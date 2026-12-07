package gg.isme.tv;

import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.os.Build;
import java.util.EnumMap;
import java.util.Map;

/** Lazy, process-local snapshot. Query only on the source resolution worker,
 * never on the UI thread. Nominal resolution is a hint; no frame rate,
 * profile, bit depth or exact dimensions are known at discovery time. */
final class AndroidCodecCapabilities implements CodecRanking.Capabilities {
    private static final class Limit {
        int maxHeight, hardwareHeight;
        boolean uncertain;
    }
    private final Map<CodecRanking.Codec,Limit> limits=new EnumMap<>(CodecRanking.Codec.class);
    private boolean enumerationSucceeded;
    private AndroidCodecCapabilities(){
        try{
            MediaCodecInfo[] infos=new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos();
            for(MediaCodecInfo info:infos){
                if(info.isEncoder())continue;
                for(String mime:info.getSupportedTypes()){
                    for(CodecRanking.Codec codec:CodecRanking.Codec.values()){
                        if(codec==CodecRanking.Codec.UNKNOWN||!codec.mime.equalsIgnoreCase(mime))continue;
                        Limit limit=limits.computeIfAbsent(codec,k->new Limit());
                        try{
                            var caps=info.getCapabilitiesForType(mime);
                            if(caps.isFeatureRequired(MediaCodecInfo.CodecCapabilities.FEATURE_SecurePlayback)||
                               caps.isFeatureRequired(MediaCodecInfo.CodecCapabilities.FEATURE_TunneledPlayback))continue;
                            var video=caps.getVideoCapabilities();
                            if(video==null){limit.uncertain=true;continue;}
                            int height=video.getSupportedHeights().getUpper();
                            limit.maxHeight=Math.max(limit.maxHeight,height);
                            if(Build.VERSION.SDK_INT>=29&&info.isHardwareAccelerated())
                                limit.hardwareHeight=Math.max(limit.hardwareHeight,height);
                        }catch(RuntimeException e){limit.uncertain=true;}
                    }
                }
            }
            enumerationSucceeded=infos.length>0;
        }catch(RuntimeException|LinkageError ignored){enumerationSucceeded=false;}
    }
    private static final class Holder {
        static final AndroidCodecCapabilities INSTANCE=new AndroidCodecCapabilities();
    }
    static CodecRanking.Capabilities get(){return Holder.INSTANCE;}
    @Override public CodecRanking.Support support(CodecRanking.Codec codec,int height){
        if(!enumerationSucceeded||codec==CodecRanking.Codec.UNKNOWN)return CodecRanking.Support.UNKNOWN;
        Limit limit=limits.get(codec);
        if(limit==null)return CodecRanking.Support.LIMITED;
        if(height<=0)return CodecRanking.Support.UNKNOWN;
        if(limit.hardwareHeight>=height)return CodecRanking.Support.HARDWARE;
        if(limit.maxHeight>=height)return CodecRanking.Support.SUPPORTED;
        return limit.uncertain?CodecRanking.Support.UNKNOWN:CodecRanking.Support.LIMITED;
    }
}
