package gg.isme.desktop;

import org.libtorrent4j.*;
import org.libtorrent4j.swig.settings_pack;
import java.io.IOException;
import java.util.concurrent.TimeUnit;

/** Test-only local swarm. Use libtorrent's actual bound port, not a port
 * selected by a different socket and then released before native binding. */
final class LoopbackSeeder {
    private LoopbackSeeder() {}

    static SessionParams isolated() {
        return new SessionParams(new SettingsPack().listenInterfaces("127.0.0.1:0")
            .setBoolean(settings_pack.bool_types.enable_dht.swigValue(), false)
            .setBoolean(settings_pack.bool_types.enable_lsd.swigValue(), false)
            .setBoolean(settings_pack.bool_types.enable_upnp.swigValue(), false)
            .setBoolean(settings_pack.bool_types.enable_natpmp.swigValue(), false)
            .setBoolean(settings_pack.bool_types.allow_multiple_connections_per_ip.swigValue(), true)
            .setBoolean(settings_pack.bool_types.enable_incoming_tcp.swigValue(), true)
            .setBoolean(settings_pack.bool_types.enable_outgoing_tcp.swigValue(), true)
            .setBoolean(settings_pack.bool_types.enable_incoming_utp.swigValue(), false)
            .setBoolean(settings_pack.bool_types.enable_outgoing_utp.swigValue(), false));
    }

    static void start(SessionManager seeder) throws Exception {
        for (int attempt = 1; attempt <= 3; attempt++) {
            seeder.start(isolated());
            long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(2);
            while (System.nanoTime() < deadline) {
                if (seeder.swig().is_listening() && seeder.swig().listen_port() > 0) return;
                Thread.sleep(50);
            }
            // Windows can assign a TCP port that is reserved for UDP. Start a
            // fresh session so libtorrent can acquire another ephemeral port.
            seeder.stop();
        }
        throw new IOException("Loopback seeder could not bind an ephemeral listener after three attempts");
    }

    static String awaitReady(SessionManager seeder, TorrentInfo info) throws Exception {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(25);
        String state = "missing";
        int port = 0;
        while (System.nanoTime() < deadline) {
            TorrentHandle h = seeder.find(info.infoHash());
            if (h != null && h.isValid()) {
                TorrentStatus s = h.status();
                state = s.state().name();
                port = seeder.swig().listen_port();
                if (s.isSeeding() && h.havePiece(0) && seeder.swig().is_listening() && port > 0) {
                    return "127.0.0.1:" + port;
                }
            }
            Thread.sleep(100);
        }
        throw new IOException("Loopback seed not ready: state=" + state + ", portBound=" + (port > 0));
    }
}
