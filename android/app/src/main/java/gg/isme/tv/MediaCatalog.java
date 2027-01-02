package gg.isme.tv;

import org.json.JSONArray;
import org.json.JSONObject;
import android.content.Context;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Public, key-free Stremio metadata. Queries run on the TV, never on SEBASTECH.
 * The previous TMDB server secret cannot be packaged into a public APK.
 */
final class MediaCatalog {
    static final String CINEMETA = "https://v3-cinemeta.strem.io";
    static final long MAX_BYTES = 7L * 1024 * 1024 * 1024;

    static JSONObject getJson(String address, int maxBytes) throws Exception {
        return getJson(address, maxBytes, 12000, 16000);
    }

    private static JSONObject getJson(String address, int maxBytes, int connectMs, int readMs) throws Exception {
        return getJson(address, maxBytes, connectMs, readMs, 0);
    }

    private static JSONObject getJson(String address, int maxBytes, int connectMs, int readMs,
                                      long deadline) throws Exception {
        URL url = new URL(address);
        if (!"https".equalsIgnoreCase(url.getProtocol())) throw new IOException("HTTPS required");
        HttpURLConnection connection = (HttpURLConnection) url.openConnection();
        connection.setConnectTimeout(SourceProviders.remainingTimeout(deadline, connectMs));
        connection.setReadTimeout(SourceProviders.remainingTimeout(deadline, readMs));
        if (deadline != 0) connection.setInstanceFollowRedirects(false);
        connection.setRequestProperty("Accept", "application/json");
        connection.setRequestProperty("User-Agent", "isme-tv/1.0");
        try {
            if (connection.getResponseCode() != 200) throw new IOException("Provider HTTP " + connection.getResponseCode());
            if (deadline != 0) {
                String contentType = connection.getContentType();
                String mime = contentType == null ? "" : contentType.split(";", 2)[0].trim().toLowerCase(Locale.ROOT);
                if (!mime.equals("application/json") && !mime.endsWith("+json"))
                    throw new IOException("Discovery response must be JSON");
            }
            ByteArrayOutputStream bytes = new ByteArrayOutputStream();
            try (InputStream in = connection.getInputStream()) {
                byte[] b = new byte[8192];
                int n;
                while ((n = in.read(b)) != -1) {
                    SourceProviders.remainingTimeout(deadline, readMs);
                    if (bytes.size() + n > maxBytes) throw new IOException("Provider data too large");
                    bytes.write(b, 0, n);
                }
            }
            SourceProviders.remainingTimeout(deadline, readMs);
            return new JSONObject(bytes.toString("UTF-8"));
        } finally { connection.disconnect(); }
    }

    static JSONObject movieRuntime(String imdb) throws Exception {
        if(!imdb.matches("tt[0-9]{7,10}"))throw new IOException("Invalid movie ID");
        JSONObject meta=getJson(CINEMETA+"/meta/movie/"+imdb+".json",1024*1024,
            2500,3000,SourceProviders.deadlineAfter(5000)).optJSONObject("meta");
        if(meta==null||!imdb.equals(meta.optString("id"))||!"movie".equals(meta.optString("type")))
            throw new IOException("Movie metadata identity mismatch");
        return new JSONObject().put("imdb",imdb).put("runtime",meta.optString("runtime",""))
            .put("year",meta.optString("releaseInfo",meta.optString("year","")));
    }

