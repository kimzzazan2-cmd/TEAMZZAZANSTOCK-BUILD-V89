package kr.pe.teamzzazan.stock;

import android.app.Activity;
import android.view.View;
import org.json.JSONObject;

/** Stable entry point for downloaded, compiled feature modules. */
public interface FeatureModule {
    String title();
    View create(Activity host, JSONObject state);
}
