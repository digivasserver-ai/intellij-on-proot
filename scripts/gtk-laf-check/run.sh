#!/usr/bin/env bash
# Compare the GTK look-and-feel across JVMs.
#
#   ./run.sh                 # bundled JBR + first system JDK 21/17 found
#   ./run.sh /path/to/jvm    # test specific JVM(s)
#
# Needs a running X display: DISPLAY=:99 by default (see bin/idea for Xvfb).
#
# Note: the JVM under test only needs `java`. The class is compiled once with any
# `javac` found on the box, because some distributions ship a JRE-only package
# (openSUSE's java-21-openjdk has no javac; java-21-openjdk-devel does).
trap '' 36
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
IDEA_HOME="${IDEA_HOME:-$HOME/idea}"
export DISPLAY="${DISPLAY:-:99}"

# --- collect the JVMs to test -------------------------------------------------
candidates=("$@")
if [ ${#candidates[@]} -eq 0 ]; then
  [ -x "$IDEA_HOME/jbr/bin/java" ] && candidates+=("$IDEA_HOME/jbr")
  for jdk in \
    /usr/lib64/jvm/java-21-openjdk-21 \
    /usr/lib64/jvm/java-21-openjdk \
    /usr/lib/jvm/java-21-openjdk-arm64 \
    /usr/lib/jvm/java-21-openjdk \
    /usr/lib64/jvm/java-17-openjdk-17 \
    /usr/lib/jvm/java-17-openjdk-arm64
  do
    if [ -x "$jdk/bin/java" ]; then
      candidates+=("$jdk")
      break
    fi
  done
fi

if [ ${#candidates[@]} -eq 0 ]; then
  echo "no JVMs found; pass a JVM path as an argument" >&2
  exit 2
fi

# --- find one javac to compile the probe --------------------------------------
JAVAC=""
for jdk in \
  "$IDEA_HOME/jbr" \
  /usr/lib64/jvm/java-21-openjdk-devel \
  /usr/lib64/jvm/java-21-openjdk-21 \
  /usr/lib64/jvm/java-17-openjdk-17 \
  /usr/lib64/jvm/java-17-openjdk \
  /usr/lib/jvm/java-21-openjdk-arm64 \
  /usr/lib/jvm/java-17-openjdk-arm64
do
  if [ -x "$jdk/bin/javac" ]; then JAVAC="$jdk/bin/javac"; break; fi
done
command -v javac >/dev/null 2>&1 && [ -z "$JAVAC" ] && JAVAC="$(command -v javac)"

if [ -z "$JAVAC" ]; then
  echo "error: no javac found; install a JDK (openSUSE: zypper install java-21-openjdk-devel)" >&2
  exit 2
fi

# --- compile once -------------------------------------------------------------
# Target Java 17 so the class also loads on older JVMs in the list: javac 21
# emits class file 65, which a Java 17 runtime rejects with
# UnsupportedClassVersionError. `--release 17` needs javac >= 17, so fall back to
# a plain compile if it is rejected.
out="$(mktemp -d)"
cleanup() { rm -rf "$out"; }
trap cleanup EXIT
if ! "$JAVAC" --release 17 -d "$out" "$HERE/GtkLafTest.java" 2>/dev/null; then
  if ! "$JAVAC" -d "$out" "$HERE/GtkLafTest.java"; then
    echo "error: compile failed with $JAVAC" >&2
    exit 3
  fi
fi
echo "compiled with $JAVAC"
echo

# --- run on each JVM ----------------------------------------------------------
for jdk in "${candidates[@]}"; do
  echo "=== $jdk ==="
  if [ ! -x "$jdk/bin/java" ]; then
    echo "  skip: no bin/java" >&2
    continue
  fi
  timeout 60 "$jdk/bin/java" -Djdk.gtk.version=3 -Djdk.gtk.verbose=true \
    -cp "$out" GtkLafTest 2>&1 | sed 's/^/  /'
  echo
done
