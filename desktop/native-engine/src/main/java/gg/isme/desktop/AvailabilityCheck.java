package gg.isme.desktop;

/** One short-lived metadata-only invocation. Does not initialize the torrent engine. */
public final class AvailabilityCheck {
    public static void main(String[] args) {
        String result = "unverified";
        if ((args.length == 2 || args.length == 3) && args[1].length() <= 512) {
            try { result = MediaCatalog.availability(args[0], args[1],args.length==3?args[2]:""); }
            catch (Exception ignored) {}
        }
        System.out.println(result);
    }
}
