package gg.isme.desktop;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import org.json.JSONObject;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.concurrent.*;
import java.util.regex.*;

/** Private loopback sidecar. One process and one cache per player. */
public final class DesktopServer {
    private final TorrentEngine engine;
    private final HttpServer server;
    private final String token;
    private final ExecutorService workers = Executors.newFixedThreadPool(8);
    private final Semaphore streamSlots = new Semaphore(3);
    private boolean closed;
    private DesktopServer(File cache, String token) throws IOException {
        this(new TorrentEngine(cache), token);
    }
    DesktopServer(TorrentEngine engine, String token) throws IOException {
        this.token = token;
        this.engine = engine;
        server = HttpServer.create(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0), 16);
        server.setExecutor(workers);
        server.createContext("/", this::handle);
    }
    public static void main(String[] args) throws Exception {
        String token = System.getenv("ISME_DESKTOP_TOKEN");
        String cache = System.getenv("ISME_DESKTOP_CACHE");
        if (token == null || !token.matches("[a-f0-9]{64}") || cache == null)
            throw new IllegalArgumentException("Missing private session configuration");
        Path path = Path.of(cache).toRealPath(LinkOption.NOFOLLOW_LINKS);
        if (Files.isSymbolicLink(path) || !Files.isDirectory(path) ||
            !path.getFileName().toString().startsWith("isme-session-"))
            throw new IllegalArgumentException("Invalid private cache");
        try (var entries = Files.list(path)) {
            if (entries.findAny().isPresent()) throw new IllegalArgumentException("Cache must be empty");
        }
        // Fail the handshake if the packaged JNI library cannot actually load.
        Class.forName("org.libtorrent4j.swig.libtorrent_jni");
        String rulesUrl = System.getenv("ISME_SOURCE_RULES_URL");
        if (rulesUrl != null && !rulesUrl.trim().isEmpty()) {
            SourceRules.configure(rulesUrl.trim(), path.getParent() != null
                ? path.getParent().resolve("source-rules-cache.json").toFile() : null);
        }
        DesktopServer app = new DesktopServer(path.toFile(), token);
        Runtime.getRuntime().addShutdownHook(new Thread(app::close));
        app.start();
        System.out.println(new JSONObject().put("port", app.port()).put("protocol", 1));
        System.out.flush();
        // The parent owns stdin. EOF closes this server even after parent failure.
        try { while (System.in.read() != -1) {} } finally { app.close(); }
        System.exit(0);
    }
    void start() { server.start(); }
    int port() { return server.getAddress().getPort(); }
    synchronized void close() {
        if (closed) return;
        closed = true;
        server.stop(0);
        workers.shutdownNow();
        engine.stop();
        engine.awaitCleanup();
    }
    private boolean authorized(HttpExchange ex) {
        String header = ex.getRequestHeaders().getFirst("x-isme-token");
        return header != null && MessageDigest.isEqual(token.getBytes(StandardCharsets.US_ASCII),
            header.getBytes(StandardCharsets.US_ASCII));
    }
    private void handle(HttpExchange ex) {
        try {
            if (!authorized(ex)) { empty(ex, 403); return; }
            String method = ex.getRequestMethod(), path = ex.getRequestURI().getPath();
            if ("GET".equals(method) && "/api/state".equals(path)) {
                json(ex, 200, engine.state());
            } else if ("POST".equals(method) && "/api/offline-sources".equals(path)) {
                byte[] bytes=ex.getRequestBody().readNBytes(4097);
                if(bytes.length>4096){empty(ex,413);return;}
                JSONObject body=new JSONObject(new String(bytes,StandardCharsets.UTF_8));
                String id=body.optString("id"),episode=body.optString("episode"),title=body.optString("title");
                if(!id.matches("imdb:tt[0-9]{7,10}")||title.length()>512||
                    (!episode.isEmpty()&&(!episode.matches("tt[0-9]{7,10}:[0-9]{1,5}:[0-9]{1,5}")||
                     !episode.startsWith(id.substring(5)+":")))){empty(ex,400);return;}
                if(MediaFileIdentity.comingSoon(body.optString("year"),body.optString("releaseDate"),!episode.isEmpty())){
                    json(ex,422,new JSONObject().put("error","Media has not been released"));return;
                }
                org.json.JSONArray sources=new org.json.JSONArray();
                java.util.List<MediaCatalog.Source> rows=engine.lookupOfflineSources(episode.isEmpty()?id.substring(5):episode,title);
                if(episode.isEmpty())rows=MediaCatalog.eligibleMovieSources(rows,title,body.optString("year"));
                for(MediaCatalog.Source source:rows)sources.put(source.publicJson());
                json(ex,200,new JSONObject().put("sources",sources));
            } else if ("POST".equals(method) && "/api/start".equals(path)) {
                byte[] bytes = ex.getRequestBody().readNBytes(32769);
                if (bytes.length > 32768) { empty(ex, 413); return; }
                JSONObject body = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
                String id = body.optString("id"), title = body.optString("title"), magnet = body.optString("magnet");
                String episode = body.optString("episode");
                int index = body.optInt("source", 0);
                if (id.length() > 100 || title.length() > 512 || magnet.length() > 16000 || index < 0 || index > 15 ||
                    (magnet.isEmpty() && !id.matches("imdb:tt[0-9]{7,10}")) ||
                    (!magnet.isEmpty() && !magnet.matches("(?i)^magnet:\\?xt=urn:btih:[a-f0-9]{40}(?:&[^\\r\\n]*)?$")) ||
                    (!episode.isEmpty() && !episode.matches("tt[0-9]{7,10}:[0-9]{1,5}:[0-9]{1,5}"))) {
                    empty(ex, 400); return;
                }
                if (!episode.isEmpty() && (!id.startsWith("imdb:") || !episode.startsWith(id.substring(5) + ":"))) {
                    empty(ex, 400); return;
                }
                if(magnet.isEmpty()&&MediaFileIdentity.comingSoon(body.optString("year"),body.optString("releaseDate"),!episode.isEmpty())){
                    json(ex,422,new JSONObject().put("error","Media has not been released"));return;
                }
                String key=body.optString("offlineKey",""),identity=body.optString("offlineIdentity","");
                if((!key.isEmpty()&&!key.matches("[a-f0-9]{40}:(?:-1|[0-9]{1,10})"))||
                    (!identity.isEmpty()&&!identity.matches("[a-fA-F0-9]{40}:[0-9]+:[0-9]+"))||
                    (!magnet.isEmpty()&&(!key.isEmpty()||!identity.isEmpty()))){empty(ex,400);return;}
                long generation = engine.start(id,title,index,magnet,episode,true,true,body.optString("year",""),key,identity);
                json(ex, 200, new JSONObject().put("accepted", true).put("generation",generation));
            } else if ("POST".equals(method) && "/api/prepare-next".equals(path)) {
                byte[] bytes = ex.getRequestBody().readNBytes(4097);
                if (bytes.length > 4096) { empty(ex, 413); return; }
                JSONObject body = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
                String id = body.optString("id"), episode = body.optString("episode"),
                    next = body.optString("next"), title = body.optString("title");
                if (!validNext(id, episode, next) || title.length() > 512) { empty(ex, 400); return; }
                if(MediaFileIdentity.comingSoon("",body.optString("releaseDate"),true)){
                    json(ex,422,new JSONObject().put("error","Episode has not aired"));return;
                }
                boolean accepted = engine.prepareNext(id, episode, next, title);
                json(ex, 200, new JSONObject().put("accepted", accepted));
            } else if ("POST".equals(method) && "/api/stop".equals(path)) {
                engine.stop(); json(ex, 200, new JSONObject().put("stopped", true));
            } else if (("GET".equals(method) || "HEAD".equals(method)) && "/stream/video".equals(path)) {
                if (!streamSlots.tryAcquire()) { empty(ex, 503); return; }
                try { stream(ex, "HEAD".equals(method)); }
                finally { streamSlots.release(); }
            } else empty(ex, 404);
        } catch (org.json.JSONException badRequest) {
            try { if (ex.getResponseCode() == -1) empty(ex, 400); } catch (IOException ignored) {}
        } catch (Exception failure) {
            // Do not append JSON once media headers have been sent.
            try { if (ex.getResponseCode() == -1) empty(ex, 500); } catch (IOException ignored) {}
        } finally { ex.close(); }
    }
    static boolean validNext(String id, String episode, String next) {
        if (!id.matches("imdb:tt[0-9]{7,10}")) return false;
        String prefix = id.substring(5) + ":";
        if (!episode.startsWith(prefix) || !next.startsWith(prefix)) return false;
        String pattern = "tt[0-9]{7,10}:[0-9]{1,5}:[0-9]{1,5}";
        if (!episode.matches(pattern) || !next.matches(pattern)) return false;
        String[] a = episode.split(":"), b = next.split(":");
        int as = Integer.parseInt(a[1]), ae = Integer.parseInt(a[2]);
        int bs = Integer.parseInt(b[1]), be = Integer.parseInt(b[2]);
        return as > 0 && ae > 0 && be > 0 && (bs == as && be > ae || bs > as);
    }
    static long[] range(String header, long size) {
        if (size <= 0) throw new IllegalArgumentException("Invalid size");
        if (header == null) return new long[]{0, size - 1};
        Matcher m = Pattern.compile("^bytes=(\\d*)-(\\d*)$").matcher(header);
        if (!m.matches() || (m.group(1).isEmpty() && m.group(2).isEmpty())) throw new IllegalArgumentException("Invalid range");
        long start = 0, end = size - 1;
        if (m.group(1).isEmpty()) {
            long suffix = Long.parseLong(m.group(2));
            if (suffix <= 0) throw new IllegalArgumentException("Invalid suffix");
            start = Math.max(0, size - suffix);
        } else {
            start = Long.parseLong(m.group(1));
            if (!m.group(2).isEmpty()) end = Math.min(end, Long.parseLong(m.group(2)));
        }
        if (start >= size || end < start) throw new IllegalArgumentException("Unsatisfiable range");
        return new long[]{start, end};
    }
    private void stream(HttpExchange ex, boolean head) throws Exception {
        long generation = engine.generation();
        if (!("session=" + generation).equals(ex.getRequestURI().getRawQuery())) { empty(ex, 410); return; }
        long size = engine.movieSize();
        if (size <= 0 || !"ready".equals(engine.state().optString("status"))) { empty(ex, 409); return; }
        String header = ex.getRequestHeaders().getFirst("Range");
        long[] span;
        try { span = range(header, size); } catch (IllegalArgumentException failure) {
            ex.getResponseHeaders().set("Content-Range", "bytes */" + size); empty(ex, 416); return;
        }
        if (generation != engine.generation()) { empty(ex, 410); return; }
        long count = span[1] - span[0] + 1;
        ex.getResponseHeaders().set("Content-Type", engine.mimeType());
        ex.getResponseHeaders().set("Cache-Control", "no-store");
        ex.getResponseHeaders().set("Accept-Ranges", "bytes");
        if (header != null) ex.getResponseHeaders().set("Content-Range", "bytes " + span[0] + "-" + span[1] + "/" + size);
        if (head) ex.getResponseHeaders().set("Content-Length", Long.toString(count));
        ex.sendResponseHeaders(header == null ? 200 : 206, head ? -1 : count);
        if (!head) engine.writeRange(span[0], span[1], generation, ex.getResponseBody());
    }
    private static void empty(HttpExchange ex, int code) throws IOException { ex.sendResponseHeaders(code, -1); }
    private static void json(HttpExchange ex, int code, JSONObject data) throws IOException {
        byte[] bytes = data.toString().getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", "application/json; charset=utf-8");
        ex.getResponseHeaders().set("Cache-Control", "no-store");
        ex.sendResponseHeaders(code, bytes.length);
        ex.getResponseBody().write(bytes);
    }
}
