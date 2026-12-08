package com.windstock.translator64;

import dalvik.system.DexClassLoader;

import java.io.File;

// Loads the game's own Java (com.unity3d.player.*, com.nianticlabs.*) child-first and routes
// System.loadLibrary("main"/"unity"/...) to the arm64 proxy for the matching arm32 library
// (Chucny's Translator design: plugins/<pkg>/proxy/lib<name>.so -> plugins/<pkg>/lib/lib<name>.so).
final class GameLoader extends DexClassLoader {
    private static final String BRIDGE_PREFIX = "com.chucny.translator.core.";
    private final File libDir, proxyDir, proxyTemplate;

    GameLoader(String dexPath, File codeCache, File libDir, File proxyDir, File proxyTemplate, ClassLoader parent) {
        super(dexPath, codeCache.getPath(), null, parent);
        this.libDir = libDir; this.proxyDir = proxyDir; this.proxyTemplate = proxyTemplate;
    }

    private static boolean platform(String n) {
        return n.startsWith("java.") || n.startsWith("javax.") || n.startsWith("android.")
            || n.startsWith("dalvik.") || n.startsWith("sun.");
    }

    @Override protected Class<?> loadClass(String name, boolean resolve) throws ClassNotFoundException {
        synchronized (this) {
            Class<?> c = findLoadedClass(name);
            if (c == null) {
                if (name.equals("bitter.jnibridge.JNIBridge$a")) {
                    // ours: Unity's handler + Android 17 default-method fix (see that class)
                    bitter.jnibridge.JNIBridge$a.gameLoader = this;
                    c = getParent().loadClass(name);
                } else if (name.startsWith(BRIDGE_PREFIX) || name.startsWith("com.windstock.")) c = getParent().loadClass(name);
                else if (platform(name)) c = super.loadClass(name, false);
                else try { c = findClass(name); } catch (ClassNotFoundException e) { c = super.loadClass(name, false); }
            }
            if (resolve) resolveClass(c);
            return c;
        }
    }

    @Override public String findLibrary(String name) {
        File arm32 = new File(libDir, "lib" + name + ".so");
        if (!arm32.isFile()) return null;
        return makeProxy(arm32.getName());
    }

    // one proxy per arm32 library, under proxyDir
    String makeProxy(String fileName) {
        File proxy = new File(proxyDir, fileName);
        if (!proxy.isFile()) {
            try {
                proxyDir.mkdirs();
                try (java.io.InputStream in = new java.io.FileInputStream(proxyTemplate);
                     java.io.OutputStream out = new java.io.FileOutputStream(proxy)) {
                    byte[] b = new byte[1 << 16]; int n;
                    while ((n = in.read(b)) > 0) out.write(b, 0, n);
                }
                proxy.setReadOnly(); proxy.setExecutable(true, true);
            } catch (java.io.IOException e) { return null; }
        }
        return proxy.getPath();
    }
}
