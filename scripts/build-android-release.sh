#!/usr/bin/env bash
set -Eeuo pipefail

# One-command MAAM ID Android release builder.
# Keystore and passwords stay outside the repository.
#
# Environment variables (see README.md for details):
#   ANDROID_HOME / ANDROID_SDK_ROOT  Android SDK path
#   ANDROID_NDK_HOME / NDK_HOME      Android NDK path (default: newest under $ANDROID_HOME/ndk)
#   JAVA_HOME                        JDK 17 installation
#   ANDROID_BUILD_TOOLS              build-tools version (default: newest installed)
#   GOROOT / PATH                    Go toolchain for mobile-sing-box
#   MAAM_ANDROID_TARGET              Rust target to build (default: aarch64)
#   MAAM_GRADLE_HEAP                 Gradle daemon heap (default: 1536m)
#   MAAM_KEYSTORE                    keystore path (default: ~/.maam-id/maam-id-release.keystore)
#   MAAM_KEY_ALIAS                   key alias (default: maam-id)
#   MAAM_KEY_PASSWORD                keystore + key password (avoids the prompt)
#   MAAM_PUBLISH                     y/N upload to GitHub Release (avoids the prompt)
#   MAAM_RELEASE_TAG                 release tag (default: v<version>-id.1)
#   MAAM_RELEASE_CLOBBER             1 = overwrite existing release assets
#   MAAM_RELEASE_REPO                GitHub repo (default: prototypeall850-creator/maam-id)

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\n\033[1;33mWARN: %s\033[0m\n' "$*" >&2; }
die() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# Keystore, temp files and prompts must not end up readable by other users.
umask 077

log "Menyiapkan toolchain Android"

TARGET="${MAAM_ANDROID_TARGET:-aarch64}"

case "$TARGET" in
  aarch64) default_singbox_abi="arm64-v8a" ;;
  armv7) default_singbox_abi="armeabi-v7a" ;;
  x86_64) default_singbox_abi="x86_64" ;;
  i686) default_singbox_abi="x86" ;;
  *) default_singbox_abi="" ;;
esac
if [[ -n "$default_singbox_abi" && -z "${MAAM_SINGBOX_ABIS:-}" ]]; then
  export MAAM_SINGBOX_ABIS="$default_singbox_abi"
fi

if [[ -n "${JAVA_HOME:-}" ]]; then
  export PATH="$JAVA_HOME/bin:$PATH"
fi

if [[ -z "${ANDROID_HOME:-}" ]]; then
  for candidate in "${ANDROID_SDK_ROOT:-}" "$HOME/Android/Sdk" "$HOME/Library/Android/sdk"; do
    if [[ -n "$candidate" && -d "$candidate" ]]; then
      ANDROID_HOME="$candidate"
      break
    fi
  done
fi
[[ -n "${ANDROID_HOME:-}" && -d "$ANDROID_HOME" ]] ||
  die "Android SDK tidak ditemukan. Set ANDROID_HOME (atau ANDROID_SDK_ROOT)."
export ANDROID_HOME
export ANDROID_SDK_ROOT="$ANDROID_HOME"

export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$HOME/.cargo/bin:$PATH"

# The account-session plugin shells out to mobile-sing-box/build.sh, which needs
# Go. Add the usual install locations before checking, otherwise the failure
# only shows up minutes later inside Gradle.
if ! command -v go >/dev/null; then
  for candidate in "$HOME/tools/go/bin" "$HOME/go/bin" /usr/local/go/bin /usr/lib/go/bin; do
    if [[ -x "$candidate/go" ]]; then
      PATH="$candidate:$PATH"
      break
    fi
  done
fi

command -v node >/dev/null || die "Node.js tidak ditemukan"
command -v npm >/dev/null || die "npm tidak ditemukan"
command -v cargo >/dev/null || die "Rust/Cargo tidak ditemukan"
command -v go >/dev/null || die "Go tidak ditemukan (dibutuhkan untuk mobile-sing-box). Set GOROOT/PATH."
command -v java >/dev/null || die "Java tidak ditemukan. Set JAVA_HOME ke JDK 17."
command -v keytool >/dev/null || die "keytool tidak ditemukan. Set JAVA_HOME ke JDK 17."

