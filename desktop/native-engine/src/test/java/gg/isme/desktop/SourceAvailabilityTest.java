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
