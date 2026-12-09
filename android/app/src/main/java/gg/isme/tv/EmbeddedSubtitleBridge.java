package gg.isme.tv;

import android.util.LongSparseArray;
import androidx.media3.common.C;
import androidx.media3.common.Format;
import androidx.media3.common.TrackSelectionOverride;
import androidx.media3.common.Tracks;
import androidx.media3.common.text.Cue;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.DecoderCounters;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugins.videoplayer.VideoPlayerPlugin;
import io.flutter.plugins.videoplayer.VideoPlayer;
import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Narrow adapter for the pinned video_player_android 2.9.1 player registry.
 * No second player, media reload, network request, or retained decoder reference.
 * All calls run on the Flutter/ExoPlayer application thread. */
@UnstableApi
final class EmbeddedSubtitleBridge {
    private final FlutterEngine engine;
    EmbeddedSubtitleBridge(FlutterEngine engine){this.engine=engine;}
    private ExoPlayer player(long id) throws Exception {
        VideoPlayerPlugin plugin=(VideoPlayerPlugin)engine.getPlugins().get(VideoPlayerPlugin.class);
        if(plugin==null)throw new IllegalStateException("Video player plugin unavailable");
        Field field=VideoPlayerPlugin.class.getDeclaredField("videoPlayers");
        field.setAccessible(true);
        Object registry=field.get(plugin);
        if(!(registry instanceof LongSparseArray<?>))throw new IllegalStateException("Player registry changed");
        Object instance=((LongSparseArray<?>)registry).get(id);
        if(!(instance instanceof VideoPlayer))throw new IllegalStateException("Player unavailable");
        return ((VideoPlayer)instance).getExoPlayer();
    }
    void install(){
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),"gg.isme/embedded_subtitles")
            .setMethodCallHandler((call,result)->{
                try{
                    Number id=call.argument("playerId");
                    if(id==null||id.longValue()<0)throw new IllegalArgumentException("Invalid player ID");
                    ExoPlayer p=player(id.longValue());
                    if("snapshot".equals(call.method))result.success(snapshot(p));
                    else if("select".equals(call.method)){
                        String track=call.argument("trackId");
                        select(p,track);result.success(null);
                    }else if("diagnostics".equals(call.method)){
                        Map<String,Object> data=new HashMap<>();
                        DecoderCounters counters=p.getVideoDecoderCounters();
                        if(counters!=null){counters.ensureUpdated();data.put("droppedFrames",counters.droppedBufferCount);
                            data.put("renderedFrames",counters.renderedOutputBufferCount);}
                        result.success(data);
                    }else result.notImplemented();
                }catch(Exception e){result.error("SUBTITLE_BRIDGE","Embedded subtitle operation unavailable",null);}
            });
    }
    private static String id(int group,int track){return group+":"+track;}
    private static Map<String,Object> snapshot(ExoPlayer p){
        Map<String,Object> data=new HashMap<>();
        DecoderCounters counters=p.getVideoDecoderCounters();
        if(counters!=null){counters.ensureUpdated();data.put("renderedFrames",counters.renderedOutputBufferCount);}
        List<Map<String,Object>> tracks=new ArrayList<>();
        List<Tracks.Group> groups=p.getCurrentTracks().getGroups();
        String selected="no";
        for(int g=0;g<groups.size();g++){
            Tracks.Group group=groups.get(g);
            if(group.getType()!=C.TRACK_TYPE_TEXT)continue;
            for(int t=0;t<group.length;t++){
                if(!group.isTrackSupported(t))continue;
                Format f=group.getTrackFormat(t);
                String key=id(g,t);
                Map<String,Object> item=new HashMap<>();
                item.put("id",key);item.put("language",f.language);
                String label=f.label==null?"":f.label;
                if((f.selectionFlags&C.SELECTION_FLAG_FORCED)!=0)label+=" Forced";
                item.put("title",label.trim());
                tracks.add(item);
                if(group.isTrackSelected(t))selected=key;
            }
        }
        StringBuilder text=new StringBuilder();
        if(!"no".equals(selected)){
            for(Cue cue:p.getCurrentCues().cues){
                if(cue.bitmap!=null&&!data.containsKey("bitmap")){
                    // Bounded single image cue for supported bitmap tracks.
                    // Avoid full-frame allocations on constrained TVs.
                    android.graphics.Bitmap bitmap=cue.bitmap;
                    if((long)bitmap.getWidth()*bitmap.getHeight()<=2073600L){
                        java.io.ByteArrayOutputStream out=new java.io.ByteArrayOutputStream();
                        if(bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG,100,out)&&out.size()<=512*1024)
                            data.put("bitmap",out.toByteArray());
                    }
                }
                if(cue.text==null)continue;
                if(text.length()>0)text.append('\n');
                text.append(cue.text);
                if(text.length()>8192){text.setLength(8192);break;}
            }
        }
        data.put("tracks",tracks);data.put("selected",selected);data.put("text",text.toString());
        return data;
    }
    private static void select(ExoPlayer p,String id){
        var builder=p.getTrackSelectionParameters().buildUpon().clearOverridesOfType(C.TRACK_TYPE_TEXT);
        if("no".equals(id)){
            p.setTrackSelectionParameters(builder.setTrackTypeDisabled(C.TRACK_TYPE_TEXT,true).build());return;
        }
        List<Tracks.Group> groups=p.getCurrentTracks().getGroups();
        for(int g=0;g<groups.size();g++){
            Tracks.Group group=groups.get(g);
            if(group.getType()!=C.TRACK_TYPE_TEXT)continue;
            for(int t=0;t<group.length;t++){
                if(id(g,t).equals(id)&&group.isTrackSupported(t)){
                    p.setTrackSelectionParameters(builder.setTrackTypeDisabled(C.TRACK_TYPE_TEXT,false)
                        .setOverrideForType(new TrackSelectionOverride(group.getMediaTrackGroup(),t)).build());return;
                }
            }
        }
        throw new IllegalArgumentException("Subtitle track no longer available");
    }
}
