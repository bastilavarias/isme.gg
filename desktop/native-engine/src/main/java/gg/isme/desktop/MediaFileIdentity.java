package gg.isme.desktop;

import java.text.Normalizer;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Reject only explicit, contradictory release-year evidence. A filename
 * is not an authoritative media ID; unknown years are not invented. */
final class MediaFileIdentity {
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
}
