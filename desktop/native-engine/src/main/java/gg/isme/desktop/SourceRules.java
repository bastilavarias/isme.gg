package gg.isme.desktop;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Lightweight, fail-open remote source ranking & blocking rules.
 * Fetches schema v1 JSON with ETag/304 caching and falls back to bundled defaults.
 */
final class SourceRules {
    static final int SCHEMA_VERSION = 1;
    static final int MAX_BYTES = 64 * 1024;
    static final int DEFAULT_TTL_SECONDS = 900;
    static final int FETCH_TIMEOUT_MS = 3000;

    static final class PreferRule {
        final List<String> allTokens;
        final String infoHash;

        PreferRule(List<String> allTokens, String infoHash) {
            this.allTokens = allTokens;
            this.infoHash = infoHash;
        }

        boolean matches(String lowerName, String lowerHash) {
            if (!infoHash.isEmpty() && !infoHash.equals(lowerHash)) return false;
            for (String token : allTokens) {
                if (!lowerName.contains(token)) return false;
            }
            return !infoHash.isEmpty() || !allTokens.isEmpty();
        }
    }

    static final class TitleRule {
        final String matchTitle;
        final List<PreferRule> prefer;
        final Set<String> blockHashes;
        final List<String> blockTokens;

        TitleRule(String matchTitle, List<PreferRule> prefer, Set<String> blockHashes, List<String> blockTokens) {
            this.matchTitle = matchTitle;
            this.prefer = prefer;
            this.blockHashes = blockHashes;
            this.blockTokens = blockTokens;
        }
    }

    final int schema;
    final int ttlSeconds;
    final List<String> boostTokens;
    final List<String> demoteTokens;
    final List<String> blockTokens;
    final Map<String, TitleRule> titlesByImdb;
    final Map<String, TitleRule> titlesByName;

    private static final SourceRules BUNDLED_DEFAULT = buildBundledDefault();
    private static final AtomicReference<SourceRules> ACTIVE = new AtomicReference<>(BUNDLED_DEFAULT);
    private static final AtomicBoolean REFRESHING = new AtomicBoolean(false);
    private static volatile String configuredUrl = "";
    private static volatile File configuredCacheFile = null;
    private static volatile String cachedEtag = "";
    private static volatile long nextRefreshAtMs = 0L;

    SourceRules(int schema, int ttlSeconds, List<String> boostTokens, List<String> demoteTokens,
                List<String> blockTokens, Map<String, TitleRule> titlesByImdb) {
        this.schema = schema;
        this.ttlSeconds = ttlSeconds;
        this.boostTokens = Collections.unmodifiableList(boostTokens);
        this.demoteTokens = Collections.unmodifiableList(demoteTokens);
        this.blockTokens = Collections.unmodifiableList(blockTokens);
        this.titlesByImdb = Collections.unmodifiableMap(titlesByImdb);
        Map<String, TitleRule> byName = new HashMap<>();
        for (TitleRule tr : titlesByImdb.values()) {
            if (!tr.matchTitle.isEmpty()) byName.put(tr.matchTitle, tr);
        }
        this.titlesByName = Collections.unmodifiableMap(byName);
    }

    static SourceRules bundledDefault() {
        return BUNDLED_DEFAULT;
    }

    static SourceRules current() {
        return ACTIVE.get();
    }

    static void setForTesting(SourceRules rules) {
        ACTIVE.set(rules == null ? BUNDLED_DEFAULT : rules);
    }

    static void resetForTesting() {
        ACTIVE.set(BUNDLED_DEFAULT);
        configuredUrl = "";
        configuredCacheFile = null;
        cachedEtag = "";
        nextRefreshAtMs = 0L;
    }

    static void configure(String url, File cacheFile) {
        String clean = url == null ? "" : url.trim();
        configuredUrl = clean;
        configuredCacheFile = cacheFile;
        cachedEtag = "";
        nextRefreshAtMs = 0L;
        if (cacheFile != null && cacheFile.isFile()) {
            try {
                byte[] raw = readBounded(new FileInputStream(cacheFile), MAX_BYTES);
                ACTIVE.set(parse(new String(raw, StandardCharsets.UTF_8)));
            } catch (Exception ignored) {
                // Keep bundled default if local cache is corrupt.
            }
        }
        if (!clean.isEmpty()) refreshAsync();
    }

