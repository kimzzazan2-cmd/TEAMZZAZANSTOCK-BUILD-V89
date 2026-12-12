package kr.pe.teamzzazan.stock;
import android.app.Activity;
import android.os.*;
import android.content.*;
import android.graphics.Color;
import android.view.*;
import android.widget.*;
import org.json.JSONObject;
import java.io.*;
import java.net.*;
import java.nio.file.*;
import java.util.concurrent.*;
import android.os.Bundle;
import android.content.Intent;
import android.view.View;
import java.io.File;
import android.content.Context;
import android.util.Base64;
import dalvik.system.InMemoryDexClassLoader;
import org.eclipse.jdt.core.compiler.batch.BatchCompiler;
import com.android.tools.r8.*;
import java.nio.*;
import java.security.*;
import java.security.spec.X509EncodedKeySpec;
import java.util.*;
import java.util.zip.*;
import android.app.*;
import android.content.pm.*;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import java.nio.file.Files;
import java.util.Locale;
public final class LauncherActivity extends Activity {
 // Update downloads can fall back to 443. Market data always uses this HTTPS origin.
 static final String BASE="https://teamzzazan.xyz:8080";
 private final Handler ui=new Handler(Looper.getMainLooper());
 private final ExecutorService worker=Executors.newSingleThreadExecutor();
 private volatile AppModule app;
 private JSONObject offeredUpdate;private TextView updateButton;private boolean updatePromptShowing;private FrameLayout frame;private LinearLayout loading;private TextView status;private ProgressBar bar;
 private volatile boolean busy,resumed,closed;private volatile long version,visibleSince;private android.content.SharedPreferences store;
 private final Runnable poll=new Runnable(){public void run(){if(closed)return;check();ui.postDelayed(this,10000);}};
 @Override public void onCreate(Bundle state){super.onCreate(state);store=getSharedPreferences("thin_shell_v1",MODE_PRIVATE);frame=new FrameLayout(this);frame.setBackgroundColor(Color.rgb(20,25,33));setContentView(frame);showLoading();ApkInstaller.result(this,getIntent());busy=true;
  worker.execute(()->{try{String meta=store.getString("active","");if(meta.isEmpty())throw new IOException("first install");restore(new JSONObject(meta));}
   catch(Throwable e){try{String previous=store.getString("previous","");if(previous.isEmpty())throw e;restore(new JSONObject(previous));}catch(Throwable fallback){ui.post(()->{busy=false;status.setText("앱을 준비하고 있습니다…");check();});}}});
 }
 private File packageFile(JSONObject m)throws Exception{File dir=new File(getFilesDir(),"app-packages");dir.mkdirs();return new File(dir,m.getString("sha256")+".zip");}
 private void restore(JSONObject m)throws Exception{File file=packageFile(m);ShellRuntime.verify(m,file);JSONObject policy=ShellRuntime.policy(file);if(policy.optBoolean("requires_apk",false)&&ApkInstaller.installed(this)<policy.getLong("apk_version_code"))throw new IOException("APK upgrade pending");ShellRuntime.Loaded ready=ShellRuntime.compile(this,m,file,p->ui.post(()->progress(p)));ui.post(()->activate(ready,m,false));}
 private void check(){
  if(busy||closed)return;
  int session=store.getInt("install_session",0);if(session>0){if(getPackageManager().getPackageInstaller().getSessionInfo(session)!=null)return;store.edit().remove("install_session").apply();}
  busy=true;
  worker.execute(()->{try{
   JSONObject m=new JSONObject(new String(get(new URL(BASE+"/download/app-bundle.json"),131072),"UTF-8"));
   ShellRuntime.verifyMetadata(m);
   if(m.getLong("version")<store.getLong("high_water",0))throw new SecurityException("downgrade");
   JSONObject active=new JSONObject(store.getString("active","{}"));
   if(app!=null&&m.getString("sha256").equals(active.optString("sha256"))){
    ui.post(()->{busy=false;clearOffer();});return;
   }
   if(app!=null&&m.getString("sha256").equals(store.getString("rejected_hash",""))){ui.post(()->busy=false);return;}
   ui.post(()->{busy=false;if(closed)return;if(app==null)applyUpdate(m);else offerUpdate(m,false);});
  }catch(Throwable e){android.util.Log.e("TEAMZZAZAN-Shell","Update check failed",e);ui.post(()->{busy=false;if(app==null)status.setText("앱을 불러오지 못했습니다. 자동으로 다시 시도합니다.\n"+failureHint(e));});}});
 }
 private void applyUpdate(JSONObject m){
  if(busy||closed)return;busy=true;showLoading();progress(5);
  worker.execute(()->{try{
   ShellRuntime.verifyMetadata(m);if(m.getLong("version")<store.getLong("high_water",0))throw new SecurityException("downgrade");
   String path=m.getString("archive");if(!path.matches("/download/(?:bundles/)?[A-Za-z0-9._-]+\\.zip"))throw new SecurityException("archive path");
   File file=packageFile(m);boolean reusable=false;
   if(file.isFile())try{ShellRuntime.verify(m,file);reusable=true;}catch(Exception invalid){file.delete();}
   if(!reusable){File pending=new File(file+".tmp");try{
    byte[] bytes=get(new URL(BASE+path),33554432);Files.write(pending.toPath(),bytes);ShellRuntime.verify(m,pending);Files.move(pending.toPath(),file.toPath(),StandardCopyOption.REPLACE_EXISTING);
   }finally{pending.delete();}}
   JSONObject policy=ShellRuntime.policy(file);
   if(policy.optBoolean("requires_apk",false)&&ApkInstaller.installed(this)<policy.getLong("apk_version_code")){
    ui.post(()->status.setText("앱 업데이트 파일을 받아오고 있습니다…"));File apk=ApkInstaller.download(this,BASE,policy);
    ui.post(()->{try{ApkInstaller.start(this,apk);}catch(Exception e){android.util.Log.e("TEAMZZAZAN-Shell","APK install failed",e);busy=false;if(app!=null)frame.removeView(loading);}});return;
   }
   ShellRuntime.Loaded ready=ShellRuntime.compile(this,m,file,p->ui.post(()->progress(p)));
   ui.postDelayed(()->activate(ready,m,true),Math.max(0,5000-(android.os.SystemClock.elapsedRealtime()-visibleSince)));
  }catch(Throwable e){android.util.Log.e("TEAMZZAZAN-Shell","Update failed",e);ui.post(()->{busy=false;if(app==null)status.setText("앱을 불러오지 못했습니다. 자동으로 다시 시도합니다.\n"+failureHint(e));else{frame.removeView(loading);Toast.makeText(this,"업데이트를 적용하지 못했습니다. 저장된 버전을 계속 사용합니다.",Toast.LENGTH_LONG).show();showUpdateButton();}});}});
 }
 private void offerUpdate(JSONObject m,boolean manual){
  if(closed)return;offeredUpdate=m;store.edit().putString("offered_update",m.toString()).apply();showUpdateButton();
  String hash=m.optString("sha256");
  if(!resumed||updatePromptShowing||(!manual&&hash.equals(store.getString("deferred_update",""))))return;
  updatePromptShowing=true;
  android.app.AlertDialog dialog=new android.app.AlertDialog.Builder(this)
   .setTitle("새 업데이트가 있습니다")
   .setMessage("업데이트하시겠습니까? 나중에 업데이트해도 현재 버전을 계속 사용할 수 있습니다.")
   .setPositiveButton("지금 업데이트",(d,w)->{store.edit().putString("deferred_update",hash).apply();applyUpdate(m);})
   .setNegativeButton("나중에",(d,w)->store.edit().putString("deferred_update",hash).apply())
   .create();
  dialog.setOnCancelListener(d->store.edit().putString("deferred_update",hash).apply());
  dialog.setOnDismissListener(d->updatePromptShowing=false);dialog.show();
 }
 private void showUpdateButton(){
  if(app==null||offeredUpdate==null||closed)return;
  if(updateButton!=null&&updateButton.getParent()!=null)return;
  updateButton=new TextView(this);updateButton.setText("업데이트");updateButton.setTextSize(12);updateButton.setTextColor(Color.WHITE);
  int pad=(int)(10*getResources().getDisplayMetrics().density);updateButton.setPadding(pad,pad/2,pad,pad/2);
  android.graphics.drawable.GradientDrawable bg=new android.graphics.drawable.GradientDrawable();bg.setColor(Color.rgb(44,65,95));bg.setCornerRadius(pad);updateButton.setBackground(bg);
  FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(-2,-2,Gravity.TOP|Gravity.END);lp.setMargins(pad,pad,pad,pad);frame.addView(updateButton,lp);
  updateButton.setOnClickListener(v->{if(offeredUpdate!=null&&!busy)offerUpdate(offeredUpdate,true);});
 }
 private void clearOffer(){offeredUpdate=null;if(updateButton!=null)frame.removeView(updateButton);store.edit().remove("offered_update").remove("deferred_update").apply();}
 private void restoreOffer(){
  try{String saved=store.getString("offered_update","");if(saved.isEmpty())return;JSONObject m=new JSONObject(saved);ShellRuntime.verifyMetadata(m);
   if(!m.getString("sha256").equals(new JSONObject(store.getString("active","{}")).optString("sha256")))offerUpdate(m,false);
  }catch(Exception invalid){store.edit().remove("offered_update").apply();}
 }
 private void activate(ShellRuntime.Loaded ready,JSONObject m,boolean downloaded){if(closed){try{ready.app.onDestroy();}catch(Throwable ignored){}busy=false;return;}
  try{ready.app.attach(this,ready.assets);ready.app.onCreate(null);View view=ready.app.content();if(view==null)throw new IllegalStateException("empty app screen");
   AppModule old=app;View previousView=old==null?null:old.content();if(old!=null&&resumed)old.onPause();
   try{frame.removeAllViews();frame.addView(view,new FrameLayout.LayoutParams(-1,-1));if(resumed)ready.app.onResume();}
   catch(Throwable startError){frame.removeAllViews();if(previousView!=null)frame.addView(previousView,new FrameLayout.LayoutParams(-1,-1));if(old!=null&&resumed)old.onResume();throw startError;}
   app=ready.app;version=m.getLong("version");if(old!=null)try{old.onDestroy();}catch(Throwable cleanupError){android.util.Log.e("TEAMZZAZAN-Shell","Old app cleanup",cleanupError);}
   String before=store.getString("active","");android.content.SharedPreferences.Editor edit=store.edit();if(!before.isEmpty()&&!before.equals(m.toString()))edit.putString("previous",before);
   edit.putString("active",m.toString()).putLong("high_water",Math.max(store.getLong("high_water",0),version)).apply();
   if(offeredUpdate!=null&&m.optString("sha256").equals(offeredUpdate.optString("sha256")))clearOffer();else restoreOffer();
  }catch(Throwable e){android.util.Log.e("TEAMZZAZAN-Shell","App start failed",e);store.edit().putString("rejected_hash",m.optString("sha256")).apply();try{ready.app.onDestroy();}catch(Throwable ignored){}if(app==null){showLoading();status.setText("새 앱을 실행하지 못했습니다. 이전 앱을 복원합니다.");String previous=store.getString("previous","");if(!previous.isEmpty()&&!previous.equals(m.toString()))worker.execute(()->{try{restore(new JSONObject(previous));}catch(Throwable failure){android.util.Log.e("TEAMZZAZAN-Shell","Rollback failed",failure);}});}else{frame.removeView(loading);Toast.makeText(this,"업데이트를 적용하지 못했습니다.",Toast.LENGTH_SHORT).show();showUpdateButton();}}
  finally{busy=false;}
 }
 private static String failureHint(Throwable error){
  String msg=String.valueOf(error.getMessage());
  if(msg.contains("HTTP"))return "다운로드 서버 응답: "+msg;
  if(msg.contains("compiler/android.jar"))return "APK에 컴파일 참조 파일이 누락되었습니다.";
  if(msg.contains("Java compilation"))return "서버 Java 코드의 컴파일에 실패했습니다.";
  if(msg.contains("signature")||msg.contains("hash"))return "업데이트 파일 검증에 실패했습니다.";
  if(error instanceof java.net.UnknownHostException)return "서버 주소를 확인할 수 없습니다.";
  if(error instanceof javax.net.ssl.SSLException)return "서버 인증서 연결에 실패했습니다.";
  if(error instanceof java.net.SocketTimeoutException)return "서버 응답 시간이 초과되었습니다.";
  return "오류: "+error.getClass().getSimpleName();
 }
 private byte[] get(URL url,int limit)throws Exception{
  Exception last=null;
  String[] origins=url.getPath().startsWith("/download/")?new String[]{BASE,"https://teamzzazan.xyz"}:new String[]{BASE};
  for(String origin:origins){
   HttpURLConnection c=(HttpURLConnection)new URL(origin+url.getFile()).openConnection();
   c.setConnectTimeout(12000);c.setReadTimeout(25000);c.setInstanceFollowRedirects(false);c.setRequestProperty("Cache-Control","no-cache");
   try{int code=c.getResponseCode();if(code!=200)throw new IOException("HTTP "+code+" ("+c.getURL().getAuthority()+")");
    try(InputStream in=c.getInputStream();ByteArrayOutputStream out=new ByteArrayOutputStream()){byte[] bytes=new byte[65536];int n;while((n=in.read(bytes))!=-1){if(out.size()+n>limit)throw new IOException("download size");out.write(bytes,0,n);}return out.toByteArray();}
   }catch(Exception e){last=e;}finally{c.disconnect();}
  }
  throw last==null?new IOException("download failed"):last;
 }
 private void showLoading(){if(loading!=null&&loading.getParent()!=null)return;visibleSince=android.os.SystemClock.elapsedRealtime();loading=new LinearLayout(this);loading.setOrientation(1);loading.setGravity(Gravity.CENTER);loading.setPadding(36,36,36,36);loading.setBackgroundColor(Color.rgb(20,25,33));status=new TextView(this);status.setTextColor(Color.WHITE);status.setTextSize(17);status.setText("새 앱을 준비하고 있습니다…");loading.addView(status);bar=new ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal);bar.setMax(100);loading.addView(bar,new LinearLayout.LayoutParams(-1,24));frame.addView(loading,new FrameLayout.LayoutParams(-1,-1));}
 private void progress(int p){if(bar!=null)bar.setProgress(p);if(status!=null)status.setText(p>=90?"적용을 준비하고 있습니다…":p>=70?"기기에 맞게 변환하고 있습니다…":p>=40?"앱을 빌드하고 있습니다…":"새 앱을 받아오고 있습니다…");}
 @Override public void onResume(){super.onResume();resumed=true;
  if(store.getBoolean("awaiting_permission",false)){store.edit().remove("awaiting_permission").apply();String path=store.getString("pending_apk","");if(!path.isEmpty()&&getPackageManager().canRequestPackageInstalls())try{ApkInstaller.start(this,new File(path));}catch(Exception e){busy=false;}else busy=false;}
if(app!=null){app.onResume();restoreOffer();}ui.removeCallbacks(poll);ui.post(poll);}
 @Override public void onPause(){resumed=false;ui.removeCallbacks(poll);if(app!=null)app.onPause();super.onPause();}
 @Override public void onNewIntent(Intent i){super.onNewIntent(i);setIntent(i);if(ApkInstaller.result(this,i)){busy=false;if(app!=null)frame.removeView(loading);return;}if(app!=null)app.onNewIntent(i);}
 @Override public void onBackPressed(){if(app!=null)app.onBackPressed();else super.onBackPressed();}
 @Override public void onDestroy(){closed=true;ui.removeCallbacksAndMessages(null);if(app!=null)app.onDestroy();worker.shutdownNow();super.onDestroy();}