# Pick the highest installed version. `sort -V` is not portable to older macOS,
# and plain lexicographic sort ranks 9.0.0 above 36.0.0, so let node compare.
latest_version_dir() {
  local dir="$1"
  [[ -d "$dir" ]] || return 0
  node -e '
    const fs = require("fs");
    const path = require("path");
    const dir = process.argv[1];
    const cmp = (a, b) => {
      const pa = a.split(/[.\-_]/), pb = b.split(/[.\-_]/);
      for (let i = 0; i < Math.max(pa.length, pb.length); i += 1) {
        const na = Number(pa[i] ?? 0), nb = Number(pb[i] ?? 0);
        if (Number.isNaN(na) || Number.isNaN(nb)) {
          const sa = pa[i] ?? "", sb = pb[i] ?? "";
          if (sa !== sb) return sa < sb ? -1 : 1;
        } else if (na !== nb) {
          return na < nb ? -1 : 1;
        }
      }
      return 0;
    };
    const entries = fs.readdirSync(dir, { withFileTypes: true }).filter((e) => e.isDirectory()).map((e) => e.name);
    entries.sort(cmp);
    if (entries.length) process.stdout.write(path.join(dir, entries[entries.length - 1]));
  ' "$dir"
}

if [[ -z "${NDK_HOME:-${ANDROID_NDK_HOME:-}}" ]]; then
  NDK_HOME="$(latest_version_dir "$ANDROID_HOME/ndk")"
fi
[[ -n "${NDK_HOME:-}" ]] || NDK_HOME="${ANDROID_NDK_HOME:-}"
[[ -n "${NDK_HOME:-}" && -d "$NDK_HOME" ]] ||
  die "Android NDK tidak ditemukan. Set NDK_HOME (atau ANDROID_NDK_HOME)."
export NDK_HOME
export ANDROID_NDK_HOME="$NDK_HOME"

if [[ -n "${ANDROID_BUILD_TOOLS:-}" ]]; then
  BUILD_TOOLS="$ANDROID_HOME/build-tools/$ANDROID_BUILD_TOOLS"
else
  BUILD_TOOLS="$(latest_version_dir "$ANDROID_HOME/build-tools")"
fi
[[ -x "$BUILD_TOOLS/apksigner" ]] || die "apksigner tidak ditemukan di ${BUILD_TOOLS:-$ANDROID_HOME/build-tools}. Set ANDROID_BUILD_TOOLS."
[[ -x "$BUILD_TOOLS/zipalign" ]] || die "zipalign tidak ditemukan di ${BUILD_TOOLS:-$ANDROID_HOME/build-tools}. Set ANDROID_BUILD_TOOLS."

# Gradle honouring GRADLE_OPTS -Xmx only covers the launcher JVM. The daemon
# (which runs Kotlin/R8 and is the memory hog) reads org.gradle.jvmargs, so it
# must be overridden explicitly, otherwise gradle.properties keeps it at 2048m.
# Keep any user-provided GRADLE_OPTS but always pin the daemon heap.
GRADLE_HEAP="${MAAM_GRADLE_HEAP:-1536m}"
if [[ "${GRADLE_OPTS:-}" != *"org.gradle.jvmargs"* ]]; then
  export GRADLE_OPTS="${GRADLE_OPTS:-} -Dorg.gradle.jvmargs=\"-Xmx${GRADLE_HEAP} -Dfile.encoding=UTF-8\""
fi
if [[ "${GRADLE_OPTS:-}" != *"org.gradle.workers.max"* ]]; then
  export GRADLE_OPTS="$GRADLE_OPTS -Dorg.gradle.workers.max=1"
fi
if [[ "${GRADLE_OPTS:-}" != *"org.gradle.daemon"* ]]; then
  export GRADLE_OPTS="$GRADLE_OPTS -Dorg.gradle.daemon=false"
fi
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-1}"

