# MAAM ID

**Multi-Agent Account Manager — edisi Android berbahasa Indonesia**

MAAM ID membantu Anda mengelola beberapa akun AI, memisahkan sesi login,
mengatur proxy dan zona waktu per akun, serta menggabungkan beberapa AI dalam
satu ruang kerja.

Proyek ini dikembangkan dan didistribusikan dari repository mandiri:

> https://github.com/prototypeall850-creator/maam-id

MAAM ID berbasis kode **v0.9.1** dari
[`ldjx7/multi-agent-account-manager`](https://github.com/ldjx7/multi-agent-account-manager).
Atribusi dan lisensi Apache-2.0 tetap dipertahankan di `LICENSE` dan `NOTICE`.

## Fitur utama

- Antarmuka Android dengan Bahasa Indonesia sebagai bahasa utama.
- Manajemen banyak akun dengan sesi WebView yang terisolasi.
- Dukungan akun **Muse, Hark, Cue, dan Dot**.
- Penambahan situs AI custom dan endpoint API yang kompatibel dengan OpenAI.
- Chat langsung dan kolaborasi beberapa akun AI dalam grup.
- Import Cookie dan pengelolaan status login akun.
- Proxy per akun, proxy pool, rotasi node, dan pemeriksaan koneksi.
- VPN Sistem Android (VpnService + TUN sing-box gvisor) dengan pilihan node, IPv6, MTU, dan daftar aplikasi dikecualikan.
- Ambil proxy gratis otomatis (moderasi + tes latency) dan auto-refresh pool tiap 6 jam.
- Pengaturan zona waktu per akun untuk kebutuhan layanan seperti Muse.
- Preset zona waktu: **Tokyo, Singapore, New York, Los Angeles, London**.
- Sinkronisasi terenkripsi melalui self-hosted server, WebDAV, LAN, atau file.
- Tema terang/gelap, notifikasi, suara notifikasi, dan pengaturan tampilan.
- Dukungan lampiran gambar, video, dan dokumen pada chat yang tersedia di Android.

## Provider yang tidak disertakan

Provider berikut sengaja dihapus atau dinonaktifkan dari edisi Indonesia:

- 小豆 · Doubao
- Gemini · Google
- Instinct
- Grok Bot

Fitur komunitas QQ/WeChat/Telegram, sponsor upstream, akun Pro upstream,
official cloud upstream, dan updater upstream juga tidak ditampilkan di build
ini karena tidak relevan dengan distribusi MAAM ID.

Fitur khusus desktop seperti computer use, MCP desktop, browser bridge, tray,
global shortcut, dan kanal IM tidak ikut tampil di APK Android.

## Instalasi Android

Halaman [Releases](https://github.com/prototypeall850-creator/maam-id/releases)
hanya berisi APK Android — tidak ada installer macOS, Windows, atau iOS.

Unduh `MAAM-ID-<versi>-arm64-release.apk`, lalu buka file APK di perangkat
Android dan izinkan instalasi dari sumber yang dipilih jika diminta.

APK release bersifat `arm64-v8a` (perangkat Android 64-bit modern). Untuk
perangkat armv7 atau emulator x86_64, build sendiri dengan
`MAAM_ANDROID_TARGET=armv7` atau `MAAM_ANDROID_TARGET=x86_64`.

## Build dari source

### Prasyarat

- Node.js 22 atau lebih baru
- Rust stable dengan target Android
- Go 1.25 atau lebih baru
- JDK 17
- Android SDK platform 36
- Android NDK 28.2.13676358

Tambahkan target Rust Android:

```bash
rustup target add \
  aarch64-linux-android \
  armv7-linux-androideabi \
  i686-linux-android \
  x86_64-linux-android
```

Build APK:

```bash
npm ci
npm run build
npm run tauri -- android init --ci --skip-targets-install
npm run tauri -- android build --apk --ci
```

Atau gunakan script sekali jalan yang juga membuat keystore, menandatangani,
memverifikasi, dan menawarkan upload ke GitHub Release:

```bash
chmod +x scripts/build-android-release.sh
./scripts/build-android-release.sh
```

Keystore disimpan di `~/.maam-id/` dan tidak masuk repository.

Script tersebut membaca variabel environment berikut (semua opsional; tanpa
variabel ini script berjalan interaktif):

| Variabel | Default | Fungsi |
|---|---|---|
| `ANDROID_HOME` | `$HOME/Android/Sdk` | Lokasi Android SDK |
| `NDK_HOME` | NDK terbaru di `$ANDROID_HOME/ndk` | Lokasi Android NDK |
| `JAVA_HOME` | `java` di `PATH` | JDK 17 untuk Gradle dan keytool |
| `ANDROID_BUILD_TOOLS` | build-tools terbaru | Versi `zipalign`/`apksigner` |
| `MAAM_ANDROID_TARGET` | `aarch64` | Target Rust yang dibangun |
| `MAAM_GRADLE_HEAP` | `1536m` | Heap JVM Gradle (turunkan bila OOM) |
| `MAAM_KEYSTORE` | `~/.maam-id/maam-id-release.keystore` | Lokasi keystore |
| `MAAM_KEY_ALIAS` | `maam-id` | Alias key di keystore |
| `MAAM_KEY_PASSWORD` | *(prompt)* | Password keystore + key |
| `MAAM_PUBLISH` | *(prompt)* | `y` untuk upload, `n` untuk melewati |
| `MAAM_RELEASE_TAG` | `v<versi>-id.1` | Tag GitHub Release |
| `MAAM_RELEASE_REPO` | `prototypeall850-creator/maam-id` | Repo tujuan rilis |
| `MAAM_RELEASE_CLOBBER` | *(kosong)* | `1` untuk menimpa aset rilis yang sudah ada |

Contoh build non-interaktif (CI/headless):

```bash
MAAM_KEY_PASSWORD=... MAAM_PUBLISH=n ./scripts/build-android-release.sh
```

Nama file APK dan tag rilis diturunkan dari `version` di
`src-tauri/tauri.conf.json`, jadi naikkan versi di sana sebelum merilis build
baru. Tanpa `MAAM_RELEASE_CLOBBER=1`, script menolak menimpa aset rilis yang
sudah ada.

APK hasil build berada di:

```text
src-tauri/gen/android/app/build/outputs/apk/
```

Workflow `.github/workflows/release.yml` juga Android-only: `push` tag `v*`
(atau `workflow_dispatch` dengan *Publish Release*) membangun APK arm64,
menandatanganinya, lalu mengunggah `MAAM-ID-<versi>-arm64-release.apk` ke
GitHub Release dengan judul "MAAM ID <tag>". Tag harus cocok dengan `version`
di `src-tauri/tauri.conf.json`, selain itu job publish berhenti.

Build release memerlukan keystore Android milik pengembang. Jangan commit
keystore, password, atau kredensial signing ke repository.

## Struktur proyek

| Direktori | Isi |
|---|---|
| `src/` | UI, tema, locale, dan logika frontend |
| `src/locales/` | Bahasa Inggris dan Bahasa Indonesia |
| `src-tauri/src/` | Backend Rust dan integrasi provider |
| `src-tauri/plugins/` | Plugin native Android |
| `src-tauri/mobile-sing-box/` | Sidecar proxy Android |
| `public/` | Logo, suara, dan aset aplikasi |

## Kontribusi

Issue dan pull request yang berkaitan dengan Android, Bahasa Indonesia,
perbaikan provider, keamanan, dan stabilitas sangat diterima. Silakan gunakan
repository ini sebagai sumber utama pengembangan MAAM ID.

## Lisensi dan atribusi

MAAM ID menggunakan lisensi **Apache License 2.0**. Lihat:

- [`LICENSE`](LICENSE)
- [`NOTICE`](NOTICE)

MAAM ID adalah distribusi dan pengembangan mandiri, namun tetap memberikan
atribusi kepada proyek sumber sesuai kewajiban lisensinya.