    static JSONObject catalog(Context app, String collection, String query) throws Exception {
        String url;
        if (query != null && !query.trim().isEmpty()) {
            url = CINEMETA + "/catalog/movie/top/search=" + encode(query.trim()) + ".json";
        } else {
            String suffix;
            switch (collection) {
                case "action": suffix = "top/genre=Action"; break;
                case "scifi": suffix = "top/genre=Sci-Fi"; break;
                case "horror": suffix = "top/genre=Horror"; break;
                case "comedy": suffix = "top/genre=Comedy"; break;
                case "romance": suffix = "top/genre=Romance"; break;
                case "top_rated": suffix = "imdbRating"; break;
                // TMDB snapshots generated with authenticated build tools, not on the TV.
                // Each entry carries IMDb ID so the local torrent engine can resolve it.
                case "pinoy":
                case "korean":
                case "english":
                    return bundledCatalog(app, collection);
                default: suffix = "top";
            }
            url = CINEMETA + "/catalog/movie/" + suffix + ".json";
        }
        JSONObject response = getJson(url, 1024 * 1024);
        JSONArray metas = response.optJSONArray("metas");
        JSONArray items = new JSONArray();
        if (metas != null) for (int i = 0; i < metas.length() && items.length() < 50; i++) {
            JSONObject meta = metas.optJSONObject(i);
            if (meta == null || !"movie".equals(meta.optString("type"))) continue;
            String imdb = meta.optString("id");
            String title = meta.optString("name");
            if (!imdb.matches("tt[0-9]{7,10}") || title.isEmpty()) continue;
            JSONObject movie = new JSONObject();
            movie.put("id", "imdb:" + imdb);
            movie.put("title", title);
            movie.put("type", "Movie");
            movie.put("description", meta.optString("description", ""));
            if (meta.optJSONArray("genres") != null) movie.put("genres", meta.optJSONArray("genres"));
            else if (meta.optJSONArray("genre") != null) movie.put("genres", meta.optJSONArray("genre"));
            if (!meta.isNull("runtime")) movie.put("runtime", meta.optString("runtime", ""));
            movie.put("year", meta.optString("releaseInfo", "").matches("^\\d{4}.*")
                ? Integer.parseInt(meta.optString("releaseInfo").substring(0, 4)) : JSONObject.NULL);
            movie.put("releaseDate", meta.optString("released", ""));
            movie.put("poster", meta.optString("poster", ""));
            movie.put("backdrop", meta.optString("background", ""));
            if(!meta.isNull("imdbRating"))movie.put("ratingLabel",meta.optString("imdbRating",""));
            movie.put("available", false);
            items.put(movie);
        }
        return new JSONObject().put("items", items).put("source", "cinemeta")
            .put("page", 1).put("totalPages", 1).put("totalResults", items.length())
            .put("collection", collection).put("query", query == null ? "" : query);
    }

    private static JSONObject bundledCatalog(Context app, String collection) throws Exception {
        try (InputStream in = app.getAssets().open("catalogs/" + collection + ".json")) {
            ByteArrayOutputStream bytes = new ByteArrayOutputStream();
            byte[] buffer = new byte[8192];
            int n;
            while ((n = in.read(buffer)) != -1) {
                if (bytes.size() + n > 1024 * 1024) throw new IOException("Catalog snapshot too large");
                bytes.write(buffer, 0, n);
            }
            JSONObject result = new JSONObject(bytes.toString("UTF-8"));
            JSONArray items = result.optJSONArray("items");
            if (items == null || items.length() == 0)
                throw new IOException("No movies in " + collection + " catalog");
            return result;
        }
    }

    static final class Source {
        final String name, magnet, hash, quality;
        final int seeders, index, fileIndex;
        final long bytes;
        final CodecRanking.Codec codec;
        final CodecRanking.Support support;
        Source(String name, String magnet, String hash, String quality, int seeders, long bytes, int index) {
            this(name,magnet,hash,quality,seeders,bytes,index,-1);
        }
        Source(String name, String magnet, String hash, String quality, int seeders, long bytes, int index,int fileIndex) {
            this(name,magnet,hash,quality,seeders,bytes,index,fileIndex,CodecRanking.Codec.UNKNOWN,CodecRanking.Support.UNKNOWN);
        }
        Source(String name,String magnet,String hash,String quality,int seeders,long bytes,int index,int fileIndex,
                CodecRanking.Codec codec,CodecRanking.Support support){
            this.name = name; this.magnet = magnet; this.hash = hash;
            this.quality = quality; this.seeders = seeders; this.bytes = bytes; this.index = index;
            this.fileIndex=fileIndex;this.codec=codec;this.support=support;
        }
        String downloadKey() { return hash.toLowerCase(Locale.ROOT)+":"+fileIndex; }
        JSONObject publicJson() throws Exception {
            return new JSONObject().put("name", name).put("index", index).put("downloadKey",downloadKey())
                .put("quality", quality).put("seeders", seeders)
                .put("codecHint",codec.name()).put("codecSupportHint",support.name())
                .put("bytes", bytes > 0 ? bytes : JSONObject.NULL);
        }
    }

