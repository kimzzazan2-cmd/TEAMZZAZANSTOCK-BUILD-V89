
package kr.pe.teamzzazan.stock;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.os.Build;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.util.Locale;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;

public class WatchWidgetLiveService extends Service {
    static volatile boolean running = false;
    private volatile boolean stopped;
    private JSONArray configuredCache;
    private long configuredCacheAt;
    private String lastDisplayKey="";
    private long lastDisplayAt;
    private ScheduledExecutorService executor;
    private final java.util.Map<String, Long> logoRetryAt = new java.util.concurrent.ConcurrentHashMap<>();
    private final java.util.concurrent.ExecutorService logoExecutor = Executors.newSingleThreadExecutor();

    @Override public android.os.IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (running) return START_NOT_STICKY;
        Notification notification = QuoteNotifications.serviceNotification(this);
        try { if (Build.VERSION.SDK_INT >= 29) startForeground(72105, notification, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC); else startForeground(72105, notification); }
        catch (RuntimeException e) { WatchWidgetProvider.render(this, "실시간 시작 불가 · 앱을 연 뒤 재시도"); stopSelf(); return START_NOT_STICKY; }
        stopped = false; running = true;
        try{QuoteNotifications.publish(this,new JSONArray(getSharedPreferences(WatchWidgetProvider.STORE,0).getString("rows","[]")),false);}catch(Exception ignored){}
        WatchWidgetProvider.render(this, "관심종목 실시간 연결 중…");
        if (executor == null || executor.isShutdown() || executor.isTerminated()) executor = Executors.newSingleThreadScheduledExecutor();
        executor.scheduleWithFixedDelay(this::updateWatchlist, 0, 100, TimeUnit.MILLISECONDS);
        return START_NOT_STICKY;
    }

    private long lastSaverPoll=0;
    private void updateWatchlist() {
        if(getSharedPreferences("teamzzazan_native_v1",0).getBoolean("data_saver",false)){
            long now=android.os.SystemClock.elapsedRealtime();
            if(now-lastSaverPoll<10000)return;
            lastSaverPoll=now;
        }
        if (stopped || Thread.currentThread().isInterrupted()) return;
        try {
            JSONArray widgetItems;
            try{widgetItems=loadConfiguredItems();}catch(Exception e){if(!QuoteNotifications.enabled(this))throw e;widgetItems=new JSONArray();}
            java.util.Set<String> widgetKeys=new java.util.HashSet<>();
            for(int i=0;i<widgetItems.length();i++){JSONObject item=widgetItems.optJSONObject(i);if(item!=null)widgetKeys.add(QuoteNotifications.key(item));}
            JSONArray configured = QuoteNotifications.merge(this, widgetItems);
            JSONArray rows = new JSONArray();
            for (int i = 0; i < configured.length(); i++) {
                if (stopped) return;
                JSONObject item = configured.optJSONObject(i);
                if (item == null) continue;
                String code = item.optString("code", "").trim().toUpperCase(Locale.US);
                String market = item.optString("market", "US").trim().toUpperCase(Locale.US);
                if (!code.matches("[A-Za-z0-9.^_-]{1,24}") || !(market.equals("US") || market.equals("KR"))) continue;
                String name = item.optString("name", code);
                try {
                    boolean kr = market.equals("KR");
                    JSONObject quote = get((kr ? "/api/kr/main-analyze?code=" : "/api/fast-price?code=") + URLEncoder.encode(code, "UTF-8"));
                    double price = quote.optDouble(kr ? "price_krw" : "price", 0);
                    if (!(price > 0)) continue;
                    double pct = quote.optDouble("change_pct", Double.NaN), base = quote.optDouble("base", 0);
                    if (Double.isNaN(pct) && base > 0) pct = (price / base - 1) * 100;
                    JSONObject row = new JSONObject(); row.put("code", code); row.put("market", market); row.put("name", name); row.put("price", price); row.put("received_at", System.currentTimeMillis());
                    if (!Double.isNaN(pct) && !Double.isInfinite(pct)) row.put("pct", pct);
                    String logoPath = ensureLogo(code, market, name);
                    if (!logoPath.isEmpty()) row.put("logo_path", logoPath);
                    rows.put(row);
                } catch (Exception ignored) { }
            }
            if(stopped)return;
            StringBuilder visual=new StringBuilder();
            visual.append(QuoteNotifications.enabled(this)).append(QuoteNotifications.selected(this)).append(rows.length()<configured.length());
            for(int i=0;i<rows.length();i++){JSONObject row=rows.optJSONObject(i);if(row!=null)visual.append(row.optString("market")).append(row.optString("code")).append(row.optDouble("price")).append(row.optDouble("pct")).append(row.optString("logo_path"));}
            long now=android.os.SystemClock.elapsedRealtime();String visualKey=visual.toString();
            if(visualKey.equals(lastDisplayKey)&&now-lastDisplayAt<1000)return;
            lastDisplayKey=visualKey;lastDisplayAt=now;
            QuoteNotifications.publish(this,rows,rows.length()<configured.length());
            if (rows.length() > 0 || configured.length() == 0) {
                JSONArray widgetRows=new JSONArray();
                for(int i=0;i<rows.length();i++){JSONObject r=rows.optJSONObject(i);if(r!=null&&widgetKeys.contains(QuoteNotifications.key(r)))widgetRows.put(r);}
                getSharedPreferences(WatchWidgetProvider.STORE, 0).edit().putString("rows", widgetRows.toString()).apply();
                WatchWidgetProvider.render(this, "LIVE · " + rows.length() + "개 종목 실시간 갱신");
            } else {
                WatchWidgetProvider.render(this, "갱신 실패 · 이전 시세 유지");
            }
        } catch (Exception error) {
            if(stopped)return;
            try{QuoteNotifications.publish(this,new JSONArray(getSharedPreferences(WatchWidgetProvider.STORE,0).getString("rows","[]")),true);}catch(Exception ignored){}
            WatchWidgetProvider.render(this, "관심종목 조회 실패 · 이전 시세 유지"); }
    }

    private JSONArray loadConfiguredItems() throws Exception {
        long now=android.os.SystemClock.elapsedRealtime();
        if(configuredCache!=null&&now-configuredCacheAt<10000)return new JSONArray(configuredCache.toString());
        JSONObject response = get("/api/watchlist?_=" + System.currentTimeMillis());
        JSONArray items = response.optJSONArray("items");
        if(items!=null&&items.length()>0){configuredCache=new JSONArray(items.toString());configuredCacheAt=now;return items;}
        android.content.SharedPreferences selected = getSharedPreferences("teamzzazan_native_v1", 0);
        JSONObject fallback = new JSONObject(); fallback.put("code", selected.getString("code", "AAPL")); fallback.put("market", selected.getString("market", "US")); fallback.put("name", selected.getString("name", selected.getString("code", "AAPL")));
        JSONArray one = new JSONArray(); one.put(fallback); configuredCache=new JSONArray(one.toString());configuredCacheAt=now;return one;
    }

    private String ensureLogo(String code, String market, String name) {
        File dir = new File(getFilesDir(), "widget_logos"); if (!dir.exists() && !dir.mkdirs()) return "";
        File target = new File(dir, market + "_" + code.replaceAll("[^A-Za-z0-9._-]", "_") + ".png");
        if (target.isFile() && target.length() > 0) return target.getAbsolutePath();
        String key = market + ":" + code;
        long now = System.currentTimeMillis();
        Long retryAt = logoRetryAt.get(key);
        if (retryAt != null && now < retryAt) return "";
        logoRetryAt.put(key, now + TimeUnit.MINUTES.toMillis(10));
        if (!stopped && !logoExecutor.isShutdown()) {
            try { logoExecutor.execute(() -> fetchLogo(code, market, target)); }
            catch (java.util.concurrent.RejectedExecutionException ignored) { }
        }
        return "";
    }

    private void fetchLogo(String code, String market, File target) {
        if (stopped) return;
        // US ticker image endpoint; no domain guessing or cross-market ticker mapping.
        if ("US".equals(market) && downloadLogo(
                "https://financialmodelingprep.com/image-stock/" + Uri.encode(code) + ".png", target)) return;
        try {
            JSONObject info = get(("KR".equals(market) ? "/api/kr/stock-info?code=" : "/api/stock-info?code=") + URLEncoder.encode(code, "UTF-8"));
            String logoUrl = firstString(info, "logo_url", "logoUrl", "logo", "image_url", "icon_url");
            if (!logoUrl.isEmpty() && downloadLogo(logoUrl, target)) return;
            {
                String website = firstString(info, "website", "homepage", "url");
                if (!website.isEmpty()) {
                    try {
                        Uri uri = Uri.parse(website.contains("://") ? website : "https://" + website);
                        if (uri.getHost() != null) {
                            String origin = "https://" + uri.getHost();
                            if (downloadLogo(origin + "/apple-touch-icon.png", target)) return;
                            downloadLogo(origin + "/favicon.ico", target);
                        }
                    }
                    catch (Exception ignored) { }
                }
            }
        } catch (Exception ignored) { }
    }

    private boolean downloadLogo(String logoUrl, File target) {
        HttpURLConnection c = null;
        try {
            if (stopped || Thread.currentThread().isInterrupted()) return false;
            URL u = new URL(logoUrl); if (!"https".equalsIgnoreCase(u.getProtocol())) return false;
            c = (HttpURLConnection) u.openConnection(); c.setConnectTimeout(2500); c.setReadTimeout(3500); c.setUseCaches(true); c.setRequestProperty("User-Agent", "TEAMZZAZAN-Widget/1.0");
            if (c.getResponseCode() < 200 || c.getResponseCode() >= 300) return false;
            try (InputStream in = c.getInputStream(); ByteArrayOutputStream out = new ByteArrayOutputStream()) {
                byte[] buf = new byte[8192]; int n, total = 0; while ((n = in.read(buf)) >= 0) { total += n; if (total > 512 * 1024) return false; out.write(buf, 0, n); }
                byte[] data = out.toByteArray();
                BitmapFactory.Options bounds = new BitmapFactory.Options();
                bounds.inJustDecodeBounds = true;
                BitmapFactory.decodeByteArray(data, 0, data.length, bounds);
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return false;
                BitmapFactory.Options options = new BitmapFactory.Options();
                options.inSampleSize = 1;
                while (Math.max(bounds.outWidth, bounds.outHeight) / options.inSampleSize > 256) options.inSampleSize *= 2;
                Bitmap b = BitmapFactory.decodeByteArray(data, 0, data.length, options); if (b == null) return false;
                int max = Math.max(b.getWidth(), b.getHeight()); if (max > 128) { float s = 128f / max; b = Bitmap.createScaledBitmap(b, Math.max(1, (int) (b.getWidth() * s)), Math.max(1, (int) (b.getHeight() * s)), true); }
                if (stopped) return false;
                File temp = new File(target.getParentFile(), target.getName() + ".tmp");
                try (FileOutputStream fos = new FileOutputStream(temp)) {
                    if (!b.compress(Bitmap.CompressFormat.PNG, 92, fos)) return false;
                }
                return temp.renameTo(target);
            }
        } catch (Exception ignored) { return false; } finally { if (c != null) c.disconnect(); }
    }

    private String firstString(JSONObject o, String... keys) { for (String k : keys) { String v = o.optString(k, ""); if (v != null && !v.trim().isEmpty() && !"null".equalsIgnoreCase(v)) return v.trim(); } return ""; }

    private JSONObject get(String endpoint) throws Exception {
        if (stopped || Thread.currentThread().isInterrupted()) throw new InterruptedException();
        HttpURLConnection connection = (HttpURLConnection) new URL("https://kemonofurrybest.com:23052" + endpoint).openConnection();
        try { connection.setConnectTimeout(4000); connection.setReadTimeout(5000); connection.setUseCaches(false); connection.setRequestProperty("Accept", "application/json"); if (connection.getResponseCode() != 200) throw new IOException("HTTP");
            StringBuilder text = new StringBuilder(); try (BufferedReader r = new BufferedReader(new InputStreamReader(connection.getInputStream(), "UTF-8"))) { String line; while ((line = r.readLine()) != null) { if (stopped) throw new InterruptedException(); text.append(line); if (text.length() > 1000000) throw new IOException("large response"); } }
            JSONObject obj = new JSONObject(text.toString()); if (obj.has("error") && !obj.isNull("error") && !obj.optString("error").isEmpty()) throw new IOException("API error"); return obj;
        } finally { connection.disconnect(); }
    }

    @Override public void onTimeout(int startId, int type) { stopped = true; running = false; if (executor != null) executor.shutdownNow(); logoExecutor.shutdownNow(); WatchWidgetProvider.render(this, "Android 실행시간 제한 · 앱을 열어 재시작"); stopSelf(); }
    @Override public void onDestroy() { stopped = true; running = false; if (executor != null) executor.shutdownNow(); logoExecutor.shutdownNow(); QuoteNotifications.clear(this); stopForeground(true); WatchWidgetProvider.render(this, "중지됨 · 앱을 열면 자동 재시작"); super.onDestroy(); }
}
