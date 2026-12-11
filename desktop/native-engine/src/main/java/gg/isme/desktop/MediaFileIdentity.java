package gg.isme.desktop;

import java.text.Normalizer;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Reject only explicit, contradictory release-year evidence. A filename
 * is not an authoritative media ID; unknown years are not invented. */
final class MediaFileIdentity {
    /** Explicit, candidate-local rejection; never used for session or path failures. */
    static final class CandidateIdentityFailure extends java.io.IOException {
        CandidateIdentityFailure(String reason) { super(reason); }
    }
    private static final Pattern EPISODE_TAG = Pattern.compile(
        "(?i)(?<![a-z0-9])(?:s([0-9]{1,5})[ ._-]*e([0-9]{1,5})|([0-9]{1,5})x([0-9]{1,5}))(?![a-z0-9])");
    private static final Pattern EPISODE_SPAN = Pattern.compile(
        "(?i)^(?:[ ._]*e[0-9]{1,5}|[ ._]*-[ ._]*(?:s[0-9]{1,5}[ ._-]*e|e)?[0-9]{1,5})(?![a-z0-9])");
    private static String normalize(String value) {
        return Normalizer.normalize(value == null ? "" : value, Normalizer.Form.NFKD)
            .replaceAll("\\p{M}+", "").toLowerCase(Locale.ROOT)
            .replaceAll("[^\\p{L}\\p{N}]+", " ").trim();
    }
    static String year(String value) {
        if(value==null)return "";
        Matcher match=Pattern.compile("^(\\d{4})(?:$|\\D)").matcher(value.trim());
        if(!match.find())return "";
        int n=Integer.parseInt(match.group(1));
        return n>=1888&&n<=2100?match.group(1):"";
    }
    static boolean conflictingYear(String filename,String title,String expected) {
        String wanted=year(expected), label=normalize(title), actual=normalize(filename);
        if(wanted.isEmpty()||label.isEmpty()||!actual.startsWith(label+" "))return false;
        String found=year(actual.substring(label.length()+1));
        return !found.isEmpty()&&!found.equals(wanted);
    }

    static boolean conflictingEpisode(String filename, String episodeKey) {
        if (!episodeKey.matches("tt[0-9]{7,10}:[0-9]{1,5}:[0-9]{1,5}")) return false;
        String[] parts = episodeKey.split(":");
        int season = Integer.parseInt(parts[1]), episode = Integer.parseInt(parts[2]);
        Matcher tag = EPISODE_TAG.matcher(filename);
        boolean found = false;
        while (tag.find()) {
            // A compound filename can legitimately contain the requested episode.
            if (EPISODE_SPAN.matcher(filename.substring(tag.end())).find()) return false;
            found = true;
            int seasonGroup = tag.group(1) == null ? 3 : 1;
            if (Integer.parseInt(tag.group(seasonGroup)) == season &&
                Integer.parseInt(tag.group(seasonGroup + 1)) == episode) return false;
        }
        return found;
    }
}