    static String availability(String imdbId, String title, long deadline) {
        return availability(imdbId,title,"",deadline);
    }
    static String availability(String imdbId, String title,String year,long deadline) {
        boolean episodic = imdbId.matches("tt[0-9]{7,10}:[0-9]{1,5}:[0-9]{1,5}");
        if (!episodic && !imdbId.matches("tt[0-9]{7,10}")) return "unverified";
        String path = "/stream/" + (episodic ? "series" : "movie") + "/" + imdbId + ".json";
        return SourceProviders.inspectUntil(provider -> {
            JSONObject result = getJson(provider.base + path, 2 * 1024 * 1024, 1200, 1500, deadline);
            List<Source> rows=parseAvailabilitySources(result,title,episodic);
            if(episodic)return rows;
            List<Source> eligible=eligibleMovieSources(rows,title,year);
            if(!rows.isEmpty()&&eligible.isEmpty())throw new IOException("Movie identity unverified");
            return eligible;
        }, source -> source.seeders > 0, deadline);
    }

    static List<Source> parseAvailabilitySources(JSONObject result, String title, boolean episodic) throws Exception {
        JSONArray streams = result.optJSONArray("streams");
        if (streams == null) throw new IOException("Invalid discovery response");
        JSONArray torrents = new JSONArray();
        boolean malformed = false;
        for (int i = 0; i < streams.length(); i++) {
            JSONObject row = streams.optJSONObject(i);
            if (row == null) {
                malformed = true;
            } else if (row.has("infoHash")) {
                if (row.opt("infoHash") instanceof String hash && hash.matches("(?i)[a-f0-9]{40}"))
                    torrents.put(row);
                else
                    malformed = true;
            } else if (java.util.stream.Stream.of("url", "externalUrl", "ytId", "nzbUrl")
                .noneMatch(key -> row.opt(key) instanceof String value && !value.trim().isEmpty())) {
                malformed = true;
            }
        }
        List<Source> sources = parseSources(new JSONObject().put("streams", torrents), title, episodic);
        if (sources.isEmpty() && malformed) throw new IOException("Invalid discovery stream");
        return sources;
    }

    static List<Source> resolve(String imdbId, String title) throws Exception {
        return resolve(imdbId,title,MobileQualityPolicy.LEGACY);
    }

    static List<Source> resolve(String imdbId, String title, MobileQualityPolicy policy) throws Exception {
        return resolve(imdbId,title,policy,false);
    }
    static List<Source> resolve(String imdbId,String title,MobileQualityPolicy policy,boolean playback) throws Exception {
        boolean episodic=imdbId.matches("tt[0-9]{7,10}:[0-9]{1,5}:[0-9]{1,5}");
        if (!episodic&&!imdbId.matches("tt[0-9]{7,10}")) throw new IOException("Invalid media ID");
        SourceRules.refreshAsync();
        String path = "/stream/" + (episodic ? "series" : "movie") + "/" + imdbId + ".json";
        if (!playback) return SourceProviders.firstAvailable(provider -> {
            JSONObject result = getJson(provider.base + path, 2 * 1024 * 1024, 4000, 6000);
            return parseSources(result,imdbId,title,episodic,policy,null);
        });
        final long deadline = SourceProviders.deadlineAfter(18000);
        final CodecRanking.Capabilities caps = AndroidCodecCapabilities.get();
        List<List<Source>> providerLists = SourceProviders.mergeTopProviders(provider -> {
            JSONObject result = getJson(provider.base + path, 2 * 1024 * 1024, 3500, 4500, deadline);
            return parseSources(result,imdbId,title,episodic,policy,caps);
        }, 2, 3500L, deadline);
        return mergeAndRankSources(providerLists, imdbId, title, episodic, policy, caps);
    }

