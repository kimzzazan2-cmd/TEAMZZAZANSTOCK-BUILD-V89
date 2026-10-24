package kr.pe.teamzzazan.stock;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.EditText;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Space;
import android.widget.TextView;

import java.net.HttpURLConnection;
import java.net.URL;

public class LauncherActivity extends Activity {

    private static final String BASE_URL = "https://kemonofurrybest.com:23052";
    private static final int BG = Color.rgb(15, 18, 24);
    private static final int CARD = Color.rgb(24, 28, 36);
    private static final int CARD_2 = Color.rgb(31, 36, 46);
    private static final int TEXT = Color.rgb(245, 247, 250);
    private static final int SUB = Color.rgb(151, 160, 176);
    private static final int ACCENT = Color.rgb(80, 140, 255);
    private static final int GOOD = Color.rgb(47, 205, 133);
    private static final int BAD = Color.rgb(255, 93, 93);

    private final Handler main = new Handler(Looper.getMainLooper());

    private TextView connectionView;
    private TextView marketView;
    private TextView symbolView;
    private TextView nameView;
    private TextView priceView;
    private TextView changeView;
    private TextView contentTitle;
    private LinearLayout contentBody;

    private String market = "US";
    private String symbol = "AAPL";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        getWindow().setStatusBarColor(BG);
        getWindow().setNavigationBarColor(BG);

