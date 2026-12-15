package gg.isme.tv;

import java.net.URI;
import java.util.Locale;

/** Music-only policy, intentionally separate from Brave's generic matcher. */
final class MusicFilterPolicy {
    static final String DEFAULT_RULES = "||scorecardresearch.com^\n||quantserve.com^\n||demdex.net^\n||outbrain.com^\n||taboola.com^";
    private static final String[] PROVIDER_HOSTS = {"music.youtube.com","www.youtube.com","youtube.com","m.youtube.com"};
    // Preserve the provider's own resources, media delivery, authentication and advertising.
    private static final String[] PROTECTED = {"youtube.com","youtu.be","youtube-nocookie.com","googlevideo.com","ytimg.com","google.com","googleapis.com","gstatic.com","googleusercontent.com","doubleclick.net","googlesyndication.com","googleadservices.com","googletagservices.com","google-analytics.com","googletagmanager.com","ggpht.com"};

    private static String host(String url) {
        try {
            URI u = URI.create(url);
            if (!"https".equalsIgnoreCase(u.getScheme()) || u.getRawUserInfo()!=null || u.getPort()!=-1 || u.getHost()==null) return "";
            return u.getHost().toLowerCase(Locale.ROOT);
        } catch (RuntimeException e) { return ""; }
    }
    private static boolean within(String host,String domain) {
        return host.equals(domain) || host.endsWith("."+domain);
    }
    static boolean allowedNavigation(String url) {
        if ("about:blank".equals(url)) return true;
        String h=host(url);
        for(String domain:PROVIDER_HOSTS) if(h.equals(domain)) return true;
        return false;
    }
    static boolean eligible(String url,String source,String method,boolean mainFrame,boolean range) {
        if(mainFrame || range || !"GET".equals(method) || url==null || source==null ||
           url.length()>8192 || !allowedNavigation(source) || "about:blank".equals(source)) return false;
        String h=host(url);
        if(h.isEmpty()) return false;
        for(String domain:PROTECTED) if(within(h,domain)) return false;
        try {
            String path=URI.create(url).getPath();
            if(path==null) return false;
            if(path.toLowerCase(Locale.ROOT).matches(".*\\.(mp4|m4a|webm|m3u8|mpd|aac|mp3|opus|ogg|ts|wav)$")) return false;
        } catch(RuntimeException ex) {return false;}
        return true;
    }
    // Signed package may supply only bounded domain rules (no scriptlets, redirects or regex).
    static String validatedRules(String raw) {
        if(raw==null || raw.length()>16384) return DEFAULT_RULES;
        String[] lines=raw.split("\\r?\\n",-1);
        if(lines.length>256) return DEFAULT_RULES;
        StringBuilder out=new StringBuilder();
        for(String line:lines) {
            if(line.isEmpty()) continue;
            if(!line.matches("(?:@@)?\\|\\|[a-z0-9](?:[a-z0-9.-]{0,251}[a-z0-9])?\\^")) return DEFAULT_RULES;
            out.append(line).append('\n');
        }
        return out.toString();
    }
    private MusicFilterPolicy(){}
}