APP_VERSION="$(node -e 'const fs=require("fs");const c=JSON.parse(fs.readFileSync("src-tauri/tauri.conf.json","utf8"));process.stdout.write(String(c.version||""))')"
[[ -n "$APP_VERSION" ]] || die "Versi kosong di src-tauri/tauri.conf.json"

log "Menyiapkan keystore release"

KEYSTORE="${MAAM_KEYSTORE:-$HOME/.maam-id/maam-id-release.keystore}"
KEY_ALIAS="${MAAM_KEY_ALIAS:-maam-id}"
KEYSTORE_DIR="$(dirname "$KEYSTORE")"
if [[ ! -d "$KEYSTORE_DIR" ]]; then
  mkdir -p "$KEYSTORE_DIR"
  chmod 700 "$KEYSTORE_DIR"
fi

if [[ ! -f "$KEYSTORE" ]]; then
  STOREPASS="${MAAM_KEY_PASSWORD:-}"
  if [[ -z "$STOREPASS" ]]; then
    [[ -t 0 ]] || die "Keystore belum ada dan MAAM_KEY_PASSWORD kosong. Set MAAM_KEY_PASSWORD atau jalankan secara interaktif."
    read -r -s -p "Buat password keystore MAAM ID: " STOREPASS || die "Input dibatalkan"
    printf '\n'
    STOREPASS_CONFIRM=""
    read -r -s -p "Ulangi password: " STOREPASS_CONFIRM || die "Input dibatalkan"
    printf '\n'
    [[ -n "$STOREPASS" && "$STOREPASS" == "$STOREPASS_CONFIRM" ]] || die "Password tidak sama atau kosong"
  fi
  log "Membuat keystore baru: $KEYSTORE"
  MAAM_KEYTOOL_PASS="$STOREPASS" keytool -genkeypair -v \
    -keystore "$KEYSTORE" \
    -alias "$KEY_ALIAS" \
    -keyalg RSA -keysize 2048 -validity 10000 \
    -storepass:env MAAM_KEYTOOL_PASS -keypass:env MAAM_KEYTOOL_PASS \
    -dname "CN=MAAM ID, OU=MAAM ID, O=MAAM ID, L=Jakarta, ST=DKI Jakarta, C=ID" >/dev/null
  unset MAAM_KEYTOOL_PASS STOREPASS STOREPASS_CONFIRM
else
  [[ -f "$KEYSTORE" ]] && chmod 600 "$KEYSTORE" 2>/dev/null || true
fi

KEY_PASS="${MAAM_KEY_PASSWORD:-}"
if [[ -z "$KEY_PASS" ]]; then
  [[ -t 0 ]] || die "MAAM_KEY_PASSWORD kosong. Set MAAM_KEY_PASSWORD atau jalankan secara interaktif."
  read -r -s -p "Password keystore ($KEYSTORE): " KEY_PASS || die "Input dibatalkan"
  printf '\n'
fi
[[ -n "$KEY_PASS" ]] || die "Password keystore kosong"

log "Memastikan dependency Node.js"
if [[ ! -d node_modules ]]; then
  npm ci
fi

log "Memeriksa frontend"
npm run i18n:check
npm run build

log "Menyiapkan project Android"
if [[ ! -x src-tauri/gen/android/gradlew ]]; then
  npm run tauri -- android init --ci --skip-targets-install
fi

# Sets the launcher label from tauri.conf.json and pins compileSdk/targetSdk.
node scripts/sync-android-resources.mjs

log "Build release Android $TARGET"
# arm64 is the correct first release target for modern Android phones and
# avoids the memory cost of compiling four ABIs at once.
npm run tauri -- android build --apk --ci --target "$TARGET"

log "Memilih APK hasil build"

APK_ROOT="src-tauri/gen/android/app/build/outputs/apk"
[[ -d "$APK_ROOT" ]] || die "Direktori output APK tidak ditemukan: $APK_ROOT"

# Only release outputs are signed. A debug APK must never be picked up here:
# it is debuggable and enables cleartext traffic.
UNSIGNED_APK=""
while IFS= read -r candidate; do
  [[ -f "$candidate" ]] || continue
  if [[ -z "$UNSIGNED_APK" || "$candidate" -nt "$UNSIGNED_APK" ]]; then
    UNSIGNED_APK="$candidate"
  fi
