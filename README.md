# IntelliJ IDEA on an Android phone (Termux proot, aarch64, no root)

Run **IntelliJ IDEA** on an aarch64 Android phone inside a
[proot-distro](https://github.com/termux/proot-distro) Linux container — no root and no
desktop environment. The screen is served over VNC on loopback, so you can open it from
a viewer app on the phone itself or through an SSH tunnel from a computer.

**Verified 2026-12-05** on:

| | |
|---|---|
| Device | Samsung SM-S721B (Exynos 2400), Android 17 / SDK 37, 7.2 GB RAM |
| Container | Termux + `proot-distro` openSUSE Tumbleweed aarch64, glibc 2.44 |
| IDE | IntelliJ IDEA 2025.3 `IU-253.28294.334` (free tier), `linuxARM64` build |
| Display | TigerVNC `Xvnc :99` at 1280x900, VNC on `127.0.0.1:5900` (Xvfb fallback) |

## The short version

JetBrains ships a native `linuxARM64` build, so the IDE installs and runs. The one real
trap: **the bundled JetBrains Runtime (JBR 21) cannot initialise the GTK look-and-feel
inside this proot** and dies at startup with:

```
**Start Failed**
Internal error
java.lang.InternalError: Unable to load native GTK libraries
    at java.desktop/com.sun.java.swing.plaf.gtk.GTKLookAndFeel.initialize(GTKLookAndFeel.java:1434)
```

Run the IDE on a normal **OpenJDK 21** instead and it works. `bin/idea` picks one up
automatically.

## Quick start

```bash
./scripts/install.sh     # download + SHA-256 verify + extract to ~/idea
./bin/idea               # start the display if needed, then launch the IDE
```

`bin/idea` prints where the screen is served, for example:

```
idea: created VNC password file ~/.secrets/idea-vnc.pass
idea: VNC password: XxXxXxXx
idea: VNC on 127.0.0.1:5900
```

Point any VNC viewer at `127.0.0.1:5900` with that password:

- **on the phone** — install any VNC viewer app (bVNC, AVnc, …). The proot shares the
  phone's loopback, so `127.0.0.1:5900` reaches the container directly. Verified from
  the Android shell: `nc 127.0.0.1 5900` → `RFB 003.008`.
- **from a computer** — forward the port over SSH, then connect the viewer to
  `localhost:5900`:

  ```bash
  ssh -N -L 5900:127.0.0.1:5900 -p 2222 root@<phone>
  ```

### No viewer app? Use the browser

```bash
./bin/idea-web        # starts the IDE if needed, plus a noVNC proxy, prints a URL
```

It serves the display as a web page on `127.0.0.1:6080` and prints a link that connects
in one tap:

```
http://127.0.0.1:6080/vnc.html?autoconnect=1&resize=scale&password=…
```

Open that in the phone's browser — the proot shares the phone's loopback, so nothing
needs installing. From a computer, forward port 6080 over SSH as above and open
`http://localhost:6080/vnc.html`. `bin/idea-web --stop` stops only the proxy; the IDE
keeps running.

This route needs [noVNC](https://github.com/novnc/noVNC) (static files) and
[websockify](https://github.com/novnc/websockify); the plain VNC route needs neither.

`bin/idea --status` shows what is running. `bin/idea --stop` stops the IDE and the
display.

Screenshot the display with:

```bash
DISPLAY=:99 import -screen -window root /tmp/idea.png
```

`-screen` matters: plain `import -window root` captures only the root window, and every
IDE window is a child, so the result is a black image.

## Requirements

| | |
|---|---|
| CPU | aarch64 / arm64 |
| OS | any glibc Linux inside a Termux proot (tested: openSUSE Tumbleweed) |
| RAM | ~1.5 GB free for the welcome screen; more for real projects |
| Disk | 4.1 GB installed + 1.4 GB for the tarball |
| Packages | a Java 21 **runtime**, `tigervnc` (`Xvnc`) or `Xvfb`; `xdotool` / `imagemagick` optional (UI scripting) |

```bash
# openSUSE Tumbleweed — java-21-openjdk is JRE-only, which is all the IDE needs
zypper install java-21-openjdk tigervnc xdotool ImageMagick

# Debian / Ubuntu proots
apt install openjdk-21-jre-headless tigervnc-standalone-server xdotool imagemagick
```

`tigervnc` provides `Xvnc` (display + VNC in one process) and `vncpasswd`. Without it,
`bin/idea` falls back to a headless `Xvfb` screen you can only capture, not watch.

The browser route additionally needs [noVNC](https://github.com/novnc/noVNC) (static
files) and [websockify](https://github.com/novnc/websockify) (a WebSocket↔TCP proxy):

```bash
gh api repos/novnc/noVNC/releases/latest --jq .tag_name     # e.g. v1.7.0
curl -fsSL -o novnc.tar.gz "https://github.com/novnc/noVNC/archive/refs/tags/v1.7.0.tar.gz"
mkdir -p ~/novnc && tar -xzf novnc.tar.gz -C ~/novnc --strip-components=1
uv venv ~/venvs/novnc && uv pip install --python ~/venvs/novnc/bin/python websockify
```

`bin/idea-web` looks for them at `/root/novnc` and `/root/venvs/novnc/bin/websockify`;
override with `NOVNC_DIR` and `WS_BIN`.

A JDK is only needed to compile the GTK probe (`java-21-openjdk-devel` on openSUSE);
`scripts/gtk-laf-check/run.sh` picks up any `javac` it can find and runs the probe on
each JVM separately.

## Why the bundled runtime fails

`GTKEngine.loadGTK()` returns false even though GTK is installed, `dlopen`s cleanly and
initialises. It is JBR-specific: the same GTK and the same display work with OpenJDK 17
and 21. Full evidence trail in [docs/gtk-laf-failure.md](docs/gtk-laf-failure.md); the
reproducer is in [`scripts/gtk-laf-check/`](scripts/gtk-laf-check).

What was ruled out:

| hypothesis | result |
|---|---|
| GTK missing or broken | refuted — C probe `dlopen`s `libgtk-3.so.0`, `gtk_init_check()` → 1 |
| missing GTK2 | irrelevant — `-Djdk.gtk.version=2` fails identically |
| bad X display | refuted — system JDK 17 and 21 load GTK on the same `:99` |
| JNI symbols absent | refuted — `libawt_xawt.so` exports the 20 `GTKEngine` entry points |
| `dlopen` never reaches GTK | refuted — `LD_DEBUG=files` shows the link map and ELF init |
| fixable by preloading GTK | refuted — `LD_PRELOAD=/lib64/libgtk-3.so.0` changes nothing |

The cheapest diagnostic is `-Djdk.gtk.verbose=true`. Measured on this setup with the
script in this repo (`scripts/gtk-laf-check/run.sh`, output verbatim):

```
compiled with /root/idea/jbr/bin/javac

=== /root/idea/jbr ===
  java.version=21.0.8
  java.vm.vendor=JetBrains s.r.o.
  jdk.gtk.version=3
  Looking for GTK3 library...
  Failed to load GTK library.
  RESULT: GTK_LAF_FAIL
    java.lang.InternalError: Unable to load native GTK libraries

=== /usr/lib64/jvm/java-21-openjdk-21 ===
  java.version=21.0.13.1
  java.vm.vendor=Oracle Corporation
  jdk.gtk.version=3
  Looking for GTK3 library...
  GTK3 library loaded.
  RESULT: GTK_LAF_OK
```

OpenJDK 17.0.21.1 reports `GTK_LAF_OK` on the same display as well.

## What was verified

- `scripts/install.sh` run end-to-end on the device: SHA-256 `OK`, top-level directory
  guard passed, 4.1 GB extracted, heap capped, `rc=0`.
- `scripts/gtk-laf-check/run.sh` run against three JVMs on one display:
  JBR 21.0.8 → `GTK_LAF_FAIL`; OpenJDK 21.0.13.1 → `GTK_LAF_OK`;
  OpenJDK 17.0.21.1 → `GTK_LAF_OK`.
- IDE launched via `bin/idea` and its Welcome window rendered; screenshot OCR reads
  `Welcome to IntelliJ IDEA` / `Create a new project to start from scratch.`
- Cold start with nothing running (no X server, no `DISPLAY`, no `IDEA_JDK`): display
  started, JDK 21 selected, Welcome window at 27–33 s.
- VNC: `RFB 003.008` from a loopback client and from the Android shell
  (`adb shell nc 127.0.0.1 5900`), so a viewer on the phone reaches it directly.
- Browser route: `bin/idea-web` serves noVNC over websockify — `HTTP/1.1 101 Switching
  Protocols` on the WebSocket, and the first frame carries `RFB 003.008`. The phone's
  own loopback loads the page (`HTTP/1.1 200 OK` from `adb shell nc 127.0.0.1 6080`),
  so it works with no app installed and nothing forwarded.
- RSS: 65 MB at first paint, ~830 MB once the welcome screen is fully loaded
  (heap capped at 1 GB).
- No fatal errors in `idea.log`; two advisory banners remain (script launcher,
  non-bundled runtime) — both expected on this setup.

## Troubleshooting

**`ExceptionInInitializerError` at `sun.awt.X11.XToolkit.<clinit>`** — the display in
`DISPLAY` is not answering. The common cause is a *stale socket*: when the X server dies
(container restart, killed proot) `/tmp/.X11-unix/X99` is left behind, and a client that
trusts the file fails deep inside the JVM. A socket file is not a server, exactly as a
pidfile is not a process. `bin/idea` probes the display (`xdotool` → `xset` → `xdpyinfo`
→ `python3` socket connect) and restarts the display if it does not answer; if you
exported `DISPLAY` yourself, unset it or start the X server manually.

**`Unable to load native GTK libraries`** — you are on the bundled JBR. `bin/idea` avoids
it by selecting a system OpenJDK 21; if you launch `bin/idea.sh` directly, set
`IDEA_JDK=/usr/lib64/jvm/java-21-openjdk-21` first.

**Black screenshot** — use `import -screen -window root`. Plain `import -window root`
captures only the root window and every IDE window is a child.

## Files

| path | purpose |
|---|---|
| `bin/idea` | launcher: display management (Xvnc/Xvfb), `IDEA_JDK` default, `--status`, `--stop` |
| `bin/idea-web` | browser route: starts the IDE, serves noVNC via websockify on `127.0.0.1:6080` |
| `scripts/install.sh` | download, SHA-256 verify, fail-closed extract |
| `scripts/gtk-laf-check/` | minimal Swing reproducer + runner for the GTK defect |
| `docs/gtk-laf-failure.md` | full investigation: commands, outputs, conclusions |

## Notes

- If `scripts/install.sh` reports a SHA-256 mismatch, JetBrains replaced the artifact
  upstream. Verify the new build before updating `SHA256` in the script.
- Heap is capped at `-Xmx1024m` in `~/idea/bin/idea64.vmoptions` by `install.sh`
  (idempotent, keeps a `*.bak-YYYYMMDD` copy). The shipped default is 2048 MB, too much
  for a phone that shares RAM with everything else. Raise it if you have headroom:
  `-Xmx1536m` is a reasonable next step on a 8 GB device.
- The JBR failure is **not fixed**, only worked around: it still reproduces with the
  bundled runtime, and `bin/idea` simply never uses it. If a later JBR release works in
  your proot, set `IDEA_JDK=~/idea/jbr` and drop the workaround.
- **Trade-off of the workaround:** JCEF (the embedded Chromium used for Markdown preview
  and other web views) ships its natives with the bundled runtime, so it stays disabled
  on a system JDK. The editor, builds, debugger and terminal are unaffected. If you need
  the embedded browser more than the GTK look-and-feel, run on the bundled JBR — on a
  setup where its GTK initialisation works.
- No binaries are redistributed here. IntelliJ IDEA is JetBrains software under its own
  licence; the installer downloads it directly from JetBrains.
- **`bin/idea-web --stop` never uses `pgrep -f`.** A pattern like `websockify .*:6080`
  also matches the shell whose command line contains that text, so the first version
  killed its own caller. It uses a pidfile plus a `/proc/<pid>/cmdline` check instead,
  which cannot self-match. The same trap applies to any "is it running?" check.
- The VNC password is generated once into `~/.secrets/idea-vnc.pass` (mode 600) and the
  browser link embeds it for one-tap connect. On a shared machine, remove `&password=…`
  from the URL and type it instead.

## Licence

MIT — see [LICENSE](LICENSE). Applies to the scripts and documentation in this
repository only.
