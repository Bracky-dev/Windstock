#!/usr/bin/env python3
"""Make Unity 5.3's JNIBridge proxy survive interface methods newer Android adds.

    patch_jnibridge.py <smali dir>      (the decoded game, e.g. <apktool out>/smali)

Unity hands C# objects to Java as java.lang.reflect.Proxy instances; every call goes to
JNIBridge$a.invoke -> native JNIBridge.invoke, which looks the method up on the C# side.
Android 17 added a DEFAULT overload, ServiceConnection.onServiceConnected(ComponentName,
IBinder, IBinderSession), and calls that one. A Proxy routes default methods to the handler
too, the C# side has no such method, and the game dies with NoSuchMethodError
(GitHub issue #2, Galaxy S26 Ultra).

The fix: the old invoke becomes invoke0; the new invoke calls it and, on NoSuchMethodError,
retries the same method with fewer trailing parameters (what Android's default overloads do
themselves), and if none exists and the method returns void, does nothing.
"""
import glob, os, sys

MARK = "# windstock: default-method fallback"

NEW = MARK + """
.method public final invoke(Ljava/lang/Object;Ljava/lang/reflect/Method;[Ljava/lang/Object;)Ljava/lang/Object;
    .locals 7

    :try_start_0
    invoke-virtual {p0, p1, p2, p3}, Lbitter/jnibridge/JNIBridge$a;->invoke0(Ljava/lang/Object;Ljava/lang/reflect/Method;[Ljava/lang/Object;)Ljava/lang/Object;

    move-result-object p1
    :try_end_0
    .catch Ljava/lang/NoSuchMethodError; {:try_start_0 .. :try_end_0} :catch_0

    return-object p1

    :catch_0
    move-exception v0

    invoke-virtual {p2}, Ljava/lang/reflect/Method;->getParameterTypes()[Ljava/lang/Class;

    move-result-object v1

    array-length v2, v1

    add-int/lit8 v2, v2, -0x1

    :goto_0
    const/4 v3, 0x0

    if-ltz v2, :cond_1

    :try_start_1
    invoke-virtual {p2}, Ljava/lang/reflect/Method;->getDeclaringClass()Ljava/lang/Class;

    move-result-object v4

    invoke-virtual {p2}, Ljava/lang/reflect/Method;->getName()Ljava/lang/String;

    move-result-object v5

    invoke-static {v1, v2}, Ljava/util/Arrays;->copyOf([Ljava/lang/Object;I)[Ljava/lang/Object;

    move-result-object v6

    check-cast v6, [Ljava/lang/Class;

    invoke-virtual {v4, v5, v6}, Ljava/lang/Class;->getMethod(Ljava/lang/String;[Ljava/lang/Class;)Ljava/lang/reflect/Method;

    move-result-object p2
    :try_end_1
    .catch Ljava/lang/NoSuchMethodException; {:try_start_1 .. :try_end_1} :catch_1

    if-eqz p3, :goto_1

    invoke-static {p3, v2}, Ljava/util/Arrays;->copyOf([Ljava/lang/Object;I)[Ljava/lang/Object;

    move-result-object v3

    :goto_1
    invoke-virtual {p0, p1, p2, v3}, Lbitter/jnibridge/JNIBridge$a;->invoke(Ljava/lang/Object;Ljava/lang/reflect/Method;[Ljava/lang/Object;)Ljava/lang/Object;

    move-result-object p1

    return-object p1

    :catch_1
    move-exception v3

    add-int/lit8 v2, v2, -0x1

    goto :goto_0

    :cond_1
    invoke-virtual {p2}, Ljava/lang/reflect/Method;->getReturnType()Ljava/lang/Class;

    move-result-object p1

    sget-object p2, Ljava/lang/Void;->TYPE:Ljava/lang/Class;

    if-ne p1, p2, :cond_2

    return-object v3

    :cond_2
    throw v0
.end method
"""

OLD_SIG = ".method public final invoke(Ljava/lang/Object;Ljava/lang/reflect/Method;[Ljava/lang/Object;)Ljava/lang/Object;"


def main():
    root = sys.argv[1]
    hits = glob.glob(os.path.join(root, "**", "bitter", "jnibridge", "JNIBridge$a.smali"), recursive=True)
    if len(hits) != 1:
        sys.exit(f"JNIBridge$a.smali: found {len(hits)} under {root}")
    p = hits[0]
    s = open(p, encoding="utf-8").read()
    if MARK in s:
        print("    JNIBridge already patched")
        return
    if s.count(OLD_SIG) != 1:
        sys.exit("JNIBridge$a.invoke not found -- different Unity version?")
    s = s.replace(OLD_SIG, OLD_SIG.replace("invoke(", "invoke0("))
    s = s.rstrip("\n") + "\n\n" + NEW
    open(p, "w", encoding="utf-8").write(s)
    print("    JNIBridge default-method fallback added")


if __name__ == "__main__":
    main()
