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
        File root=new File(app.getFilesDir(),"offline-v1");
        File file=new File(root,id+"."+ext);
        if(!file.getCanonicalFile().equals(file.getAbsoluteFile())||!file.isFile())throw new IOException("Missing private video");
        return file;
    }
    private Uri owned(String id,String locator) throws IOException{
        if(id==null||!id.matches("[a-f0-9]{32}")||locator==null||!locator.equals(journal.getString(id,"")))throw new IOException("Unknown offline media");
        Uri uri=Uri.parse(locator);
        if(!"content".equals(uri.getScheme())||!"media".equals(uri.getAuthority()))throw new IOException("Invalid media URI");
        return uri;
    }
    private boolean complete(Uri uri,long size){
        try(var cursor=resolver.query(uri,new String[]{MediaStore.Video.Media.SIZE,MediaStore.Video.Media.IS_PENDING},null,null,null)){
            return cursor!=null&&cursor.moveToFirst()&&cursor.getLong(0)==size&&cursor.getInt(1)==0;
        }catch(Exception e){return false;}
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
            if(complete(old,size))return previous;
            resolver.delete(old,null,null);
            if(!journal.edit().remove(id).commit())throw new IOException("Journal unavailable");
        }
        ContentValues row=new ContentValues();
        row.put(MediaStore.Video.Media.DISPLAY_NAME,name);
        row.put(MediaStore.Video.Media.MIME_TYPE,mime(ext));
        row.put(MediaStore.Video.Media.RELATIVE_PATH,DIR);
        row.put(MediaStore.Video.Media.IS_PENDING,1);
        Uri uri=resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI,row);
        if(uri==null)throw new IOException("Could not reserve gallery file");
        try{
            if(!journal.edit().putString(id,uri.toString()).commit())throw new IOException("Journal unavailable");
            MessageDigest hash=MessageDigest.getInstance("SHA-256");
            long count=0;
            try(InputStream input=new FileInputStream(source);OutputStream output=resolver.openOutputStream(uri,"w")){
                if(output==null)throw new IOException("Gallery storage unavailable");
                byte[] buffer=new byte[256*1024];int n;
                while((n=input.read(buffer))!=-1){output.write(buffer,0,n);hash.update(buffer,0,n);count+=n;}
                output.flush();
            }
            if(count!=size||!hex(hash.digest()).equals(digest))throw new IOException("File integrity failed");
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
        if(!expected.equals(file))throw new IOException("Invalid path");
        return androidx.core.content.FileProvider.getUriForFile(app,app.getPackageName()+".fileprovider",file);
    }
    static String mime(String ext){
        switch(ext){case "mkv":return "video/x-matroska";case "webm":return "video/webm";case "mov":return "video/quicktime";default:return "video/mp4";}
    }
}
