package gg.isme.tv;

import android.app.Activity;
import android.content.SharedPreferences;
import android.content.Intent;
import android.net.Uri;
import android.graphics.Color;
import android.os.Bundle;
import android.view.ViewGroup;
import android.webkit.*;
import android.widget.*;
import java.io.ByteArrayInputStream;
import java.util.Collections;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;

/** Non-exported in-app browser. No add-on bridge is exposed to provider pages. */
public final class MusicBrowserActivity extends Activity {
    private WebView web;
    private TextView status;
    private Switch filtering;
    private MusicContentFilter engine;
    private volatile boolean enabled;
    private volatile String page="about:blank";
    private String initial, resumePage;
    private boolean resetHistory;
    private boolean paused;
    private final AtomicInteger blocked=new AtomicInteger();
    private SharedPreferences prefs;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        initial=getIntent().getStringExtra("destination");
        if(initial==null || !MusicFilterPolicy.allowedNavigation(initial) || "about:blank".equals(initial)){finish();return;}
        prefs=getSharedPreferences("music_content_filter",MODE_PRIVATE);
        engine=new MusicContentFilter(getIntent().getStringExtra("rules"));
        enabled=engine.available() && prefs.getBoolean("enabled",true);
        LinearLayout root=new LinearLayout(this);root.setOrientation(LinearLayout.VERTICAL);root.setBackgroundColor(0xff181818);
        LinearLayout bar=new LinearLayout(this);bar.setOrientation(LinearLayout.HORIZONTAL);
        Button back=new Button(this);back.setText("Back");back.setOnClickListener(v->onBackPressed());bar.addView(back);
        Button reload=new Button(this);reload.setText("Reload");reload.setOnClickListener(v->reload());bar.addView(reload);
        String fallback=getIntent().getStringExtra("fallback");
        if(fallback!=null&&MusicFilterPolicy.allowedNavigation(fallback)){
            Button alternate=new Button(this);alternate.setText("YouTube");alternate.setOnClickListener(v->load(fallback));bar.addView(alternate);
        }
        filtering=new Switch(this);filtering.setText("Filter");filtering.setTextColor(Color.WHITE);filtering.setChecked(enabled);
        filtering.setEnabled(engine.available());bar.addView(filtering,new LinearLayout.LayoutParams(0,ViewGroup.LayoutParams.WRAP_CONTENT,1));
        root.addView(bar);
        Button nowPlaying=new Button(this);nowPlaying.setText("Open selected track in player");
        nowPlaying.setOnClickListener(v->selectTrack());
        root.addView(nowPlaying);
        status=new TextView(this);status.setTextColor(0xffdddddd);status.setPadding(16,8,16,8);root.addView(status);
        web=new WebView(this);
        WebSettings settings=web.getSettings();
        settings.setJavaScriptEnabled(true);settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);settings.setAllowContentAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);settings.setSupportMultipleWindows(false);
        settings.setMediaPlaybackRequiresUserGesture(true);
        CookieManager.getInstance().setAcceptThirdPartyCookies(web,false);
        web.setWebViewClient(new WebViewClient(){
            @Override public boolean shouldOverrideUrlLoading(WebView view,WebResourceRequest request){
                return request.isForMainFrame() && !MusicFilterPolicy.allowedNavigation(request.getUrl().toString());
            }
            @Override public void onPageStarted(WebView view,String url,android.graphics.Bitmap icon){
                if(!MusicFilterPolicy.allowedNavigation(url)){
                    view.stopLoading();view.loadUrl("about:blank");
                    status.setText("External navigation blocked.");return;
                }
                if(!"about:blank".equals(url))page=url;
            }
            @Override public void onPageFinished(WebView view,String url){
                if(resetHistory && !"about:blank".equals(url)){view.clearHistory();resetHistory=false;}
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view,WebResourceRequest request){
                if(!enabled)return null;
                Map<String,String> headers=request.getRequestHeaders();
                boolean range=false;
                if(headers!=null)for(String key:headers.keySet())if("range".equalsIgnoreCase(key)){range=true;break;}
                String url=request.getUrl().toString(), source=page;
                if(!MusicFilterPolicy.eligible(url,source,request.getMethod(),request.isForMainFrame(),range) || !engine.matches(url,source))return null;
                blocked.incrementAndGet();
                runOnUiThread(()->{if(!isFinishing()&&!isDestroyed())updateStatus();});
                return new WebResourceResponse("text/plain","UTF-8",200,"OK",Collections.singletonMap("Cache-Control","no-store"),new ByteArrayInputStream(new byte[0]));
            }
            @Override public void onReceivedError(WebView view,WebResourceRequest request,WebResourceError error){
                if(request.isForMainFrame()) status.setText("Provider page unavailable. Reload or return to Music.");
            }
            @Override public boolean onRenderProcessGone(WebView view,RenderProcessGoneDetail detail){
                Toast.makeText(MusicBrowserActivity.this,"Music browser stopped. Reopen Music.",Toast.LENGTH_SHORT).show();
                if(web==view){
                    enabled=false;
                    if(view.getParent() instanceof ViewGroup)((ViewGroup)view.getParent()).removeView(view);
                    view.destroy();web=null;
                }
                finish();return true;
            }
        });
        root.addView(web,new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,0,1));
        setContentView(root);
        filtering.setOnCheckedChangeListener((button,checked)->{
            enabled=engine.available()&&checked;prefs.edit().putBoolean("enabled",enabled).apply();reload();
        });
        load(initial);
    }
    private void selectTrack(){
        String url=web==null?null:web.getUrl();
        String id=null;
        if(url!=null&&MusicFilterPolicy.allowedNavigation(url)&&!"about:blank".equals(url)){
            try{
                Uri uri=Uri.parse(url);
                if("/watch".equals(uri.getPath())&&uri.getQueryParameters("v").size()==1)
                    id=uri.getQueryParameter("v");
            }catch(RuntimeException ignored){}
        }
        if(id==null||!id.matches("[A-Za-z0-9_-]{11}")){
            Toast.makeText(this,"Select a track with a YouTube watch link first.",Toast.LENGTH_SHORT).show();return;
        }
        enabled=false;
        web.stopLoading();web.loadUrl("about:blank");web.onPause();
        setResult(RESULT_OK,new Intent().putExtra("videoId",id));
        finish();
    }
    private void updateStatus(){
        if(status!=null)status.setText(!engine.available()?"Brave filtering unavailable · normal browsing":enabled?"Brave filter · "+blocked.get()+" blocked":"Filtering off");
    }
    private void load(String url){
        if(web==null || !MusicFilterPolicy.allowedNavigation(url))return;
        page=url;blocked.set(0);updateStatus();
        if(url.startsWith("https://www.youtube.com/embed/")){
            web.loadUrl(url,Collections.singletonMap("Referer","https://"+getPackageName()+"/"));
        } else web.loadUrl(url);
    }
    private void reload(){load("about:blank".equals(page)?initial:page);}
    @Override public void onBackPressed(){
        if(web!=null&&web.canGoBack())web.goBack();else finish();
    }
    @Override protected void onPause(){
        super.onPause();if(web==null)return;
        resumePage=page;paused=true;page="about:blank";
        // No hidden/background provider playback.
        web.stopLoading();web.loadUrl("about:blank");web.onPause();
    }
    @Override protected void onResume(){
        super.onResume();if(web!=null&&paused){paused=false;web.onResume();resetHistory=true;load(resumePage==null?initial:resumePage);}
    }
    @Override protected void onDestroy(){
        enabled=false;
        if(web!=null){
            web.stopLoading();web.setWebViewClient(new WebViewClient());
            if(web.getParent() instanceof ViewGroup)((ViewGroup)web.getParent()).removeView(web);
            web.destroy();web=null;
        }
        super.onDestroy();
    }
}