done < <(find "$APK_ROOT" -type f -path '*/release/*-unsigned.apk' 2>/dev/null)
[[ -n "$UNSIGNED_APK" ]] ||
  die "APK release unsigned tidak ditemukan di $APK_ROOT/*/release/. Build gagal atau output sudah terhapus."

BADGING=""
[[ -x "$BUILD_TOOLS/aapt2" ]] ||
  die "aapt2 tidak ditemukan di $BUILD_TOOLS; dibutuhkan untuk memverifikasi versi APK."
BADGING="$("$BUILD_TOOLS/aapt2" dump badging "$UNSIGNED_APK" 2>/dev/null || true)"
[[ -n "$BADGING" ]] || die "Gagal membaca badging APK: $UNSIGNED_APK"
if grep -q "application-debuggable" <<<"$BADGING"; then
  die "APK yang ditemukan adalah build debug ($UNSIGNED_APK). Hapus output debug lalu build ulang."
fi

# tauri.properties (which feeds versionCode) lives in the gitignored
# src-tauri/gen tree and is not rewritten on every build, so a stale value
# silently ships a release with the old version code. Verify instead of trust.
EXPECTED_CODE="$(node -e '
  const [major, minor, patch] = process.argv[1].split(".").map((n) => Number(n) || 0);
  process.stdout.write(String(major * 1000000 + minor * 1000 + patch));
' "$APP_VERSION")"
APK_VERSION_NAME="$(grep -m1 -o "versionName='[^']*'" <<<"$BADGING" | sed "s/versionName='//; s/'$//")"
APK_VERSION_CODE="$(grep -m1 -o "versionCode='[^']*'" <<<"$BADGING" | sed "s/versionCode='//; s/'$//")"
[[ "$APK_VERSION_NAME" == "$APP_VERSION" ]] ||
  die "versionName APK '$APK_VERSION_NAME' tidak cocok dengan tauri.conf.json '$APP_VERSION'. Hapus src-tauri/gen/android lalu build ulang."
[[ "$APK_VERSION_CODE" == "$EXPECTED_CODE" ]] ||
  die "versionCode APK '$APK_VERSION_CODE' tidak cocok dengan '$EXPECTED_CODE' untuk versi $APP_VERSION. Hapus src-tauri/gen/android/app/tauri.properties lalu build ulang."
log "Versi APK terverifikasi: $APK_VERSION_NAME (versionCode $APK_VERSION_CODE)"

NATIVE_CODES="$(grep -m1 '^native-code:' <<<"$BADGING" | sed "s/^native-code: //; s/'//g" || true)"
ABI_COUNT="$(wc -w <<<"$NATIVE_CODES" | tr -d ' ')"
case "$ABI_COUNT" in
  0) ABI_SLUG="$TARGET" ;;
  1) [[ "$NATIVE_CODES" == "arm64-v8a" ]] && ABI_SLUG="arm64" || ABI_SLUG="$NATIVE_CODES" ;;
  *) ABI_SLUG="universal" ;;
esac

SIGNED_APK="$ROOT_DIR/MAAM-ID-${APP_VERSION}-${ABI_SLUG}-release.apk"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/maam-id-release.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
ALIGNED_APK="$WORK_DIR/aligned.apk"
# Sign into the work dir first: a failed signing must not destroy the previous
# release APK that is already sitting in the repo root.
STAGED_APK="$WORK_DIR/signed.apk"

log "Menandatangani APK ($UNSIGNED_APK)"
"$BUILD_TOOLS/zipalign" -P 16 -f 4 "$UNSIGNED_APK" "$ALIGNED_APK"
# Pass the password via the environment so it never shows up in `ps`.
export MAAM_APKSIGNER_PASS="$KEY_PASS"
"$BUILD_TOOLS/apksigner" sign \
  --ks "$KEYSTORE" \
  --ks-key-alias "$KEY_ALIAS" \
  --ks-pass env:MAAM_APKSIGNER_PASS \
  --key-pass env:MAAM_APKSIGNER_PASS \
  --v1-signing-enabled true \
  --v2-signing-enabled true \
  --v3-signing-enabled true \
  --out "$STAGED_APK" \
  "$ALIGNED_APK"