        setContentView(buildScreen());
        checkServer();
    }

    private View buildScreen() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(BG);

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);

        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setPadding(dp(16), dp(12), dp(16), dp(24));

        page.addView(buildHeader());
        page.addView(space(14));
        page.addView(buildMarketSwitch());
        page.addView(space(12));
        page.addView(buildSearch());
        page.addView(space(14));
        page.addView(buildQuoteCard());
        page.addView(space(12));
        page.addView(buildStats());
        page.addView(space(14));
        page.addView(buildTabs());
        page.addView(space(10));

        contentTitle = text("호가", 18, TEXT, true);
        page.addView(contentTitle);
        page.addView(space(8));

        contentBody = new LinearLayout(this);
        contentBody.setOrientation(LinearLayout.VERTICAL);
        contentBody.setPadding(dp(14), dp(14), dp(14), dp(14));
        contentBody.setBackground(cardDrawable(CARD, 16));
        page.addView(contentBody, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        showNativeQuotePlaceholder();

        scroll.addView(page, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f
        ));
        root.addView(buildBottomNav());

        return root;
    }

    private View buildHeader() {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER_VERTICAL);

        LinearLayout titles = new LinearLayout(this);
        titles.setOrientation(LinearLayout.VERTICAL);

        TextView title = text("TEAMZZAZAN", 20, TEXT, true);
        TextView subtitle = text("NATIVE STOCK TERMINAL", 10, SUB, false);

        titles.addView(title);
        titles.addView(subtitle);

        row.addView(titles, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        connectionView = text("연결 확인중", 11, SUB, true);
        connectionView.setPadding(dp(10), dp(7), dp(10), dp(7));
        connectionView.setBackground(cardDrawable(CARD_2, 20));
        row.addView(connectionView);

        return row;
    }

    private View buildMarketSwitch() {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setPadding(dp(4), dp(4), dp(4), dp(4));
        row.setBackground(cardDrawable(CARD, 14));

        Button us = compactButton("미국주식");
        Button kr = compactButton("국내주식");

        us.setOnClickListener(v -> {
            market = "US";
            symbol = "AAPL";
            updateMarketUi();
        });

        kr.setOnClickListener(v -> {
            market = "KR";
            symbol = "005930";
            updateMarketUi();
        });

        row.addView(us, new LinearLayout.LayoutParams(0, dp(44), 1f));
        row.addView(kr, new LinearLayout.LayoutParams(0, dp(44), 1f));

        marketView = text("", 1, Color.TRANSPARENT, false);
        marketView.setVisibility(View.GONE);

        return row;
    }

    private View buildSearch() {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER_VERTICAL);

        EditText input = new EditText(this);
        input.setSingleLine(true);
        input.setHint("티커 또는 종목코드");
        input.setHintTextColor(SUB);
        input.setTextColor(TEXT);
        input.setTextSize(15);
        input.setPadding(dp(14), 0, dp(14), 0);
        input.setBackground(cardDrawable(CARD, 14));

        Button search = compactButton("검색");
        search.setOnClickListener(v -> {
            String value = input.getText().toString().trim().toUpperCase();
            if (!value.isEmpty()) {
                symbol = value;
                updateSymbolUi();
                showNativeQuotePlaceholder();
            }
        });

        row.addView(input, new LinearLayout.LayoutParams(0, dp(48), 1f));

        LinearLayout.LayoutParams bp = new LinearLayout.LayoutParams(dp(72), dp(48));
        bp.setMargins(dp(8), 0, 0, 0);
        row.addView(search, bp);

        return row;
    }

    private View buildQuoteCard() {
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(18), dp(18), dp(18), dp(18));
        card.setBackground(cardDrawable(CARD, 18));

        LinearLayout top = new LinearLayout(this);
        top.setGravity(Gravity.CENTER_VERTICAL);

        LinearLayout nameBox = new LinearLayout(this);
        nameBox.setOrientation(LinearLayout.VERTICAL);

        symbolView = text(symbol, 22, TEXT, true);
        nameView = text("Apple", 13, SUB, false);

        nameBox.addView(symbolView);
        nameBox.addView(nameView);

        top.addView(nameBox, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        Button star = compactButton("☆");
        star.setTextSize(24);
        top.addView(star, new LinearLayout.LayoutParams(dp(52), dp(44)));

        card.addView(top);
        card.addView(space(16));

        priceView = text("$ --", 34, TEXT, true);
        changeView = text("--  ·  --%", 15, SUB, true);

        card.addView(priceView);
        card.addView(space(4));
        card.addView(changeView);

        return card;
    }

    private View buildStats() {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);

        row.addView(statCard("거래량", "--"), new LinearLayout.LayoutParams(0, dp(78), 1f));
        row.addView(horizontalGap(8));
        row.addView(statCard("체결강도", "--"), new LinearLayout.LayoutParams(0, dp(78), 1f));
        row.addView(horizontalGap(8));
        row.addView(statCard("환율", "--"), new LinearLayout.LayoutParams(0, dp(78), 1f));

        return row;
    }

    private View statCard(String label, String value) {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        box.setBackground(cardDrawable(CARD, 14));

        box.addView(text(label, 11, SUB, false));
        box.addView(space(4));
        box.addView(text(value, 15, TEXT, true));

        return box;
    }

    private View buildTabs() {
        HorizontalScrollView scroll = new HorizontalScrollView(this);
        scroll.setHorizontalScrollBarEnabled(false);

        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);

        String[] tabs = {"호가", "차트", "급등예상", "종목정보", "커뮤니티"};

        for (String tab : tabs) {
            Button button = compactButton(tab);
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, dp(42));
            p.setMargins(0, 0, dp(8), 0);
            row.addView(button, p);

            button.setOnClickListener(v -> showTab(((Button) v).getText().toString()));
        }

        scroll.addView(row);
        return scroll;
    }

    private View buildBottomNav() {
        LinearLayout nav = new LinearLayout(this);
        nav.setOrientation(LinearLayout.HORIZONTAL);
        nav.setPadding(dp(8), dp(6), dp(8), dp(8));
        nav.setBackgroundColor(Color.rgb(12, 15, 20));

        String[] items = {"홈", "관심종목", "모의투자"};

        for (String item : items) {
            Button button = compactButton(item);
            button.setBackgroundColor(Color.TRANSPARENT);
            nav.addView(button, new LinearLayout.LayoutParams(0, dp(52), 1f));
        }

        return nav;
    }

    private void showTab(String tab) {
        contentTitle.setText(tab);
        contentBody.removeAllViews();

        if ("호가".equals(tab)) {
            showNativeQuotePlaceholder();
            return;
        }

        contentBody.addView(text(
                tab + " 네이티브 화면 연결 준비",
                15, TEXT, true
        ));
        contentBody.addView(space(8));
        contentBody.addView(text(
                "이 영역도 WebView 없이 Android 네이티브 UI로 구현합니다.",
                13, SUB, false
        ));
    }

    private void showNativeQuotePlaceholder() {
        if (contentBody == null) return;

        contentBody.removeAllViews();

        TextView caption = text(
                market.equals("US") ? "매도호가        가격        매수호가"
                                    : "매도호가        가격        매수호가",
                12, SUB, true
        );
        caption.setGravity(Gravity.CENTER);
        contentBody.addView(caption);
        contentBody.addView(space(10));

        for (int i = 0; i < 7; i++) {
            LinearLayout row = new LinearLayout(this);
            row.setGravity(Gravity.CENTER_VERTICAL);

            TextView ask = text("--", 13, BAD, false);
            ask.setGravity(Gravity.START);

            TextView px = text("--", 14, TEXT, true);
            px.setGravity(Gravity.CENTER);

            TextView bid = text("--", 13, GOOD, false);
            bid.setGravity(Gravity.END);

            row.addView(ask, new LinearLayout.LayoutParams(0, dp(32), 1f));
            row.addView(px, new LinearLayout.LayoutParams(0, dp(32), 1f));
            row.addView(bid, new LinearLayout.LayoutParams(0, dp(32), 1f));

            contentBody.addView(row);
        }

        TextView note = text(
                "네이티브 UI 동작 확인 후 실제 시세 API를 연결합니다.",
                11, SUB, false
        );
        note.setGravity(Gravity.CENTER);
        note.setPadding(0, dp(10), 0, 0);
        contentBody.addView(note);
    }

    private void updateMarketUi() {
        updateSymbolUi();

        if ("US".equals(market)) {
            nameView.setText("Apple");
            priceView.setText("$ --");
        } else {
            nameView.setText("삼성전자");
            priceView.setText("₩ --");
        }

        changeView.setText("--  ·  --%");
        showNativeQuotePlaceholder();
    }

    private void updateSymbolUi() {
        symbolView.setText(symbol);
        nameView.setText("종목 조회 전");
        priceView.setText("US".equals(market) ? "$ --" : "₩ --");
        changeView.setText("--  ·  --%");
    }

    private void checkServer() {
        connectionView.setText("서버 확인중");
        connectionView.setTextColor(SUB);

        new Thread(() -> {
            HttpURLConnection con = null;
            try {
                URL url = new URL(BASE_URL + "/");
                con = (HttpURLConnection) url.openConnection();
                con.setConnectTimeout(5000);
                con.setReadTimeout(5000);
                con.setRequestMethod("GET");
                con.setInstanceFollowRedirects(true);

                int code = con.getResponseCode();

                main.post(() -> {
                    if (code >= 200 && code < 500) {
                        connectionView.setText("서버 연결됨");
                        connectionView.setTextColor(GOOD);
                    } else {
                        connectionView.setText("서버 " + code);
                        connectionView.setTextColor(BAD);
                    }
                });
            } catch (Exception e) {
                main.post(() -> {
                    connectionView.setText("서버 연결 실패");
                    connectionView.setTextColor(BAD);
                });
            } finally {
                if (con != null) con.disconnect();
            }
        }).start();
    }

    private Button compactButton(String label) {
        Button b = new Button(this);
        b.setAllCaps(false);
        b.setText(label);
        b.setTextColor(TEXT);
        b.setTextSize(13);
        b.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        b.setPadding(dp(10), 0, dp(10), 0);
        b.setBackground(cardDrawable(CARD_2, 12));
        return b;
    }

    private TextView text(String value, float sp, int color, boolean bold) {
        TextView tv = new TextView(this);
        tv.setText(value);
        tv.setTextSize(sp);
        tv.setTextColor(color);
        tv.setGravity(Gravity.CENTER_VERTICAL);
        if (bold) tv.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        return tv;
    }

    private GradientDrawable cardDrawable(int color, int radiusDp) {
        GradientDrawable gd = new GradientDrawable();
        gd.setColor(color);
        gd.setCornerRadius(dp(radiusDp));
        return gd;
    }

    private View space(int dp) {
        Space s = new Space(this);
        s.setLayoutParams(new LinearLayout.LayoutParams(1, dp(dp)));
        return s;
    }

    private View horizontalGap(int dp) {
        Space s = new Space(this);
        s.setLayoutParams(new LinearLayout.LayoutParams(dp(dp), 1));
        return s;
    }

    private int dp(int value) {
        return (int) (value * getResources().getDisplayMetrics().density + 0.5f);
    }
}