private interface AppModule {
 void attach(Activity host,File assets);
 void onCreate(Bundle state); View content();
 void onResume(); void onPause(); void onDestroy();
 void onNewIntent(Intent intent); void onBackPressed();
}

private static final class ReflectiveModule implements AppModule {
 private final Object target;
 ReflectiveModule(Object target){this.target=target;}
 private Object invoke(String method,Class<?>[] types,Object... args){
  try{return target.getClass().getMethod(method,types).invoke(target,args);}
  catch(java.lang.reflect.InvocationTargetException e){Throwable cause=e.getCause();if(cause instanceof Error)throw (Error)cause;if(cause instanceof RuntimeException)throw (RuntimeException)cause;throw new IllegalStateException(method,cause);}
  catch(Exception e){throw new IllegalStateException(method,e);}
 }
 public void attach(Activity host,File assets){invoke("attach",new Class<?>[]{Activity.class,File.class},host,assets);}
 public void onCreate(Bundle state){invoke("onCreate",new Class<?>[]{Bundle.class},state);}
 public View content(){return (View)invoke("content",new Class<?>[0]);}
 public void onResume(){invoke("onResume",new Class<?>[0]);}
 public void onPause(){invoke("onPause",new Class<?>[0]);}
 public void onDestroy(){invoke("onDestroy",new Class<?>[0]);}
 public void onNewIntent(Intent intent){invoke("onNewIntent",new Class<?>[]{Intent.class},intent);}
 public void onBackPressed(){invoke("onBackPressed",new Class<?>[0]);}
}