    static List<Source> parseSources(JSONObject result, String title, boolean episodic) throws Exception {
        return parseSources(result,"",title,episodic,MobileQualityPolicy.LEGACY,null);
    }

    static List<Source> parseSources(JSONObject result, String title, boolean episodic, MobileQualityPolicy policy) throws Exception {
        return parseSources(result,"",title,episodic,policy,null);
    }
    static List<Source> parseSources(JSONObject result,String title,boolean episodic,MobileQualityPolicy policy,
            CodecRanking.Capabilities capabilities) throws Exception {
        return parseSources(result,"",title,episodic,policy,capabilities);
    }
    static List<Source> parseSources(JSONObject result,String imdbId,String title,boolean episodic,MobileQualityPolicy policy,
            CodecRanking.Capabilities capabilities) throws Exception {
        JSONArray streams = result.optJSONArray("streams");
        List<Source> found = new ArrayList<>();
        if (streams == null) return found;
        SourceRules rules = SourceRules.current();
        for (int i = 0; i < streams.length(); i++) {
            JSONObject stream = streams.optJSONObject(i);
            if (stream == null) continue;
            String hash = stream.optString("infoHash", "").toLowerCase(Locale.ROOT);
            if (!hash.matches("[a-f0-9]{40}")) continue;
            // Only accept direct torrent results, not debrid or HTTP playback links.
            if (!stream.optString("url", "").isEmpty() || !stream.optString("externalUrl", "").isEmpty()) continue;
            JSONObject hints = stream.optJSONObject("behaviorHints");
            String providerTitle = stream.optString("title", "");
            String description = stream.optString("description", "");
            String filename = hints == null ? "" : hints.optString("filename", "");
            String display = !providerTitle.isEmpty() ? providerTitle : !filename.isEmpty() ? filename : description;
            if (display.isEmpty()) display = stream.optString("name", "");
            String shortName = display.split("\\n", 2)[0];
            String release = display + "\n" + description + "\n" + stream.optString("name", "");
            // For episodic content the resolver key includes exact season and
            // episode; translated and alternate titles need not match the display title.
            if (!episodic&&!containsTitle(shortName, title)) continue;
            int fileIndex=stream.optInt("fileIdx",-1);
            if(fileIndex < -1)continue;
            long bytes = hints == null ? -1 : hints.optLong("videoSize", -1);
            if (bytes <= 0) bytes = parseSize(release);
            // A pack can report aggregate size. The engine separately checks the
            // selected video's size and refuses ambiguous multi-file episodes.
            if (bytes > MAX_BYTES&&(!episodic||fileIndex<0)) continue;
            String quality = classifyQuality(filename,shortName,stream.optString("name",""),release);
            if (release.toLowerCase(Locale.ROOT).matches("(?s).*(?:\\bcam\\b|telesync|hdcam).*")) continue;
            if (!episodic && rules.isBlocked(imdbId, title, shortName, hash)) continue;
            int seeders = 0;
            java.util.regex.Matcher seedMatch = java.util.regex.Pattern.compile("👤\\s*(\\d+)").matcher(release);
            if (seedMatch.find()) {
                try { seeders = Integer.parseInt(seedMatch.group(1)); }
                catch (NumberFormatException ignored) { seeders = 0; }
            }
            String magnet = "magnet:?xt=urn:btih:" + hash;
            JSONArray trackers = stream.optJSONArray("sources");
            if (trackers != null) for (int j = 0; j < trackers.length() && j < 20; j++) {
                String src = trackers.optString(j, "");
                if (src.startsWith("tracker:")) {
                    String tr = src.substring(8);
                    if (tr.startsWith("udp://") || tr.startsWith("https://") || tr.startsWith("wss://"))
                        magnet += "&tr=" + encode(tr);
                }
            }
            if (magnet.indexOf("&tr=") < 0) magnet += "&tr=" + encode("udp://tracker.opentrackr.org:1337/announce");
            CodecRanking.Codec codec=CodecRanking.classify(filename,shortName,release);
            CodecRanking.Support support=CodecRanking.support(codec,quality,capabilities);
            found.add(new Source(shortName,magnet,hash,quality,seeders,bytes,0,fileIndex,codec,support));
        }
        return rankSources(found, imdbId, title, episodic, policy, capabilities);
    }

