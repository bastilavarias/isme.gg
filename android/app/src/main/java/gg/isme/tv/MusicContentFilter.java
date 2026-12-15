package gg.isme.tv;

/** Native Brave matcher. No URL logging or telemetry. */
final class MusicContentFilter {
    private static final boolean LOADED;
    static {
        boolean ok=false;
        try {System.loadLibrary("isme_music_filter");ok=true;}
        catch(LinkageError | SecurityException ignored){}
        LOADED=ok;
    }
    private static native boolean nativeConfigure(String rules);
    private static native boolean nativeMatches(String url,String source);
    private final boolean available;
    MusicContentFilter(String rules) {
        boolean ok=false;
        if(LOADED) {
            try {ok=nativeConfigure(MusicFilterPolicy.validatedRules(rules));}
            catch(RuntimeException | LinkageError ignored){}
        }
        available=ok;
    }
    boolean available(){return available;}
    boolean matches(String url,String source){
        if(!available)return false;
        try{return nativeMatches(url,source);}
        catch(RuntimeException | LinkageError ignored){return false;}
    }
}