private static final String API_SOURCE="package kr.pe.teamzzazan.stock;\nimport android.app.Activity;\nimport android.os.Bundle;\nimport android.content.Intent;\nimport android.view.View;\nimport java.io.File;\npublic interface AppModule {\n void attach(Activity host,File assets);\n void onCreate(Bundle state); View content();\n void onResume(); void onPause(); void onDestroy();\n void onNewIntent(Intent intent); void onBackPressed();\n}\n";
private static final String REMOTE_SOURCE="package kr.pe.teamzzazan.stock;\nimport android.app.Activity;\nimport android.content.Context;\nimport android.content.ContextWrapper;\nimport android.content.Intent;\nimport android.os.Bundle;\nimport android.view.View;\nimport android.view.Window;\nimport android.view.WindowManager;\nimport java.io.File;\npublic abstract class RemoteActivity extends ContextWrapper implements AppModule {\n protected Activity host; private File assets; private View content;\n public RemoteActivity(){super(null);}\n public final void attach(Activity host,File assets){this.host=host;this.assets=assets;attachBaseContext(host);}\n public final View content(){return content;}\n public final void setContentView(View view){content=view;}\n public final Window getWindow(){return host.getWindow();}\n public final WindowManager getWindowManager(){return host.getWindowManager();}\n public final Intent getIntent(){return host.getIntent();}\n public final void setIntent(Intent intent){host.setIntent(intent);}\n public final boolean isFinishing(){return host.isFinishing();}\n public final void requestPermissions(String[] names,int code){host.requestPermissions(names,code);}\n public final void runOnUiThread(Runnable task){host.runOnUiThread(task);}\n public final File bundleAsset(String path){\n  try{File f=new File(assets,path).getCanonicalFile();if(!f.getPath().startsWith(assets.getCanonicalPath()+File.separator))throw new SecurityException(\"asset path\");return f;}\n  catch(java.io.IOException e){throw new IllegalArgumentException(e);}\n }\n public final Class<?> launcherClass(){return host.getClass();}\n public void onCreate(Bundle state){} public void onResume(){} public void onPause(){} public void onDestroy(){}\n public void onNewIntent(Intent intent){host.setIntent(intent);}\n public void onBackPressed(){host.finish();}\n // Android-registered widget/notification components remain platform adapters in the APK.\n protected static void platformCall(Context context,String name,String method,Object... values){\n  try{\n   Class<?> type=Class.forName(\"kr.pe.teamzzazan.stock.\"+name,true,RemoteActivity.class.getClassLoader());\n   Context actual=context instanceof RemoteActivity?((RemoteActivity)context).host:context;\n   for(java.lang.reflect.Method m:type.getDeclaredMethods()){\n    if(!m.getName().equals(method)||m.getParameterTypes().length!=values.length+1)continue;\n    if(!m.getParameterTypes()[0].isInstance(actual))continue;\n    Object[] args=new Object[values.length+1];args[0]=actual;System.arraycopy(values,0,args,1,values.length);\n    m.setAccessible(true);m.invoke(null,args);return;\n   }\n   throw new NoSuchMethodException(name+\".\"+method);\n  }catch(Exception e){android.util.Log.e(\"TEAMZZAZAN-Platform\",\"Platform adapter failed\",e);}\n }\n public static final class WatchWidgetProvider {\n  public static void startAutomatically(Context c){platformCall(c,\"WatchWidgetProvider\",\"startAutomatically\");}\n }\n public static final class QuoteNotifications {\n  public static void showSettings(Context c,String code,String market,String name){platformCall(c,\"QuoteNotifications\",\"showSettings\",code,market,name);}\n }\n}\n";
private static final String LAMBDA_JAR="UEsDBBQACAgIAFFiPl0AAAAAAAAAAAAAAAAJAAQATUVUQS1JTkYv/soAAAMAUEsHCAAAAAACAAAAAAAAAFBLAwQUAAgICABRYj5dAAAAAAAAAAAAAAAAFAAAAE1FVEEtSU5GL01BTklGRVNULk1G803My0xLLS7RDUstKs7Mz7NSMNQz4OVyLkpNLElN0XWqBAqY6xnoGRkoaIQmleaVlGrycvFyAQBQSwcI69BaHzgAAAA3AAAAUEsDBAoAAAgAAFFiPl0AAAAAAAAAAAAAAAAFAAAAamF2YS9QSwMECgAACAAAUWI+XQAAAAAAAAAAAAAAAAoAAABqYXZhL2xhbmcvUEsDBAoAAAgAAFFiPl0AAAAAAAAAAAAAAAARAAAAamF2YS9sYW5nL2ludm9rZS9QSwMEFAAICAgAUWI+XQAAAAAAAAAAAAAAACgAAABqYXZhL2xhbmcvaW52b2tlL0xhbWJkYU1ldGFmYWN0b3J5LmNsYXNztZJbSwJBFMf/4229pXazDIqIIu0hCXozepGiYMsHLYieRney1XVm2R0lv0DQx+lJKKj36DNFsxloShZB8zD/mXN+58zlnJe3hycAu1iKwge/hkAcQYQIUg3aoXmL8nq+VG2wmiQI7ZnclPsE/mzuXEOYYHMAnXG3bdvCkcwo2cyh0hT84KbGbG8RhebljhGsDSJM3hFNltdpq2rQEybpFa1J4XQJAkVhMIKkbnJ22m5VmVOhVUtZYq1h7DWrj2VTea6FcUS5YTF3XRei2bYLQ1hZOiavF74LrHRt9jdn/8jJsblxb5FaVtmUrECQoJb88g23//S+S320tj/cLFoWbafGDk2vBumxgm17sQTxY86ZU7So6zJXQ5pg41fX17BIsDIZVc3Xh7EDr1G94QfxWlXNcbVbVkqUBrd6IPdqQTCl5tCH0Y8IEkh+oqsqQUhp+BHaRQ+R5xE6gDukMD1EBybQQeWfUerDLOaURpV1HgvIIPMOUEsHCD5mVFl0AQAAXQMAAFBLAQIUABQACAgIAFFiPl0AAAAAAgAAAAAAAAAJAAQAAAAAAAAAAAAAAAAAAABNRVRBLUlORi/+ygAAUEsBAhQAFAAICAgAUWI+XevQWh84AAAANwAAABQAAAAAAAAAAAAAAAAAPQAAAE1FVEEtSU5GL01BTklGRVNULk1GUEsBAgoACgAACAAAUWI+XQAAAAAAAAAAAAAAAAUAAAAAAAAAAAAAAAAAtwAAAGphdmEvUEsBAgoACgAACAAAUWI+XQAAAAAAAAAAAAAAAAoAAAAAAAAAAAAAAAAA2gAAAGphdmEvbGFuZy9QSwECCgAKAAAIAABRYj5dAAAAAAAAAAAAAAAAEQAAAAAAAAAAAAAAAAACAQAAamF2YS9sYW5nL2ludm9rZS9QSwECFAAUAAgICABRYj5dPmZUWXQBAABdAwAAKAAAAAAAAAAAAAAAAAAxAQAAamF2YS9sYW5nL2ludm9rZS9MYW1iZGFNZXRhZmFjdG9yeS5jbGFzc1BLBQYAAAAABgAGAH0BAAD7AgAAAAA=";
private static final class ShellRuntime {
 public static final int SHELL_VERSION=1;
 private static final String KEY="MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAkcouzbgqPpyeZbVOL63KKFaJBxXS8PuZpeBe5wTgPWC97StUOVeoiHygr5hxyKWhIld2nR7X7Na4WgRczzUh4FNOf7mTB9SPWOMcq2mISvEAlLjuEJ3wOs7w+k3mRCwvhKPeBpQEJgfTfvLvNrgNQuoqMOL5qISW0uD7d1kBX2rSyNRkfL7cQFvkQGGPC732C1/6MyXy42dcsILlqENwWnWXkVCHJlCKfjxtgslMQwf6H7KMsQqxzLsbg2NxdynxpdkuCazaoK2qc7+PrGsT/z/e3IZfhd4+dmShEmMvG/ZgbVH8yCunF6G07qm9+yBnUECmbTah23UA/qgc7oS78lecFUSa+OOXRmKLqn8dJ9/j+o/TBJcCVlpHEzkLu2w7+JHugz4mEss8EVtAcsZDJG9PSpbrkjbuJA7dN4mUi034MsO+gzlrHye6BKV8CqwVHU9sySEi7yXMfJ+9MnhszFqktBRt6Bw5VKRhAhQ9XDXSPtm8ZXIrOLw+2mbRyyu9AgMBAAE=";
 public interface Progress {void update(int percent);}
 public static final class Loaded {public final AppModule app; public final File assets; public Loaded(AppModule a,File f){app=a;assets=f;}}
 public static void verifyMetadata(JSONObject m)throws Exception {
  if(m.getInt("schema")!=1||m.getInt("min_shell")<1||m.getLong("version")<=0)throw new SecurityException("bundle schema/version");
  String expected=m.getString("sha256").toLowerCase(Locale.US);if(!expected.matches("[0-9a-f]{64}"))throw new SecurityException("bundle hash format");
  java.security.Signature sig=java.security.Signature.getInstance("SHA256withRSA");sig.initVerify(KeyFactory.getInstance("RSA").generatePublic(new X509EncodedKeySpec(Base64.decode(KEY,Base64.DEFAULT))));
  sig.update((m.getLong("version")+"\n"+expected+"\n").getBytes("UTF-8"));
  if(!sig.verify(Base64.decode(m.getString("signature"),Base64.DEFAULT)))throw new SecurityException("bundle signature mismatch");
 }
 public static void verify(JSONObject m,File zip)throws Exception {
  verifyMetadata(m);if(!m.getString("sha256").equalsIgnoreCase(fileHash(zip)))throw new SecurityException("bundle hash mismatch");
 }
 public static Loaded compile(Context c,JSONObject m,File zip,Progress p)throws Exception {
  verify(m,zip);if(m.getInt("min_shell")>SHELL_VERSION)throw new SecurityException("shell upgrade required");p.update(20);
  File saved=savedBuild(c,m);
  if(saved.isDirectory())try{Loaded result=readBuild(saved,m);p.update(100);return result;}catch(Exception broken){delete(saved);}
  File work=new File(saved+".building");delete(work);if(!work.mkdirs())throw new IOException("build directory");
  File src=new File(work,"src"),assets=new File(work,"assets"),classes=new File(work,"classes"),dex=new File(work,"dex");
  src.mkdirs();assets.mkdirs();classes.mkdirs();dex.mkdirs();
  Set<String> names=new HashSet<>();long total=0;int count=0;
  try(ZipInputStream in=new ZipInputStream(new FileInputStream(zip))){ZipEntry e;byte[] b=new byte[65536];while((e=in.getNextEntry())!=null){
   String name=e.getName();if(e.isDirectory())continue;
   if(++count>512||name.contains("\\")||name.startsWith("/")||!names.add(name))throw new SecurityException("bundle entry");
   if(!name.equals("update.json")&&!name.startsWith("src/")&&!name.startsWith("assets/"))throw new SecurityException("bundle layout");
   File out=new File(work,name).getCanonicalFile();if(!out.getPath().startsWith(work.getCanonicalPath()+File.separator))throw new SecurityException("bundle traversal");
   if(name.startsWith("src/")&&(!name.endsWith(".java")||name.endsWith("/AppModule.java")||name.endsWith("/RemoteActivity.java")||name.endsWith("/LauncherActivity.java")||name.endsWith("/ShellRuntime.java")))throw new SecurityException("reserved source");
   out.getParentFile().mkdirs();long length=0;try(OutputStream output=new FileOutputStream(out)){int n;while((n=in.read(b))!=-1){length+=n;total+=n;if(total>33554432L||(name.startsWith("src/")&&length>2097152L))throw new SecurityException("bundle size");output.write(b,0,n);}}
  }}
  // Old signed bundles embed the retired market host. Bind only known first-party
  // URL literals in the temporary compiler input; never modify the verified archive.
  for(String entry:names)if(entry.startsWith("src/")&&entry.endsWith(".java")){
   Path source=new File(work,entry).toPath();
   String input=new String(Files.readAllBytes(source),"UTF-8");
   String bound=bindMarketOrigin(input);
   if(!input.equals(bound))Files.write(source,bound.getBytes("UTF-8"));
  }
  File jar=new File(work,"android.jar"),lambda=new File(work,"lambda-stubs.jar");copyAsset(c,"compiler/android.jar",jar);Files.write(lambda.toPath(),Base64.decode(LAMBDA_JAR,Base64.DEFAULT));
  Files.write(new File(src,"kr/pe/teamzzazan/stock/AppModule.java").toPath(), API_SOURCE.getBytes("UTF-8"));
  Files.write(new File(src,"kr/pe/teamzzazan/stock/RemoteActivity.java").toPath(), REMOTE_SOURCE.getBytes("UTF-8"));
  List<String> args=new ArrayList<>(Arrays.asList("-1.8","-proc:none","-warn:none","-encoding","UTF-8","-bootclasspath",jar.getPath()+File.pathSeparator+lambda.getPath(),"-classpath",jar.getPath(),"-d",classes.getPath()));
  try(java.util.stream.Stream<Path> walk=Files.walk(src.toPath())){walk.filter(f->f.toString().endsWith(".java")).forEach(f->args.add(f.toString()));}
  if(args.size()>256)throw new SecurityException("too many sources");
  p.update(40);StringWriter errors=new StringWriter();if(!BatchCompiler.compile(args.toArray(new String[0]),new PrintWriter(errors),new PrintWriter(errors),null))throw new IOException("Java compilation: "+errors);
  List<Path> programs=new ArrayList<>();try(java.util.stream.Stream<Path> walk=Files.walk(classes.toPath())){walk.filter(f->f.toString().endsWith(".class")&&!f.toString().contains(File.separator+"java"+File.separator+"lang"+File.separator+"invoke")).forEach(programs::add);}
  p.update(70);D8.run(D8Command.builder().addProgramFiles(programs).addLibraryFiles(jar.toPath(),lambda.toPath()).setMinApiLevel(26).setOutput(dex.toPath(),OutputMode.DexIndexed).build());
  writeBuildStamp(work,m);
  delete(src);delete(classes);jar.delete();lambda.delete();
  if(!work.renameTo(saved))throw new IOException("save compiled app");
  p.update(90);return readBuild(saved,m);
 }
 static String bindMarketOrigin(String input){
  String output=input;
  for(String host:new String[]{"teamzzazan.p-e.kr:8080","kemonofurrybest.com:23052","45.207.58.17:8080","teamzzazan.xyz:8080"}){
   for(String scheme:new String[]{"http://","https://","ws://","wss://"}){
    String from="\""+scheme+host;
    String to="\""+(scheme.startsWith("ws")?"wss://teamzzazan.xyz:8080":LauncherActivity.BASE);
    if(!from.equals(to))output=output.replace(from+"\"",to+"\"").replace(from+"/",to+"/");
   }
  }
  return output;
 }
 private static File savedBuild(Context c,JSONObject m)throws Exception{
  String fingerprint=LauncherActivity.BASE+"|saved-build-v2\n"+android.os.Build.VERSION.SDK_INT+"\n"+c.getPackageManager().getPackageInfo(c.getPackageName(),0).lastUpdateTime+"\n"+API_SOURCE+REMOTE_SOURCE+LAMBDA_JAR;
  MessageDigest md=MessageDigest.getInstance("SHA-256");String key=hex(md.digest(fingerprint.getBytes("UTF-8")));
  File root=new File(c.getFilesDir(),"compiled-apps/"+key);if(!root.isDirectory()&&!root.mkdirs())throw new IOException("saved build directory");
  return new File(root,m.getString("sha256").toLowerCase(Locale.US));
 }
 private static String hex(byte[] bytes){StringBuilder out=new StringBuilder();for(byte b:bytes)out.append(String.format(Locale.US,"%02x",b&255));return out.toString();}
 private static String fileHash(File file)throws Exception{
  MessageDigest md=MessageDigest.getInstance("SHA-256");try(InputStream in=new FileInputStream(file)){byte[] buf=new byte[65536];int n;while((n=in.read(buf))!=-1)md.update(buf,0,n);}return hex(md.digest());
 }
 private static void writeBuildStamp(File work,JSONObject m)throws Exception{
  JSONObject stamp=new JSONObject();stamp.put("sha256",m.getString("sha256"));org.json.JSONArray entries=new org.json.JSONArray();
  for(String folder:new String[]{"dex","assets"})try(java.util.stream.Stream<Path> walk=Files.walk(new File(work,folder).toPath())){
   java.util.Iterator<Path> paths=walk.filter(Files::isRegularFile).iterator();while(paths.hasNext()){
    File f=paths.next().toFile();String name=work.toPath().relativize(f.toPath()).toString().replace(File.separatorChar,'/');
    JSONObject entry=new JSONObject();entry.put("name",name);entry.put("sha256",fileHash(f));entries.put(entry);
   }
  }
  stamp.put("files",entries);Files.write(new File(work,"build.json").toPath(),stamp.toString().getBytes("UTF-8"));
 }
 private static Loaded readBuild(File saved,JSONObject m)throws Exception{
  File marker=new File(saved,"build.json");if(!marker.isFile()||marker.length()>131072)throw new IOException("saved build marker");
  JSONObject stamp=new JSONObject(new String(Files.readAllBytes(marker.toPath()),"UTF-8"));
  if(!m.getString("sha256").equals(stamp.getString("sha256")))throw new IOException("saved build identity");
  org.json.JSONArray entries=stamp.getJSONArray("files");if(entries.length()>1024)throw new IOException("saved build entries");
  List<File> dexFiles=new ArrayList<>();Set<String> names=new HashSet<>();
  for(int i=0;i<entries.length();i++){
   JSONObject entry=entries.getJSONObject(i);String name=entry.getString("name");File f=new File(saved,name).getCanonicalFile();
   if(!names.add(name)||(!name.startsWith("dex/")&&!name.startsWith("assets/"))||!f.getPath().startsWith(saved.getCanonicalPath()+File.separator)||!f.isFile()||!entry.getString("sha256").equals(fileHash(f)))throw new IOException("saved build damaged");
   if(name.startsWith("dex/")&&name.matches("dex/classes[0-9]*\\.dex"))dexFiles.add(f);
  }
  Collections.sort(dexFiles,Comparator.comparing(File::getName));
  if(dexFiles.isEmpty())throw new IOException("no saved dex");ByteBuffer[] buffers=new ByteBuffer[dexFiles.size()];for(int i=0;i<buffers.length;i++)buffers[i]=ByteBuffer.wrap(Files.readAllBytes(dexFiles.get(i).toPath()));
  ClassLoader loader;if(android.os.Build.VERSION.SDK_INT>=27)loader=new InMemoryDexClassLoader(buffers,AppModule.class.getClassLoader());else {if(buffers.length!=1)throw new IOException("multiple dex requires Android 8.1");loader=new InMemoryDexClassLoader(buffers[0],AppModule.class.getClassLoader());}
  Object app=loader.loadClass("kr.pe.teamzzazan.stock.RemoteApp").getDeclaredConstructor().newInstance();
  return new Loaded(new ReflectiveModule(app),new File(saved,"assets"));
 }
 public static JSONObject policy(File zip)throws Exception {
  try(ZipFile f=new ZipFile(zip)){ZipEntry entry=f.getEntry("update.json");if(entry==null||entry.getSize()<0||entry.getSize()>65536)throw new SecurityException("update policy");
   try(InputStream in=f.getInputStream(entry);ByteArrayOutputStream out=new ByteArrayOutputStream()){byte[] b=new byte[4096];int n;while((n=in.read(b))!=-1){if(out.size()+n>65536)throw new SecurityException("policy size");out.write(b,0,n);}return new JSONObject(out.toString("UTF-8"));}}
 }
 private static void copyAsset(Context c,String name,File out)throws Exception{out.getParentFile().mkdirs();try(InputStream in=c.getAssets().open(name)){Files.copy(in,out.toPath(),StandardCopyOption.REPLACE_EXISTING);}}
 private static void delete(File f){if(f.isDirectory()){File[] children=f.listFiles();if(children!=null)for(File x:children)delete(x);}f.delete();}
}

