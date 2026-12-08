package com.windstock.translator64;

// Server-routing hooks inside libzbridge (Windstock additions to Chucny's Translator).
final class WsHooks {
    static { System.loadLibrary("zbridge"); }

    static native void nInit(Class<?> wsNet);
    static native boolean nGuestReady();

    // The Windstock agent (Frida gadget, script mode) starts once il2cpp is up and Unity has not
    // drawn a frame yet. loadLibrary blocks until the script's top level (config, hooks) has run.
    static void startAgentWhenReady(java.io.File base) {
        // debug switch: an empty file files/<base>/no-agent keeps the agent out
        if (new java.io.File(base, "no-agent").exists()) { android.util.Log.i("wst64", "[agent] disabled (no-agent file)"); return; }
        Thread t = new Thread(() -> {
            try {
                for (int i = 0; i < 3000 && !nGuestReady(); ++i) Thread.sleep(10);
                System.loadLibrary("frida-gadget");
                android.util.Log.i("wst64", "[agent] gadget loaded");
            } catch (Throwable e) {
                android.util.Log.i("wst64", "[agent] no gadget: " + e);
            }
        }, "wst-agent");
        t.setDaemon(true);
        t.start();
    }
}
