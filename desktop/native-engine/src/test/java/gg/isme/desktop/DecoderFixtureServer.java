package gg.isme.desktop;

import org.json.JSONObject;
import org.libtorrent4j.*;
import org.libtorrent4j.swig.settings_pack;
import java.io.*;
import java.nio.file.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Base64;
import java.util.HexFormat;
import java.security.SecureRandom;

/** Test-only real video seed. Never consults external providers or trackers. */
public final class DecoderFixtureServer {
    private static SessionParams isolated(int port) {
        return new SessionParams(new SettingsPack().listenInterfaces("127.0.0.1:" + port)
            .setBoolean(settings_pack.bool_types.enable_dht.swigValue(),false)
            .setBoolean(settings_pack.bool_types.enable_lsd.swigValue(),false)
            .setBoolean(settings_pack.bool_types.enable_upnp.swigValue(),false)
            .setBoolean(settings_pack.bool_types.enable_natpmp.swigValue(),false)
            .setBoolean(settings_pack.bool_types.allow_multiple_connections_per_ip.swigValue(),true));
    }
    public static void main(String[] args) throws Exception {
        Path root=Files.createTempDirectory("isme-decoder-test-");
        Path seed=Files.createDirectory(root.resolve("seed"));
        Path cache=Files.createDirectory(root.resolve("cache"));
        byte[] media;
        try(InputStream in=DecoderFixtureServer.class.getResourceAsStream("/playback-fixture.b64")){
            if(in==null)throw new IOException("Missing generated fixture");
            media=Base64.getMimeDecoder().decode(in.readAllBytes());
        }
        if(media.length!=2763)throw new IOException("Unexpected fixture size");
        Files.write(seed.resolve("fixture.mkv"),media);
        // One verified piece contains the entire tiny, self-generated test video.
        ByteArrayOutputStream metadata=new ByteArrayOutputStream();
        metadata.write(("d4:infod6:lengthi"+media.length+"e4:name11:fixture.mkv12:piece lengthi16384e6:pieces20:").getBytes(StandardCharsets.US_ASCII));
        metadata.write(MessageDigest.getInstance("SHA-1").digest(media));
        metadata.write("ee".getBytes(StandardCharsets.US_ASCII));
        TorrentInfo info=new TorrentInfo(metadata.toByteArray());
        int port;
        try(ServerSocket sock=new ServerSocket(0,1,InetAddress.getByName("127.0.0.1"))){port=sock.getLocalPort();}
        SessionManager seeder=new SessionManager(false);
        byte[] random=new byte[32];new SecureRandom().nextBytes(random);
        String token=HexFormat.of().formatHex(random);
        TorrentEngine engine=new TorrentEngine(cache.toFile(),isolated(0),(id,title)->java.util.List.of());
        DesktopServer server=new DesktopServer(engine,token);
        try{
            seeder.start(isolated(port));
            seeder.download(info,seed.toFile());
            long deadline=System.nanoTime()+java.util.concurrent.TimeUnit.SECONDS.toNanos(25);
            boolean seeded=false;
            while(System.nanoTime()<deadline){
                TorrentHandle h=seeder.find(info.infoHash());
                if(h!=null&&h.isValid()&&h.havePiece(0)){seeded=true;break;}
                Thread.sleep(100);
            }
            if(!seeded)throw new IOException("Could not seed generated video");
            server.start();
            System.out.println(new JSONObject().put("port",server.port()).put("token",token)
              .put("magnet","magnet:?xt=urn:btih:"+info.infoHash().toHex()+"&x.pe=127.0.0.1:"+port));
            System.out.flush();
            while(System.in.read()!=-1){}
        }finally{
            server.close();seeder.stop();
            try(var files=Files.walk(root)){
                for(Path path:files.sorted(java.util.Comparator.reverseOrder()).toList()){
                    try{Files.deleteIfExists(path);}catch(IOException ignored){}
                }
            }
        }
        System.exit(0);
    }
}
