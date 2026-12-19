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
        final String name, magnet, hash, quality, transport, streamUrl, provider;
        private final String customDownloadKey;
        final java.util.Map<String, String> httpHeaders;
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
            this(name,magnet,hash,quality,seeders,bytes,index,fileIndex,codec,support,"torrent","","",
                java.util.Collections.emptyMap(),"");
        }
        Source(String name,String magnet,String hash,String quality,int seeders,long bytes,int index,int fileIndex,
                CodecRanking.Codec codec,CodecRanking.Support support,String transport,String streamUrl,
                String customDownloadKey,java.util.Map<String,String> httpHeaders,String provider){
            this.name = name; this.magnet = magnet; this.hash = hash;
            this.quality = quality; this.seeders = seeders; this.bytes = bytes; this.index = index;
            this.fileIndex=fileIndex;this.codec=codec;this.support=support;
            this.transport="http".equals(transport)?"http":"torrent";
            this.streamUrl=streamUrl==null?"":streamUrl;
            this.customDownloadKey=customDownloadKey==null?"":customDownloadKey;
            this.httpHeaders=httpHeaders==null?java.util.Collections.emptyMap()
                :java.util.Collections.unmodifiableMap(new java.util.LinkedHashMap<>(httpHeaders));
            this.provider=provider==null?"":provider;
        }
        boolean isHttp() { return "http".equals(transport) && !streamUrl.isEmpty(); }
        String downloadKey() {
            if (!customDownloadKey.isEmpty()) return customDownloadKey;
            return hash.toLowerCase(Locale.ROOT)+":"+fileIndex;
        }
        JSONObject publicJson() throws Exception {
            JSONObject row = new JSONObject().put("name", name).put("index", index).put("downloadKey",downloadKey())
                .put("transport", transport)
                .put("quality", quality).put("seeders", seeders)
                .put("codecHint",codec.name()).put("codecSupportHint",support.name())
                .put("bytes", bytes > 0 ? bytes : JSONObject.NULL);
            if (!provider.isEmpty()) row.put("provider", provider);
            return row;
        }
    }

    static String availability(String imdbId, String title, long deadline) {
        return availability(imdbId,title,"",deadline);
    }
    static String availability(String imdbId, String title,String year,long deadline) {
        boolean episodic = imdbId.matches("tt[0-9]{7,10}:[0-9]{1,5}:[0-9]{1,5}");
        if (!episodic && !imdbId.matches("tt[0-9]{7,10}")) return "unverified";
        String serviceBase = SourceProviders.sourcesBaseUrl();
        if (!serviceBase.isEmpty()) {
            try {
                String endpoint = serviceBase + "/v1/availability/" + (episodic ? "tv" : "movie") + "/" + imdbId;
                JSONObject res = getJson(endpoint, 64 * 1024, 1500, 2500, deadline);
                String st = res.optString("status", "");
                if ("found".equals(st) || "limited".equals(st) || "unavailable".equals(st) || "unverified".equals(st)) {
                    return st;
                }
            } catch (Exception ignored) { /* Fall back to direct provider inspection. */ }
        }
        String path = "/stream/" + (episodic ? "series" : "movie") + "/" + imdbId + ".json";
        return SourceProviders.inspectUntil(provider -> {
            JSONObject result = getJson(provider.base + path, 2 * 1024 * 1024, 1200, 1500, deadline);
            List<Source> rows=parseAvailabilitySources(result,title,episodic);
            if(episodic)return rows;
            List<Source> eligible=eligibleMovieSources(rows,title,year);
            if(!rows.isEmpty()&&eligible.isEmpty())throw new IOException("Movie identity unverified");
            return eligible;
        }, source -> source.seeders > 0 || source.isHttp(), deadline);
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
        CodecRanking.Capabilities capabilities = playback ? AndroidCodecCapabilities.get() : null;
        String serviceBase = SourceProviders.sourcesBaseUrl();
        if (!serviceBase.isEmpty()) {
            try {
                long svcDeadline = SourceProviders.deadlineAfter(6500);
                List<Source> remote = resolveFromService(serviceBase, imdbId, title, episodic, policy, capabilities, svcDeadline);
                if (!remote.isEmpty()) return remote;
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                throw e;
            } catch (Exception ignored) { /* Fall back to direct client-side parallel providers. */ }
        }
        String path = "/stream/" + (episodic ? "series" : "movie") + "/" + imdbId + ".json";
        if (!playback) return SourceProviders.firstAvailable(provider -> {
            JSONObject result = getJson(provider.base + path, 2 * 1024 * 1024, 4000, 6000);
            return parseSources(result,title,episodic,policy,null);
        });
        final long deadline = SourceProviders.deadlineAfter(10000);
        List<Source> merged = SourceProviders.parallelAll(provider -> {
            JSONObject result = getJson(provider.base + path, 2 * 1024 * 1024, 3500, 4500, deadline);
            return parseSources(result,title,episodic,policy,capabilities);
        }, deadline);
        return sortAndDiversify(merged, policy, capabilities);
    }

    static List<Source> resolveFromService(String serviceBase, String imdbId, String title, boolean episodic,
            MobileQualityPolicy policy, CodecRanking.Capabilities capabilities, long deadline) throws Exception {
        String endpoint;
        if (episodic) {
            String[] parts = imdbId.split(":");
            endpoint = serviceBase + "/v1/sources/tv/" + parts[0] + "/" + parts[1] + "/" + parts[2];
        } else {
            endpoint = serviceBase + "/v1/sources/movie/" + imdbId;
        }
        JSONObject data = getJson(endpoint, 2 * 1024 * 1024, 2500, 4500, deadline);
        return parseServiceSources(data, title, episodic, policy, capabilities);
    }

    static List<Source> parseServiceSources(JSONObject data, String title, boolean episodic,
            MobileQualityPolicy policy, CodecRanking.Capabilities capabilities) {
        JSONArray rows = data.optJSONArray("sources");
        List<Source> found = new ArrayList<>();
        if (rows == null) return found;
        for (int i = 0; i < rows.length(); i++) {
            JSONObject row = rows.optJSONObject(i);
            if (row == null) continue;
            String transport = row.optString("transport", "torrent").toLowerCase(Locale.ROOT);
            String name = row.optString("name", "").trim();
            if (name.isEmpty()) continue;
            String quality = row.optString("quality", "Unknown");
            String provider = row.optString("provider", "");
            long bytes = row.optLong("bytes", -1);
            CodecRanking.Codec codec = CodecRanking.classify(name, row.optString("codecHint", ""));
            CodecRanking.Support support = CodecRanking.support(codec, quality, capabilities);
            if ("http".equals(transport)) {
                String streamUrl = row.optString("url", "").trim();
                if (!isSafeHttpStreamUrl(streamUrl)) continue;
                String key = row.optString("downloadKey", "").trim();
                if (!key.matches("http:[a-f0-9]{16,64}")) continue;
                java.util.Map<String, String> hdrs = new java.util.LinkedHashMap<>();
                JSONObject rawHeaders = row.optJSONObject("headers");
                if (rawHeaders != null) {
                    java.util.Iterator<String> it = rawHeaders.keys();
                    while (it.hasNext()) {
                        String hk = it.next();
                        String hv = rawHeaders.optString(hk, "").trim();
                        if (!hv.isEmpty() && hv.length() <= 512 && !hv.contains("\r") && !hv.contains("\n")) {
                            hdrs.put(hk, hv);
                        }
                    }
                }
                found.add(new Source(name, "", "", quality, 0, bytes, 0, -1, codec, support,
                    "http", streamUrl, key, hdrs, provider));
            } else {
                String hash = row.optString("hash", "").toLowerCase(Locale.ROOT);
                String magnet = row.optString("magnet", "").trim();
                int fileIndex = row.optInt("fileIndex", -1);
                if (!hash.matches("[a-f0-9]{40}") || fileIndex < -1) continue;
                if (!magnet.matches("(?i)^magnet:\\?xt=urn:btih:[a-f0-9]{40}(?:&[^\\r\\n]*)?$")) {
                    magnet = "magnet:?xt=urn:btih:" + hash + "&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce";
                }
                if (!episodic && !containsTitle(name, title)) continue;
                if (bytes > MAX_BYTES && (!episodic || fileIndex < 0)) continue;
                int seeders = Math.max(0, row.optInt("seeders", 0));
                found.add(new Source(name, magnet, hash, quality, seeders, bytes, 0, fileIndex, codec, support,
                    "torrent", "", "", java.util.Collections.emptyMap(), provider));
            }
        }
        return sortAndDiversify(found, policy, capabilities);
    }

    static boolean isSafeHttpStreamUrl(String raw) {
        if (raw == null || raw.isEmpty() || raw.length() > 2048) return false;
        try {
            java.net.URI uri = java.net.URI.create(raw);
            if (!"https".equalsIgnoreCase(uri.getScheme()) || uri.getUserInfo() != null) return false;
            String host = uri.getHost();
            if (host == null || host.isEmpty()) return false;
            String lower = host.toLowerCase(Locale.ROOT);
            if (lower.equals("localhost") || lower.endsWith(".local") || lower.endsWith(".internal")
                || lower.startsWith("127.") || lower.startsWith("10.") || lower.startsWith("192.168.")
                || lower.equals("::1")) return false;
            return true;
        } catch (IllegalArgumentException e) {
            return false;
        }
    }

    static List<Source> sortAndDiversify(List<Source> found, MobileQualityPolicy policy, CodecRanking.Capabilities capabilities) {
        List<Source> torrents = new ArrayList<>();
        List<Source> https = new ArrayList<>();
        for (Source s : found) {
            if (s.isHttp()) https.add(s);
            else torrents.add(s);
        }
        java.util.Comparator<Source> cmp = (a, b) -> {
            if (capabilities != null) {
                int support = Integer.compare(CodecRanking.tier(a.support), CodecRanking.tier(b.support));
                if (support != 0) return support;
                if (policy != MobileQualityPolicy.CELLULAR) {
                    int viability = Boolean.compare(b.seeders > 0, a.seeders > 0);
                    if (viability != 0) return viability;
                }
                return CodecRanking.compare(policy, a.quality, a.bytes, score(a, true), a.support,
                    b.quality, b.bytes, score(b, true), b.support);
            }
            return policy.compare(a.quality, a.bytes, score(a, false), b.quality, b.bytes, score(b, false));
        };
        torrents.sort(cmp);
        https.sort(cmp);
        // Torrents first (embedded subtitles & multi-audio), HTTP strictly as fallback tier.
        List<Source> combined = new ArrayList<>(torrents.size() + https.size());
        combined.addAll(torrents);
        combined.addAll(https);
        return diverseSources(combined);
    }

    static List<Source> parseSources(JSONObject result, String title, boolean episodic) throws Exception {
        return parseSources(result,title,episodic,MobileQualityPolicy.LEGACY);
    }

    static List<Source> parseSources(JSONObject result, String title, boolean episodic, MobileQualityPolicy policy) throws Exception {
        return parseSources(result,title,episodic,policy,null);
    }
    static List<Source> parseSources(JSONObject result,String title,boolean episodic,MobileQualityPolicy policy,
            CodecRanking.Capabilities capabilities) throws Exception {
        JSONArray streams = result.optJSONArray("streams");
        List<Source> found = new ArrayList<>();
        if (streams == null) return found;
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
        found.sort((a,b)->{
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
                entry.seeders,entry.bytes,resultList.size(),entry.fileIndex,entry.codec,entry.support,
                entry.transport,entry.streamUrl,entry.isHttp()?entry.downloadKey():"",entry.httpHeaders,entry.provider));
        }
        return resultList;
    }

    /** Keep only corroborated movie labels; no claim of authenticated video identity.
     * Preserve existing ranking and reassign the public snapshot indices.
     * Actual selected-file metadata is checked independently before readiness. */
    static List<Source> eligibleMovieSources(List<Source> rows,String title,String year) {
        List<Source> eligible=new ArrayList<>();
        for(Source row:rows){
            if(row.isHttp()||MediaFileIdentity.movieEvidence(row.name,title,year))eligible.add(row);
        }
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
        if(playback)return q+CodecRanking.bonus(src.codec,src.support)+Math.min(45,src.seeders)*2;
        // Keep the existing offline candidate ranking unchanged.
        int codec = src.name.matches("(?i).*(?:x265|hevc|av1|hdr).*") ? -50 : 0;
        if (src.name.toLowerCase(Locale.ROOT).contains("mp4")) codec += 12;
        return q + codec + Math.min(45, src.seeders) * 2;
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
