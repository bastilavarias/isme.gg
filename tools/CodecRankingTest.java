package gg.isme.tv;

public final class CodecRankingTest {
    private static void check(boolean result,String label){if(!result)throw new AssertionError(label);}
    public static void main(String[] args){
        var avc=CodecRanking.Codec.AVC;
        var mpeg4=CodecRanking.Codec.MPEG4;
        var unknown=CodecRanking.Codec.UNKNOWN;
        var hevc=CodecRanking.Codec.HEVC;
        var limited=CodecRanking.Support.LIMITED;
        var hardware=CodecRanking.Support.HARDWARE;
        var supported=CodecRanking.Support.SUPPORTED;
        var uncertain=CodecRanking.Support.UNKNOWN;
        check(CodecRanking.classify("Fixture.1080p.mp4")==unknown,"MP4 container is not a codec");
        check(CodecRanking.classify("Fixture.1080p.mkv")==unknown,"MKV container is not a codec");
        check(CodecRanking.classify("Fixture.H.264.mp4")==avc,"AVC");
        check(CodecRanking.classify("Fixture.XviD.mp4")==mpeg4,"XviD");
        check(CodecRanking.classify("Fixture.DivX")==mpeg4,"DivX");
        check(CodecRanking.classify("video/mp4v-es")==mpeg4,"MPEG4 MIME");
        check(CodecRanking.classify("Fixture.MPEG-4.Part.2")==mpeg4,"MPEG4 Part 2");
        check(CodecRanking.classify("Fixture.HEVC")==hevc,"HEVC");
        check(CodecRanking.classify("Fixture.AV1")==CodecRanking.Codec.AV1,"AV1");
        check(CodecRanking.classify("Fixture.VP9")==CodecRanking.Codec.VP9,"VP9");
        check(CodecRanking.classify("Fixture.x264","x265")==avc,"Filename priority");
        check(CodecRanking.classify("Fixture.x264.x265")==unknown,"Conflicting hints");
        check(CodecRanking.classify("Fixture.AVCinema")==unknown,"Token boundary");
        CodecRanking.Capabilities fake=(codec,height)->codec==mpeg4&&height>288?limited:
            codec==avc&&height<=1080&&height>0?hardware:uncertain;
        check(CodecRanking.support(mpeg4,"1080p",fake)==limited,"Emulator MPEG4 limit");
        check(CodecRanking.support(avc,"1080p",fake)==hardware,"Emulator AVC");
        check(CodecRanking.support(unknown,"1080p",fake)==uncertain,"Unknown remains eligible");
        check(CodecRanking.support(avc,"1080p",null)==uncertain,"No capability lookup");
        check(CodecRanking.tier(limited)>CodecRanking.tier(uncertain),"Demote limited, never exclude");
        check(CodecRanking.compare(MobileQualityPolicy.WIFI,"1080p",100,200,limited,
            "720p",200,50,hardware)>0,"Known limit precedes Wi-Fi resolution preference");
        check(CodecRanking.compare(MobileQualityPolicy.CELLULAR,"480p",100,200,limited,
            "720p",200,50,uncertain)>0,"Known limit precedes cellular size preference");
        check(CodecRanking.compare(MobileQualityPolicy.WIFI,"1080p",100,10,uncertain,
            "720p",200,100,hardware)<0,"Unknown hints retain network resolution policy");
        check(CodecRanking.compare(MobileQualityPolicy.WIFI,"1080p",100,100,hardware,
            "1080p",200,80,uncertain)<0,"Rank within a quality");
        check(CodecRanking.bonus(avc,hardware)>CodecRanking.bonus(mpeg4,supported)+90,"AVC beats max seeder advantage for legacy codec");
        check(CodecRanking.bonus(hevc,hardware)>CodecRanking.bonus(hevc,uncertain),"Hardware-aware HEVC");
        check(CodecRanking.bonus(unknown,uncertain)==0,"Neutral unknown");
        System.out.println("CodecRanking checks passed");
    }
}
