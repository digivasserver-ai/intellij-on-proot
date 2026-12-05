# The GTK look-and-feel failure in JBR 21 (and how it was isolated)

Investigated 2026-12-05. Every command below is re-runnable; outputs are trimmed to the
relevant lines.

## Symptom

Launching IntelliJ IDEA 2025.3 with its bundled JetBrains Runtime inside a Termux proot
ends at a **Start Failed** dialog:

```
java.lang.InternalError: Unable to load native GTK libraries
    at java.desktop/com.sun.java.swing.plaf.gtk.GTKLookAndFeel.initialize(GTKLookAndFeel.java:1434)
    at com.intellij.ide.ui.laf.LookAndFeelThemeAdapterKt.createBaseLaF(LookAndFeelThemeAdapter.kt:313)
    at com.intellij.platform.ide.bootstrap.UiKt$initLafAndScale$baseLaF$1.invokeSuspend(ui.kt:96)
```

Setting `-Djdk.gtk.version=3` (or `2`) in `idea64.vmoptions` changes nothing.

## Environment

| | |
|---|---|
| container | proot-distro, openSUSE Tumbleweed aarch64, glibc 2.44 |
| GTK | `libgtk-3.so.0` 3.24.52 (GTK2 not installed) |
| display | `Xvfb :99 -screen 0 1280x900x24` |
| failing runtime | JBR 21.0.8 (`JBR-21.0.8+9-1163.69-jcef`) |
| working runtimes | OpenJDK 17.0.21.1 and OpenJDK 21.0.13.1 (openSUSE builds) |

## Step 1 — is GTK itself present and usable?

A C probe that does exactly what the JVM does — `dlopen` then initialise:

```c
void *h = dlopen("libgtk-3.so.0", RTLD_LAZY | RTLD_GLOBAL);
int (*init_check)(int *, char ***) = dlsym(h, "gtk_init_check");
int ok = init_check(NULL, NULL);
```

```
LAZY OK   libgtk-3.so.0          handle=0x422030 gtk_check_version=0x7f7c1ccb2c
NOW  OK   libgtk-3.so.0 handle=0x422030
gtk_init_check -> 1 (DISPLAY WORKS)
```

GTK loads and initialises. The display is fine.

## Step 2 — does it reproduce outside IntelliJ?

`scripts/gtk-laf-check/GtkLafTest.java` sets the GTK look-and-feel and reports the result.
Run with `-Djdk.gtk.verbose=true`, which is the cheapest diagnostic available:

```
# bundled JBR 21
Looking for GTK3 library...
Failed to load GTK library.
RESULT: GTK_LAF_FAIL

# OpenJDK 17 and 21, same display, same GTK
Looking for GTK3 library...
GTK3 library loaded.
RESULT: GTK_LAF_OK
```

So it is a JBR issue, not an IntelliJ issue and not a GTK issue.

## Step 3 — rule out the loader

`LD_DEBUG=files` shows the library being mapped and its ELF constructor running:

```
file=libgtk-3.so.0 [0];  dynamically loaded by $IDEA_HOME/jbr/lib/libawt_xawt.so [0]
file=libgtk-3.so.0 [0];  generating link map
...
calling init: /lib64/libgtk-3.so.0
```

Pre-loading GTK globally does not change the outcome either:

```bash
LD_PRELOAD=/lib64/libgtk-3.so.0 $IDEA_HOME/jbr/bin/java GtkLafTest
# -> Failed to load GTK library.
```

So `dlopen` is not the problem.

## Step 4 — rule out missing JNI symbols

```bash
nm -D --defined-only $IDEA_HOME/jbr/lib/libawt_xawt.so | grep -c GTKEngine
# 20
```

The GTK JNI entry points (`native_loadGTK`, `native_get_gtk_setting`, the `paint_*`
family) and `getGdkScale` / `check_gtk` are all exported.

## Conclusion

JBR's `GTKEngine.loadGTK()` rejects the library *after* it has been mapped and
initialised. The failure is inside JBR's GTK binding when running under this proot; it is
not a missing package, a broken display or a packaging error, so it cannot be fixed by
installing GTK or setting `jdk.gtk.version`.

**Workaround:** run the IDE on a normal OpenJDK 21 (`IDEA_JDK`), where the GTK
look-and-feel initialises normally. That is what `bin/idea` does.

## Side observations

- `import -window root` captures only the root window, so IDE screenshots come out
  black; use `import -screen -window root`.
- `idea.sh` prints an advisory banner when `IDEA_JDK` points at a non-JBR runtime and
  another when launched through the script rather than the native launcher. Both are
  expected and harmless here.
- On a cold start the first window appears in ~12 s; the IDE is usable but not fast on a
  phone-class CPU.
