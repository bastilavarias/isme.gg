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
