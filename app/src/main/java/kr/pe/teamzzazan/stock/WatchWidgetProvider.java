package kr.pe.teamzzazan.stock;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.widget.RemoteViews;

public class WatchWidgetProvider extends AppWidgetProvider {
    static final String STORE = "watch_widget";
    static final String ACTION = "kr.pe.teamzzazan.stock.WIDGET_REFRESH";
    static final String STOP = "kr.pe.teamzzazan.stock.WIDGET_STOP";

    @Override public void onUpdate(Context c, AppWidgetManager manager, int[] ids) {
        startAutomatically(c);
    }

    static void startAutomatically(Context c) {
        if (AppWidgetManager.getInstance(c).getAppWidgetIds(
                new ComponentName(c, WatchWidgetProvider.class)).length == 0) return;
        if (WatchWidgetLiveService.running) return;
        try {
            Intent service = new Intent(c, WatchWidgetLiveService.class);
            if (android.os.Build.VERSION.SDK_INT >= 26) c.startForegroundService(service);
            else c.startService(service);
            render(c, "자동 갱신 연결 중…");
        } catch (RuntimeException e) {
            render(c, "앱을 열면 자동 갱신이 시작됩니다");
        }
    }

    @Override public void onReceive(Context c, Intent intent) {
        super.onReceive(c, intent);
        if (STOP.equals(intent.getAction())) {
            c.stopService(new Intent(c, WatchWidgetLiveService.class));
        } else if (ACTION.equals(intent.getAction())) {
            if (WatchWidgetLiveService.running) {
                c.stopService(new Intent(c, WatchWidgetLiveService.class));
                return;
            }
            try {
                Intent start = new Intent(c, WatchWidgetLiveService.class);
                if (android.os.Build.VERSION.SDK_INT >= 26) c.startForegroundService(start);
                else c.startService(start);
            } catch (RuntimeException e) {
                render(c, "시작 불가 · 앱을 연 뒤 다시 눌러주세요");
            }
        }
    }

    @Override public void onDisabled(Context c) { c.stopService(new Intent(c, WatchWidgetLiveService.class)); }

    static void render(Context c, String status) {
        AppWidgetManager manager = AppWidgetManager.getInstance(c);
        int[] ids = manager.getAppWidgetIds(new ComponentName(c, WatchWidgetProvider.class));
        for (int id : ids) {
            RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.watch_widget);
            v.setTextViewText(R.id.widget_status, status);
            v.setViewVisibility(R.id.widget_refresh, android.view.View.GONE);
            v.setContentDescription(R.id.widget_refresh, WatchWidgetLiveService.running ? "실시간 갱신 중지" : "실시간 갱신 시작");
            Intent refresh = new Intent(c, WatchWidgetProvider.class).setAction(ACTION);
            v.setOnClickPendingIntent(R.id.widget_refresh, PendingIntent.getBroadcast(c, 0, refresh, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
            v.setOnClickPendingIntent(R.id.widget_title, PendingIntent.getActivity(c, 0, new Intent(c, LauncherActivity.class), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
            Intent template = new Intent(c, LauncherActivity.class);
            int flags = PendingIntent.FLAG_UPDATE_CURRENT;
            if (android.os.Build.VERSION.SDK_INT >= 31) flags |= PendingIntent.FLAG_MUTABLE;
            v.setPendingIntentTemplate(R.id.widget_grid, PendingIntent.getActivity(c, 1, template, flags));
            Intent adapter = new Intent(c, WatchWidgetRemoteViewsService.class);
            adapter.putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id);
            v.setRemoteAdapter(R.id.widget_grid, adapter);
            v.setEmptyView(R.id.widget_grid, R.id.widget_empty);
            manager.updateAppWidget(id, v);
        }
        if (ids.length > 0) manager.notifyAppWidgetViewDataChanged(ids, R.id.widget_grid);
    }
}