unset MAAM_APKSIGNER_PASS KEY_PASS

log "Memverifikasi APK"
# --min-sdk-version 23 makes apksigner actually verify the v1 signature;
# without it v1 is skipped because the manifest minSdk is 24.
VERIFY_OUT="$("$BUILD_TOOLS/apksigner" verify --min-sdk-version 23 --verbose "$STAGED_APK" 2>&1)" ||
  { printf '%s\n' "$VERIFY_OUT" >&2; die "Verifikasi tanda tangan APK gagal"; }
# apksigner emits one warning per AndroidX entry; keep the log readable.
printf '%s\n' "$VERIFY_OUT" | grep -v -e '^WARNING: META-INF/' -e 'not protected by signature' || true
grep -q 'Verified using v2 scheme (APK Signature Scheme v2): true' <<<"$VERIFY_OUT" ||
  die "APK tidak memiliki tanda tangan v2"
grep -q 'Verified using v3 scheme (APK Signature Scheme v3): true' <<<"$VERIFY_OUT" ||
  die "APK tidak memiliki tanda tangan v3"

# Only publish the artifact after the signature checks pass.
mv -f "$STAGED_APK" "$SIGNED_APK"
# apksigner also emits a v4 .idsig next to --out; keep it beside the APK.
if [[ -f "$STAGED_APK.idsig" ]]; then
  mv -f "$STAGED_APK.idsig" "$SIGNED_APK.idsig"
fi
chmod 644 "$SIGNED_APK"
[[ -f "$SIGNED_APK.idsig" ]] && chmod 644 "$SIGNED_APK.idsig"
if command -v sha256sum >/dev/null; then
  sha256sum "$SIGNED_APK"
else
  shasum -a 256 "$SIGNED_APK"
fi
ls -lh "$SIGNED_APK"

PUBLISH="${MAAM_PUBLISH:-}"
if [[ -z "$PUBLISH" ]]; then
  if [[ -t 0 ]]; then
    read -r -p "Upload ke GitHub Release sekarang? [y/N] " PUBLISH || die "Input dibatalkan"
  else
    PUBLISH="n"
    warn "stdin bukan TTY dan MAAM_PUBLISH kosong; upload dilewati."
  fi
fi

if [[ "$PUBLISH" =~ ^([yY]|[yY][eE][sS])$ ]]; then
  command -v gh >/dev/null || die "GitHub CLI (gh) tidak ditemukan"
  gh auth status >/dev/null 2>&1 || die "Belum login GitHub. Jalankan: gh auth login"
  REPO="${MAAM_RELEASE_REPO:-prototypeall850-creator/maam-id}"
  TAG="${MAAM_RELEASE_TAG:-v${APP_VERSION}-id.1}"
  if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
    if [[ "${MAAM_RELEASE_CLOBBER:-}" == "1" ]]; then
      warn "Menimpa aset release $TAG (MAAM_RELEASE_CLOBBER=1)"
      gh release upload "$TAG" "$SIGNED_APK" --repo "$REPO" --clobber
    else
      # Refuse to silently replace an already published build; version bumps
      # must be explicit.
      gh release upload "$TAG" "$SIGNED_APK" --repo "$REPO"
    fi
  else
    gh release create "$TAG" "$SIGNED_APK" \
      --repo "$REPO" \
      --title "MAAM ID $TAG" \
      --notes "Rilis Android MAAM ID berbahasa Indonesia. Provider aktif: Muse, Hark, Cue, Dot. Preset zona waktu: Tokyo, Singapore, New York, Los Angeles, London."
  fi
  printf '\nRelease: https://github.com/%s/releases/tag/%s\n' "$REPO" "$TAG"
fi

printf '\n\033[1;32mSELESAI\033[0m\nAPK: %s\n' "$SIGNED_APK"