    static void refreshAsync() {
        String url = configuredUrl;
        if (url.isEmpty()) return;
        if (System.currentTimeMillis() < nextRefreshAtMs) return;
        if (!REFRESHING.compareAndSet(false, true)) return;
        Thread t = new Thread(() -> {
            try {
                fetchAndApply(url, configuredCacheFile, false);
            } catch (Exception ignored) {
                // Fail open: keep active valid ruleset.
            } finally {
                REFRESHING.set(false);
            }
        }, "isme-source-rules");
        t.setDaemon(true);
        t.start();
    }

    static boolean fetchAndApply(String address, File cacheFile, boolean allowLocalHttp) throws Exception {
        URL url = new URL(address);
        String proto = url.getProtocol() == null ? "" : url.getProtocol().toLowerCase(Locale.ROOT);
        boolean isLoopback = "127.0.0.1".equals(url.getHost()) || "localhost".equalsIgnoreCase(url.getHost());
        if (!"https".equals(proto) && !(allowLocalHttp && "http".equals(proto) && isLoopback)) {
            throw new IOException("HTTPS required for source rules");
        }
        HttpURLConnection conn = (HttpURLConnection) url.openConnection();
        conn.setConnectTimeout(FETCH_TIMEOUT_MS);
        conn.setReadTimeout(FETCH_TIMEOUT_MS);
        conn.setInstanceFollowRedirects(false);
        conn.setRequestProperty("Accept", "application/json");
        conn.setRequestProperty("User-Agent", "isme-desktop/1.0");
        String etag = cachedEtag;
        if (etag != null && !etag.isEmpty()) {
            conn.setRequestProperty("If-None-Match", etag);
        }
        try {
            int code = conn.getResponseCode();
            if (code == HttpURLConnection.HTTP_NOT_MODIFIED) {
                SourceRules cur = ACTIVE.get();
                nextRefreshAtMs = System.currentTimeMillis() + cur.ttlSeconds * 1000L;
                return false;
            }
            if (code != HttpURLConnection.HTTP_OK) {
                throw new IOException("Source rules HTTP " + code);
            }
            byte[] raw;
            try (InputStream in = conn.getInputStream()) {
                raw = readBounded(in, MAX_BYTES);
            }
            SourceRules parsed = parse(new String(raw, StandardCharsets.UTF_8));
            ACTIVE.set(parsed);
            String newEtag = conn.getHeaderField("ETag");
            if (newEtag != null && !newEtag.trim().isEmpty()) {
                cachedEtag = newEtag.trim();
            }
            nextRefreshAtMs = System.currentTimeMillis() + parsed.ttlSeconds * 1000L;
            if (cacheFile != null) {
                writeQuietly(cacheFile, raw);
            }
            return true;
        } finally {
            conn.disconnect();
        }
    }

