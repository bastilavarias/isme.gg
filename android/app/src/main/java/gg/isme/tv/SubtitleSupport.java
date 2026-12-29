package gg.isme.tv;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Remote subtitle metadata and SRT to WebVTT conversion, fetched on-device. */
final class SubtitleSupport {
    private static final Pattern SEASON_ONLY_TAG = Pattern.compile(
        "(?i)(?<![a-z0-9])season[ ._-]*0*([0-9]{1,3})(?![0-9])");
    private static final Pattern EPISODE_TAG = Pattern.compile(
        "(?i)(?<![a-z0-9])(?:s0*([0-9]{1,5})[ ._-]*e0*([0-9]{1,5})|0*([0-9]{1,5})x0*([0-9]{1,5}))(?![a-z0-9])");
    private static final Pattern LIMITED_TITLE = Pattern.compile(
        "(?i)\\b(forced|commentary|signs|songs|karaoke)\\b");
    private static final Pattern SDH_TITLE = Pattern.compile(
        "(?i)\\b(sdh|hi)\\b");
    private static final Pattern BRACKET_GROUP = Pattern.compile(
        "^\\s*\\[([^\\]\\r\\n]{2,40})\\]");
    private static final Pattern DASH_GROUP = Pattern.compile(
        "-([A-Za-z0-9]{2,24})(?:\\.[A-Za-z0-9]{2,4})?$");
    private static final Pattern TOKEN_SPLIT = Pattern.compile("[^a-z0-9]+");

    private String lastImdb = "";
    private String lastVideoName = "";
    private JSONArray rows = new JSONArray();
    private long revision;
    private long lastGeneration = -1;

    JSONObject tracks(String imdb, long generation) throws Exception {
        return tracks(imdb, generation, "");
    }

    JSONObject tracks(String imdb, long generation, String videoFileName) throws Exception {
        if (!imdb.matches("tt[0-9]{7,10}(?::[0-9]{1,5}:[0-9]{1,5})?")) return new JSONObject().put("tracks", new JSONArray());
        final String currentVideo = videoFileName == null ? "" : videoFileName.trim();
        final long requestRevision;
        synchronized (this) {
            if (generation < lastGeneration) throw new IOException("Stale subtitle request");
            if (generation > lastGeneration) {
                reset();
                lastGeneration = generation;
            }
            if (imdb.equals(lastImdb) && currentVideo.equals(lastVideoName) && rows.length() > 0) return publicTracks(rows);
            requestRevision = revision;
        }
        {
            JSONObject data = MediaCatalog.getJson(
                "https://opensubtitles-v3.strem.io/subtitles/"+(imdb.contains(":")?"series":"movie")+"/" + imdb + ".json", 2 * 1024 * 1024);
            JSONArray incoming = data.optJSONArray("subtitles");
            JSONArray valid = rankIncoming(incoming, imdb, currentVideo);
            synchronized (this) {
                if (requestRevision != revision) throw new IOException("Stale subtitle request");
                // Keep stable IDs if another request already populated this media.
                if (!imdb.equals(lastImdb) || !currentVideo.equals(lastVideoName) || rows.length() == 0) {
                    rows = valid;
                    lastImdb = imdb;
                    lastVideoName = currentVideo;
                }
                return publicTracks(rows);
            }
        }
    }

    static JSONArray rankIncoming(JSONArray incoming, String imdb, String videoFileName) throws Exception {
        List<JSONObject> accepted = new ArrayList<>();
        Set<String> seenUrls = new HashSet<>();
        if (incoming != null) for (int i = 0; i < incoming.length() && accepted.size() < 150; i++) {
            JSONObject item = incoming.optJSONObject(i);
            if (item == null) continue;
            String url = item.optString("url");
            String lang = item.optString("lang");
            if (!allowed(url) || !lang.matches("[a-z]{2,3}") || !seenUrls.add(url)) continue;
            String subName = item.optString("subtitleFileName", "");
            if (conflictingSubtitleEpisode(subName, imdb)) continue;
            JSONObject copy = new JSONObject(item.toString());
            copy.put("_score", scoreMatch(subName, videoFileName, imdb));
            accepted.add(copy);
        }
        accepted.sort((a, b) -> Integer.compare(b.optInt("_score", 0), a.optInt("_score", 0)));
        JSONArray valid = new JSONArray();
        for (JSONObject item : accepted) valid.put(item);
        return valid;
    }

    static boolean conflictingSubtitleEpisode(String subtitleName, String imdb) {
        if (subtitleName == null || subtitleName.isEmpty() || !imdb.contains(":")) return false;
        if (MediaFileIdentity.conflictingEpisode(subtitleName, imdb)) return true;
        String[] parts = imdb.split(":");
        if (parts.length != 3) return false;
        int expectedSeason = Integer.parseInt(parts[1]);
        Matcher seasonOnly = SEASON_ONLY_TAG.matcher(subtitleName);
        boolean foundSeason = false;
        while (seasonOnly.find()) {
            foundSeason = true;
            if (Integer.parseInt(seasonOnly.group(1)) == expectedSeason) return false;
        }
        return foundSeason;
    }