    static List<Source> mergeAndRankSources(List<List<Source>> providerLists, String imdbId, String title,
            boolean episodic, MobileQualityPolicy policy, CodecRanking.Capabilities capabilities) {
        if (providerLists == null || providerLists.isEmpty()) return new ArrayList<>();
        java.util.LinkedHashMap<String, Source> byKey = new java.util.LinkedHashMap<>();
        SourceRules rules = SourceRules.current();
        for (List<Source> rows : providerLists) {
            if (rows == null) continue;
            for (Source entry : rows) {
                if (entry == null) continue;
                if (!episodic && rules.isBlocked(imdbId, title, entry.name, entry.hash)) continue;
                String key = entry.downloadKey();
                Source existing = byKey.get(key);
                if (existing == null || entry.seeders > existing.seeders ||
                    (entry.seeders == existing.seeders && entry.bytes > existing.bytes)) {
                    byKey.put(key, entry);
                }
            }
        }
        return rankSources(new ArrayList<>(byKey.values()), imdbId, title, episodic, policy, capabilities);
    }

    private static List<Source> rankSources(List<Source> found, String imdbId, String title,
            boolean episodic, MobileQualityPolicy policy, CodecRanking.Capabilities capabilities) {
        SourceRules rules = SourceRules.current();
        found.sort((a,b)->{
            if (!episodic) {
                int preferred = Integer.compare(
                    rules.preferRank(imdbId, title, a.name, a.hash),
                    rules.preferRank(imdbId, title, b.name, b.hash));
                if (preferred != 0) return preferred;
            }
            if(capabilities!=null) {
                // Known incompatible hints remain a lower tier. On Wi-Fi and TV,
                // reported peer availability outranks resolution preference.
                int support = Integer.compare(CodecRanking.tier(a.support),CodecRanking.tier(b.support));
                if(support!=0)return support;
                if(policy!=MobileQualityPolicy.CELLULAR){
                    int viability=Boolean.compare(b.seeders>0,a.seeders>0);
                    if(viability!=0)return viability;
                }
                return CodecRanking.compare(policy,a.quality,a.bytes,score(a,true),a.support,
                    b.quality,b.bytes,score(b,true),b.support);
            }
            return policy.compare(a.quality,a.bytes,score(a,false),b.quality,b.bytes,score(b,false));
        });
        return diverseSources(found);
    }

    static String classifyQuality(String... evidence) {
        for(String value:evidence){
            if(value==null)continue;
            var matcher=java.util.regex.Pattern.compile("(?i)(?<![a-z0-9])(?:(144|240|360|480|540|576|720|1080|1440|2160|4320)p|(4k|8k))(?![a-z0-9])").matcher(value);
            String quality=null;
            while(matcher.find()){
                String next=matcher.group(1)!=null?matcher.group(1)+"p":matcher.group(2).equalsIgnoreCase("4k")?"2160p":"4320p";
                if(quality!=null&&!quality.equals(next))return "Unknown";
                quality=next;
            }
            if(quality!=null)return quality;
        }
        return "Unknown";
    }

    // Keep existing ranking, but reserve one slot for every discovered
    // resolution before filling the bounded candidate list.
    static List<Source> diverseSources(List<Source> ranked){
        List<Source> unique=new ArrayList<>();
        java.util.HashSet<String> seen=new java.util.HashSet<>();
        java.util.LinkedHashMap<String,Source> representatives=new java.util.LinkedHashMap<>();
        for(Source entry:ranked){
            if(!seen.add(entry.downloadKey()))continue;
            unique.add(entry);
            representatives.putIfAbsent(entry.quality,entry);
        }
        java.util.HashSet<Source> keep=new java.util.HashSet<>(representatives.values());
        java.util.HashSet<String> second=new java.util.HashSet<>();
        for(Source entry:unique){
            if(keep.size()>=16)break;
            if(!keep.contains(entry)&&second.add(entry.quality))keep.add(entry);
        }
        for(Source entry:unique){if(keep.size()>=16)break;keep.add(entry);}
        List<Source> resultList=new ArrayList<>();
        for(Source entry:unique){
            if(!keep.contains(entry))continue;
            resultList.add(new Source(entry.name,entry.magnet,entry.hash,entry.quality,
                entry.seeders,entry.bytes,resultList.size(),entry.fileIndex,entry.codec,entry.support));
        }
        return resultList;
    }

