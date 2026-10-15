package kr.pe.teamzzazan.stock;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.os.Build;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.util.*;

/** User-selected ongoing quote cards. Shares the widget feed; no second polling loop. */
public final class QuoteNotifications {
    private static final String STORE="quote_notifications", CHANNEL="quote_cards_v1";
    private static SharedPreferences prefs(Context c){return c.getSharedPreferences(STORE,0);}
    static JSONArray selected(Context c){try{return new JSONArray(prefs(c).getString("items","[]"));}catch(Exception e){return new JSONArray();}}
    static boolean enabled(Context c){return prefs(c).getBoolean("enabled",false);}
    static String key(JSONObject o){return o.optString("market","US")+":"+o.optString("code");}
    static JSONArray merge(Context c,JSONArray rows){
        if(!enabled(c))return rows;
        Set<String> keys=new HashSet<>();for(int i=0;i<rows.length();i++){JSONObject o=rows.optJSONObject(i);if(o!=null)keys.add(key(o));}
        JSONArray choices=selected(c);for(int i=0;i<choices.length();i++){JSONObject o=choices.optJSONObject(i);if(o!=null&&keys.add(key(o)))rows.put(o);}return rows;
    }
    static Notification serviceNotification(Context c){
        NotificationManager nm=(NotificationManager)c.getSystemService(Context.NOTIFICATION_SERVICE);
        String channel="quote_service_v1";
        if(Build.VERSION.SDK_INT>=26)nm.createNotificationChannel(new NotificationChannel(channel,"시세 연결",NotificationManager.IMPORTANCE_LOW));
        PendingIntent open=PendingIntent.getActivity(c,74998,new Intent(c,LauncherActivity.class).putExtra("quote_settings",true).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP|Intent.FLAG_ACTIVITY_SINGLE_TOP),PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder b=Build.VERSION.SDK_INT>=26?new Notification.Builder(c,channel):new Notification.Builder(c);
        return b.setSmallIcon(R.drawable.ic_notification_icon).setContentTitle("시세 연결 중").setContentText("종목 알림 설정 열기").setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false).setPriority(Notification.PRIORITY_LOW).build();
    }
    static synchronized void clear(Context c){NotificationManager nm=(NotificationManager)c.getSystemService(Context.NOTIFICATION_SERVICE);for(int i=0;i<5;i++)nm.cancel("quote_card",73000+i);}
    static synchronized void publish(Context c,JSONArray rows,boolean failed){
        if(!enabled(c)){clear(c);if(WatchWidgetLiveService.running)((NotificationManager)c.getSystemService(Context.NOTIFICATION_SERVICE)).notify(72105,serviceNotification(c));return;}
        NotificationManager nm=(NotificationManager)c.getSystemService(Context.NOTIFICATION_SERVICE);
        if(Build.VERSION.SDK_INT>=26){NotificationChannel ch=new NotificationChannel(CHANNEL,"실시간 종목 카드",NotificationManager.IMPORTANCE_LOW);ch.setSound(null,null);ch.enableVibration(false);nm.createNotificationChannel(ch);}
        Map<String,JSONObject> data=new HashMap<>();for(int i=0;i<rows.length();i++){JSONObject r=rows.optJSONObject(i);if(r!=null)data.put(key(r),r);}
        JSONArray choices=selected(c);
        Map<String,JSONObject> previous=new HashMap<>();
        try{JSONArray old=new JSONArray(prefs(c).getString("last_rows","[]"));for(int j=0;j<old.length();j++){JSONObject r=old.optJSONObject(j);if(r!=null)previous.put(key(r),r);}}catch(Exception ignored){}
        JSONArray retained=new JSONArray();
        for(int i=0;i<5;i++){
            if(i>=choices.length()){nm.cancel("quote_card",73000+i);continue;}
            JSONObject choice=choices.optJSONObject(i);if(choice==null)continue;
            JSONObject row=data.get(key(choice));boolean missing=row==null;if(missing)row=previous.get(key(choice));if(row!=null)retained.put(row);String code=choice.optString("code"),market=choice.optString("market","US");
            Intent open=new Intent(c,LauncherActivity.class).setData(android.net.Uri.parse("teamzzazan://quote/"+market+"/"+android.net.Uri.encode(code))).putExtra("widget_code",code).putExtra("widget_market",market).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP|Intent.FLAG_ACTIVITY_SINGLE_TOP);
            PendingIntent pi=PendingIntent.getActivity(c,74000+i,open,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
            Intent settings=new Intent(c,LauncherActivity.class).putExtra("quote_settings",true).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP|Intent.FLAG_ACTIVITY_SINGLE_TOP);
            PendingIntent config=PendingIntent.getActivity(c,74999,settings,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
            double price=row==null?0:row.optDouble("price",0),pct=row==null?Double.NaN:row.optDouble("pct",Double.NaN);
            String priceText=price>0?("KR".equals(market)?String.format(Locale.KOREA,"%,.0f원",price):String.format(Locale.US,"$%,.2f",price)):"시세 대기";
            String change=Double.isNaN(pct)?"—":String.format(Locale.US,"%+.2f%%",pct);
            long received=row==null?0:row.optLong("received_at",0);
            boolean stale=failed||missing||received==0||System.currentTimeMillis()-received>30000;
            String status=received==0?"연결 대기":(stale?"갱신 지연 · ":"수신 ")+new java.text.SimpleDateFormat("HH:mm:ss",Locale.KOREA).format(new Date(received));
            RemoteViews view=new RemoteViews(c.getPackageName(),R.layout.quote_notification);
            view.setTextViewText(R.id.quote_name,choice.optString("name",code)+" · "+code);
            view.setTextViewText(R.id.quote_price,priceText);view.setTextViewText(R.id.quote_change,change);
            view.setTextColor(R.id.quote_change,Double.isNaN(pct)||pct==0?Color.LTGRAY:pct>0?Color.rgb(255,110,125):Color.rgb(103,170,255));
            view.setOnClickPendingIntent(R.id.quote_open,pi);
            Bitmap logo=row==null?null:BitmapFactory.decodeFile(row.optString("logo_path",""));
            if(logo==null){logo=Bitmap.createBitmap(96,96,Bitmap.Config.ARGB_8888);Canvas canvas=new Canvas(logo);Paint p=new Paint(3);p.setColor(Color.rgb(50,70,100));canvas.drawCircle(48,48,46,p);p.setColor(Color.WHITE);p.setTextSize(32);p.setTextAlign(Paint.Align.CENTER);canvas.drawText(code.substring(0,Math.min(3,code.length())),48,59,p);}
            view.setImageViewBitmap(R.id.quote_logo,logo);
            Notification.Builder b=Build.VERSION.SDK_INT>=26?new Notification.Builder(c,CHANNEL):new Notification.Builder(c);
            b.setSmallIcon(R.drawable.ic_notification_icon).setContentTitle(code+" "+priceText).setContentText(change+" · "+status).setContentIntent(pi).setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false).setSubText(status).setVisibility(Notification.VISIBILITY_PRIVATE).setPriority(Notification.PRIORITY_LOW);
            if(Build.VERSION.SDK_INT>=24)b.setCustomContentView(view).setCustomBigContentView(view).setStyle(new Notification.DecoratedCustomViewStyle());else b.setContent(view);
            b.addAction(new Notification.Action.Builder((android.graphics.drawable.Icon)null,"설정",config).build());
            try{if(i==0){nm.cancel("quote_card",73000);nm.notify(72105,b.build());}else nm.notify("quote_card",73000+i,b.build());}catch(SecurityException ignored){}
        }
        prefs(c).edit().putString("last_rows",retained.toString()).apply();
    }
    private static int dp(Context c,int n){return Math.round(n*c.getResources().getDisplayMetrics().density);}
    public static void showSettings(Activity a,String code,String market,String name){
        android.app.Dialog dialog=new android.app.Dialog(a);LinearLayout panel=new LinearLayout(a);panel.setOrientation(1);panel.setPadding(dp(a,20),dp(a,20),dp(a,20),dp(a,16));
        android.graphics.drawable.GradientDrawable bg=new android.graphics.drawable.GradientDrawable();bg.setColor(Color.rgb(24,30,40));bg.setCornerRadius(dp(a,22));panel.setBackground(bg);
        TextView title=new TextView(a);title.setText("시세 알림 설정");title.setTextSize(21);title.setTextColor(Color.WHITE);panel.addView(title);
        Switch enabled=new Switch(a);enabled.setText("알림창에 종목 표시");enabled.setTextColor(Color.WHITE);enabled.setChecked(enabled(a));enabled.setPadding(0,dp(a,16),0,dp(a,12));panel.addView(enabled);
        TextView help=new TextView(a);help.setText("최대 5개 · 현재 종목과 관심종목에서 선택\n시세 갱신 시 소리·진동 없이 표시됩니다.");help.setTextColor(Color.LTGRAY);panel.addView(help);
        LinkedHashMap<String,JSONObject> options=new LinkedHashMap<>();Set<String> checked=new HashSet<>();JSONArray saved=selected(a);
        for(int i=0;i<saved.length();i++){JSONObject r=saved.optJSONObject(i);if(r!=null){options.put(key(r),r);checked.add(key(r));}}
        try{JSONObject current=new JSONObject().put("code",code).put("market",market).put("name",name);options.put(key(current),current);
            JSONArray cached=new JSONArray(a.getSharedPreferences(WatchWidgetProvider.STORE,0).getString("rows","[]"));for(int i=0;i<cached.length();i++){JSONObject r=cached.optJSONObject(i);if(r!=null)options.put(key(r),r);}
        }catch(Exception ignored){}
        ScrollView scroll=new ScrollView(a);LinearLayout list=new LinearLayout(a);list.setOrientation(1);scroll.addView(list);panel.addView(scroll,new LinearLayout.LayoutParams(-1,dp(a,200)));
        Map<CheckBox,JSONObject> boxes=new LinkedHashMap<>();for(JSONObject r:options.values()){CheckBox cb=new CheckBox(a);cb.setText(r.optString("name",r.optString("code"))+"  "+r.optString("code")+" · "+r.optString("market"));cb.setTextColor(Color.WHITE);cb.setChecked(checked.contains(key(r)));list.addView(cb);boxes.put(cb,r);}
        TextView save=new TextView(a);save.setText("저장");save.setTextSize(16);save.setTextColor(Color.WHITE);save.setGravity(Gravity.CENTER);android.graphics.drawable.GradientDrawable sb=new android.graphics.drawable.GradientDrawable();sb.setColor(Color.rgb(35,125,240));sb.setCornerRadius(dp(a,14));save.setBackground(sb);panel.addView(save,new LinearLayout.LayoutParams(-1,dp(a,48)));
        NativeMotion.press(save);
        save.setOnClickListener(v->{JSONArray items=new JSONArray();for(Map.Entry<CheckBox,JSONObject> e:boxes.entrySet())if(e.getKey().isChecked())items.put(e.getValue());if(items.length()>5||(enabled.isChecked()&&items.length()==0)){Toast.makeText(a,"표시할 종목을 1~5개 선택해주세요.",Toast.LENGTH_SHORT).show();return;}
            prefs(a).edit().putBoolean("enabled",enabled.isChecked()).putString("items",items.toString()).apply();clear(a);
            try{publish(a,new JSONArray(a.getSharedPreferences(WatchWidgetProvider.STORE,0).getString("rows","[]")),false);}catch(Exception ignored){}
            if(enabled.isChecked()){if(Build.VERSION.SDK_INT>=33&&a.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED)a.requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS},4101);try{Intent s=new Intent(a,WatchWidgetLiveService.class);if(Build.VERSION.SDK_INT>=26)a.startForegroundService(s);else a.startService(s);}catch(RuntimeException ex){Toast.makeText(a,"시세 서비스 시작 실패 · 앱을 다시 열어주세요.",Toast.LENGTH_LONG).show();}}
            dialog.dismiss();});
        dialog.setContentView(panel);if(dialog.getWindow()!=null){dialog.getWindow().setBackgroundDrawableResource(android.R.color.transparent);dialog.getWindow().setLayout(a.getResources().getDisplayMetrics().widthPixels-dp(a,32),-2);}dialog.show();NativeMotion.enter(panel);if(dialog.getWindow()!=null)dialog.getWindow().setLayout(a.getResources().getDisplayMetrics().widthPixels-dp(a,32),-2);
    }
}
