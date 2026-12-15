package gg.isme.tv;
public final class MusicFilterPolicyTest {
    private static void expect(boolean value){if(!value)throw new AssertionError();}
    public static void main(String[] args){
        String page="https://music.youtube.com/";
        expect(MusicFilterPolicy.allowedNavigation(page));
        expect(!MusicFilterPolicy.allowedNavigation("intent://music.youtube.com"));
        expect(!MusicFilterPolicy.allowedNavigation("https://music.youtube.com.evil.example/"));
        expect(MusicFilterPolicy.eligible("https://tracking.example/pixel",page,"GET",false,false));
        for(String url:new String[]{"https://www.youtube.com/api","https://r1.googlevideo.com/videoplayback","https://ad.doubleclick.net/test","https://tracking.example/file.mp4","https://tracking.example/file.m3u8"}){
            expect(!MusicFilterPolicy.eligible(url,page,"GET",false,false));
        }
        expect(!MusicFilterPolicy.eligible("https://tracking.example/pixel",page,"POST",false,false));
        expect(!MusicFilterPolicy.eligible("https://tracking.example/pixel",page,"GET",true,false));
        expect(!MusicFilterPolicy.eligible("https://tracking.example/pixel",page,"GET",false,true));
        expect(MusicFilterPolicy.validatedRules("||ads.example^\n@@||ads.example^").contains("@@"));
        expect(MusicFilterPolicy.validatedRules("example##body").equals(MusicFilterPolicy.DEFAULT_RULES));
        System.out.println("MusicFilterPolicy tests passed");
    }
}
