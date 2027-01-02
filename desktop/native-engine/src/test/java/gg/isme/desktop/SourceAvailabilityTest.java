package gg.isme.desktop;

import java.io.IOException;
import java.util.List;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class SourceAvailabilityTest {
    @Test void validatesDiscoveryStreamShape() throws Exception {
        assertTrue(MediaCatalog.parseAvailabilitySources(
            new org.json.JSONObject("{\"streams\":[]}"), "Big Buck Bunny", false).isEmpty());
        assertTrue(MediaCatalog.parseAvailabilitySources(
            new org.json.JSONObject("{\"streams\":[{\"ytId\":\"fixture\"}]}"), "Big Buck Bunny", false).isEmpty());
        assertThrows(IOException.class, () -> MediaCatalog.parseAvailabilitySources(
            new org.json.JSONObject("{\"streams\":[null]}"), "Big Buck Bunny", false));
        assertThrows(IOException.class, () -> MediaCatalog.parseAvailabilitySources(
            new org.json.JSONObject("{\"streams\":[{\"url\":42}]}"), "Big Buck Bunny", false));
        assertThrows(IOException.class, () -> MediaCatalog.parseAvailabilitySources(
            new org.json.JSONObject("{\"streams\":[{\"infoHash\":\"invalid\"}]}"), "Big Buck Bunny", false));
    }

    @Test void movieCandidatesRejectWrongYearAndUnknownLabels() {
        var old=new MediaCatalog.Source("Fixture.1997.1080p","","a".repeat(40),"1080p",99,100,0,0);
        var unknown=new MediaCatalog.Source("Fixture.1080p","","b".repeat(40),"1080p",98,100,1,0);
        var correct=new MediaCatalog.Source("Fixture.2020.720p","","c".repeat(40),"720p",1,100,2,0);
        var eligible=MediaCatalog.eligibleMovieSources(List.of(old,unknown,correct),"Fixture","2020");
        assertEquals(1,eligible.size());
        assertEquals(correct.downloadKey(),eligible.get(0).downloadKey());
        assertEquals(0,eligible.get(0).index);
    }
    @Test void stableOfflineSourceSelectionDoesNotFollowRank() throws Exception {
        String a="a".repeat(40),b="b".repeat(40);
        var first=new MediaCatalog.Source("Raw A","",a,"Unknown",0,100,0,4);
        var second=new MediaCatalog.Source("Raw B","",b,"Unknown",0,100,1,-1);
        assertEquals(1,MediaCatalog.offlineSelection(List.of(second,first),0,first.downloadKey(),""));
        assertEquals(0,MediaCatalog.offlineSelection(List.of(second,first),0,"",b+":7:100"));
        assertThrows(IOException.class,()->MediaCatalog.offlineSelection(List.of(second),0,first.downloadKey(),""));
        assertEquals("Raw A",first.publicJson().getString("name"));
    }
    @Test void normalizesResolutionWithoutGuessing() {
        assertEquals("2160p",MediaCatalog.classifyQuality("Fixture.4K"));
        assertEquals("4320p",MediaCatalog.classifyQuality("Fixture.8k"));
        assertEquals("1080p",MediaCatalog.classifyQuality("Fixture.1080P", "720p"));
        assertEquals("Unknown",MediaCatalog.classifyQuality("1080p 720p"));
        assertEquals("Unknown",MediaCatalog.classifyQuality("1080"));
    }
    @Test void retainsRankedRepresentativesAcrossTheSourceCap() {
        var ranked=new java.util.ArrayList<MediaCatalog.Source>();
        for(int i=0;i<24;i++)ranked.add(new MediaCatalog.Source("fixture "+i,"",
            String.format("%040x",i),"1080p",100-i,1000,i));
        ranked.add(new MediaCatalog.Source("fixture 4k","","a".repeat(40),"2160p",3,1000,24));
        ranked.add(new MediaCatalog.Source("fixture 720","","b".repeat(40),"720p",2,1000,25));
        ranked.add(ranked.get(0));
        var retained=MediaCatalog.diverseSources(ranked);
        assertEquals(16,retained.size());
        assertEquals(ranked.get(0).downloadKey(),retained.get(0).downloadKey());
        assertTrue(retained.stream().anyMatch(s->s.quality.equals("2160p")));
        assertTrue(retained.stream().anyMatch(s->s.quality.equals("720p")));
        for(int i=0;i<retained.size();i++)assertEquals(i,retained.get(i).index);
    }
    @Test void prefersPlsubHevcAdlDefaultOnlyForAvengersDoomsday() throws Exception {
        String webripHash = "1".repeat(40);
        String adlHash = "2".repeat(40);
        var payload = new org.json.JSONObject()
            .put("streams", new org.json.JSONArray()
                .put(new org.json.JSONObject()
                    .put("infoHash", webripHash)
                    .put("title", "Avengers.Doomsday.2026.1080p.WEBRip.x264-RMXG.mp4\n👤 90"))
                .put(new org.json.JSONObject()
                    .put("infoHash", adlHash)
                    .put("title", "Avengers.Doomsday.2026.PLSUB.AI.1080p.10bit.DCRip.DD5.1.x265.HEVC-AdL.mkv\n👤 12")));

        var doomsday = MediaCatalog.parseSources(payload, "Avengers: Doomsday", false);
        assertEquals(2, doomsday.size());
        assertEquals(adlHash + ":-1", doomsday.get(0).downloadKey());
        assertEquals(0, doomsday.get(0).index);

        var eligible = MediaCatalog.eligibleMovieSources(doomsday, "Avengers: Doomsday", "2026");
        assertEquals(adlHash + ":-1", eligible.get(0).downloadKey());
        assertEquals(0, eligible.get(0).index);

        // Fallback when HEVC-AdL is absent from the scrape
        var fallbackPayload = new org.json.JSONObject()
            .put("streams", new org.json.JSONArray()
                .put(new org.json.JSONObject()
                    .put("infoHash", webripHash)
                    .put("title", "Avengers.Doomsday.2026.1080p.WEBRip.x264-RMXG.mp4\n👤 90")));
        var fallback = MediaCatalog.parseSources(fallbackPayload, "Avengers: Doomsday", false);
        assertEquals(1, fallback.size());
        assertEquals(webripHash + ":-1", fallback.get(0).downloadKey());

        // Non-Doomsday movies keep normal ranking (x264 mp4 with more seeders outranks x265 HEVC-AdL)
        var otherPayload = new org.json.JSONObject()
            .put("streams", new org.json.JSONArray()
                .put(new org.json.JSONObject()
                    .put("infoHash", webripHash)
                    .put("title", "Some.Other.Movie.2026.1080p.WEBRip.x264-RMXG.mp4\n👤 90"))
                .put(new org.json.JSONObject()
                    .put("infoHash", adlHash)
                    .put("title", "Some.Other.Movie.2026.PLSUB.AI.1080p.10bit.DCRip.DD5.1.x265.HEVC-AdL.mkv\n👤 12")));
        var other = MediaCatalog.parseSources(otherPayload, "Some Other Movie", false);
        assertEquals(webripHash + ":-1", other.get(0).downloadKey());
    }

    @Test void sourceRulesRemoteFetchETagBlockingAndParallelMerge() throws Exception {
        SourceRules.resetForTesting();
        try {
            String h1 = "a".repeat(40);
            String h2 = "b".repeat(40);
            String h3 = "c".repeat(40);

            String rulesJson = """
                {
                  "schema": 1,
                  "ttlSeconds": 600,
                  "global": {
                    "boostTokens": ["web-dl", "bluray"],
                    "demoteTokens": ["hdtc", "line"],
                    "blockTokens": ["cam"]
                  },
                  "titles": {
                    "tt9999999": {
                      "matchTitle": "example film",
                      "prefer": [
                        { "infoHash": "%s" },
                        { "allTokens": ["dcprip", "rmteam"] }
                      ],
                      "blockHashes": ["%s"],
                      "blockTokens": ["480p"]
                    }
                  }
                }
                """.formatted(h2, h3);

            com.sun.net.httpserver.HttpServer srv = com.sun.net.httpserver.HttpServer.create(
                new java.net.InetSocketAddress("127.0.0.1", 0), 0);
            java.util.concurrent.atomic.AtomicInteger hits = new java.util.concurrent.atomic.AtomicInteger();
            srv.createContext("/v1/source-rules", ex -> {
                hits.incrementAndGet();
                String inm = ex.getRequestHeaders().getFirst("If-None-Match");
                ex.getResponseHeaders().set("ETag", "\"etag-v1\"");
                if ("\"etag-v1\"".equals(inm)) {
                    ex.sendResponseHeaders(304, -1);
                } else {
                    byte[] body = rulesJson.getBytes(java.nio.charset.StandardCharsets.UTF_8);
                    ex.sendResponseHeaders(200, body.length);
                    ex.getResponseBody().write(body);
                }
                ex.close();
            });
            srv.start();
            try {
                String url = "http://127.0.0.1:" + srv.getAddress().getPort() + "/v1/source-rules";
                assertTrue(SourceRules.fetchAndApply(url, null, true));
                // Second fetch sends If-None-Match and receives 304 -> returns false
                assertFalse(SourceRules.fetchAndApply(url, null, true));
                assertEquals(2, hits.get());
            } finally {
                srv.stop(0);
            }

            // Provider 1 has h1 (high seeders) + h3 (blocked hash); Provider 2 has h2 (preferred hash) + h1 (higher seeders)
            var p1 = List.of(
                new MediaCatalog.Source("Example.Film.2026.1080p.WEB-DL.x264", "", h1, "1080p", 50, 2000, 0, -1),
                new MediaCatalog.Source("Example.Film.2026.1080p.Blocked", "", h3, "1080p", 200, 2000, 1, -1)
            );
            var p2 = List.of(
                new MediaCatalog.Source("Example.Film.2026.1080p.WEB-DL.x264", "", h1, "1080p", 80, 2000, 0, -1),
                new MediaCatalog.Source("Example.Film.2026.1080p.Clean", "", h2, "1080p", 10, 2000, 1, -1)
            );

            var lists = SourceProviders.mergeTopProviders(provider -> {
                if (provider == SourceProviders.Provider.TORRENTIO) return p1;
                if (provider == SourceProviders.Provider.MEDIAFUSION) return p2;
                return List.of();
            }, 2, 2000L, SourceProviders.deadlineAfter(5000));

            var merged = MediaCatalog.mergeAndRankSources(lists, "tt9999999", "Example Film", false);
            assertEquals(2, merged.size());
            // h2 is preferred by rule, h3 is blocked, h1 kept the higher seeder count (80) from provider 2
            assertEquals(h2 + ":-1", merged.get(0).downloadKey());
            assertEquals(h1 + ":-1", merged.get(1).downloadKey());
            assertEquals(80, merged.get(1).seeders);
        } finally {
            SourceRules.resetForTesting();
        }
    }

    @Test void distinguishesEmptyFromFailure() {
        assertEquals("unavailable", SourceProviders.<Integer>inspect(p -> List.of(), n -> n > 0, 1000));
        assertEquals("unverified", SourceProviders.<Integer>inspect(p -> {
            if (p == SourceProviders.Provider.TORRENTIO) throw new IOException("offline");
            return List.of();
        }, n -> n > 0, 1000));
        assertEquals("found", SourceProviders.inspect(p -> List.of(10), n -> n > 0, 1000));
        assertEquals("limited", SourceProviders.inspect(p -> List.of(0), n -> n > 0, 1000));
        assertEquals("unverified", SourceProviders.<Integer>inspect(p -> null, n -> n > 0, 1000));
    }
}
