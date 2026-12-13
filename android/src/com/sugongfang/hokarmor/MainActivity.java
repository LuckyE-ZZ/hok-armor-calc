package com.sugongfang.hokarmor;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.os.Vibrator;
import android.view.KeyEvent;
import android.view.Window;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;

import java.io.ByteArrayInputStream;
import java.io.InputStream;

public class MainActivity extends Activity {

    private static final String ASSET_HOST = "appassets.androidplatform.net";

    private WebView web;
    private boolean usedFallback = false;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        Window w = getWindow();
        if (Build.VERSION.SDK_INT >= 21) {
            w.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS);
            w.setStatusBarColor(Color.parseColor("#0a0c11"));
            w.setNavigationBarColor(Color.parseColor("#0a0c11"));
        }

        web = new WebView(this);
        web.setBackgroundColor(Color.parseColor("#0a0c11"));

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setAllowFileAccess(true);
        s.setAllowContentAccess(true);
        s.setUseWideViewPort(true);
        s.setLoadWithOverviewMode(true);
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        s.setTextZoom(100);
        s.setCacheMode(WebSettings.LOAD_DEFAULT);
        try {
            s.setAllowFileAccessFromFileURLs(true);
            s.setAllowUniversalAccessFromFileURLs(true);
        } catch (Exception ignored) { }

        web.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView v, String url) {
                // 兜底：资源拦截万一没生效（白屏），退回 file:// 直接读 assets
                if (usedFallback) return;
                web.evaluateJavascript(
                        "(function(){try{return (document.body&&document.body.innerText.trim().length)||0;}catch(e){return 0;}})()",
                        new ValueCallback<String>() {
                            @Override
                            public void onReceiveValue(String value) {
                                try {
                                    int n = Integer.parseInt(String.valueOf(value).replace("\"", "").trim());
                                    if (n < 10 && !usedFallback) {
                                        usedFallback = true;
                                        web.loadUrl("file:///android_asset/app.html");
                                    }
                                } catch (Exception ignored) { }
                            }
                        });
            }

            @Override
            public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest req) {
                android.net.Uri u = req.getUrl();
                if (u == null || !ASSET_HOST.equals(u.getHost())) return null;
                String path = u.getPath();
                if (path == null || path.equals("/")) path = "/app.html";
                String name = path.startsWith("/") ? path.substring(1) : path;
                try {
                    InputStream is = getAssets().open(name);
                    String mime = mimeOf(name);
                    String enc = (mime.startsWith("text/") || mime.contains("javascript")
                            || mime.contains("json")) ? "utf-8" : null;
                    return new WebResourceResponse(mime, enc, is);
                } catch (Exception e) {
                    return new WebResourceResponse("text/plain", "utf-8",
                            new ByteArrayInputStream("not found".getBytes()));
                }
            }
        });

        web.addJavascriptInterface(new Bridge(), "AndroidApp");
        setContentView(web);

        // 用虚拟 https 域名加载，页面处于安全上下文：localStorage 稳定可靠
        web.loadUrl("https://" + ASSET_HOST + "/app.html");
    }

    private String mimeOf(String p) {
        if (p.endsWith(".html")) return "text/html";
        if (p.endsWith(".js")) return "application/javascript";
        if (p.endsWith(".css")) return "text/css";
        if (p.endsWith(".png")) return "image/png";
        if (p.endsWith(".jpg") || p.endsWith(".jpeg")) return "image/jpeg";
        if (p.endsWith(".json")) return "application/json";
        if (p.endsWith(".svg")) return "image/svg+xml";
        return "application/octet-stream";
    }

    /* 返回键：先收面板，再退出 */
    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_BACK && web != null) {
            web.evaluateJavascript(
                    "(function(){try{return window.closeSheet?window.closeSheet():'0';}catch(e){return '0';}})()",
                    new ValueCallback<String>() {
                        @Override
                        public void onReceiveValue(String value) {
                            if (value == null || !value.contains("1")) finish();
                        }
                    });
            return true;
        }
        return super.onKeyDown(keyCode, event);
    }

    private void toastOnUi(final String msg) {
        runOnUiThread(new Runnable() {
            @Override
            public void run() {
                Toast.makeText(MainActivity.this, msg, Toast.LENGTH_SHORT).show();
            }
        });
    }

    public class Bridge {

        @JavascriptInterface
        public String platform() {
            return "android";
        }

        @JavascriptInterface
        public String version() {
            return "1.0";
        }

        @JavascriptInterface
        public void toast(String msg) {
            toastOnUi(msg == null ? "" : msg);
        }

        @JavascriptInterface
        public void vibrate(int ms) {
            try {
                Vibrator vb = (Vibrator) getSystemService(Context.VIBRATOR_SERVICE);
                if (vb != null && vb.hasVibrator()) vb.vibrate(Math.max(1, Math.min(ms, 60)));
            } catch (Exception ignored) { }
        }

        @JavascriptInterface
        public void copy(String text) {
            try {
                ClipboardManager cm = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
                cm.setPrimaryClip(ClipData.newPlainText("armor", text == null ? "" : text));
                toastOnUi("已复制");
            } catch (Exception e) {
                toastOnUi("复制失败");
            }
        }
    }
}
