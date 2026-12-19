# MAAM ID

**Multi-Agent Account Manager — Indonesian Android edition**

MAAM ID helps you manage multiple AI accounts, keep their login sessions
isolated, configure per-account proxies and time zones, and combine several AI
assistants in one workspace.

This is a standalone distribution based on **v0.9.1** of
[`ldjx7/multi-agent-account-manager`](https://github.com/ldjx7/multi-agent-account-manager).
Attribution and the Apache-2.0 license are kept in `LICENSE` and `NOTICE`.

## Features

- Indonesian-first Android UI.
- Multi-account management with isolated WebView sessions.
- Muse, Hark, Cue and Dot account support.
- Custom AI sites and OpenAI-compatible API endpoints.
- Direct chat and multi-account group collaboration.
- Cookie import and login status management.
- Per-account proxy, proxy pools, node rotation and connectivity checks.
- Android System VPN (VpnService + sing-box gvisor TUN) with node selection, IPv6, MTU and excluded-app list.
- Auto-fetch free proxies with latency testing and 6-hour pool auto-refresh.
- Per-account time zones for services such as Muse.
- Time zone presets: Tokyo, Singapore, New York, Los Angeles, London.
- Encrypted sync via self-hosted server, WebDAV, LAN or file.
- Light/dark themes, notifications, notification sounds and appearance settings.
- Image, video and document attachments in chats available on Android.

## Not included

The following are intentionally removed or disabled in this edition:

- Providers: 小豆 · Doubao, Gemini · Google, Instinct, Grok Bot.
- Upstream community (QQ/WeChat/Telegram), sponsor entries, upstream Pro
  accounts, official cloud and the upstream self-updater.
- Desktop-only features (computer use, MCP desktop, browser bridge, tray,
  global shortcut, IM channels) do not appear in the Android APK.

## Install

The [Releases](https://github.com/prototypeall850-creator/maam-id/releases) page
contains Android builds only — there are no macOS, Windows or iOS installers.

Download `MAAM-ID-<version>-arm64-release.apk`, open it on the device and allow
installation from the chosen source when prompted.

Release APKs are `arm64-v8a` (modern 64-bit Android devices). To build for
armv7 or an x86_64 emulator, use `MAAM_ANDROID_TARGET=armv7` or
`MAAM_ANDROID_TARGET=x86_64`.

## Build from source

### Requirements

- Node.js 22+
- Rust stable with the Android target
- Go 1.25+
- JDK 17
- Android SDK platform 36
- Android NDK 28.2.13676358

```bash
npm ci
npm run build
npm run tauri -- android init --ci --skip-targets-install
npm run tauri -- android build --apk --ci --target aarch64
```

Or use the one-command release script, which also creates the keystore, signs,
verifies and offers to upload to GitHub Release:

```bash
chmod +x scripts/build-android-release.sh
./scripts/build-android-release.sh
```

The keystore is stored in `~/.maam-id/` and never committed. See `README.md`
(Indonesian) for the full list of environment variables.

The CI workflow `.github/workflows/release.yml` is Android-only as well: pushing
a `v*` tag (or running `workflow_dispatch` with *Publish Release*) builds the
arm64 APK, signs it and uploads `MAAM-ID-<version>-arm64-release.apk` to a
GitHub Release titled "MAAM ID <tag>". The tag must match `version` in
`src-tauri/tauri.conf.json`.

## Project layout

| Directory | Contents |
|---|---|
| `src/` | UI, theme, locales and frontend logic |
| `src/locales/` | English and Indonesian strings |
| `src-tauri/src/` | Rust backend and provider integrations |
| `src-tauri/plugins/` | Native Android plugins |
| `src-tauri/mobile-sing-box/` | Android proxy sidecar |
| `public/` | Logos, sounds and app assets |

## Contributing

Issues and pull requests about Android, Indonesian localization, provider fixes,
security and stability are welcome.

## License and attribution

MAAM ID is licensed under the **Apache License 2.0**. See [`LICENSE`](LICENSE)
and [`NOTICE`](NOTICE).

MAAM ID is an independent distribution and development effort that keeps the
attribution required by the source project's license.
