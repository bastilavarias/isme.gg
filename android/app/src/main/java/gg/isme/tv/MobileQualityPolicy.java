package gg.isme.tv;

import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Default quality preference for mobile playback, not a bitrate cap.
 * Unknown connectivity and TV preserve the existing policy. */
enum MobileQualityPolicy {
    LEGACY, CELLULAR, WIFI;

    static MobileQualityPolicy forNetwork(boolean tv, boolean wifi, boolean cellular) {
        if (tv) return LEGACY;
        if (wifi) return WIFI;
        return cellular ? CELLULAR : LEGACY;
    }

    private static final Pattern RESOLUTION = Pattern.compile(
        "(?i)(?<![a-z0-9])(144|240|360|480|540|576|720|1080|1440|2160|4320)p(?![a-z0-9])");

    static String quality(String... evidence) {
        for (String value : evidence) {
            if (value == null) continue;
            Matcher match = RESOLUTION.matcher(value);
            String found = null;
            while (match.find()) {
                String label = match.group(1) + "p";
                if (found != null && !found.equals(label)) return "Unknown";
                found = label;
            }
            if (found != null) return found;
            if (Pattern.compile("(?i)(?<![a-z0-9])4k(?![a-z0-9])").matcher(value).find()) return "2160p";
        }
        return "Unknown";
    }

    static int height(String quality) {
        if (quality == null || !RESOLUTION.matcher(quality.toLowerCase(Locale.ROOT)).matches()) return 0;
        return Integer.parseInt(quality.substring(0, quality.length() - 1));
    }

    /** Lower priority value sorts first. Unknown resolution is never called low quality. */
    int priority(String quality) {
        int height = height(quality);
        if (height == 0) return Integer.MAX_VALUE;
        if (this == CELLULAR) return height;
        if (this == WIFI) {
            if (height == 1080) return 0;
            return height < 1080 ? 1080 - height : 10000 + height;
        }
        return 0;
    }

    int compare(String a, long aBytes, int aScore, String b, long bBytes, int bScore) {
        if (this != LEGACY) {
            int byQuality = Integer.compare(priority(a), priority(b));
            if (byQuality != 0) return byQuality;
            if (this == CELLULAR && height(a) > 0) {
                long first = aBytes > 0 ? aBytes : Long.MAX_VALUE;
                long second = bBytes > 0 ? bBytes : Long.MAX_VALUE;
                int bySize = Long.compare(first, second);
                if (bySize != 0) return bySize;
            }
        }
        return Integer.compare(bScore, aScore);
    }
}
