#!/usr/bin/env bash
# Download, verify and extract the IntelliJ IDEA linuxARM64 build.
#
#   IDEA_HOME  installation directory   (default: ~/idea)
#   STAGE      download directory       (default: ${TMPDIR:-/tmp}/intellij-download)
#
# Pinned build: 2025.3 (IU-253.28294.334). If the SHA-256 check fails, JetBrains has
# replaced the artifact upstream: verify the new build, then update VERSION/SHA256.
trap '' 36
set -euo pipefail

VERSION="2025.3"
SHA256="07c83a9d219fa8945b6accb7f3284658553e5c812053a97621b8f84bc031e57c"
URL="https://download.jetbrains.com/idea/idea-${VERSION}-aarch64.tar.gz"

IDEA_HOME="${IDEA_HOME:-$HOME/idea}"
STAGE="${STAGE:-${TMPDIR:-/tmp}/intellij-download}"

case "$(uname -m)" in
  aarch64 | arm64) ;;
  *)
    echo "error: this build is linuxARM64, host is $(uname -m)" >&2
    exit 1
    ;;
esac

mkdir -p "$STAGE"
TARBALL="$STAGE/$(basename "$URL")"

if [ ! -f "$TARBALL" ]; then
  echo "downloading $URL"
  curl -fL --retry 3 --retry-delay 2 -o "$TARBALL.part" "$URL"
  mv "$TARBALL.part" "$TARBALL"
else
  echo "using existing download $TARBALL"
fi

echo "verifying SHA-256"
echo "$SHA256  $TARBALL" | sha256sum -c -

# Fail closed unless the archive has exactly one top-level directory.
#
# `head -1` closes the pipe early, so tar is killed by SIGPIPE and exits 141.
# Under `set -o pipefail` that would abort the whole script right here, after the
# download succeeded and before anything is extracted — a silent no-op install.
# Disable pipefail for this one probe only.
set +o pipefail
TOP="$(tar -tzf "$TARBALL" 2>/dev/null | head -1 | cut -d/ -f1)"
set -o pipefail
if [ -z "$TOP" ] || [ "$TOP" = "." ] || [ "$TOP" = ".." ]; then
  echo "error: unexpected archive layout (top-level entry: '$TOP')" >&2
  exit 1
fi
echo "archive top-level directory: $TOP"

mkdir -p "$IDEA_HOME"
echo "extracting to $IDEA_HOME"
tar -xzf "$TARBALL" -C "$IDEA_HOME" --strip-components=1

# Cap the JVM for phone-class RAM. The shipped default (-Xmx2048m) competes with
# everything else on the device. Idempotent: only rewrites if the cap is absent,
# and keeps a timestamped backup of the original.
VMOPTS="$IDEA_HOME/bin/idea64.vmoptions"
if [ -f "$VMOPTS" ] && ! grep -qx -- '-Xmx1024m' "$VMOPTS"; then
  cp -p "$VMOPTS" "$VMOPTS.bak-$(date +%Y%m%d)"
  tmp="$VMOPTS.tmp.$$"
  sed -e 's/^-Xmx.*/-Xmx1024m/' \
      -e 's/^-XX:ReservedCodeCacheSize=.*/-XX:ReservedCodeCacheSize=256m/' \
      "$VMOPTS" > "$tmp"
  grep -q '^-Xmx' "$tmp" || echo '-Xmx1024m' >> "$tmp"
  grep -q '^-XX:MaxMetaspaceSize=' "$tmp" || echo '-XX:MaxMetaspaceSize=512m' >> "$tmp"
  chmod 644 "$tmp"
  mv "$tmp" "$VMOPTS"
  echo "heap capped: -Xmx1024m (backup $VMOPTS.bak-$(date +%Y%m%d))"
fi

echo "installed: $IDEA_HOME"
echo "launch:    $(cd "$(dirname "$0")/.." && pwd)/bin/idea"
