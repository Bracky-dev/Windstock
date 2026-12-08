package com.windstock.translator64;

import android.app.Activity;
import android.content.res.AssetManager;
import android.os.Bundle;
import android.util.Log;
import android.view.View;

import com.chucny.translator.core.ZBridge;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;

// Hosts the real Unity player; the game's arm32 libraries run through Chucny's Translator
// runtime (AGPL-3.0; original code ZailoxTT; guest sysroot AOSP). See NOTICE.
public class ZbActivity extends Activity {
    private static final String TAG = "wst64";
    static final String PKG = "com.nianticlabs.pokemongo";
    static final int TARGET_SDK = 23;
    public static ClassLoader gameLoader;   // the Windstock agent points Frida's Java bridge at it
    private Object unityPlayer;
    private android.content.pm.ApplicationInfo guestInfo;

    // The game finds its own libraries beside nativeLibraryDir; the runtime serves the arm32
    // files for paths under plugins/<pkg>/proxy/, so that is the directory the game is told.
    @Override public android.content.pm.ApplicationInfo getApplicationInfo() {
        android.content.pm.ApplicationInfo real = super.getApplicationInfo();
        if (guestInfo == null) return real;
        return guestInfo;
    }

    // Where the runtime (zb/), the plugin (plugins/<pkg>/) and device.id live. Windstock 64
    // (android-launcher, w64 flavour) keeps them in files/t64, next to the launcher's own files.
    protected File baseDir() { return getFilesDir(); }

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        try { getExternalFilesDir(null); getExternalCacheDir(); getObbDir(); } catch (Exception ignored) {}
        // Staging (a few hundred MB on first run) and the net config (which may wait for the
        // launcher / a permission answer) run off the UI thread; the player starts when they are done.
        new Thread(() -> {
            try {
                File base = baseDir();
                base.mkdirs();
                File zb = new File(base, "zb");
                File root = new File(new File(base, "plugins"), PKG);
                stage(base, zb, root);
                try { configureNet(); } catch (Exception e) { Log.e(TAG, "[zb] net config failed", e); }
                WsNet.init(base);
                runOnUiThread(() -> startGame(base, zb, root));
            } catch (Throwable t) {
                Log.e(TAG, "[zb] staging failed", t);
            }
        }, "wst-stage").start();
    }

    private void startGame(File base, File zb, File root) {
        try {
            File lib = new File(root, "lib"), proxy = new File(root, "proxy");
            android.content.pm.ApplicationInfo ai = new android.content.pm.ApplicationInfo(super.getApplicationInfo());
            ai.nativeLibraryDir = proxy.getPath();
            guestInfo = ai;
            WsHooks.nInit(WsNet.class);
            ZBridge.setReportFile(new File(base, "zb-report.txt").getPath());
            GameLoader loader = new GameLoader(new File(base, "game-classes.zip").getPath(),
                getCodeCacheDir(), lib, proxy, new File(zb, "host/libzbproxy.so"), getClassLoader());
            for (String n : lib.list()) loader.makeProxy(n);
            gameLoader = loader;
            ZBridge.activatePlugin(root.getPath(), TARGET_SDK, loader);
            WsHooks.startAgentWhenReady(base);
            Class<?> cls = loader.loadClass("com.unity3d.player.UnityPlayer");
            unityPlayer = cls.getConstructor(android.content.ContextWrapper.class).newInstance(this);
            setContentView((View) unityPlayer);
            cls.getMethod("requestFocus").invoke(unityPlayer);
            cls.getMethod("resume").invoke(unityPlayer);
            // focus came (or not) before the player existed: tell it now
            cls.getMethod("windowFocusChanged", boolean.class).invoke(unityPlayer, hasWindowFocus());
        } catch (Throwable t) {
            Log.e(TAG, "[zb] start failed", t);
        }
    }

    // Windstock 64: point WsNet at the server the launcher chose (WsNet.configure).
    protected void configureNet() {}

    private void up(String m) {
        if (unityPlayer == null) return;
        try { unityPlayer.getClass().getMethod(m).invoke(unityPlayer); } catch (Throwable ignore) {}
    }
    @Override protected void onResume() { super.onResume(); up("resume"); }
    @Override protected void onPause() { super.onPause(); up("pause"); }
    @Override public void onWindowFocusChanged(boolean f) {
        super.onWindowFocusChanged(f);
        if (unityPlayer != null) try {
            unityPlayer.getClass().getMethod("windowFocusChanged", boolean.class).invoke(unityPlayer, f);
        } catch (Throwable ignore) {}
    }

    // ---- assets -> filesDir (zbrt/** -> zb/**, guest/** -> plugins/<pkg>/lib/**, game-classes.zip) ----
    private void stage(File files, File zb, File root) throws Exception {   // files = baseDir()
        File stamp = new File(files, ".zb-staged");
        String want = String.valueOf(getPackageManager().getPackageInfo(getPackageName(), 0).lastUpdateTime);
        String have = "";
        try (InputStream in = new java.io.FileInputStream(stamp)) {
            byte[] buf = new byte[64]; int n = in.read(buf); if (n > 0) have = new String(buf, 0, n, "US-ASCII");
        } catch (Exception ignored) {}
        if (want.equals(have)) return;
        AssetManager am = getAssets();
        copyTree(am, "zbrt", zb);
        File lib = new File(root, "lib"); lib.mkdirs();
        for (String n : am.list("guest")) {
            File out = new File(lib, n);
            copyFile(am, "guest/" + n, out);
            out.setReadable(true, false);
            Log.i(TAG, "[zb] fix " + n + ": " + ZBridge.fixGuestLibrary(out.getPath()));
        }
        copyFile(am, "game-classes.zip", new File(files, "game-classes.zip"));
        new File(files, "game-classes.zip").setReadOnly();
        try (OutputStream os = new FileOutputStream(stamp)) { os.write(want.getBytes("US-ASCII")); }
    }
    private void copyTree(AssetManager am, String path, File dest) throws Exception {
        String[] kids = am.list(path);
        if (kids == null || kids.length == 0) { copyFile(am, path, dest); return; }
        dest.mkdirs();
        for (String k : kids) copyTree(am, path + "/" + k, new File(dest, k));
    }
    private void copyFile(AssetManager am, String a, File out) throws Exception {
        out.getParentFile().mkdirs();
        if (out.exists()) { out.setWritable(true); out.delete(); }
        try (InputStream in = am.open(a); OutputStream os = new FileOutputStream(out)) {
            byte[] buf = new byte[1 << 16]; int n;
            while ((n = in.read(buf)) > 0) os.write(buf, 0, n);
        }
    }
}
