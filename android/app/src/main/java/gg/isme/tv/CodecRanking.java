package gg.isme.tv;

import java.util.Locale;
import java.util.regex.Pattern;

/** Provider hints are not inspected media tracks. Never reject a candidate
 * just because its name or the advertised device limits are uncertain. */
final class CodecRanking {
    enum Codec {
        AVC("video/avc"), HEVC("video/hevc"), AV1("video/av01"),
        MPEG4("video/mp4v-es"), VP9("video/x-vnd.on2.vp9"), UNKNOWN("");
        final String mime;
        Codec(String mime){this.mime=mime;}
    }
    enum Support { UNKNOWN, SUPPORTED, HARDWARE, LIMITED }
    interface Capabilities { Support support(Codec codec, int height); }
    private static final Pattern[] TOKENS={
        token("x264|h[._ -]?264|avc1?|avc3"),
        token("x265|h[._ -]?265|hevc|hev1|hvc1"),
        token("av1|av01"),
        token("xvid|divx|mp4v|mpeg[._ -]?4[._ -]?part[._ -]?2|mpeg[._ -]?4[._ -]?asp"),
        token("vp9|vp09")
    };
    private static Pattern token(String choices){
        return Pattern.compile("(?i)(?<![a-z0-9])(?:"+choices+")(?![a-z0-9])");
    }
    static Codec classify(String... evidence){
        for(String value:evidence){
            if(value==null||value.isEmpty())continue;
            Codec found=Codec.UNKNOWN;
            for(int i=0;i<TOKENS.length;i++){
                if(!TOKENS[i].matcher(value).find())continue;
                Codec next=Codec.values()[i];
                if(found!=Codec.UNKNOWN&&found!=next)return Codec.UNKNOWN;
                found=next;
            }
            if(found!=Codec.UNKNOWN)return found;
        }
        return Codec.UNKNOWN;
    }
    static Support support(Codec codec,String quality,Capabilities capabilities){
        if(codec==Codec.UNKNOWN||capabilities==null)return Support.UNKNOWN;
        return capabilities.support(codec,MobileQualityPolicy.height(quality));
    }
    static int tier(Support support){return support==Support.LIMITED?1:0;}
    static int compare(MobileQualityPolicy policy,String a,long aBytes,int aScore,Support aSupport,
            String b,long bBytes,int bScore,Support bSupport){
        int bySupport=Integer.compare(tier(aSupport),tier(bSupport));
        return bySupport!=0?bySupport:policy.compare(a,aBytes,aScore,b,bBytes,bScore);
    }
    static int bonus(Codec codec,Support support){
        if(support==Support.LIMITED)return -120;
        int score;
        switch(codec){
            case AVC: score=65;break;
            case HEVC:case AV1:case VP9: score=support==Support.HARDWARE?35:support==Support.SUPPORTED?0:-25;break;
            case MPEG4: score=-80;break;
            default: score=0;
        }
        return score+(support==Support.HARDWARE?10:0);
    }
}
