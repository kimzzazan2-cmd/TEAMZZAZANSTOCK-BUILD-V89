package kr.pe.teamzzazan.stock;

import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.widget.RemoteViews;
import android.widget.RemoteViewsService;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.File;
import java.util.Locale;

public class WatchWidgetRemoteViewsService extends RemoteViewsService {
    @Override public RemoteViewsFactory onGetViewFactory(Intent intent) { return new Factory(getApplicationContext()); }

    private static final class Factory implements RemoteViewsFactory {
        private final Context context;
        private JSONArray rows = new JSONArray();
        Factory(Context context) { this.context = context; }
        @Override public void onCreate() { load(); }
        @Override public void onDataSetChanged() { load(); }
        @Override public void onDestroy() { rows = new JSONArray(); }
        @Override public int getCount() { return rows.length(); }

        @Override public RemoteViews getViewAt(int position) {
            RemoteViews v = new RemoteViews(context.getPackageName(), R.layout.watch_widget_item);
            JSONObject row = rows.optJSONObject(position);
            if (row == null) return v;
            String code = row.optString("code", "");
            String market = row.optString("market", "US");
            String name = row.optString("name", code);
            v.setTextViewText(R.id.widget_item_name, (name.isEmpty() ? code : name) + " · " + code);
            double price = row.optDouble("price", 0), pct = row.optDouble("pct", Double.NaN);
            boolean kr = "KR".equalsIgnoreCase(market);
            String value = price > 0 ? (kr ? String.format(Locale.KOREA, "%,.0f원", price) : String.format(Locale.US, price < 1 ? "$%.4f" : "$%.2f", price)) : "시세 대기";
            if (!Double.isNaN(pct)) value += "  " + String.format(Locale.US, "%+.2f%%", pct);
            v.setTextViewText(R.id.widget_item_price, value);
            v.setTextColor(R.id.widget_item_price, Double.isNaN(pct) || pct == 0 ? Color.rgb(183, 208, 255) : pct > 0 ? Color.rgb(240, 113, 131) : Color.rgb(141, 183, 255));
            Bitmap logo = readLogo(row.optString("logo_path", ""));
            if (logo == null) logo = initialsLogo(name.isEmpty() ? code : name, code);
            v.setImageViewBitmap(R.id.widget_item_logo, logo);
            Intent fill = new Intent();
            fill.putExtra("widget_code", code);
            fill.putExtra("widget_market", market);
            fill.setData(android.net.Uri.parse("teamzzazan-widget://stock/" + market + "/" + android.net.Uri.encode(code)));
            v.setOnClickFillInIntent(R.id.widget_item_root, fill);
            v.setOnClickFillInIntent(R.id.widget_item_logo, fill);
            v.setOnClickFillInIntent(R.id.widget_item_name, fill);
            v.setOnClickFillInIntent(R.id.widget_item_price, fill);
            return v;
        }
        @Override public RemoteViews getLoadingView() { return null; }
        @Override public int getViewTypeCount() { return 1; }
        @Override public long getItemId(int position) { return position; }
        @Override public boolean hasStableIds() { return true; }

        private void load() {
            try { rows = new JSONArray(context.getSharedPreferences(WatchWidgetProvider.STORE, 0).getString("rows", "[]")); }
            catch (Exception ignored) { rows = new JSONArray(); }
        }
        private Bitmap readLogo(String path) {
            if (path == null || path.isEmpty()) return null;
            try { File f = new File(path); return f.isFile() ? BitmapFactory.decodeFile(path) : null; }
            catch (Exception ignored) { return null; }
        }
        private Bitmap initialsLogo(String name, String code) {
            int size = 96;
            Bitmap b = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888);
            Canvas canvas = new Canvas(b);
            int hash = (code == null ? "" : code).hashCode();
            canvas.drawColor(Color.rgb(48 + Math.abs(hash % 42), 66 + Math.abs(hash / 7 % 42), 98 + Math.abs(hash / 13 % 42)));
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            p.setColor(Color.WHITE); p.setTypeface(Typeface.DEFAULT_BOLD); p.setTextAlign(Paint.Align.CENTER); p.setTextSize(34);
            String text = name == null || name.isEmpty() ? code : name.trim();
            if (text == null || text.isEmpty()) text = "?";
            String[] parts = text.split("\\s+");
            String initials = parts.length >= 2 ? parts[0].substring(0, 1) + parts[1].substring(0, 1) : text.substring(0, Math.min(2, text.length()));
            canvas.drawText(initials.toUpperCase(Locale.getDefault()), size / 2f, size / 2f - (p.ascent() + p.descent()) / 2f, p);
            return b;
        }
    }
}
