package gg.isme.tv;

public final class MobileQualityPolicyTest {
    private static void check(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }

    public static void main(String[] args) {
        MobileQualityPolicy data = MobileQualityPolicy.CELLULAR;
        MobileQualityPolicy wifi = MobileQualityPolicy.WIFI;
        MobileQualityPolicy legacy = MobileQualityPolicy.LEGACY;
        check(MobileQualityPolicy.forNetwork(false,false,true)==data,"Cellular");
        check(MobileQualityPolicy.forNetwork(false,true,false)==wifi,"Wi-Fi");
        check(MobileQualityPolicy.forNetwork(false,true,true)==wifi,"Wi-Fi takes precedence");
        check(MobileQualityPolicy.forNetwork(false,false,false)==legacy,"Unknown network");
        check(MobileQualityPolicy.forNetwork(true,false,true)==legacy,"TV unchanged");
        check(MobileQualityPolicy.quality("Fixture.360p.mp4").equals("360p"),"360p");
        check(MobileQualityPolicy.quality("Fixture.1080p.mkv","720p").equals("1080p"),"Filename takes precedence");
        check(MobileQualityPolicy.quality("360p 1080p").equals("Unknown"),"Ambiguous label");
        check(MobileQualityPolicy.quality("Fixture.4K").equals("2160p"),"4K label");
        check(MobileQualityPolicy.quality("Fixture 1080").equals("Unknown"),"No guessed resolution");
        check(data.compare("360p",500,0,"480p",100,100)<0,"Lowest known resolution first");
        check(data.compare("480p",100,0,"480p",200,100)<0,"Smaller file at same resolution");
        check(data.compare("480p",-1,0,"Unknown",10,100)<0,"Known before unknown");
        check(wifi.compare("1080p",200,0,"720p",100,100)<0,"1080p default");
        check(wifi.compare("720p",100,0,"2160p",200,100)<0,"Lower fallback before 4K");
        check(legacy.compare("480p",100,0,"720p",200,100)>0,"Legacy scoring unchanged");
        System.out.println("MobileQualityPolicy checks passed");
    }
}