    static int scoreMatch(String subtitleName, String videoFileName, String imdb) {
        String sub = subtitleName == null ? "" : subtitleName.trim();
        if (sub.isEmpty()) return 0;
        int score = 0;
        if (imdb != null && imdb.contains(":")) {
            String[] parts = imdb.split(":");
            if (parts.length == 3) {
                int season = Integer.parseInt(parts[1]), episode = Integer.parseInt(parts[2]);
                Matcher m = EPISODE_TAG.matcher(sub);
                while (m.find()) {
                    int s = Integer.parseInt(m.group(1) != null ? m.group(1) : m.group(3));
                    int e = Integer.parseInt(m.group(2) != null ? m.group(2) : m.group(4));
                    if (s == season && e == episode) { score += 40; break; }
                }
            }
        }
        String video = videoFileName == null ? "" : videoFileName.trim();
        if (!video.isEmpty()) {
            String videoGroup = releaseGroup(video);
            String subGroup = releaseGroup(sub);
            if (!videoGroup.isEmpty() && videoGroup.equals(subGroup)) score += 25;
            Set<String> videoTokens = releaseTokens(video);
            Set<String> subTokens = releaseTokens(sub);
            int shared = 0;
            for (String token : subTokens) {
                if (videoTokens.contains(token)) shared++;
            }
            score += Math.min(60, shared * 10);
        }
        if (LIMITED_TITLE.matcher(sub).find()) score -= 20;
        if (SDH_TITLE.matcher(sub).find()) score -= 2;
        return score;
    }

    private static String releaseGroup(String name) {
        Matcher bracket = BRACKET_GROUP.matcher(name);
        if (bracket.find()) return bracket.group(1).trim().toLowerCase(Locale.ROOT);
        Matcher dash = DASH_GROUP.matcher(name);
        if (dash.find()) return dash.group(1).trim().toLowerCase(Locale.ROOT);
        return "";
    }

    private static Set<String> releaseTokens(String name) {
        Set<String> tokens = new HashSet<>();
        for (String part : TOKEN_SPLIT.split(name.toLowerCase(Locale.ROOT))) {
            if (part.length() < 3) continue;
            if (part.equals("srt") || part.equals("vtt") || part.equals("mkv") || part.equals("mp4") || part.equals("avi")) continue;
            if (part.equals("eng") || part.equals("english") || part.equals("sub") || part.equals("subs") || part.equals("subtitle")) continue;
            tokens.add(part);
        }
        return tokens;
    }

    private static JSONObject publicTracks(JSONArray rows) throws Exception {
        JSONArray publicItems = new JSONArray();
        for (int i = 0; i < rows.length(); i++) {
            JSONObject item = rows.getJSONObject(i);
            String lang = item.optString("lang", "eng");
            String label = "eng".equals(lang) ? "English" : "fil".equals(lang) ? "Filipino" :
                "tgl".equals(lang) ? "Tagalog" : "kor".equals(lang) ? "Korean" : lang.toUpperCase(Locale.ROOT);
            publicItems.put(new JSONObject()
                .put("id", i).put("lang", lang).put("label", label)
                .put("name", item.optString("subtitleFileName", "Subtitle"))
                .put("origin", "OpenSubtitles").put("score", item.optInt("_score", 0)));
        }
        return new JSONObject().put("tracks", publicItems);
    }

    byte[] subtitle(int id, double offsetSeconds, long generation) throws Exception {
        final String address;
        synchronized (this) {
            if (generation != lastGeneration || id < 0 || id >= rows.length() || Double.isNaN(offsetSeconds) || Math.abs(offsetSeconds) > 30)
                throw new IOException("Invalid subtitle selection");
            address = rows.getJSONObject(id).optString("url");
        }
        if (!allowed(address)) throw new IOException("Subtitle URL rejected");
        HttpURLConnection connection = (HttpURLConnection) new URL(address).openConnection();
        connection.setInstanceFollowRedirects(false);
        connection.setConnectTimeout(10000);
        connection.setReadTimeout(15000);
        ByteArrayOutputStream buffer = new ByteArrayOutputStream();
        try {
            if (connection.getResponseCode() != 200) throw new IOException("Subtitle service unavailable");
            try (InputStream in = connection.getInputStream()) {
                byte[] chunk = new byte[4096];
                int n;
                while ((n = in.read(chunk)) != -1) {
                    if (buffer.size() + n > 768 * 1024) throw new IOException("Subtitle too large");
                    buffer.write(chunk, 0, n);
                }
            }
        } finally { connection.disconnect(); }
        String raw = buffer.toString("UTF-8").replaceFirst("^\uFEFF", "").replace("\r\n", "\n").replace("\r", "\n");
        String vtt = raw.startsWith("WEBVTT") ? raw : "WEBVTT\n\n" + raw;
        Pattern time = Pattern.compile("(\\d{2}:\\d{2}:\\d{2})[,.](\\d{3})");
        Matcher m = time.matcher(vtt);
        StringBuffer shifted = new StringBuffer();
        while (m.find()) {
            String[] hms = m.group(1).split(":");
            long ms = (((Long.parseLong(hms[0]) * 60 + Long.parseLong(hms[1])) * 60
                + Long.parseLong(hms[2])) * 1000 + Long.parseLong(m.group(2)));
            ms = Math.max(0, ms + Math.round(offsetSeconds * 1000));
            long hours = ms / 3600000, minutes = (ms / 60000) % 60;
            long seconds = (ms / 1000) % 60, remainder = ms % 1000;
            m.appendReplacement(shifted, String.format(Locale.ROOT, "%02d:%02d:%02d.%03d",
                hours, minutes, seconds, remainder));
        }
        m.appendTail(shifted);
        return shifted.toString().getBytes(StandardCharsets.UTF_8);
    }

    synchronized void reset() { revision++; rows = new JSONArray(); lastImdb = ""; lastVideoName = ""; }

    private static boolean allowed(String value) {
        try {
            URL url = new URL(value);
            return "https".equals(url.getProtocol())
                && url.getHost().matches("(?i)subs[0-9]+\\.strem\\.io")
                && url.getPath().startsWith("/en/download/")
                && url.getUserInfo() == null
                && value.length() < 1024;
        } catch (Exception error) { return false; }
    }
}