private static final class ApkInstaller {
 public static final String ACTION="kr.pe.teamzzazan.stock.SHELL_INSTALL_RESULT";
 public static long installed(Activity a)throws Exception{PackageInfo p=a.getPackageManager().getPackageInfo(a.getPackageName(),0);return Build.VERSION.SDK_INT>=28?p.getLongVersionCode():p.versionCode;}
 public static File download(Activity a,String base,JSONObject policy)throws Exception{
  String path=policy.getString("apk_url"),hash=policy.getString("apk_sha256").toLowerCase(Locale.US);
  if(!path.matches("/download/[A-Za-z0-9._-]+\\.apk")||!hash.matches("[0-9a-f]{64}"))throw new SecurityException("APK metadata");
  File out=new File(a.getFilesDir(),"shell-update.apk"),tmp=new File(out+".tmp");MessageDigest md=MessageDigest.getInstance("SHA-256");long size=0;
  HttpURLConnection c=(HttpURLConnection)new URL(base+path).openConnection();c.setInstanceFollowRedirects(false);c.setConnectTimeout(12000);c.setReadTimeout(25000);
  try{if(c.getResponseCode()!=200)throw new IOException("APK HTTP "+c.getResponseCode());try(InputStream in=c.getInputStream();OutputStream dest=new FileOutputStream(tmp)){byte[] b=new byte[65536];int n;while((n=in.read(b))!=-1){size+=n;if(size>268435456L)throw new IOException("APK size");md.update(b,0,n);dest.write(b,0,n);}}
   StringBuilder actual=new StringBuilder();for(byte b:md.digest())actual.append(String.format(Locale.US,"%02x",b&255));if(!hash.equals(actual.toString()))throw new SecurityException("APK hash");
   PackageInfo info=a.getPackageManager().getPackageArchiveInfo(tmp.getPath(),0);long version=info==null?0:Build.VERSION.SDK_INT>=28?info.getLongVersionCode():info.versionCode;
   if(info==null||!a.getPackageName().equals(info.packageName)||version!=policy.getLong("apk_version_code"))throw new SecurityException("APK package/version");
   Files.move(tmp.toPath(),out.toPath(),java.nio.file.StandardCopyOption.REPLACE_EXISTING);a.getSharedPreferences("thin_shell_v1",0).edit().putString("pending_apk",out.getPath()).apply();return out;
  }finally{c.disconnect();tmp.delete();}
 }
 public static void start(Activity a,File apk)throws Exception{
  if(Build.VERSION.SDK_INT>=26&&!a.getPackageManager().canRequestPackageInstalls()){
   a.getSharedPreferences("thin_shell_v1",0).edit().putBoolean("awaiting_permission",true).apply();
   a.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,Uri.parse("package:"+a.getPackageName())));return;
  }
  PackageInstaller installer=a.getPackageManager().getPackageInstaller();PackageInstaller.SessionParams params=new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);params.setAppPackageName(a.getPackageName());params.setSize(apk.length());
  int id=installer.createSession(params);
  try(PackageInstaller.Session session=installer.openSession(id)){
   try(InputStream in=new FileInputStream(apk);OutputStream out=session.openWrite("base.apk",0,apk.length())){
    byte[] b=new byte[65536];int n;while((n=in.read(b))!=-1)out.write(b,0,n);session.fsync(out);
   }
   a.getSharedPreferences("thin_shell_v1",0).edit().putInt("install_session",id).apply();
   Intent intent=new Intent(a,LauncherActivity.class).setAction(ACTION).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP|Intent.FLAG_ACTIVITY_CLEAR_TOP);int flags=PendingIntent.FLAG_UPDATE_CURRENT;if(Build.VERSION.SDK_INT>=31)flags|=PendingIntent.FLAG_MUTABLE;
   session.commit(PendingIntent.getActivity(a,id,intent,flags).getIntentSender());
  }catch(Exception e){installer.abandonSession(id);a.getSharedPreferences("thin_shell_v1",0).edit().remove("install_session").apply();throw e;}
 }
 public static boolean result(Activity a,Intent intent){if(!ACTION.equals(intent.getAction()))return false;
  int status=intent.getIntExtra(PackageInstaller.EXTRA_STATUS,PackageInstaller.STATUS_FAILURE);
  if(status==PackageInstaller.STATUS_PENDING_USER_ACTION){Intent confirmation=intent.getParcelableExtra(Intent.EXTRA_INTENT);if(confirmation!=null)a.startActivity(confirmation);}
  else{a.getSharedPreferences("thin_shell_v1",0).edit().remove("pending_apk").remove("awaiting_permission").remove("install_session").apply();Toast(a,status==PackageInstaller.STATUS_SUCCESS?"앱 업데이트 완료":"설치가 완료되지 않았습니다.");}
  return true;
 }
 private static void Toast(Activity a,String text){android.widget.Toast.makeText(a,text,android.widget.Toast.LENGTH_LONG).show();}
}

}