    static SourceRules parse(String jsonText) throws Exception {
        if (jsonText == null || jsonText.trim().isEmpty()) {
            throw new IOException("Empty source rules JSON");
        }
        JSONObject root = new JSONObject(jsonText);
        int schema = root.optInt("schema", -1);
        if (schema != SCHEMA_VERSION) {
            throw new IOException("Unsupported source rules schema: " + schema);
        }
        int ttl = root.optInt("ttlSeconds", DEFAULT_TTL_SECONDS);
        if (ttl < 60) ttl = 60;
        if (ttl > 86400) ttl = 86400;

        JSONObject global = root.optJSONObject("global");
        List<String> boost = readTokenList(global == null ? null : global.optJSONArray("boostTokens"));
        List<String> demote = readTokenList(global == null ? null : global.optJSONArray("demoteTokens"));
        List<String> block = readTokenList(global == null ? null : global.optJSONArray("blockTokens"));

        Map<String, TitleRule> byImdb = new HashMap<>();
        JSONObject titles = root.optJSONObject("titles");
        if (titles != null) {
            JSONArray keys = titles.names();
            if (keys != null) {
                for (int i = 0; i < keys.length(); i++) {
                    String rawKey = keys.optString(i, "");
                    String imdb = normalizeImdb(rawKey);
                    if (!imdb.matches("tt[0-9]{7,10}")) continue;
                    JSONObject obj = titles.optJSONObject(rawKey);
                    if (obj == null) continue;
                    String matchTitle = normalizeTitle(obj.optString("matchTitle", ""));
                    List<PreferRule> prefer = new ArrayList<>();
                    JSONArray prefArr = obj.optJSONArray("prefer");
                    if (prefArr != null) {
                        for (int j = 0; j < prefArr.length(); j++) {
                            JSONObject p = prefArr.optJSONObject(j);
                            if (p == null) continue;
                            List<String> tokens = readTokenList(p.optJSONArray("allTokens"));
                            String hash = p.optString("infoHash", "").trim().toLowerCase(Locale.ROOT);
                            if (!hash.isEmpty() && !hash.matches("[a-f0-9]{40}")) hash = "";
                            if (!tokens.isEmpty() || !hash.isEmpty()) {
                                prefer.add(new PreferRule(tokens, hash));
                            }
                        }
                    }
                    Set<String> blockHashes = new HashSet<>();
                    JSONArray bhArr = obj.optJSONArray("blockHashes");
                    if (bhArr != null) {
                        for (int j = 0; j < bhArr.length(); j++) {
                            String h = bhArr.optString(j, "").trim().toLowerCase(Locale.ROOT);
                            if (h.matches("[a-f0-9]{40}")) blockHashes.add(h);
                        }
                    }
                    List<String> blockTokens = readTokenList(obj.optJSONArray("blockTokens"));
                    byImdb.put(imdb, new TitleRule(matchTitle, Collections.unmodifiableList(prefer),
                        Collections.unmodifiableSet(blockHashes), Collections.unmodifiableList(blockTokens)));
                }
            }
        }
        return new SourceRules(schema, ttl, boost, demote, block, byImdb);
    }

    TitleRule ruleFor(String imdbId, String title) {
        String imdb = normalizeImdb(imdbId);
        if (!imdb.isEmpty()) {
            TitleRule byId = titlesByImdb.get(imdb);
            if (byId != null) return byId;
        }
        String normTitle = normalizeTitle(title);
        if (!normTitle.isEmpty()) {
            return titlesByName.get(normTitle);
        }
        return null;
    }

    boolean isBlocked(String imdbId, String title, String releaseName, String infoHash) {
        String lowerName = releaseName == null ? "" : releaseName.toLowerCase(Locale.ROOT);
        String lowerHash = infoHash == null ? "" : infoHash.toLowerCase(Locale.ROOT);
        for (String tok : blockTokens) {
            if (containsBoundaryToken(lowerName, tok)) return true;
        }
        TitleRule tr = ruleFor(imdbId, title);
        if (tr != null) {
            if (!lowerHash.isEmpty() && tr.blockHashes.contains(lowerHash)) return true;
            for (String tok : tr.blockTokens) {
                if (lowerName.contains(tok)) return true;
            }
        }
        return false;
    }

    int preferRank(String imdbId, String title, String releaseName, String infoHash) {
        TitleRule tr = ruleFor(imdbId, title);
        if (tr == null || tr.prefer.isEmpty()) return Integer.MAX_VALUE;
        String lowerName = releaseName == null ? "" : releaseName.toLowerCase(Locale.ROOT);
        String lowerHash = infoHash == null ? "" : infoHash.toLowerCase(Locale.ROOT);
        for (int i = 0; i < tr.prefer.size(); i++) {
            if (tr.prefer.get(i).matches(lowerName, lowerHash)) return i;
        }
        return Integer.MAX_VALUE;
    }

