package gg.isme.tv;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import java.io.*;
import java.security.MessageDigest;
import java.util.Locale;

/** Only app-owned, verified offline files may be published or opened. */
final class OfflineMediaStore {
    private static final String DIR=Environment.DIRECTORY_MOVIES+"/isme.gg/";
    private final Context app;
    private final ContentResolver resolver;
    private final SharedPreferences journal;
    OfflineMediaStore(Context context){
        app=context.getApplicationContext();
        resolver=app.getContentResolver();
        journal=app.getSharedPreferences("offline-media-v1",Context.MODE_PRIVATE);
    }
    static boolean supported(){return Build.VERSION.SDK_INT>=29;}
    private static void validate(String id,String ext) throws IOException{
        if(id==null||!id.matches("[a-f0-9]{32}")||ext==null||!ext.matches("mp4|m4v|webm|mkv|mov"))throw new IOException("Invalid offline file");
    }
    private File privateFile(String id,String ext) throws IOException{
        validate(id,ext);
        // Android may return an app-directory alias (for example /data/data
        // versus /data/user/0). Resolve the trusted root before checking a child.
        File root=new File(app.getFilesDir().getCanonicalFile(),"offline-v1");
        if(!root.getCanonicalFile().equals(root))throw new IOException("Invalid private directory");
        File file=new File(root,id+"."+ext);
        if(!file.getCanonicalFile().equals(file)||!file.isFile())throw new IOException("Missing private video");
        return file;
    }
    private Uri owned(String id,String locator) throws IOException{
        if(id==null||!id.matches("[a-f0-9]{32}")||locator==null||!locator.equals(journal.getString(id,"")))throw new IOException("Unknown offline media");
        Uri uri=Uri.parse(locator);
        if(!"content".equals(uri.getScheme())||!"media".equals(uri.getAuthority()))throw new IOException("Invalid media URI");
        return uri;
    }
    // The media scanner's SIZE column can lag after publication. Check the
    // actual open file descriptor instead of relying on indexed metadata.
    private int pending(Uri uri) throws IOException{
        try(var cursor=resolver.query(uri,new String[]{MediaStore.Video.Media.IS_PENDING},null,null,null)){
            if(cursor==null)throw new IOException("Could not query gallery file");
            return cursor.moveToFirst()?cursor.getInt(0):-1;
        }
    }
    private boolean exactSize(Uri uri,long size) throws IOException{
        try(var fd=resolver.openFileDescriptor(uri,"r")){
            return fd!=null&&fd.getStatSize()==size;
        }
    }
    private boolean complete(Uri uri,long size) throws IOException{
        return pending(uri)==0&&exactSize(uri,size);
    }
    private boolean matchesDigest(Uri uri,String digest) throws Exception{
        MessageDigest hash=MessageDigest.getInstance("SHA-256");
        try(InputStream input=resolver.openInputStream(uri)){
            if(input==null)return false;
            byte[] buffer=new byte[256*1024];int n;
            while((n=input.read(buffer))!=-1)hash.update(buffer,0,n);
        }
        return hex(hash.digest()).equals(digest);
    }
    boolean readable(String id,String locator,long size) throws IOException{
        return supported()&&complete(owned(id,locator),size);
    }
    private static String hex(byte[] data){
        StringBuilder s=new StringBuilder();for(byte b:data)s.append(String.format(Locale.ROOT,"%02x",b&255));return s.toString();
    }
    String publish(String id,String ext,String name,long size,String digest) throws Exception{
        if(!supported())throw new IOException("Shared gallery unavailable");
        File source=privateFile(id,ext);
        if(size<=0||source.length()!=size||digest==null||!digest.matches("[a-f0-9]{64}"))throw new IOException("Invalid completed video");
        if(name==null||name.trim().isEmpty()||name.length()>240||name.contains("/")||name.contains("\\")||!name.endsWith("."+ext))throw new IOException("Invalid name");
        String previous=journal.getString(id,"");
        if(!previous.isEmpty()){
            Uri old=owned(id,previous);
            int state=pending(old);
            if(state==0){
                if(exactSize(old,size)&&matchesDigest(old,digest))return previous;
                // A public file may have been edited externally. Never delete
                // it just because it no longer matches our original download.
                throw new IOException("Existing gallery file differs");
            }
            if(state==1)resolver.delete(old,null,null);
            else if(state!=-1)throw new IOException("Unknown gallery state");
            if(!journal.edit().remove(id).commit())throw new IOException("Journal unavailable");
        }
        ContentValues row=new ContentValues();
        row.put(MediaStore.Video.Media.DISPLAY_NAME,name);
        row.put(MediaStore.Video.Media.MIME_TYPE,mime(ext));
        row.put(MediaStore.Video.Media.RELATIVE_PATH,DIR);
        row.put(MediaStore.Video.Media.IS_PENDING,1);
        if(!MediaStore.getExternalVolumeNames(app).contains(MediaStore.VOLUME_EXTERNAL_PRIMARY))
            throw new IOException("Primary shared storage unavailable");
        Uri uri=resolver.insert(MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),row);
        if(uri==null)throw new IOException("Could not reserve gallery file");
        try{
            if(!journal.edit().putString(id,uri.toString()).commit())throw new IOException("Journal unavailable");
            MessageDigest hash=MessageDigest.getInstance("SHA-256");
            long count=0;
            var descriptor=resolver.openFileDescriptor(uri,"w");
            if(descriptor==null)throw new IOException("Gallery storage unavailable");
            try(FileOutputStream output=new android.os.ParcelFileDescriptor.AutoCloseOutputStream(descriptor);
                InputStream input=new FileInputStream(source)){
                byte[] buffer=new byte[256*1024];int n;
                while((n=input.read(buffer))!=-1){output.write(buffer,0,n);hash.update(buffer,0,n);count+=n;}
                output.flush();output.getFD().sync();
            }
            if(count!=size||!hex(hash.digest()).equals(digest)||!exactSize(uri,size))
                throw new IOException("File integrity failed");
            ContentValues done=new ContentValues();done.put(MediaStore.Video.Media.IS_PENDING,0);
            if(resolver.update(uri,done,null,null)!=1||!complete(uri,size))throw new IOException("Could not finalize gallery file");
            return uri.toString();
        }catch(Exception e){
            try{resolver.delete(uri,null,null);journal.edit().remove(id).commit();}catch(Exception ignored){}
            throw e;
        }
    }
    void delete(String id,String locator) throws IOException{
        if(!supported())throw new IOException("Shared gallery unavailable");
        Uri uri=owned(id,locator);resolver.delete(uri,null,null);
        journal.edit().remove(id).commit();
    }
    Uri externalUri(String locator) throws IOException{
        if(locator==null)throw new IOException("Missing video");
        if(locator.startsWith("content:")){
            // Grant only a URI recorded by our own publication journal.
            if(!journal.getAll().containsValue(locator))throw new IOException("Unknown video");
            Uri uri=Uri.parse(locator);
            if(!"media".equals(uri.getAuthority()))throw new IOException("Invalid media");
            return uri;
        }
        File file=new File(locator);
        String name=file.getName();int dot=name.lastIndexOf('.');
        if(dot<0)throw new IOException("Invalid video");
        File expected=privateFile(name.substring(0,dot),name.substring(dot+1));
        if(!expected.equals(file.getCanonicalFile()))throw new IOException("Invalid path");
        return androidx.core.content.FileProvider.getUriForFile(app,app.getPackageName()+".fileprovider",expected);
    }
    // Report only allowlisted messages; provider exceptions may contain
    // private paths and filenames.
    static String userError(Exception e){
        if(e instanceof SecurityException)return "Android denied access to shared storage.";
        if(e instanceof IllegalArgumentException)return "Android rejected the gallery destination or video format.";
        if(e instanceof IOException){
            String message=e.getMessage();
            if(message!=null)switch(message){
                case "Missing private video":case "Invalid completed video":
                case "Invalid name":case "Invalid private directory":case "Existing gallery file differs":
                case "Primary shared storage unavailable":case "Could not reserve gallery file":
                case "Gallery storage unavailable":case "File integrity failed":
                case "Could not finalize gallery file":case "Journal unavailable":
                case "Shared gallery unavailable":case "Could not query gallery file":
                case "Unknown gallery state":case "Unknown offline media":
                    return message+".";
            }
            Throwable cause=e;
            while(cause!=null){
                if(cause instanceof android.system.ErrnoException&&
                    ((android.system.ErrnoException)cause).errno==android.system.OsConstants.ENOSPC)
                    return "Not enough free space to save the gallery copy.";
                cause=cause.getCause();
            }
            return "Could not write or verify the shared video. Check free storage.";
        }
        return "Shared storage export failed ("+e.getClass().getSimpleName()+").";
    }
    static String mime(String ext){
        switch(ext){case "mkv":return "video/x-matroska";case "webm":return "video/webm";case "mov":return "video/quicktime";default:return "video/mp4";}
    }
}
