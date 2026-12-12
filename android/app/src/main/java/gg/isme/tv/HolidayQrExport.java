package gg.isme.tv;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import java.io.IOException;
import java.io.OutputStream;

/** Preserve the original JPEG bytes; no screenshot, scaling or recompression. */
final class HolidayQrExport {
    static final String NAME="ismegg-namamasko.jpg";
    static final String MIME="image/jpeg";
    private HolidayQrExport(){}
    static boolean valid(byte[] data){
        return data!=null&&data.length>=4&&data.length<=8*1024*1024&&
            (data[0]&255)==255&&(data[1]&255)==216&&(data[2]&255)==255;
    }
    static void write(ContentResolver resolver,Uri uri,byte[] data)throws IOException{
        try(OutputStream out=resolver.openOutputStream(uri,"w")){
            if(out==null)throw new IOException("Storage unavailable");
            out.write(data);out.flush();
        }
    }
    static void saveGallery(Context context,byte[] data)throws IOException{
        if(Build.VERSION.SDK_INT<29)throw new IOException("Document picker required");
        ContentResolver resolver=context.getContentResolver();
        ContentValues row=new ContentValues();
        row.put(MediaStore.Images.Media.DISPLAY_NAME,NAME);
        row.put(MediaStore.Images.Media.MIME_TYPE,MIME);
        row.put(MediaStore.Images.Media.RELATIVE_PATH,Environment.DIRECTORY_PICTURES+"/isme.gg");
        row.put(MediaStore.Images.Media.IS_PENDING,1);
        Uri uri=resolver.insert(MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),row);
        if(uri==null)throw new IOException("Gallery unavailable");
        boolean published=false;
        try{
            write(resolver,uri,data);
            ContentValues done=new ContentValues();
            done.put(MediaStore.Images.Media.IS_PENDING,0);
            if(resolver.update(uri,done,null,null)!=1)throw new IOException("Could not finalize image");
            published=true;
        }finally{
            if(!published)try{resolver.delete(uri,null,null);}catch(Exception ignored){}
        }
    }
}
