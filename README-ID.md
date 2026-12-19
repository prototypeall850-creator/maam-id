# MAAM ID (Indonesian build)

Build Bahasa Indonesia dari [ldjx7/multi-agent-account-manager](https://github.com/ldjx7/multi-agent-account-manager) **v0.9.1** (Apache-2.0), fokus **Android**.

```text
Upstream v0.9.1
  + src/locales/id.ts               (adaptasi dari fork aryarifki/MAAM)
  + wiring locale "id" di src/i18n.ts (default: Bahasa Indonesia)
  + BACKEND_EXACT_ID + BACKEND_PATTERN_RULES_ID
  + scripts/i18n-report.mjs         (laporan coverage + worklist)
  + rename app -> "MAAM ID", id.maam.accountmanager
```

## Status terjemahan

Coverage saat ini (baseline upstream v0.9.1):

| Bagian | Coverage |
|---|---|
| UI (`src/locales/id.ts` vs `en.ts`) | **1796/1796 (100%)** |
| Backend (`BACKEND_EXACT_ID` vs `BACKEND_EXACT_EN`) | **310/310 (100%)** |
| Placeholder mismatch (`{0}`, `{1}`, ...) | **0** |
| Key obsolete dari fork (dipertahankan, tidak dipakai upstream) | 86 |

`npm run i18n:check` sudah lolos (exit 0).

Jalankan:

```bash
node scripts/i18n-report.mjs
# atau
npm run i18n:report
```

Hasil worklist ditulis ke `i18n-worklist/` (sudah di-gitignore, dibuat ulang tiap kali script jalan):

| File | Isi |
|---|---|
| `ui-missing.tsv` | key UI (`src/locales/en.ts`) yang belum ada di `id.ts` — kolom `key`, `en` |
| `backend-missing.tsv` | entri `BACKEND_EXACT_EN` yang belum ada di `BACKEND_EXACT_ID` |
| `placeholder-mismatches.tsv` | terjemahan yang placeholder `{0}`-nya beda dari English |
| `ui-obsolete.tsv` | key lama di `id.ts` yang sudah tidak ada di upstream |
| `summary.json` | ringkasan coverage |

`npm run i18n:check` akan exit 1 kalau masih ada yang missing / mismatch (cocok untuk CI setelah coverage 100%).

### Cara nambah terjemahan

1. Buka `i18n-worklist/ui-missing.tsv`, terjemahkan kolom `en` ke Bahasa Indonesia.
2. Tambahkan pasangan `"<key China>": "<hasil terjemahan>"` ke `src/locales/id.ts`
   (key = kolom pertama, HARUS sama persis, termasuk placeholder `{0}`).
3. Untuk pesan error/notif dari Rust, tambahkan ke `BACKEND_EXACT_ID` di `src/i18n.ts`.
4. Jalankan ulang `npm run i18n:report` dan `npm run build`.

Catatan: key terjemahan berbentuk teks China. Kalau upstream mengganti kalimat,
key-nya berubah. Karena lookup `id` fallback ke English dulu (bukan China), UI
tetap aman — tinggal lihat `ui-missing.tsv` setelah update upstream.

## Penyesuaian edisi Indonesia

Fitur baru di versi ini:

- **VPN Sistem Android**: tombol Connect/Disconnect di *设置 → 网络与诊断*
  memakai `VpnService` + inbound TUN sing-box (gvisor). Traffic seluruh
  perangkat dibelokkan ke node terpilih; akun yang tidak punya proxy sendiri
  otomatis memakai node VPN yang sama lewat inbound `mixed` lokal.
  Bisa memilih node dari proxy pool / subscription / manual URL, IPv6
  dual-stack, MTU, dan daftar aplikasi yang dikecualikan dari VPN.
- **Ambil Proxy Gratis**: di modal proxy pool (tab *手动节点*) ada tombol untuk
  mengambil dan menguji proxy gratis dari sumber publik (proxifly, TheSpeedX,
  monosans). Proxy yang hidup bisa dimasukkan ke daftar manual dan pool bisa
  diset untuk auto-refresh tiap 6 jam.
- **Proxy lebih stabil**: timeout handshake/connect, perbaikan health check
  `{rand}`, watchdog sing-box Android/desktop, fail-closed saat pool belum siap,
  cleanup listener, dan transaksi settings dengan rollback.

Fitur yang bergantung pada layanan China/upstream dinonaktifkan di build ini:

- Provider bawaan dihapus: **小豆 · Doubao**, **Gemini · Google**, **Instinct**, **Grok Bot**.
  Provider tersisa: Muse, Hark, Cue, Dot, situs custom, dan API.
- **Komunitas** (QQ/WeChat/Telegram), **Token 赞助**, **akun login/Pro**, dan
  **updater upstream** disembunyikan dari UI; auto-check update dimatikan.
- **Sinkronisasi resmi (official cloud)** tidak dipakai; sinkronisasi tetap lewat
  self-hosted, WebDAV, LAN, atau file.
- Fitur khusus desktop (computer use, MCP, IM channel, tray, global shortcut,
  browser bridge, dll.) memang tidak aktif di Android.
- Preset zona waktu dipertahankan (Tokyo, Singapore, New York, Los Angeles, London)
  untuk kebutuhan Muse video generation.
- Atribusi Apache-2.0 tetap ada di `LICENSE`, `NOTICE`, dan README.

## Build

Prasyarat:
- Node.js 22+
- Rust stable
- Go 1.25+ (build sidecar `sing-box` Android)
- JDK 17, Android SDK platform 36, Android NDK (lihat `.github/workflows/release.yml`)
- `rustup target add aarch64-linux-android armv7-linux-androideabi i686-linux-android x86_64-linux-android` (sesuai target yang dipilih)

```bash
npm ci
npm run i18n:check && npm run build          # cek frontend (tsc + vite)
npm run tauri -- android init --ci --skip-targets-install
node scripts/sync-android-resources.mjs
NDK_HOME="$HOME/Android/Sdk/ndk/28.2.13676358" \
  npm run tauri -- android build --apk --ci --target aarch64
```

Catatan: engine sing-box Android (`libdiehao_sing_box.so`) **tidak diunduh**
lewat `scripts/fetch-sing-box.mjs`; Gradle (`BuildSingBox`) mengompilasinya
dari `src-tauri/mobile-sing-box` dengan Go + NDK (tag `with_gvisor` untuk TUN
VPN). `scripts/fetch-sing-box.mjs` hanya untuk sidecar desktop (macOS, Windows,
Linux): `node scripts/fetch-sing-box.mjs`.

Untuk build satu ABI saja (lebih cepat/kecil), set `MAAM_SINGBOX_ABIS`:
`arm64-v8a`, `armeabi-v7a`, `x86_64`, atau `x86` (dipisahkan koma).

Desktop (opsional, untuk dev cepat):

```bash
npm run tauri -- dev
```

Modul Pro upstream (`.pro-overlay`) tidak tersedia di repo publik; step CI-nya
di-guard sehingga build komunitas jalan tanpa itu.

## Update dari upstream

```bash
git fetch upstream --tags
git rebase <tag-baru>
npm run i18n:report
```

Lalu terjemahkan key baru yang muncul di `ui-missing.tsv`.

## Atribusi & lisensi

Apache-2.0. Lihat `LICENSE` dan `NOTICE`.