    int tokenScoreAdjustment(String releaseName) {
        if (releaseName == null || releaseName.isEmpty()) return 0;
        String lower = releaseName.toLowerCase(Locale.ROOT);
        for (String tok : demoteTokens) {
            if (containsBoundaryToken(lower, tok)) return -25;
        }
        for (String tok : boostTokens) {
            if (containsBoundaryToken(lower, tok)) return 15;
        }
        return 0;
    }

    private static boolean containsBoundaryToken(String lower, String token) {
        if (token.isEmpty()) return false;
        int idx = lower.indexOf(token);
        while (idx >= 0) {
            boolean leftOk = idx == 0 || !Character.isLetterOrDigit(lower.charAt(idx - 1));
            int end = idx + token.length();
            boolean rightOk = end >= lower.length() || !Character.isLetterOrDigit(lower.charAt(end));
            if (leftOk && rightOk) return true;
            idx = lower.indexOf(token, idx + 1);
        }
        return false;
    }

    static String normalizeImdb(String raw) {
        if (raw == null) return "";
        String s = raw.trim();
        if (s.startsWith("imdb:")) s = s.substring(5);
        int colon = s.indexOf(':');
        if (colon > 0) s = s.substring(0, colon);
        return s.trim();
    }

    static String normalizeTitle(String title) {
        if (title == null) return "";
        return title.toLowerCase(Locale.ROOT).replaceAll("[^a-z0-9]+", " ").trim();
    }

    private static List<String> readTokenList(JSONArray arr) {
        if (arr == null || arr.length() == 0) return Collections.emptyList();
        List<String> out = new ArrayList<>(arr.length());
        for (int i = 0; i < arr.length(); i++) {
            String s = arr.optString(i, "").trim().toLowerCase(Locale.ROOT);
            if (!s.isEmpty()) out.add(s);
        }
        return out;
    }

    private static byte[] readBounded(InputStream in, int maxBytes) throws IOException {
        try (InputStream stream = in) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buf = new byte[4096];
            int n;
            while ((n = stream.read(buf)) != -1) {
                if (out.size() + n > maxBytes) throw new IOException("Source rules exceed size cap");
                out.write(buf, 0, n);
            }
            return out.toByteArray();
        }
    }

    private static void writeQuietly(File file, byte[] raw) {
        File parent = file.getParentFile();
        if (parent != null && !parent.exists()) parent.mkdirs();
        File tmp = new File(file.getPath() + ".tmp");
        try (FileOutputStream fos = new FileOutputStream(tmp)) {
            fos.write(raw);
            fos.flush();
        } catch (IOException ignored) {
            tmp.delete();
            return;
        }
        if (!tmp.renameTo(file)) {
            file.delete();
            if (!tmp.renameTo(file)) tmp.delete();
        }
    }

    private static SourceRules buildBundledDefault() {
        List<PreferRule> doomsdayPrefer = new ArrayList<>();
        List<String> adl = new ArrayList<>();
        adl.add("plsub.ai");
        adl.add("dcrip");
        adl.add("hevc-adl");
        doomsdayPrefer.add(new PreferRule(Collections.unmodifiableList(adl), ""));

        List<String> rmteam = new ArrayList<>();
        rmteam.add("dcprip");
        rmteam.add("rmteam");
        doomsdayPrefer.add(new PreferRule(Collections.unmodifiableList(rmteam), ""));

        Map<String, TitleRule> titles = new HashMap<>();
        titles.put("tt21357150", new TitleRule(
            "avengers doomsday",
            Collections.unmodifiableList(doomsdayPrefer),
            Collections.emptySet(),
            Collections.emptyList()
        ));

        List<String> boost = new ArrayList<>();
        boost.add("dcrip");
        boost.add("hq-clean");
        boost.add("web-dl");
        boost.add("bluray");

        List<String> demote = new ArrayList<>();
        demote.add("hdtc");
        demote.add("hdts");
        demote.add("line");
        demote.add("hi-ta-te");

        return new SourceRules(SCHEMA_VERSION, DEFAULT_TTL_SECONDS, boost, demote, Collections.emptyList(), titles);
    }
}
