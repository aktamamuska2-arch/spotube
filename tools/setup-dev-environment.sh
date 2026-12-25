#!/usr/bin/env bash
#
# Spotube — dev environment setup (Debian/Ubuntu)
#
# Installs everything needed to build & run Spotube on a real Linux machine:
#   - system packages: build tools + Linux runtime libraries (VLC, WebKitGTK, GTK3, ...)
#   - JDK 21 (Temurin tarball under ~/.local/share/jdk-21 if apt has no 21)
#   - Rust 1.99.1 (pinned: Gobley 0.3.7 breaks with Cargo >= 1.100 build-script output,
#     see the note at the top of .github/workflows/spotube-release-binary.yml)
#   - optional (--android): Android SDK command-line tools + platform 37
#
# Usage:
#   ./tools/setup-dev-environment.sh [--android] [--skip-apt] [--skip-rust]
#
# After it finishes, in a shell where JAVA_HOME is exported:
#   ./gradlew :composeApp:run                  # desktop (JVM) dev run
#   ./gradlew :composeApp:assembleStableDebug  # Android debug APK (needs --android)
#
# NOTE: this cannot work in sandboxes that only allow github.com / npm / pypi egress.
# Gradle (services.gradle.org), Maven Central, Google Maven, apt and rustup all need
# open internet. See ENVIRONMENT.md for the Arena sandbox audit.
set -euo pipefail

SKIP_APT=0
SKIP_RUST=0
WITH_ANDROID=0
for arg in "$@"; do
  case "$arg" in
    --skip-apt) SKIP_APT=1 ;;
    --skip-rust) SKIP_RUST=1 ;;
    --android) WITH_ANDROID=1 ;;
    -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
    *) echo "unknown flag: $arg (try --help)" >&2; exit 2 ;;
  esac
done

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

echo "==> Spotube dev environment setup"
echo "    repo: $REPO_ROOT"

# ---------------------------------------------------------------- OS + apt --
if [ "$SKIP_APT" -eq 0 ]; then
  if [ -r /etc/os-release ]; then
    . /etc/os-release
    case "${ID:-}" in
      debian|ubuntu) ;;
      *) echo "WARNING: distro '${ID:-unknown}' is untested; package names target Debian/Ubuntu." >&2 ;;
    esac
  fi
  echo "==> Installing system packages (build tools + runtime libraries)"
  sudo apt-get update
  # shellcheck disable=SC2086
  sudo apt-get install -y \
    build-essential zlib1g-dev patchelf rpm fuse zstd \
    curl unzip python3 ca-certificates \
    libvlc5 vlc-plugin-base libwebkit2gtk-4.1-0 libgtk-3-0 \
    libasound2 libgl1 libxtst6 libxi6 libxrender1
  # CI also uses: rpm fuse build-essential zlib1g-dev patchelf zstd
  # (needed for packageGraalvmDeb/Rpm/AppImage; plain `:composeApp:run` needs
  #  only the runtime libraries in the second group.)
else
  echo "==> Skipping apt (--skip-apt)"
fi

# -------------------------------------------------------------------- JDK 21 --
java_major() {
  java -version 2>&1 | sed -n 's/.*version "\([0-9]*\).*/\1/p' | head -1
}

if [ "$(java_major)" = "21" ]; then
  echo "==> JDK 21 already present: $(java -version 2>&1 | head -1)"
elif [ "$SKIP_APT" -eq 0 ] && apt-cache show openjdk-21-jdk-headless >/dev/null 2>&1; then
  echo "==> Installing OpenJDK 21 from apt"
  sudo apt-get install -y openjdk-21-jdk-headless
  export JAVA_HOME="$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")"
  echo "    JAVA_HOME=$JAVA_HOME"
