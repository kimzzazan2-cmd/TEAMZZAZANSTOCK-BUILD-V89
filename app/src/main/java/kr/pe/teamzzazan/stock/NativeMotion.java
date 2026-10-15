package kr.pe.teamzzazan.stock;

import android.animation.ObjectAnimator;
import android.animation.PropertyValuesHolder;
import android.content.Context;
import android.provider.Settings;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.animation.DecelerateInterpolator;
import android.view.animation.OvershootInterpolator;

/** Interaction-only motion. Never attached to quote polling or chart gestures. */
public final class NativeMotion {
    private NativeMotion() {}
    private static boolean enabled(Context c){
        try{return Settings.Global.getFloat(c.getContentResolver(),Settings.Global.ANIMATOR_DURATION_SCALE,1f)>0f;}catch(RuntimeException e){return true;}
    }
    public static <T extends View> T press(T view){
        final ObjectAnimator[] animator={null};
        final boolean[] down={false};
        final float[] origin=new float[2];
        final int slop=ViewConfiguration.get(view.getContext()).getScaledTouchSlop();
        view.setOnTouchListener((v,event)->{
            if(!v.isEnabled())return false;
            int action=event.getActionMasked();
            if(action==MotionEvent.ACTION_DOWN){
                down[0]=true;origin[0]=event.getX();origin[1]=event.getY();
            }else if(action==MotionEvent.ACTION_MOVE){
                if(!down[0]||(Math.abs(event.getX()-origin[0])<=slop&&Math.abs(event.getY()-origin[1])<=slop))return false;
                down[0]=false;
            }else if(action==MotionEvent.ACTION_UP||action==MotionEvent.ACTION_CANCEL){down[0]=false;}else return false;
            if(animator[0]!=null)animator[0].cancel();
            if(!enabled(v.getContext())){v.setScaleX(1f);v.setScaleY(1f);return false;}
            float scale=down[0]?(v.getWidth()>v.getResources().getDisplayMetrics().density*180?0.985f:0.95f):1f;
            animator[0]=ObjectAnimator.ofPropertyValuesHolder(v,PropertyValuesHolder.ofFloat(View.SCALE_X,scale),PropertyValuesHolder.ofFloat(View.SCALE_Y,scale));
            animator[0].setDuration(down[0]?90:330);
            animator[0].setInterpolator(down[0]?new DecelerateInterpolator(1.6f):new OvershootInterpolator(1.35f));
            animator[0].start();
            return false;
        });
        view.addOnAttachStateChangeListener(new View.OnAttachStateChangeListener(){
            public void onViewAttachedToWindow(View v){}
            public void onViewDetachedFromWindow(View v){if(animator[0]!=null)animator[0].cancel();down[0]=false;v.setScaleX(1f);v.setScaleY(1f);}
        });
        return view;
    }
    public static void enter(View view){
        if(view==null)return;
        view.animate().cancel();
        view.setAlpha(1f);view.setTranslationY(0f);
        if(!enabled(view.getContext()))return;
        view.setAlpha(0.4f);view.setTranslationY(view.getResources().getDisplayMetrics().density*10f);
        view.animate().alpha(1f).translationY(0f).setDuration(260).setInterpolator(new DecelerateInterpolator(2f)).start();
    }
    private static final java.util.Map<View,android.animation.ValueAnimator> flashes=new java.util.WeakHashMap<>();
    /** Translucent overlay leaves existing text, depth bars and current-price borders intact. */
    public static void flash(View view,int color){
        if(view==null||!enabled(view.getContext()))return;
        view.post(()->{
            if(!view.isAttachedToWindow()||view.getWidth()==0)return;
            android.animation.ValueAnimator old=flashes.get(view);if(old!=null)old.cancel();
            android.graphics.drawable.GradientDrawable glow=new android.graphics.drawable.GradientDrawable();
            glow.setColor(color);glow.setCornerRadius(6f*view.getResources().getDisplayMetrics().density);
            glow.setBounds(0,0,view.getWidth(),view.getHeight());glow.setAlpha(0);view.getOverlay().add(glow);
            android.animation.ValueAnimator a=android.animation.ValueAnimator.ofInt(0,65,0);a.setDuration(380);
            a.addUpdateListener(t->glow.setAlpha((Integer)t.getAnimatedValue()));
            View.OnAttachStateChangeListener detach=new View.OnAttachStateChangeListener(){public void onViewAttachedToWindow(View v){}public void onViewDetachedFromWindow(View v){a.cancel();}};
            view.addOnAttachStateChangeListener(detach);
            a.addListener(new android.animation.AnimatorListenerAdapter(){@Override public void onAnimationEnd(android.animation.Animator animation){view.getOverlay().remove(glow);view.removeOnAttachStateChangeListener(detach);if(flashes.get(view)==a)flashes.remove(view);}});
            flashes.put(view,a);a.start();
        });
    }

}
