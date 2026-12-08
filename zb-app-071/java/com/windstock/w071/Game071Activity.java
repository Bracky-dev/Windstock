package com.windstock.w071;

import com.windstock.translator64.WsNet;
import com.windstock.translator64.ZbActivity;

// Pokemon GO 0.71 (the 0.67.2 Android client) on Chucny's Translator (AGPL-3.0; credits: Chucny,
// ZailoxTT, Android Open Source Project, Dynarmic -- see assets/NOTICE.txt). Same host as the
// 0.35 zb-app; only the networking differs: the 0.71 Frida agent sends the RPCs itself and
// redirects Niantic's hosts (lib/redirect.js), so WsNet's NiaNet routing stays off.
public class Game071Activity extends ZbActivity {
    @Override protected void configureNet() {
        WsNet.configure(false, null, 0, null);
    }
}