else
  echo "==> Downloading Temurin JDK 21 tarball (GitHub release asset)"
  ARCH=$([ "$(uname -m)" = "aarch64" ] && echo aarch64 || echo x64)
  ASSET_URL="$(curl -fsSL "https://api.github.com/repos/adoptium/temurin21-binaries/releases/latest" \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(next(a['browser_download_url'] for a in d['assets'] if 'jdk-${ARCH}_linux_hotspot_' in a['name'] and a['name'].endswith('.tar.gz'))")"
  DEST="$HOME/.local/share/jdk-21"
  mkdir -p "$DEST"
  curl -fsSL "$ASSET_URL" | tar -xz -C "$DEST" --strip-components=1
  export JAVA_HOME="$DEST"
  export PATH="$JAVA_HOME/bin:$PATH"
  echo "    JAVA_HOME=$JAVA_HOME"
  echo "    Add to your shell profile so future shells see it:"
  echo "      export JAVA_HOME=$JAVA_HOME"
  echo "      export PATH=\"\$JAVA_HOME/bin:\$PATH\""
fi

# ---------------------------------------------------------------------- Rust --
if [ "$SKIP_RUST" -eq 0 ]; then
  if ! command -v cargo >/dev/null 2>&1; then
    echo "==> Installing Rust 1.99.1 via rustup"
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
      | sh -s -- -y --default-toolchain 1.99.1 --profile minimal
  elif command -v rustup >/dev/null 2>&1; then
    echo "==> Ensuring Rust 1.99.1 toolchain (Gobley pin)"
    rustup toolchain install 1.99.1
    rustup default 1.99.1
  fi
  # shellcheck disable=SC1091
  [ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"
fi

# --------------------------------------------------------------- Android SDK --
if [ "$WITH_ANDROID" -eq 1 ]; then
  SDK_ROOT="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"
  echo "==> Installing Android SDK command-line tools into $SDK_ROOT"
  mkdir -p "$SDK_ROOT/cmdline-tools"
  curl -fsSL -o /tmp/cmdline-tools.zip \
    https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip
  unzip -qo /tmp/cmdline-tools.zip -d /tmp/cmdline-tools-extract
  rm -rf "$SDK_ROOT/cmdline-tools/latest"
  mv /tmp/cmdline-tools-extract/cmdline-tools "$SDK_ROOT/cmdline-tools/latest"
  export ANDROID_SDK_ROOT="$SDK_ROOT"
  export PATH="$SDK_ROOT/cmdline-tools/latest/bin:$SDK_ROOT/platform-tools:$PATH"
  # compileSdk 37 / minSdk 28 — see gradle/libs.versions.toml
  yes | sdkmanager --licenses >/dev/null || true
  sdkmanager "platform-tools" "platforms;android-37" "build-tools;37.0.0"
  echo "sdk.dir=$SDK_ROOT" > composeApp/local.properties
  echo "    ANDROID_SDK_ROOT=$SDK_ROOT (also written to composeApp/local.properties)"
else
  echo "==> Skipping Android SDK (pass --android to install it)"
fi

# --------------------------------------------------------------- Verification --
echo
echo "==> Verification"
echo "    java : $(java -version 2>&1 | head -1)"
command -v cargo >/dev/null 2>&1 && echo "    cargo: $(cargo --version)" || echo "    cargo: MISSING (Rust library build via Gobley will fail)"
free -h | sed -n '2p' | sed 's/^/    mem  : /'
MEM_MB="$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 0)"
if [ "$MEM_MB" -lt 8192 ]; then
  echo "    WARNING: ${MEM_MB} MB RAM. gradle.properties requests -Xmx6g and a native"
  echo "             (GraalVM) build peaks around ~15 GB. Use the JVM dev run"
  echo "             (:composeApp:run) on this machine, or override heap via"
  echo "             ~/.gradle/gradle.properties (org.gradle.jvmargs=-Xmx2g)."
fi
echo "    gradle: ./gradlew --version (downloads Gradle 9.9.3 on first run)"

echo
echo "==> Done. Next steps:"
echo "    export JAVA_HOME=${JAVA_HOME:-}"
echo "    ./gradlew :composeApp:run                  # desktop dev run (needs a display)"
echo "    ./gradlew :composeApp:assembleStableDebug  # Android debug APK (needs --android)"
echo "    See ENVIRONMENT.md for sandbox/network caveats."