    /** Keep only corroborated movie labels; no claim of authenticated video identity.
     * Preserve existing ranking and reassign the public snapshot indices.
     * Actual selected-file metadata is checked independently before readiness. */
    static List<Source> eligibleMovieSources(List<Source> rows,String title,String year) {
        List<Source> eligible=new ArrayList<>();
        for(Source row:rows)if(MediaFileIdentity.movieEvidence(row.name,title,year))eligible.add(row);
        return diverseSources(eligible);
    }

    // A download is identified by content and file index, never a mutable rank.
    static int offlineSelection(List<Source> sources,int fallback,String key,String identity) throws IOException {
        if(!key.isEmpty()){
            for(int i=0;i<sources.size();i++)if(sources.get(i).downloadKey().equals(key))return i;
            throw new IOException("Selected download source is unavailable");
        }
        if(!identity.isEmpty()){
            String[] parts=identity.split(":");
            if(parts.length!=3)throw new IOException("Invalid saved file identity");
            String exact=parts[0].toLowerCase(Locale.ROOT)+":"+parts[1];
            String unspecified=parts[0].toLowerCase(Locale.ROOT)+":-1";
            for(int i=0;i<sources.size();i++)if(sources.get(i).downloadKey().equals(exact))return i;
            for(int i=0;i<sources.size();i++)if(sources.get(i).downloadKey().equals(unspecified))return i;
            throw new IOException("Saved download source is unavailable");
        }
        if(fallback<0||fallback>=sources.size())throw new IOException("Source index unavailable");
        return fallback;
    }

    private static int score(Source src,boolean playback) {
        int q = "720p".equals(src.quality) ? 100 : "1080p".equals(src.quality) ? 85 :
            "480p".equals(src.quality) ? 40 : 0;
        int ruleAdj = SourceRules.current().tokenScoreAdjustment(src.name);
        if(playback)return q+CodecRanking.bonus(src.codec,src.support)+Math.min(45,src.seeders)*2+ruleAdj;
        // Keep the existing offline candidate ranking unchanged.
        int codec = src.name.matches("(?i).*(?:x265|hevc|av1|hdr).*") ? -50 : 0;
        if (src.name.toLowerCase(Locale.ROOT).contains("mp4")) codec += 12;
        return q + codec + Math.min(45, src.seeders) * 2 + ruleAdj;
    }

    private static boolean containsTitle(String release, String title) {
        if (title == null || title.trim().isEmpty()) return true;
        String a = release.toLowerCase(Locale.ROOT).replaceAll("[^a-z0-9]+", " ");
        String b = title.toLowerCase(Locale.ROOT).replaceAll("[^a-z0-9]+", " ").trim();
        return (" " + a + " ").contains(" " + b + " ");
    }

    private static long parseSize(String release) {
        java.util.regex.Matcher m = java.util.regex.Pattern
            .compile("([0-9]+(?:\\.[0-9]+)?)\\s*(GiB|GB|MiB|MB)", java.util.regex.Pattern.CASE_INSENSITIVE)
            .matcher(release);
        if (!m.find()) return -1;
        double v = Double.parseDouble(m.group(1));
        String unit = m.group(2).toLowerCase(Locale.ROOT);
        double multiplier = unit.startsWith("gi") ? Math.pow(1024, 3) :
            unit.startsWith("g") ? Math.pow(1000, 3) :
            unit.startsWith("mi") ? Math.pow(1024, 2) : Math.pow(1000, 2);
        return (long) (v * multiplier);
    }

    static String encode(String value) throws Exception {
        return URLEncoder.encode(value, StandardCharsets.UTF_8.name());
    }
}
