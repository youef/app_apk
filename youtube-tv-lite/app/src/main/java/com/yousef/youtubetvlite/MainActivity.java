package com.yousef.youtubetvlite;

import android.app.Activity;
import android.os.Bundle;
import android.os.Build;
import android.view.KeyEvent;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.graphics.Color;
import android.content.Intent;
import android.net.Uri;
import java.net.URLEncoder;

public class MainActivity extends Activity {
    private WebView webView;
    private EditText searchBox;
    private TextView status;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        if (Build.VERSION.SDK_INT >= 21) {
            getWindow().setStatusBarColor(Color.rgb(9,13,22));
            getWindow().setNavigationBarColor(Color.rgb(9,13,22));
        }
        getWindow().getDecorView().setBackgroundColor(Color.rgb(9,13,22));

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.rgb(9,13,22));
        root.setPadding(18, 10, 18, 10);

        TextView title = new TextView(this);
        title.setText("YouTube TV Lite");
        title.setTextColor(Color.WHITE);
        title.setTextSize(22);
        title.setGravity(Gravity.CENTER_VERTICAL);
        root.addView(title, new LinearLayout.LayoutParams(-1, 48));

        LinearLayout controls = new LinearLayout(this);
        controls.setOrientation(LinearLayout.HORIZONTAL);
        searchBox = new EditText(this);
        searchBox.setSingleLine(true);
        searchBox.setTextColor(Color.WHITE);
        searchBox.setHintTextColor(Color.LTGRAY);
        searchBox.setHint("ابحث عن مقطع في YouTube");
        searchBox.setImeOptions(EditorInfo.IME_ACTION_SEARCH);
        controls.addView(searchBox, new LinearLayout.LayoutParams(0, 52, 1));
        Button search = new Button(this);
        search.setText("بحث");
        controls.addView(search, new LinearLayout.LayoutParams(100, 52));
        root.addView(controls);

        status = new TextView(this);
        status.setText("جاري فتح YouTube...");
        status.setTextColor(Color.LTGRAY);
        status.setTextSize(13);
        root.addView(status, new LinearLayout.LayoutParams(-1, 28));

        webView = new WebView(this);
        webView.setBackgroundColor(Color.BLACK);
        root.addView(webView, new LinearLayout.LayoutParams(-1, 0, 1));
        setContentView(root);

        WebSettings s = webView.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setLoadsImagesAutomatically(true);
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        s.setUseWideViewPort(true);
        s.setLoadWithOverviewMode(true);

        webView.setWebChromeClient(new WebChromeClient());
        webView.setWebViewClient(new WebViewClient() {
            @Override public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
                status.setText("جاري تحميل YouTube...");
            }
            @Override public void onPageFinished(WebView view, String url) {
                status.setText("YouTube جاهز — استخدم الريموت للتنقل");
            }
            @Override public void onReceivedError(WebView view, int errorCode, String description, String failingUrl) {
                status.setText("تعذر تحميل YouTube. تحقق من الإنترنت أو حدّث Android System WebView.");
            }
            @Override public boolean shouldOverrideUrlLoading(WebView view, String url) {
                return false;
            }
        });

        search.setOnClickListener(v -> searchYouTube());
        searchBox.setOnEditorActionListener((v, actionId, event) -> {
            if (actionId == EditorInfo.IME_ACTION_SEARCH) { searchYouTube(); return true; }
            return false;
        });

        webView.setFocusable(true);
        webView.setFocusableInTouchMode(true);
        String incoming = getIntent() == null ? null : getIntent().getDataString();
        webView.loadUrl(isYoutube(incoming) ? incoming : "https://m.youtube.com/");
    }

    private void searchYouTube() {
        try {
            String q = URLEncoder.encode(searchBox.getText().toString(), "UTF-8");
            if (q.length() > 0) webView.loadUrl("https://m.youtube.com/results?search_query=" + q);
        } catch (Exception ignored) { }
    }

    private boolean isYoutube(String url) {
        if (url == null) return false;
        Uri u = Uri.parse(url);
        String host = u.getHost();
        return "youtube.com".equalsIgnoreCase(host) ||
               "www.youtube.com".equalsIgnoreCase(host) ||
               "m.youtube.com".equalsIgnoreCase(host) ||
               "youtu.be".equalsIgnoreCase(host);
    }

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        if (event.getKeyCode() == KeyEvent.KEYCODE_BACK && event.getAction() == KeyEvent.ACTION_UP) {
            if (webView != null && webView.canGoBack()) { webView.goBack(); return true; }
        }
        return super.dispatchKeyEvent(event);
    }

    @Override public void onBackPressed() {
        if (webView != null && webView.canGoBack()) webView.goBack();
        else super.onBackPressed();
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        Uri data = intent.getData();
        if (data != null && isYoutube(data.toString()) && webView != null) webView.loadUrl(data.toString());
    }

    @Override protected void onDestroy() {
        if (webView != null) { webView.stopLoading(); webView.destroy(); webView = null; }
        super.onDestroy();
    }
}
