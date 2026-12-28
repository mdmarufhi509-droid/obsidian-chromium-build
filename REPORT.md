# Obsidian Chromium Migration — Build, Feasibility & Extension Report

**Repository:** <https://github.com/mdmarufhi509-droid/obsidian-chromium-build> (public)
**Target app:** **Obsidian** Android browser — <https://github.com/jacj90021-sys/Obsidian> (read-only audit; commit `00f0eeaf098e30c0c2ffbe95f5b4ad135bd4786e`)
**Date of measurements:** 2026-12-28 (UTC)
**Scope:** research, measurements and feasibility only. No full production Chromium build was started, no paid runner/service was used, and the Obsidian repository was not modified.

---

## Labels used in this report

| Label | Meaning |
|---|---|
| **MEASURED (this repo)** | Produced by a workflow run in this repository on a free public-repository GitHub-hosted runner. Raw JSON is under [`results/`](results/). |
| **VERIFIED SOURCE** | Read directly from pinned upstream Chromium source, project source trees, git history, or live GitHub API data. |
| **CLAIM** | Stated by a project's own documentation/README or a third party; not reproduced here. |
| **ESTIMATE** | Engineering projection derived from the measurements and verified source; not measured. |

---

## 0. Executive summary

1. **Recommended architecture: Architecture B — clean-room Obsidian engine bridge on pinned upstream Chromium.** Keep Obsidian's Kotlin/Compose UI, Room database, DataStore settings, Rust adblock (`adblock-rust`), branding and user data. Replace WebView with upstream Chromium packaged as `chrome_public_apk`/`chrome_public_bundle` (`is_desktop_android=true`), joined to Obsidian through an Obsidian-owned Java/Kotlin bridge and a small GN wiring patch. No standalone full-Chromium AAR exists; Obsidian's Kotlin/Compose code must be built by Gradle into AAR(s) consumed by Chromium's GN build (the least-proven step; needs a spike).
2. **Aerium Core is the architectural blueprint, not a code dependency.** Its `api/` ↔ `bridge/` split, `@ServiceImpl`/ServiceLoader entry, optional UI library and staged GitHub-hosted checkpoint build are the closest match to what Obsidian needs, but its own code/patches are **GPL-3.0-only**. Bare is the best **permissively licensed** technical reference (BSD-3-Clause patches, documented args, no engine API). Titanium/Vanadium are **GPL-2.0-only** and off-limits for a non-GPL-2.0 app.
3. **Free GitHub-hosted runners: measured, and viable only for staged builds on a public repo.** The resource probe measured **4 vCPU / 16.76 GB RAM / 3.0 GiB pre-existing swap / 144.35 GiB root disk** on `ubuntu-latest` (Ubuntu 26.04.1 LTS), with **284.77 MB/s** ranged download speed and **32.70 GiB** reclaimable by deleting preinstalled SDK/toolchain caches. The runner's hard 6-hour job limit, 16 GB RAM and ephemeral disk mean a full Chromium APK build must be split into **~350-minute stages with ~20+ GB checkpoint artifacts** (Aerium observed: 22.72 GB artifact, 12.09 h wall / 12.07 stage-hours for a resumed build).
4. **Bounded Chromium feasibility experiment (Tasks 4–5):** definitive run [`52370648314`](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52370648314) **succeeded** in 26m41s on a free runner: pinned Chromium `160.0.8195.60` (`c63758ea…`) checkout/sync/deps/runhooks/GN took **776 s** of phase time and **~44.7 GiB** on the build mount (`gn gen`: 72,203 targets in 10.9 s); a time-boxed **`autoninja -j 2 base`** compile completed in **630 s (10m30s)**, exit 0, **3,225 Ninja steps**, **2,808 `.o` files**, **0 errors**, `out/` 1.12 GiB, **52.42 GiB free** on the build mount. The first run [`52368066595`](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368066595) failed in GN because `depot_tools` had not been bootstrapped and was fixed in commit `ffc3fe8`; its data is retained. **No `chrome_public_apk`/full build was started.** See [§4](#4-chromium-checkout-results) and [§5](#5-build-experiment-results).
5. **Extensions (Task 6):** upstream Chromium M160 has real, tested **desktop-Android extension support** behind `enable_desktop_android_extensions = is_desktop_android` (MV3 parse/validate, extension pages, **MV3 service-worker background**, **declarativeNetRequest**, content-script injection, `storage.local`/`session`, messaging, plus Android extension UI/bridge code and `chrome://extensions` developer-private `.crx`/unpacked install paths). It is explicitly **experimental** (crbug `356905053`, consolidation tracked in crbug `546631276`) and incomplete as a phone product. Aerium, Bare, Titanium and now Brave Android (behind `brave-android-extensions` flag, Nightly, Phase 1 tablets) all had to patch Chromium heavily for phone UX, MV2, off-store CRX installation, popups, persistent background processes and extension management. **Obsidian must still implement** the engine API + extension-management UI + toolbar/popup hosting + policy/defaults; if desktop extensions are a launch requirement, budget for an ongoing patch burden.
6. **Licensing (Task 7):** Chromium upstream is BSD-3-Clause plus third-party notices. Aerium is GPL-3.0-only; Titanium/Vanadium are GPL-2.0-only; Bare is BSD-3-Clause with some Apache-2.0 files and an aggregated GPL-3.0 uBlock Origin CRX; Brave is MPL-2.0. Recommended: publish Obsidian under a real permissive license, write a clean-room bridge, reuse only Chromium/BSD/Apache/MPL-compatible material with notices, avoid Aerium/Titanium/Vanadium code, and keep the patch series small so upstream Chromium updates stay regular.

---

## 1. Five-project comparison

The five candidate approaches compared below are: **upstream Chromium (desktop-Android)**, **Brave**, **Aerium Core**, **Bare**, and **Titanium**. Obsidian is included as the migrating baseline.

| Category | Upstream Chromium (M160, `is_desktop_android`) | Brave (brave-core + Chromium) | Aerium Core | Bare | Titanium |
|---|---|---|---|---|---|
| **What it is** | Pristine `chromium/src` tag `160.0.8195.60` (`c63758ea…`), built as `chrome_public_apk` with `is_desktop_android=true` | Chromium + 1,674 patch files (`brave-core`, version `1.104.32`) producing Brave's own products; `brave/brave-browser` is issues/releases/wiki only | Independent browser core: Chromium `160.0.8195.84` + 52 mostly-GPL patches; `api/` + `bridge/` engine layer | Chromium `159.0.8154.112` + 524 plain-diff patches; full custom browser UI | Chromium via Vanadium submodule (`159.0.8154.112.0`, 313 GPL-2.0-only patches) + 198-line `sed` patch script |
| **Repository** | <https://chromium.googlesource.com/chromium/src> · mirror <https://github.com/chromium/chromium> | <https://github.com/brave/brave-core> · <https://github.com/brave/brave-browser> | <https://github.com/aerium-browser/aerium-browser-core> (`aerium-browser-android` redirects here) | <https://github.com/BareBrowser/bare-browser> | <https://github.com/jqssun/android-titanium-browser> · <https://github.com/GrapheneOS/Vanadium> |
| **Inspected revision** | Tag `160.0.8195.60`, commit `c63758ea9983d2ff472db32bdb71892d3cae06c5` | `brave-core` commit `77d2de02334ce45708ae98c4fbb5d88781742c1c`; relevant files fetched via raw GitHub | `fe3d179481c8726ab8556c293025756b6a6d40d9` | `4cf0cd34d67f4e7b4a75a612439c6f3454526015` (v2.3.0) | `d81aa6627983aa72d9213d5e886ac306753decf1`; Vanadium `112d89e35f651ac4d3b46d59cca592cb63f26e75` |
| **Engine / UI architecture** | Chromium's own Java UI and Android Activities; Android desktop-class UI code exists, experimental | Chromium's own Android browser UI (Brave-branded); not an embeddable engine | In-process `chrome_public_apk`; **pure Java `api/`** (29 files) + **`bridge/`** (18 Java impls + 1 JNI C++ file) compiled into `chrome_java`; optional UI via `UiProvider`/surface slots | Chromium's own Android UI heavily modified in `chrome/android/java/src` (776 files), res (700 files); no engine API | Chromium's own Android UI patched by `sed`; no engine API |
| **Android integration for third parties** | None packaged; desktop-Android extension UI/bridges under `chrome/browser/ui/android/extensions/` (gated by `enable_extensions_core`) | None packaged; Brave-specific Android extension files (`browser/extensions/android/*`, `browser/ui/android/extensions/*`) | Best blueprint: `CoreService` (`@ServiceImpl`), `Aerium.core()`, `AeriumUi.get()`, `SurfaceFragment`/`SurfaceDialog`, minimal JNI (`extensions_bridge.cc`) | Not reusable as an engine; patches can be cherry-picked (BSD-3/Apache-2.0, per-patch audit) | Not reusable (GPL-2.0-only) |
| **Build strategy** | Standard `fetch`/`gclient sync` + `gn gen` + `autoninja chrome_public_apk`; ≥100 GB disk, ≥8 GB RAM (16+ GB / swap recommended) | Local workstation or Brave-internal CI: `pnpm run init/sync/build --target_os=android`; `install-build-deps.sh --android`; target `chrome_public_apk`; no public hosted-runner staged build workflow in `brave-core` | **24 sequential `ubuntu-24.04` jobs × 350 min** + composite `stage` action: maximize-build-space, two-slot checkpoint artifacts (10-day retention), zstd tar, `-j2`, auto-resume (cap 5) | Local Docker only (x86-64 Ubuntu 22.04); no build CI workflow (only a filter PR gate) | Single job workflow, defaults to **self-hosted** (`runner` input can be `ubuntu-latest`); no timeout/disk/checkpoint handling; builds arm then arm64 sequentially |
| **Observed CI evidence** | This repo's bounded run [`52370648314`](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52370648314) (partial: checkout + GN + `//base:base` compile, **success** in 26m41s; no APK build) | No public GitHub-hosted build results evidenced; Brave's release CI is not in `brave-core` | 90 successful `Build` runs (public API, prior audit); run `51555654076`: **12.09 h wall / 12.07 stage-hours** across 3 active stages, checkpoint artifact **22.72 GB** | None (no CI) | 79 runs; sampled runs all on `self-hosted` runners, jobs ~1.6–3.4 h |
| **Extension strategy** | Upstream **experimental** desktop-Android extensions: `enable_desktop_android_extensions = is_desktop_android`; MV3 service workers, DNR, content scripts, storage, messaging tested; Android dev-private `.crx`/unpacked install paths; UI bridges exist | `brave-android-extensions` flag (off by default) → Phase 1 tablets/foldables, Nightly; CWS/CRX/unpacked, MV3+MV2; phones have no UI entry point yet; active bug-fix phase (Dec 2026) | Patches `0008`–`0013`: trusted-catalogue & downloaded CRX install, toolbar/popups on phones, foreground extension processes, unpacked install via SAF, DevTools, Aerogel-tab support | 524 patches incl. manager UI, Install CRX, Load unpacked, bundled uBlock Origin 1.75.0 CRX (GPL-3.0), Chrome Web Store phone layout | `patch.sh`: bundled extensions, MV2 (`g_allow_mv2_for_testing=true`, `MV2DeprecationStatus::kNone`), Opera/Edge off-store installs, CWS desktop mode, phone toolbar/popups, process priority, SAF unpacked fixes |
| **License** | BSD-3-Clause + third-party notices | MPL-2.0 (`brave-core`), Chromium BSD-3 | **GPL-3.0-only** (Aerium code/patches; Chromium base BSD-3; trademarks excluded) | BSD-3-Clause; some Apache-2.0; aggregated uBlock Origin CRX GPL-3.0; ZXing Apache-2.0 | **GPL-2.0** (Titanium); Vanadium patches **GPL-2.0-only** |
| **Fit for Obsidian** | **Recommended base** (clean-room bridge + Gradle-built Compose UI) | Not a practical base; useful evidence that even a well-resourced browser vendor needs months of patches and a flag for phone extension support | **Best architecture blueprint**; reuse only if Obsidian ships GPL-3.0 or reimplement clean-room | Permissive patch source & build-args reference; wrong architecture (full UI fork) | Avoid code; conceptual reference only |
| **Main risk** | Kotlin/Compose/Room inside GN build unproven; UI/Activity hosting; experimental extension UX | Large patch surface (1,674 patch files) and no engine API; internal CI not reproducible for third parties | GPL-3.0-only contaminates combined APK if copied | Requires ≥32 GB RAM locally (16 GB OOMs), no CI; 524-patch fork | GPL-2.0-only incompatible with permissive/GPL-3.0 plans; fragile `sed` script; self-hosted only |

### 1.1 Obsidian baseline (VERIFIED SOURCE)

- Two modules: `:app` (`applicationId com.aistudio.obsidianbrowser.kxmpzq`, `minSdk 24`, `compileSdk`/`targetSdk 36`) and `:obsidian_core`. Kotlin 2.2.10, Compose BOM 2024.09.00, AGP 9.1.1, Room 2.7.0 (`obsidian_browser.db` v5), DataStore 1.1.7, WorkManager 2.12.0, `androidx.webkit:webkit:1.18.0`.
- Rust adblock: `native/obsidian-adblock/` wraps `brave/adblock-rust` v0.13.5 (rev `63a36712…`, MPL-2.0), prebuilt `libobsidian_adblock.so` for `arm64-v8a`, `armeabi-v7a`, `x86_64`.
- Engine boundary: `obsidian_core/.../engine/BrowserEngine.kt` (WebView-shaped SPI), `ChromiumEngineLoader.kt` looks up `com.obsidian.chromium.ObsidianChromiumEngineFactory` (`PINNED_CHROMIUM_VERSION = "147.0.7727.137"`) and falls back to `WebViewEngineAdapter`.
- WebView leaks in `:app`: `BrowserScreen.kt` imports `android.webkit.WebView` and casts `(tabView as? WebView)?.url`; `BrowserViewModel.kt` imports `android.webkit.ValueCallback`.
- `chromium/` is unbuilt scaffolding: `chromium.pin` (M147, `is_desktop_android=true`, `enable_desktop_android_extensions=true`, `proprietary_codecs=false`), `args.gn`, three claimed patches (`0001..0003`), `bridge/BUILD.gn.template`, and docs. No `com.obsidian.chromium.*` implementation exists; `chromium/scripts/*` referenced in `CURRENT_STATE.md` does not exist; `CURRENT_STATE.md` claims a `dist_android_aar` approach while `bridge/README.md` rejects AAR packaging.
- No root `LICENSE` file exists in Obsidian (only `LICENSE_AUDIT.md` and `native/obsidian-adblock/NOTICE`).
- Existing CI (`.github/workflows/build-apk.yml`) only builds the Gradle debug APK on `ubuntu-latest` (JDK 17, Android SDK, Gradle 9.3.1) and uploads a 30-day artifact.

---

## 2. Recommended architecture

**Decision: Architecture B — keep Obsidian as the app; use pinned upstream Chromium as the engine inside a `chrome_public_apk` / `chrome_public_bundle` host, with an Obsidian-owned clean-room bridge.** Take Aerium's separation as an architectural model only; copy no Aerium/Titanium/Vanadium code unless Obsidian deliberately relicenses under GPL-3.0 (Aerium) or GPL-2.0-only (Titanium/Vanadium — incompatible with GPL-3.0).

```
┌──────────────────────────────────────────────────────────────────────┐
│ Obsidian Chromium APK (chrome_public_apk, applicationId unchanged)   │
│                                                                      │
│  Obsidian Compose UI + ViewModel + Room + DataStore  (Gradle → AAR) │
│        │  Kotlin facade / engine-neutral SPI (no WebView types)     │
│  //obsidian/api  (Java interfaces, models)                          │
│        │                                                            │
│  //obsidian/bridge (Java compiled into chrome_java; calls Chromium   │
│        │             Tab/TabModelSelector/Profile/Activity APIs)     │
│  //obsidian/native (optional JNI/JNI-Zero: Rust adblock throttle)   │
│        │                                                            │
│  Pinned upstream Chromium (BSD-3) + minimal Obsidian GN wiring      │
│  patch + upstream desktop-Android extension system (optional,       │
│  enabled by is_desktop_android=true)                                │
└──────────────────────────────────────────────────────────────────────┘
```

### 2.1 Components

| Layer | Location | Responsibility | Notes |
|---|---|---|---|
| Engine host | Chromium `chrome_public_apk`/`bundle` | Multi-process manifest, `libchrome.so`, assets, JNI, `Tab`/`Profile` runtime | No standalone full-Chromium AAR exists (assets, services and JNI glue are not packaged by `dist_aar`); all four projects use the APK build |
| Clean-room API | `//obsidian/api` (new) | Engine-neutral interfaces: `ObsidianEngine`, `TabsApi`, `NavigationApi`, `ProfilesApi`, `BrowsingDataApi`, `DownloadsApi`, `SettingsApi`, optional `ExtensionsApi`, UI host/surface contract | No `android.webkit.*`, no `View`/`ValueCallback`/`WebChromeClient` types |
| Clean-room bridge | `//obsidian/bridge` (new, Java) | Implements the API against Chromium Java classes (`Tab`, `TabModelSelector`, `TabCreator`, `Profile`, `ChromeActivity` hooks); discovered via `@ServiceImpl` + `ServiceLoaderUtil` or a direct entry point; thin Kotlin facade lives in `obsidian_core` | Java for GN simplicity; Kotlin/Compose stays Gradle-built |
| Native (optional, later) | `//obsidian/native` (new) | `URLLoaderThrottle` / network component invoking Rust `adblock-rust` over JNI/C ABI | Phase 2 of adblock; phase 1 uses user scripts + Chromium content settings |
| UI | Gradle-built `:app` UI as AAR(s) consumed by GN (or compiled in-tree if spike succeeds) | Existing Compose screens, ViewModel logic, Room, DataStore, resources/branding | Keep `applicationId`; same DB filename for data continuity |
| Wiring patch | One small Obsidian-owned patch (own code, not copied) | Add `//obsidian/api:api_java` to `chrome_java.deps`, append bridge sources to `chrome_java.sources`, add `generate_jni` entries, add optional UI library dep, add `//obsidian/bridge:native` to `//chrome/browser` | Analogous in *shape* to Aerium patch `0001`, written independently |
| `args.gn` | `chromium.pin` + args | `target_os="android"`, `target_cpu="arm64"`, `is_desktop_android=true`, `is_official_build=true`, `is_debug=false`, `is_component_build=false`, `symbol_level=0`, `chrome_public_manifest_package="com.aistudio.obsidianbrowser.kxmpzq"`, `disable_fieldtrial_testing_config=true`, reporting/Google keys off; decide `proprietary_codecs` (currently `false` in Obsidian → H.264/AAC sites break) | Verify versionCode override args on the chosen pin |

### 2.2 Engine-SPI reshape (from WebView-shaped to engine-neutral)

Required changes in Obsidian (VERIFIED SOURCE, prior audit):

- Replace `getOrCreateTabView(...): View` with engine-neutral tab handles and surfaces: `createTab(): TabHandle`, `getTabSurface(tabId)`/host-view attachment.
- Replace `WebViewCallbacks` (`ValueCallback`, `WebChromeClient.CustomViewCallback`, WebView URL/SSL types) with engine-neutral events: load started/finished/error, URL/title/favicon/progress, new-window, file chooser, permission request, download, SSL error, find results, JS dialog.
- Replace `applySettings(tabId, tabView: View, …)` with `applySettings(tabId, …, settings)`; replace `captureTabThumbnail`, `resolveSafeBrowsingWarning` with Chromium equivalents.
- Remove `android.webkit.WebView`/`ValueCallback` imports and casts from `BrowserScreen.kt` / `BrowserViewModel.kt`; host Chromium tab content inside Compose (`AndroidView` over Chromium compositor/`ControlView`) or host Obsidian Compose chrome inside a Chromium Activity.
- `ObsidianBrowserApp`: construct engine directly for the Chromium flavor; keep the WebView flavor behind a separate build flag/transition. Chromium startup (`ChromeBrowserInitializer`, `AsyncInitializationActivity`-style lifecycle, `SplitChromeApplication`/manifest entries) must initialize before any tab/Profile use; "engine missing → fallback" only works across separate flavors.

### 2.3 What is preserved, replaced, or added

**Preserved (unchanged or only re-wired):** app identity/branding (`applicationId`, icons, strings), Compose design system and screens (Home/Quick Access, tabs, menus/dialogs, bookmarks, history, downloads, settings), `MainActivity` navigation shell, `BrowserViewModel` logic (WebView-typed plumbing changed), Room v5 schema/entities/DAOs/repository, DataStore `BrowserPreferences` keys, `UrlUtils`, `BrowserTabState`, adblock Rust crate and prebuilt `.so` files (MPL-2.0; keep `NOTICE`), policy/data classes (`CookieHardeningPolicy`, `FingerprintProtectionPolicy`, `HttpsUpgradeMode`, `WebRtcPolicy`, `SslErrorInfo`), filter-list management/workers, cosmetic/procedural rule engines and script builders, `DnsPrivacyMonitor`, `AutomaticDataClearingManager`, `DataClearingWorker`, `TaskRemovalWatcherService`, unit tests.

**Replaced/rewritten for Chromium:** `WebViewController.kt` / `WebViewEngineAdapter.kt` (Chromium flavor), WebView-hook modules (`WebViewRequestInterceptor`, `SubresourceRewriteTransport`, `ServiceWorkerRequestInterceptor`, `CosmeticInjectionController`, `PopupStagingCoordinator`, `PrivateSessionCoordinator`, `WebViewSecurityBridge`), `DataClearingBackend` (new Chromium implementation), download listener/DownloadManager glue, WebChromeClient/WebViewClient handlers, `BrowserEngine.kt` SPI, `ChromiumEngineLoader` reflection, `BrowserScreen.kt`/`BrowserViewModel.kt` WebView leaks, `androidx.webkit` dependency in the Chromium flavor, Chromium scaffolding (`args.gn`, claimed patches, bridge template, stale docs).

**Added:** `//obsidian/api`, `//obsidian/bridge`, optional `//obsidian/native` and `//obsidian/ui`, GN wiring patch, `args.gn`/pin for chosen Chromium, staged public CI workflow + checkpoint scripts, release signing + artifact/symbol archiving, `chromium.pin` watcher, root `LICENSE`/`NOTICE`.

**Data migration note:** Room, DataStore, bookmarks, downloads and downloaded files carry over. WebView cookies/site storage/service workers **cannot** be migrated to Chromium's profile (different storage engines); users must re-login. In-place updates require signing with the same key as the installed app; the current Obsidian CI debug-signs its APK.

### 2.4 Network adblock and privacy/security (highest-effort work)

- **Phase 1:** cosmetic/fingerprint/zoom/viewport scripts via Chromium user scripts at document-start; cookies/third-party cookie policy via `CookieSettings`/content settings; private tabs as OTR `Profile`; data clearing via `BrowsingDataRemover`/`Profile`/`HistoryService`; HTTPS upgrades via navigation throttles/prefs; WebRTC via `PeerConnection`/prefs; SSL error handling; DNS monitor unchanged; downloads via Chromium download delegates into Obsidian's existing storage flow.
- **Phase 2:** network-level request blocking by calling the existing Rust `AdblockRuntime` from a Chromium native network component/JNI (`URLLoaderThrottle` or equivalent), preserving main-frame redirects, subresources, WebSocket, popup and service-worker semantics. There is no Google Safe Browsing in non-Google-branded Chromium; decide the safe-browsing substitute (Bare uses uBlock filter lists).

---

## 3. Actual GitHub runner measurements

### 3.1 Resource probe — run `52368061482` (MEASURED, this repo)

- Workflow: [`.github/workflows/resource-probe.yml`](.github/workflows/resource-probe.yml), script [`scripts/resource_probe.sh`](scripts/resource_probe.sh)
- Run: <https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368061482> — conclusion **success**, started 2026-12-28 19:24:28 UTC, probe duration **79 s** (`total_probe_seconds: 79`; workflow job ~1m23s).
- Raw data: [`results/resource-probe.json`](results/resource-probe.json)
- Runner: `ubuntu-latest` resolved on this date to **Ubuntu 26.04.1 LTS**, `ImageOS=ubuntu26`, `ImageVersion=20261214.36.1`, kernel `7.0.0-1024-azure x86_64`, runner name `GitHub Actions 1000000001`.

| Metric | Actual measured value | Notes |
|---|---|---|
| CPU model | AMD EPYC 7763 64-Core Processor | KVM guest (Microsoft hypervisor) |
| vCPUs visible | **4** | 1 socket, 2 cores/socket, 2 threads/core; cgroup exposes only `cpu.stat` (no quota file) |
| Total RAM (`MemTotal`) | **16,759,398,400 bytes = 15.61 GiB** | `/proc/meminfo` |
| Available RAM at probe (`MemAvailable`) | **15,232,774,144 bytes = 14.19 GiB** | Idle runner |
| Swap before any setup | **3,221,221,376 bytes = 3.0 GiB** | Pre-existing on `ubuntu-latest` without the disk/swap action. In the feasibility run with `maximize-build-space` (`swap-size-mb: 6144`), measured `SwapTotal` was 6.0 GiB (§4.4) |
| Root disk size | **154,993,672,192 bytes = 144.35 GiB** | `df -B1 /` |
| Root disk used / free before cleanup | **62,778,568,704 B used (58.47 GiB, 41%) / 92,198,326,272 B free (85.87 GiB)** | Baseline captured before cleanup |
| Root disk free after safe cleanup | **127,305,904,128 bytes = 118.56 GiB free** | Used 27,670,990,848 B (18%) |
| Disk freed by cleanup | **35,107,577,856 bytes = 32.70 GiB** | `apt-get clean` + removing preinstalled SDK/toolchain caches |
| Download speed | **284,768,114 B/s = 284.768 MB/s = 2.278 Gbit/s** | `curl` ranged GET of 100 MiB (`104,857,600` B) from `https://dl.google.com/android/repository/android-ndk-r28-linux.zip`; HTTP 206; 0.368221 s total (TTFB 0.035 s). Only this endpoint succeeded; fallback not attempted |
| Synthetic compile benchmark | **4 s** for **64** C++17 translation units, `-O2`, parallelism 4, exit 0; `g++ (Ubuntu 15.2.0-16ubuntu1) 15.2.0` | **Not Chromium** — host CPU/compiler sanity probe only |

**Removed by cleanup (sizes printed in the workflow log; VERIFIED from run `52368061482` log):**

| Path | Size removed |
|---|---|
| `/usr/local/lib/android` | 12,215,369,728 B (11.38 GiB) |
| `/usr/share/dotnet` | 6,736,347,136 B (6.27 GiB) |
| `/opt/hostedtoolcache/CodeQL` | 1,439,596,544 B (1.34 GiB) |
| `/opt/hostedtoolcache` (remaining after CodeQL removal) | 4,485,017,600 B (4.18 GiB) |
| `/usr/local/.ghcup` | 3,979,468,800 B (3.71 GiB) |
| `/usr/share/swift` | 3,770,597,376 B (3.51 GiB) |
| `/usr/local/share/powershell` | 1,425,494,016 B (1.33 GiB) |
| `/opt/microsoft/msedge` | 721,866,752 B (0.67 GiB) |
| `/opt/ghc` | also removed |
| `apt-get clean`, `/var/lib/apt/lists/*`, `/tmp/*`, `/var/tmp/*` | cleaned |

(An earlier probe run `52367517355` also succeeded with the first script version; its speed endpoint was blocked and baseline disk capture had a bug, so run `52368061482` supersedes it.)

### 3.2 Interpretation (ESTIMATE based on measurements)

- The runner matches GitHub's documented standard Linux spec (**4 vCPU / 16 GB RAM**). The CPU is fast (EPYC 7763) and network is excellent (2.28 Gbit/s measured), so downloads/checkout are unlikely to be the bottleneck.
- **RAM, not CPU or network, is the binding constraint** for a Chromium build on this runner. With only ~14.2 GiB available and no other workload, `-j 2` is the realistic compile parallelism (Aerium's scripts default to `NINJA_JOBS:-2`; comments in that project record `-j 3` being OOM-killed). This report's own bounded compile also used `-j 2`.
- The default root filesystem has **85.87 GiB free** even before cleanup, and **118.56 GiB free** after deleting preinstalled Android/dotnet/haskell/swift/CodeQL/powershell/Edge caches. A full Chromium checkout + `out/` (~50–100 GB) is therefore *not* feasible on the default filesystem without either (a) this cleanup, and/or (b) `easimon/maximize-build-space` creating a separate build volume (which is what Aerium and this repo's feasibility workflow use).
- Swap: a fresh runner already has 3.0 GiB; in the feasibility workflow, `maximize-build-space` with `swap-size-mb: 6144` produced a **measured `SwapTotal` of 6.0 GiB** (the snapshot shows 6.0 GiB total, not 9 GiB additive). That helps avoid OOM kills at `-j 2` but is far below upstream's recommendation of ≥16 GiB swap for a 16 GB machine ([Linux build instructions](https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/docs/linux/build_instructions.md)).

### 3.3 Extensions run URL index (this repo)

| Purpose | Run | Result |
|---|---|---|
| Resource probe (Task 3) | <https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368061482> | success (see §3.1) |
| Chromium feasibility — first attempt (Task 4) | <https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368066595> | failure in `gn gen` (depot_tools not bootstrapped); fixed in `ffc3fe8`; see §4.2 |
| Chromium feasibility — definitive run (Tasks 4–5) | <https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52370648314> | **success** (26m41s job; checkout + GN + `//base:base` compile, 0 errors); see §4–§5 |

---

## 4. Chromium checkout results

### 4.1 Experiment design

Workflow [`chromium-feasibility.yml`](.github/workflows/chromium-feasibility.yml) / script [`scripts/chromium_feasibility.sh`](scripts/chromium_feasibility.sh), input `chromium_version=160.0.8195.60`. Scope is deliberately bounded: `depot_tools` + pinned Chromium checkout + `gclient sync` Android deps + `install-build-deps.sh` + `gclient runhooks` + `gn gen` for Android arm64 + a 45-minute time-boxed `autoninja -j 2 base` compile of `//base:base`. **No `chrome_public_apk`/`chrome_public_bundle` full build was attempted.**

### 4.2 Run history (both runs are reported)

| Run | Commit | Result | Notes |
|---|---|---|---|
| `52368066595` ([URL](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368066595)) | `b217623` | **failure** after 12m15s job (experiment 622 s) | Infrastructure/script bug: `gn` invoked before depot_tools had been bootstrapped (`python3_bin_reldir.txt not found. need to initialize depot_tools by running gclient, update_depot_tools or ensure_bootstrap.`). Checkout/sync/deps/runhooks all exited 0; `gn gen` exited 1 in 0 s; 0 objects compiled. JSON: [`results/feasibility-run1-52368066595.json`](results/feasibility-run1-52368066595.json) |
| `52370648314` ([URL](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52370648314)) | `ffc3fe8` | **success** after 26m41s job (experiment 24m34s = 1474 s) | Fix: clone depot_tools onto the file-backed build mount and run `depot_tools/ensure_bootstrap` as an explicit phase before any `gn`/`autoninja` call. Full result: [`results/feasibility-52370648314/`](results/feasibility-52370648314/) |

The first run's log matches the exact failure Aerium's `build.sh` documents ("autoninja fails with `python3_bin_reldir.txt not found`"), and the fix follows the same `ensure_bootstrap` pattern.

### 4.3 Definitive run — checkout & toolchain phases (MEASURED, run `52370648314`)

Runner: `GitHub Actions 1000000003`, Ubuntu 26.04.1 LTS (`ubuntu26`, image `20261214.36.1`), X64, 4 vCPU / 15.61 GiB RAM. Pinned checkout: tag **`160.0.8195.60`** → commit **`c63758ea9983d2ff472db32bdb71892d3cae06c5`** (matches upstream M160 checked for extension support in §9).

| Phase | Command | Elapsed | Exit | Actual evidence |
|---|---|---|---|---|
| `clone_depot_tools` | `git clone --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git .../chromium/depot_tools` | **1 s** | 0 | Cloned onto the build mount (not root) |
| `bootstrap_depot_tools` | `timeout 900 .../depot_tools/ensure_bootstrap` | **10 s** | 0 | Bootstraps depot_tools' pinned Python/CIPD payload |
| `checkout_chromium` | shallow fetch of tag `160.0.8195.60` into `chromium/src`, write `.gclient` (`target_os=["android"]`, `checkout_android_prebuilts_build_tools=True`, `checkout_telemetry_dependencies=False`, `codesearch=Debug`) | **196 s** | 0 | `chromium/src` grew to **7,629,942,784 B (7.11 GiB)**; whole `chromium/` 8,717,099,008 B (8.12 GiB) |
| `gclient_sync` | `gclient sync -D --no-history --nohooks` | **474 s** | 0 | `chromium/src` grew to **45,652,664,320 B (42.52 GiB)**; `chromium/` **46,753,529,856 B (43.54 GiB)**; delta ≈ **35.42 GiB** in 474 s ≈ **80.25 MB/s (0.64 Gbit/s) effective**, about 28% of the measured 284.77 MB/s ranged peak (§3). Log file is empty (`gclient` progress not captured); success is confirmed by exit code 0 and the on-disk growth |
| `install_build_deps` | `DEBIAN_FRONTEND=noninteractive timeout 1500 ./build/install-build-deps.sh --no-prompt --unsupported` | **58 s** | 0 | Ubuntu 26.04 accepted with `--unsupported`; installed system dev packages + generated locales (log 122 KB). Root free disk fell from 12.72 GB to 12.23 GB |
| `gclient_runhooks` | `timeout 1800 gclient runhooks` | **25 s** | 0 | Ran vpython install, landmines, lastchange, siso/reclient config, node_modules ensure, etc. (`chromium/` grew to **47,970,430,976 B = 44.68 GiB**) |
| `gn_gen` | `gn gen .../out/Feasibility` | **12 s** | 0 | `gn_gen.log`: `Done. Made 72203 targets from 4836 files in 10894ms`; `out` = 659,652,608 B (0.61 GiB) |
| Tool versions | — | — | — | `gn 2660 (265bd2c1415c)`, `ninja 1.12.1`, `Python 3.14.4`; preinstalled runner `clang 21.1.8` / `gcc 15.2.0` (Chromium's own bundled clang is used by the build) |

### 4.4 Disk and memory snapshots during run `52370648314` (MEASURED)

`baseline_after_maximize` is taken after `easimon/maximize-build-space@v10` (`root-reserve-mb: 16384`, `temp-reserve-mb: 2048`, `swap-size-mb: 6144`) and the workflow's `Reclaim root filesystem space` step.

| Snapshot (UTC) | Build mount (`chromium/`) size / used / free | Root `/` free | `chromium/` `du` | `out/` `du` | MemAvailable | SwapTotal / SwapFree |
|---|---|---|---|---|---|---|
| baseline 19:41:29 | 105,468,821,504 B (98.23 GiB) / 2.1 MB / **105,449,910,272 B (98.21 GiB)** | 11,926,810,624 B (11.11 GiB) | 32 KB | 4 KB | 15,416,025,088 B (14.36 GiB) | 6,442,446,848 B (6.0 GiB) / 6.0 GiB |
| after checkout tag 19:45:04 | used **8,719,200,256 B (8.12 GiB)** / free 90.09 GiB | 12,245,610,496 B (11.40 GiB) | 8,717,099,008 B (8.12 GiB) | 4 KB | 15,559,405,568 B (14.49 GiB) | 6.0 / 6.0 GiB |
| after gclient sync 19:53:17 | used **46,755,631,104 B (43.54 GiB)** / free **54.67 GiB** | 12,715,466,752 B (11.84 GiB) | 46,753,529,856 B (43.54 GiB) | 4 KB | 15,381,041,152 B (14.32 GiB) | 6.0 / 6.0 GiB |
| after install-build-deps 19:54:23 | used 46,755,631,104 B (43.54 GiB) | 12,231,208,960 B (11.39 GiB) | 46,753,529,856 B (43.54 GiB) | 4 KB | 15,261,286,400 B (14.21 GiB) | 6.0 / 6.0 GiB |
| after gclient runhooks 19:54:56 | used **47,972,532,224 B (44.68 GiB)** / free 53.53 GiB | 11,146,715,136 B (10.38 GiB) | 47,970,430,976 B (44.68 GiB) | 4 KB | 15,254,917,120 B (14.21 GiB) | 6.0 / 6.0 GiB |
| after gn gen 19:55:16 | used 48,632,238,080 B (45.29 GiB) / free 52.92 GiB | 11,141,464,064 B (10.38 GiB) | 48,630,136,832 B (45.29 GiB) | **659,652,608 B (0.61 GiB)** | 15,351,910,400 B (14.30 GiB) | 6.0 / 6.0 GiB |
| after compile 20:06:03 | used **49,166,049,280 B (45.79 GiB)** / free **56,285,995,008 B (52.42 GiB)** | 11,131,502,592 B (10.37 GiB) | 49,163,948,032 B (45.79 GiB) | **1,198,944,256 B (1.12 GiB)** | 15,279,702,016 B (14.23 GiB) | 6.0 / 5.999 GiB |

**Notes / limits of these measurements:** snapshots are taken at phase boundaries, not continuously, so they do **not** capture peak memory or peak disk during a compile; `MemAvailable` stayed ≥14.2 GiB at every snapshot and swap usage was essentially zero at the end. The `out/` directory after compiling `base` is only 1.12 GiB, while checkout + Android deps are already **~45 GiB** — a full `chrome_public_apk` build adds far more (Aerium's checkpointed tree/artifacts are ~20+ GB compressed). `gclient sync` log was empty (0 bytes) and `clone_depot_tools`/`bootstrap_depot_tools` logs are 0/0 bytes (progress on stdout not captured); phase success is recorded from exit codes and disk snapshots.

### 4.5 Checkout conclusions (MEASURED → ESTIMATE)

- **MEASURED:** On the free `ubuntu-latest` runner with `maximize-build-space` + manual root cleanup, depot_tools bootstrap + pinned M160 checkout + full Android `gclient sync` + build deps + runhooks + `gn gen` completes in **~13 minutes** of experiment time (1 + 10 + 196 + 474 + 58 + 25 + 12 = **776 s**), using **~45.3 GiB** on the build mount and leaving **~53 GiB free** on it. The root filesystem stays at ~93% used with **~10–11 GiB free** (the `maximize-build-space` root reserve), so scripts must not write large artifacts to `/`.
- **ESTIMATE:** A full Chromium build's `out/Default` for arm64 official APK plus further native deps will need substantially more than the ~53 GiB remaining on the 98 GiB build mount; this is why Aerium stages and packs the tree, and why `symbol_level=0`, `is_official_build=true`, and a lean args set matter. The feasibility script used only `//base:base`; it does not prove headroom for `chrome_public_apk`.

---

## 5. Build experiment results

### 5.1 Compile command and scope (MEASURED, run `52370648314`)

```text
timeout 2700 autoninja -C <workspace>/chromium/src/out/Feasibility -j 2 base
```

GN args (from [`results/feasibility-52370648314/chromium-feasibility.json`](results/feasibility-52370648314/chromium-feasibility.json)):

```json
{"target_os":"android","target_cpu":"arm64","is_debug":false,"is_official_build":false,
 "is_component_build":false,"symbol_level":0,"use_siso":false,
 "proprietary_codecs":false,"ffmpeg_branding":"Chromium"}
```

The Ninja target `base` resolved on the first attempt (`compile_target: base`; the script's `base:base` fallback was not needed). This is **not** `chrome_public_apk`, a browser target, an official build, or a signed package. The top-level `base` target pulls in `//base:base` plus its build-time/tool dependencies (including host tools), so the object count includes both host and Android arm64 outputs.

### 5.2 Compile result (MEASURED)

Source: [`compile_base_attempt1.log`](results/feasibility-52370648314/compile_base_attempt1.log) (275,733 B; 3,225 Ninja status lines) and `chromium-feasibility.json`.

| Metric | Actual measured value |
|---|---|
| Time cap | 2,700 s (45 min) via `timeout` |
| Compile elapsed | **630 s = 10 min 30 s** (phase `compile_base_attempt1`; well under cap, no timeout) |
| Exit code | **0** (success) |
| Ninja progress | **3,225 / 3,225** steps completed; final line `[3225/3225] AR obj/base/libbase.a` |
| Build actions in log | 2,650 `CXX`, 195 `ACTION`, 123 `ASM`, 107 `AR`, 85 `RUST`, 35 `CC`, 21 `COPY`, 7 `LINK`, 2 `CXX_MODULE` |
| `obj/base/base/` C++ compiles | **501** `CXX obj/base/base/*` lines (Android target objects) |
| Final `.o` files under `out/Feasibility` | **2,808** (count from the script's `find … -name '*.o'` query) |
| Compiler diagnostics in log | **0** `warning:` / `error:` matches; 0 `FAILED` |
| `out/Feasibility` size after compile | **1,198,944,256 B = 1.12 GiB** (was 659,652,608 B = 0.61 GiB after GN) |
| Build mount used / free after compile | **49,166,049,280 B (45.79 GiB) used / 56,285,995,008 B (52.42 GiB) free** of 105,468,821,504 B (98.23 GiB) |
| Root `/` free after compile | 11,131,502,592 B (10.37 GiB) |
| `MemAvailable` at compile-end snapshot | 15,279,702,016 B (14.23 GiB); swap free 6,441,840,640 / 6,442,446,848 B (99.99% free at snapshot; 606,208 B ≈ 592 KiB used) |
| Phase sum vs experiment total | Sum of 8 phase durations = 1 + 10 + 196 + 474 + 58 + 25 + 12 + 630 = **1,406 s**; JSON `total_seconds` = **1,474 s** (24 min 34 s). The extra **68 s** is snapshot/target-check overhead (not compile time) |

The complete definitive run from job start to finish took 26 min 41 s (19:39:26–20:06:07 UTC), including `maximize-build-space` (1 min 35 s), checkout and space reclaim, and artifact upload (1 s). Full logs are committed under [`results/feasibility-52370648314/`](results/feasibility-52370648314/) and were also uploaded as the run artifact `chromium-feasibility-52370648314-1` (id `18083226996`).

### 5.3 What the experiment proves — and what it does not (MEASURED → ESTIMATE)

- **Proven (measured):** On one free public-repo `ubuntu-latest` runner, with `maximize-build-space` and root cleanup, Obsidian's bounded workflow can clone and bootstrap `depot_tools`, fetch pinned Chromium `160.0.8195.60`, sync Android dependencies, install build deps, run hooks, generate GN for Android arm64, and compile a real Chromium target (`base`) with `-j 2` in **630 s**, exiting 0 with **3,225 Ninja steps** and **0 errors**, while leaving **52.42 GiB** free on the build mount. No OOM, timeout, or disk exhaustion occurred at any phase-boundary snapshot.
- **Not proven / limitations:** (1) Snapshots are only at 20:06:03 after compile; peak RAM during compilation is not captured, and `//base:base` is much smaller than Chrome/Blink/V8. (2) The full `chrome_public_apk` / `chrome_public_bundle` link, packaging, signing, and APK outputs were **never started**. (3) The 6-hour job limit and ~98 GiB build volume still make a one-shot full build unrealistic; staged checkpointing (§7–§8) remains an **ESTIMATE** extrapolated from Aerium's observed runs and these measurements. (4) No Gradle/Compose AAR integration, device install, rendering, or extension-runtime behavior was tested here. (5) The first attempt (`52368066595`) failed before GN due to an unbootstrapped `depot_tools`; that was an infrastructure bug fixed in commit `ffc3fe8`, not a Chromium or runner limitation.

---

## 6. RAM / disk requirements

### 6.1 Chromium official requirements (VERIFIED SOURCE / CLAIM from upstream docs)

From upstream Chromium `160.0.8195.60` build docs (`docs/android_build_instructions.md`, `docs/linux/build_instructions.md`):

| Requirement | Upstream statement |
|---|---|
| OS/arch | x86-64 Linux; Ubuntu most common (`install-build-deps.sh --unsupported` for other distros) |
| RAM | ≥8 GB; **>16 GB highly recommended** (Android build doc); Linux doc notes swap guidance of ≥32 GB swap for 8 GB RAM machines and ≥16 GB swap for 16 GB RAM machines |
| Disk | **≥100 GB free disk**; HDD needs ~50–80 GB for the build |
| Tooling | Git, Python 3.9+, `depot_tools`; Android SDK/NDK fetched by `gclient`/hooks; `build/install-build-deps.sh --android` |
| Commands | `fetch --nohooks android`, `gclient sync`, `gn gen out/Default`, `autoninja -C out/Default chrome_public_apk` (or `chrome_public_bundle`) |

### 6.2 Measured runner vs requirements (MEASURED + ESTIMATE)

| Resource | Free `ubuntu-latest` measured | Cleanup + maximize-build-space | Verdict |
|---|---|---|---|
| vCPU | 4 (AMD EPYC 7763) | same | Adequate with `-j2`; build wall time is long |
| RAM | 15.61 GiB total, 14.19 GiB available | 6.0 GiB total swap measured after `maximize-build-space` (`swap-size-mb: 6144`); probe without it had 3.0 GiB pre-existing swap | Below upstream's ">16 GB highly recommended"; **must limit parallelism to `-j2` and expect OOM risk at higher `-j`** |
| Root disk | 144.35 GiB total, 85.87 GiB free | 118.56 GiB free after safe cleanup; in the feasibility run `maximize-build-space` left a **measured 98.23 GiB build mount** (`/` kept 10.4–11.1 GiB free at snapshots) | Adequate only after expansion/cleanup; checkout + `out/` is tight for full debug/symbol builds — use `is_official_build=true`, `symbol_level=0`, `blink_symbol_level=0`, `v8_symbol_level=0` |
| Job time | 6 h hard limit (GitHub docs) | staged jobs ≤350 min | Full build cannot fit in one job; must be resumable |
| Artifact storage | Aerium checkpoint observed at 22.72 GB; two-slot scheme needs ~45 GB peak | 10-day retention on checkpoints | Must delete superseded artifacts immediately; see §7 |

### 6.3 Build configuration budget (ESTIMATE, informed by Aerium/Bare/Titanium verified args)

- **Aerium (MEASURED/VERIFIED SOURCE):** `is_official_build=true`, `is_debug=false`, `symbol_level=0`, `blink_symbol_level=0`, `v8_symbol_level=0`, `use_siso=true`, `chrome_pgo_phase=2`, `is_desktop_android=true`, Chrome codecs; full build ~12+ h wall with stages; checkpoint ~22.7 GB; `-j2`.
- **Bare (CLAIM from docs):** Docker x86-64, **≥32 GB RAM** ("At 16 GB a full build is reliably OOM-killed"), **~100 GB free disk** (~50 GB checkout), hours; author reports a 6 h 15 m clobber build.
- **Titanium (VERIFIED SOURCE):** self-hosted runners, observed jobs ~1.6–3.4 h on the project's own hardware; builds arm and arm64 sequentially; no resource limits in workflow.
- **Obsidian-specific estimate:** an arm64 `chrome_public_apk` official/no-symbol build with Obsidian bridge and Gradle-built Compose AAR will need **roughly 12–24+ hours of staged runner time** and **~20–25 GB per compressed checkpoint**, i.e. at least **3–6 stages of ≤350 min** on free hosted runners. This is an ESTIMATE; the only measured data here is the bounded `//base:base` experiment in §5 and the runner resources in §3.

---

## 7. Checkpoint storage recommendation

### 7.1 Constraints (VERIFIED SOURCE from GitHub docs)

| Constraint | Value | Source |
|---|---|---|
| Max job execution time (GitHub-hosted) | **6 hours** | [Actions limits](https://docs.github.com/en/actions/reference/limits) |
| Max workflow run time | 35 days; 50 re-runs; 256 matrix jobs | Actions limits |
| Standard runner free compute | **Free for public repositories** (standard GitHub-hosted runners); larger runners billed even on public repos | [Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions) |
| Artifact retention | Default **90 days**; custom `retention-days` 1–90; deleting a run deletes its artifacts | [upload-artifact README](https://github.com/actions/upload-artifact#retention-period), [Removing artifacts](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/remove-workflow-artifacts) |
| Cache storage | **10 GB per repository**, older caches evicted on limit, caches unused for **7 days** evicted | [actions/cache README](https://github.com/actions/cache#cache-limits), Actions billing |
| Documented artifact storage allowance | Free plan: **500 MB** included (shared with Packages); support cannot raise storage limits; overage $0.25/GB-month (private/billing context) | Actions limits + Actions billing |
| Public-repo observation | Aerium's public repo run `51555654076` held a **22.72 GB** checkpoint artifact (`build-artifact-aerium-arm64-b`, 10-day retention) with no evidenced billing | Prior public API audit |

**Caveat on artifact storage for public repos:** GitHub's billing docs explicitly state free compute for standard runners on public repositories, but the published plan table still lists artifact storage allowances and says support cannot raise storage limits. Aerium's public repo demonstrably stores a 22.72 GB artifact. A no-payment design should therefore **not depend on unlimited free artifact storage**: keep at most two checkpoint slots, set explicit short `retention-days` (10), delete the superseded slot immediately after a successful save, and never store checkpoints in Actions cache (10 GB cap makes it unusable for a ~20 GB tree).

### 7.2 Checkpoint design (recommended, modeled on Aerium's verified mechanism, written clean-room)

1. **Stage slicing:** sequential jobs (`needs:` chain) of ≤350 minutes on `ubuntu-24.04`, each: checkout repo → `maximize-build-space@v10` (root reserve 16384 MB, temp reserve 2048 MB, swap 6144 MB, remove dotnet/android/haskell/codeql/docker images, build mount `$GITHUB_WORKSPACE/chromium`) → manual root cleanup → restore checkpoint → compile for a time slice with `autoninja -j 2` (`-k 0`/time-boxed) → pack tree if unfinished → upload checkpoint; final stage publishes APK/AAB.
2. **Two alternating artifact slots** per architecture (`build-artifact-obsidian-arm64-a` / `-b`): each stage downloads the newest live slot, builds, uploads to the *other* slot, and only after a successful upload deletes the previous slot via `gh api -X DELETE repos/.../actions/artifacts/<id>`. This survives cancellation midway through an upload.
3. **Packing:** preserve nanosecond mtimes if using `siso` (`tar --format=posix` with atime/ctime deleted) or set `use_siso=false` initially for simplicity; compress with `zstd -T0 -3`; upload with `actions/upload-artifact` (`compression-level: 0` since the tar is already compressed). Optional AES-256-CTR encryption only if checkpoints contain secrets; Obsidian's source and Chromium are public, so encryption is optional.
4. **Resume after runner termination:** `auto-resume` workflow triggered on `workflow_run` failure/cancelled + manual dispatch; find the newest live checkpoint artifact (or run inputs `resume_run_id`), enforce an attempt cap (e.g. 5) and write a deterministic-failure error artifact on compile errors so auto-resume does not loop. `download-artifact` only sees the current run by default — pass `run-id` to restore from a previous run in the same repo.
5. **Timing-aware budgeting:** measure restore time (30–45 min for ~20 GB per Aerium comments) and subtract from the stage budget; avoid packing when <~15 min of compile budget remains.
6. **Expiry safety:** 10-day retention for checkpoints; if the pipeline stalls >10 days, restart from scratch. Keep the final APK/AAB artifact at 30 days and attach release builds to GitHub Releases.
7. **Why not Actions cache:** 10 GB/repo cap and 7-day unused eviction vs a ~20 GB tree → cannot hold a Chromium checkpoint.
8. **Why not free external object storage:** Cloudflare R2 free tier is 10 GB-month and Backblaze B2 first 10 GB free ([R2 pricing](https://developers.cloudflare.com/r2/pricing/), [B2 pricing](https://www.backblaze.com/cloud-storage/pricing)) — both below a ~22.7 GB checkpoint and typically require a payment method; also adds credentials and egress/complexity. They are **not recommended under the no-payment constraint**; GitHub Actions artifacts on a public repo are the only zero-cost storage observed to hold a 22.72 GB checkpoint.

**Recommendation:** GitHub Actions artifacts in the **public** `obsidian-chromium-build` repo, two alternating slots, 10-day retention, immediate retirement of old slots, no cache. If Obsidian's build repo must be private, GitHub Free artifact storage (500 MB documented) cannot hold checkpoints — self-hosted runners or a paid plan become mandatory.

---

## 8. Free GitHub Actions feasibility

| Question | Answer | Evidence |
|---|---|---|
| Are standard GitHub-hosted runners free for public repos? | **Yes** — "Standard GitHub-hosted runners in public repositories" remain free independently; larger runners are billed even for public repos | Actions billing docs (VERIFIED SOURCE) |
| Can a single 6-hour job build Chromium arm64 APK? | **No** — hard 6-hour job limit; Aerium needed ~12 h wall for a resumed build, Bare needs ≥32 GB RAM locally | Actions limits docs + Aerium run evidence |
| Can free hosted runners build it with staging? | **Yes, demonstrated by Aerium** on public `ubuntu-24.04` runners: 24 sequential stages × 350 min, `-j2`, checkpoint artifacts, 90 successful Build runs; observed run `51555654076`: 12.09 h wall / 12.07 stage-hours (active stages 5.70 h + 5.58 h + 0.73 h; 22.72 GB checkpoint artifact) | Prior public API audit (VERIFIED SOURCE/API) |
| Costs under no-payment constraint | Compute: $0 on public repo standard runners. Storage: keep ≤2 checkpoints and delete old slots; documented Free artifact allowance is 500 MB, yet public-repo practice (Aerium) shows 20+ GB artifacts. Billing docs list artifact overage at $0.25/GiB-month and cache at $0.07/GiB-month, and state usage is blocked after the included quota if no payment method is on file. This work incurred no charges; public artifact overage for large checkpoints **must not be assumed unlimited** | Actions billing/limits docs; observed Aerium artifacts; ESTIMATE for long-term no-payment behavior |
| What would break no-payment? | Private repo + hosted runners (Free plan included compute $12/mo, 500 MB artifact storage cannot hold checkpoints); larger runners; external cloud storage requiring a card; self-hosted cloud VM | Actions billing/limits docs |
| Brave-style build on free hosted runners? | **Not viable as a strategy** for Obsidian: Brave's public repo has no hosted build workflow; builds run locally or on Brave internal CI with `pnpm run init/sync/build`, full Chromium deps, official build with codecs/Widevine, no checkpoint/resume or disk-maximization; `brave-core` `buildChromiumRelease.ts` targets `chrome_public_apk` and relies on a persistent build directory | `brave-core` source at commit `77d2de0` (VERIFIED SOURCE) |
| Bare/Titanium on free hosted runners? | **Not viable as-is**: Bare has no build CI and docs state 16 GB RAM OOMs; Titanium workflows default to self-hosted (hosted input exists but no timeout/disk/checkpoint handling) | Verified source + prior API audit |

### 8.1 Aerium staged build vs Brave build strategy (Task 5)

| Dimension | Aerium Core (staged, GitHub-hosted) | Brave (`brave-core` + Chromium) | Implication for Obsidian |
|---|---|---|---|
| **Stage splitting** | 24 sequential jobs `build-1..24` on `ubuntu-24.04`, each `timeout-minutes: 350`, `continue-on-error: true`, chained with `needs`; each stage compiles for a time slice budgeted against restore time; `check-completion` fails if unfinished after 24 stages and instructs re-dispatch | No stage splitting in public source. `pnpm run init` (fetch/sync/patch Chromium), `pnpm run sync`, `pnpm run build --target_os=android` run as one long local/workstation or Brave-internal CI build; `buildChromiumRelease.ts` targets `chrome_public_apk` (official build, Widevine, Chrome codecs) and relies on a persistent build directory | Only staged design fits the 6-hour hosted job cap; Obsidian must split the build into ≤350-minute slices |
| **Resume after runner termination** | `auto-resume.yml` triggers on `workflow_run` failure/cancel and by manual dispatch; discovers newest non-expired checkpoint artifact, supports `resume_run_id` input to restore from another run (because `download-artifact` defaults to the current run), enforces `ATTEMPT_CAP: 5`, writes a deterministic-failure marker artifact (`build-error-*`, 10 days) so it does not loop on compile errors | Local rebuilds reuse the persistent `out/`/build dir; if the machine dies, re-run from scratch or whatever remains; no hosted checkpoint/resume mechanism in `brave-core` `.github/workflows` (only label/compare/update-dep automations) | Auto-resume + failure marker is essential on ephemeral hosted runners; a stalled public pipeline must be restartable without human artifact surgery |
| **Checkpoint save/restore** | After each unfinished stage: packs tree with `tar --format=posix --pax-option='delete=atime,delete=ctime'` (preserves nanosecond mtimes needed by `siso`'s `.siso_fs_state.journal`) + `zstd -T0 -3`, optional AES-256-CTR encryption, uploads to one of **two alternating artifact slots** (`build-artifact-aerium-<arch>-a`/`-b`, `actions/upload-artifact@v7`, `retention-days: 10`, `compression-level: 0`); restores with `actions/download-artifact@v8` + zstd/tar; retires the previous slot only after a successful save; publishes APK artifact at 30 days | No remote checkpointing. Build directory persists only on the local/CI machine; `pnpm run sync` re-fetches Chromium and reapplies patches when needed | Two-slot artifacts are the simplest zero-cost checkpoint store; `-j2` + `use_siso=false` initially avoids siso mtime fragility |
| **Observed size/time** | Run `51555654076`: **12.09 h wall / 12.07 stage-hours** (active stages 5.70 h + 5.58 h + 0.73 h); checkpoint artifact **22.72 GB**; 90 successful `Build` runs; `-j2` default (comments: `-j3` OOM-killed) | No public free-runner build results evidenced. Local/CI full builds are hours; same Chromium resource envelope (multi-GB checkout, large `out/`, official build) | Plan for ~20–25 GB checkpoints and multi-stage rebuilds; expect ~30–45 min restore/upload overhead per stage |
| **Free external storage** | None used; checkpoints live in GitHub Actions artifacts of the public repo. External object stores were evaluated: Cloudflare R2 free tier **10 GB-month**, Backblaze B2 **first 10 GB free** — both smaller than a 22.72 GB checkpoint and typically require a payment method; not used under the no-payment constraint | None; build artifacts live on developer/CI machines | GitHub Actions artifacts on the public repo are the only zero-cost store observed to hold the checkpoint; no external storage needed |
| **GitHub artifact/cache limits** | Artifacts: 90-day default/max, Aerium sets 10-day retention on checkpoints and deletes superseded slots immediately; Actions cache (10 GB/repo, 7-day unused eviction) is unsuitable for a ~20+ GB tree, so Aerium does **not** use it; Actions limits table lists Free artifact storage 500 MB (shared with Packages) and support cannot raise storage limits, yet Aerium's public repo held the 22.72 GB artifact in practice | No artifact/cache use for Chromium build in `brave-core` workflows | Keep ≤2 live checkpoints, delete old slots right after successful upload, never use Actions cache for the tree; do not rely on a documented free artifact quota |
| **No-payment realism** | Aerium's build workflow uses public-repo standard `ubuntu-24.04` runners (free compute per GitHub billing docs) and `GITHUB_TOKEN` for artifact API; however the committed workflow hard-codes `AERIUM_FLAVOR: full` (private UI repo via `AERIUM_UI_KEY`), requires signing secrets, and optional `AERIUM_CHECKPOINT_KEY`; a core-only path exists in `build.sh`/stage action but no committed workflow selects it | Brave's public build path assumes a full development environment with Chromium system requirements, Git 2.41+, Python 3, Node.js 26, Android deps (`install-build-deps.sh --android`), and its internal CI/`.env` secrets for official releases; no evidence of free hosted-runner builds | Obsidian can follow Aerium's staged pattern clean-room on a **public** repo with `ubuntu-latest`/`ubuntu-24.04`, but must own the workflow, signing keystore and (if needed) checkpoint encryption; no paid services or external storage are required |

**Verdict:** free GitHub Actions can support an Obsidian Chromium build **only** as a public-repo, multi-stage, checkpointed workflow with `-j2`; budget one full-time maintainer attention per rebuild and plan for ~12–24+ h CI wall time per release. This is realistic technically but operationally heavy.

---

## 9. Extension compatibility (Task 6)

This section separates **what actually exists** (verified in source or live issue tracker) from **what Obsidian would have to build**.

### 9.1 Upstream Chromium M160 — desktop-Android extensions (VERIFIED SOURCE)

Primary files fetched from tag `160.0.8195.60`:

- `extensions/buildflags/buildflags.gni`:
  ```gn
  enable_extensions = !is_android && !is_ios && !is_castos && !is_fuchsia
  enable_desktop_android_extensions = is_desktop_android
  enable_extensions_core = enable_extensions || enable_desktop_android_extensions
  ```
  Comment in file: most extension code has already been ported to Android; `enable_extensions` covers unported/excluded sites; consolidation tracked in **crbug `546631276`**.
- `chrome/browser/extensions/desktop_android_extensions_browsertest.cc` — "Smoke tests for the experimental desktop Android build, which supports extensions. See https://crbug.com/356905053"; verified test list:
  `SanityCheck`, `ParseAndValidateASimpleExtension`, `NavigateToExtensionPage`, **`ServiceWorkerBasedExtension`**, **`DeclarativeNetRequestSupport`**, **`ContentScriptInjection`**, `StorageApiTestStorageAreaLocal`, `StorageApiTestStorageAreaSession`, `ExtensionPropertyRead`, `MessagePassing`.
- Android extension UI code under `chrome/browser/ui/android/extensions/` (BUILD.gn gated on `if (enable_extensions_core)`):
  `ExtensionUi.java` (`isEnabled(Profile)`, `getExtensionOmniboxIcon`, `onOmniboxExtensionInputEntered`), `ExtensionUiBackendImpl.java`, `ExtensionAction*`, `ExtensionActionPopupContents`, `ExtensionActionsBridge`, `ExtensionInstallDialogBridge`, `ExtensionDeveloperPrivateBridge`, `ExtensionUtilBridge`, `ExtensionsMenuBridge`, `ExtensionsToolbarBridge`, `RequestAccessButtonParams`, `browser_window_helper` (bridges to `extensions::ExtensionBrowserWindowHelper` with `ChromeAndroidTask`), `side_panel`, `windowing`, plus `chrome/browser/android/extensions/` URL-override registry. C++ counterparts include `extension_action_delegate_android`, `extension_install_dialog_view_android`, `extension_keybinding_registry_android`, `extension_site_settings_android`, `extensions_menu_delegate_android`, `extensions_toolbar_android`.
- Install paths:
  - `extensions/browser/api/developer_private/developer_private_functions.cc` has explicit Android branches: `DeveloperPrivateLoadUnpackedFunction` (`StartFileLoad` handles Android content-URI selection), `DeveloperPrivateInstallDroppedFileFunction` (Android `SetDroppedPath`; `.zip` → `ZipFileInstaller`, `.crx` → `CrxInstaller::InstallCrx` with `OffStoreInstallAllowedFromSettingsPage`), picker/pack paths.
  - `chrome/browser/download/download_crx_util.cc`: off-store download install allowed only via `ExtensionManagement::IsOffstoreInstallAllowed(...)`, webstore update URL, or webstore domain; `CreateCrxInstaller` sets `error_on_unsupported_requirements(true)`; Android lacks a full `Browser` fallback (`TODO(crbug.com/474161414)`).
- API platform gating: `extensions/common/api/_api_features.json` and `_permission_features.json` gate a minority of APIs away from `desktop_android` — explicitly excluded include `app.runtime`, `app.window`, `app.currentWindowInternal`, `automation`/`automationInternal`, `audio`, `bluetoothLowEnergy` (ChromeOS), `feedbackPrivate`, `fileSystem`, `guestViewInternal`, `mimeHandler*`, `serial`, `socket*`, `sockets.tcp*`, `sockets.udp`, and sub-APIs `management.getPermissionWarningsByManifest`, `management.getSelf`, `management.installReplacementWebApp`. Core APIs — `runtime`, `storage` (local/session), `tabs`, `action`, `scripting`, `declarativeNetRequest`, `webRequest`, `alarms`, `permissions`, `management` (parent), `notifications`, `contentSettings`, `developerPrivate` — have no `desktop_android` platform exclusion in these files; actual behavior still varies by implementation.
- `extensions/common/extension_features.cc` includes `kApiDesktopAndroidNativeMessaging` and `kApiDesktopAndroidNativeMessagingBypassExtensionAllowlist` (enabled by default), and an `#if BUILDFLAG(IS_ANDROID)` block around menu-access-control features; `#if !BUILDFLAG(ENABLE_DESKTOP_ANDROID_EXTENSIONS)` guards some MV2-related behavior.
- Android manifest/API removals are **not** done in upstream: MV2 is still subject to upstream deprecation logic (`extensions/browser/manifest_v2_handler.cc`, `g_allow_mv2_for_testing` test-only override), so MV2 support/allowlisting on a phone product is a product decision/patch unless upstream changes it.

**What upstream M160 actually provides (VERIFIED):** a build configuration (`is_desktop_android=true`) where Chromium's extension system compiles on Android with MV3 parsing, extension pages, service-worker background scripts, DNR, content-script injection, storage APIs, messaging, install-dialog/bridge/menu/toolbar Java code, and developer-private install paths (drag/drop CRX, unpacked). **What upstream does not provide:** a shipping phone browser UX for extensions, guarantees for every desktop extension (Chrome Web Store install flow, MV2 catalogs, popup sizing on phones, NTP overrides, off-store policy, background-process keepalive, DevTools), or stability guarantees — the source itself labels it experimental.

### 9.2 Project-by-project capability matrix

Legend: **Yes (upstream)** = works in upstream M160 desktop-Android build (tested or code path verified); **Patched** = implemented by that project via its own patches; **Experimental / Flagged** = exists but disabled/early.

| Capability | Upstream Chromium M160 | Brave Android (Dec 2026) | Aerium Core | Bare | Titanium |
|---|---|---|---|---|---|
| Build gate | `is_desktop_android=true` → `enable_desktop_android_extensions=true`; `enable_extensions_core` builds UI | `is_desktop_android` build + runtime **`brave-android-extensions` flag off by default**; enables `WebContentsDiscard`, `LazyBrowserInterfaceBroker`, `LoadAllTabsAtStartup` overrides | `is_desktop_android` args + patches `0001` (wiring) and `0008`–`0013` | `is_desktop_android=true` + 524 patches | `is_desktop_android=true` + Vanadium patches + `patch.sh` |
| CRX installation | **Yes (upstream code path)**: `developerPrivate.installDroppedFile` `.crx` on Android (`CrxInstaller`), download-based CRX via `download_crx_util` when off-store/webstore allowed; no dedicated phone picker UI evidenced upstream | **Yes, via drag/drop onto `brave://extensions`** (confirmed by Brave dev in issue #59354 comments; dedicated "Install CRX" UI planned); CWS install supported behind flag | **Patched**: `0008` install from trusted catalogues (`download_crx_util.cc`), `ExtensionsApi.install(Activity, File, Consumer<Integer>)` for `.crx` | **Patched**: extension manager UI with Install CRX (CRX3 verification via `crx_file::Verify`), download watcher (`BareCrxDownloadWatcher`), bundled uBlock CRX | **Patched**: bundled extension assets, local CRX/ZIP install via built-in "Titanium Extension for Android" options page |
| Unpacked extensions | **Yes (upstream code path)**: `developerPrivate.loadUnpacked` with Android SAF/content-URI handling | **Yes** (issue #59354: load unpacked or `.crx`) | **Patched**: `0011` unpacked from device storage via SAF (`VirtualDocumentPath`, `unpacked_installer.cc`, l10n fixes) | **Patched**: Load unpacked in manager UI; developer_private extension changes | **Patched**: `chrome://extensions` → Developer mode → Load unpacked (SAF picker); `extensions/renderer/dispatcher.cc` `#if !BUILDFLAG(IS_ANDROID)` → `#if 1`; SAF l10n fixes |
| Chrome Web Store | Not fully evidenced as phone UX upstream; upstream builds can navigate to CWS | **Yes** behind flag; CWS laid out for desktop mode; issue #62519 requests Brave-hosted MV2 catalog integration on Android | Trusted catalogues via `0008`; UI in private Aerium UI layer | **Yes**: CWS laid out as phone list; offers to install downloaded `.crx` | **Yes**: CWS, Opera Add-ons, Microsoft Edge Add-ons; forces desktop mode for `chromewebstore.google.com` |
| MV3 | **Yes (upstream tests)**: manifest parse/validate, service worker, DNR, content scripts, storage, messaging | **Yes** (issue #59354: supports MV3 and MV2) | Supported via Chromium + patches (phone UI/process patches) | Supported via Chromium + patches | Supported via Chromium + patches |
| MV2 | Upstream Chromium code present; **deprecation logic still applies** (`ManifestV2Handler`, `g_allow_mv2_for_testing` test-only) unless product patches it | **Yes** (issue #59354); MV2 `browserAction`/`pageAction` renderer crash on Android fixed (issue #62592, closed, confirmed by user on Nightly; Dec 2026); #62519 open for Brave-hosted MV2 catalog | Not specifically exempted in inspected defaults/patches (grep found no `g_allow_mv2`/`kNone`); relies on M160 behavior | **Patched**: `0000054.patch` changes `extensions/browser/manifest_v2_handler.cc` to restore MV2 behavior | **Patched**: `g_allow_mv2_for_testing = true`; `MV2DeprecationStatus::kNone`; `browser_action.json`/`page_action.json` in `api_sources.gni` |
| Background service workers (MV3) | **Yes (upstream test)**: `ServiceWorkerBasedExtension` | Works via Chromium; Brave enables tab/WebContents feature overrides required by extensions tab APIs | **Patched**: `0010` keeps extension processes foreground (`ChildProcessLauncherHelperImpl`); `0013` keeps extensions working in Aerogel tabs (WebContents, `web_request_api.cc`, `process_manager.cc`) | **Patched**: process-manager patches (`0000094`, `0000616` etc.) | **Patched**: extension process priority `IMPORTANT`, crash reload, `tabs_api.cc` null guard/UAF fixes |
| Content scripts | **Yes (upstream test)**: `ContentScriptInjection` | Works via Chromium | Works via Chromium + UI/popup patches | Works via Chromium + patches | Works via Chromium; renderer dispatcher Android gate patched |
| Extension APIs | Upstream core APIs without `desktop_android` exclusion: runtime, storage, tabs, action, scripting, DNR, webRequest, alarms, permissions, management (parent), notifications, contentSettings, developerPrivate. Native messaging has dedicated `kApiDesktopAndroidNativeMessaging*` features (enabled by default). Explicitly excluded on `desktop_android`: app.*, automation, serial, socket*, sockets.*, fileSystem, mimeHandler*, guestViewInternal, bluetoothLowEnergy, audio, feedbackPrivate, some `management.*` sub-APIs | Same upstream API surface + Brave patch set (1,674 patch files); real-world bugs reported and fixed around tabs API, notifications, incognito access, popups (issues #62854, #62881, #62890, #62949, #62999, #63155) | Patches maintain/adapt APIs: `settings_overrides`, web_request, process manager, tabs; `ExtensionsApi.java` public API (list/setEnabled/setAllowedInAerogel/setPinned/remove/openOptions/openPopup/install/observe) + `ExtensionInfo` | Patches for extension_info_generator, developer_private_functions, bundled extensions loader, external_provider, install dialog; uBlock Origin 1.75.0 ships unmodified and works | Patches for desktop_android manifest feature, settings_overrides, incognito windows, tabs_api fixes, MV2 actions |
| Permissions | Upstream permission features have no `desktop_android` exclusion for core permissions; install dialog bridge exists in Android UI code | Works via Chromium; bugs around popups/permissions being fixed | Install dialog/UI hosted by private UI layer | Install dialog patched; Android UI | Install dialog touch filtering disabled; permissions workarounds |
| Popups / action UI | Upstream Android UI bridges exist (`ExtensionActionPopupContents`, `ExtensionActionsBridge`, `ExtensionsToolbarBridge`, `ExtensionActionContextMenuBridge`); phone toolbar UX is **not** enabled by default in upstream Chrome Android | **Phase 1**: tablets/foldables use upstream toolbar extensions UI; **phones have working extensions but no UI entry point** (issue #59354 body); popup sheet bug fixes ongoing (e.g. #62412) | **Patched**: `0009` shows extensions toolbar and popups on phones (`ToolbarManager`, `toolbar_phone.xml`, WebUI CSS, `ExtensionActionListCoordinator/Mediator/Popup`, `ToolbarPhone`) | **Patched**: ExtensionsMenu sheet/toolbar/popups (patches 0000242, 0259, 0278, 0288, 0292, 0350, 0357, 0364, 0579, 0614 etc.) | **Patched**: phone toolbar/popups, anchoring/resize/file-import workarounds, fullscreen |
| Extension management UI | Upstream `extensions` WebUI + Android bridges (`ExtensionsMenuBridge`, `ExtensionDeveloperPrivateBridge`, `ExtensionUtilBridge`, install dialog); `ExtensionUi.isEnabled(profile)` backend-gated | `brave://extensions` + Settings → Extensions (phones, on/off switches, Discover/Manage entries, `BraveExtensionsPreferences`, `ExtensionsSettingsBridge`); bugs open for the Remove button (#62118), context-menu long-press (#62711), sidebar panels (#62949), and internal pages on phones (#62999) | Private Aerium UI supplies management; core API exposes list/enable/pin/remove/options/popup; settings/site/onboarding UI patches | Full manager UI patched in (Enabled/Allow in Incognito switches, Install CRX, Load unpacked, Update all) | Built-in Titanium Extension for Android options page + `chrome://extensions` developer mode + per-extension Allow in Incognito |
| DevTools | No Android DevTools front-end in inspected M160 files | Not evidenced (user requested in Dec 2026) | **Patched**: `0012` DevTools on phones | Not evidenced | Not evidenced (patched extension context menu only) |

### 9.3 What Obsidian must implement itself (regardless of approach)

Even if Obsidian builds with `is_desktop_android=true` and gets upstream's extension core:

1. **Engine API for extensions:** an `ExtensionsApi` in `//obsidian/api` (list, enable/disable, allow in private, pin/unpin, remove, install CRX/ZIP/unpacked via SAF, open options, open popup, update, observe changes) implemented in `//obsidian/bridge` over Chromium's `ExtensionRegistry`, `ExtensionService`, `ExtensionManagement`, `ExtensionsMenuBridge`/`ExtensionUi`/`ExtensionActionsBridge`, and `developerPrivate` functions.
2. **Management/picker UI in Obsidian's Compose design:** extension list screen with toggles, details/permissions, uninstall, "Load unpacked" (SAF), "Install from file (.crx/.zip)", optional Web Store browser view (with desktop-mode layout and file picker), error reporting, and settings storage (DataStore keys).
3. **Toolbar/popup host:** a way to show pinned extension actions in Obsidian's toolbar and anchor a popup WebContents/`ExtensionActionPopupContents` over Compose, handle popup lifecycle, sizing, touch/back/fullscreen, and permission prompts.
4. **Policy/feature decisions:** whether to allow Chrome Web Store, off-store CRX installs, and MV2 extensions; whether to ship a bundled MV2 uBlock Origin-style extension (licensing/aggregation) or rely on the Rust adblock; what to disable (Safe Browsing allowlists, deprecated extension install prompts).
5. **Background/process policy:** ensure extension renderers/workers survive Obsidian's tab/activity lifecycle (foreground/importance policy, process-management hooks, private/incognito support).
6. **Testing:** a real-device matrix (CWS install, CRX drag/picker, unpacked SAF, MV3 service worker, MV2 browserAction, content scripts, popup, storage, tabs API, private mode, upgrade from existing install) plus a device smoke-test workflow.
7. **Private implementation files are not reusable:** Aerium's UI (`UiProvider`, `aerium_ui_java`) is in a private repo requiring `AERIUM_UI_KEY`, and its code is GPL-3.0-only. Bare/Titanium patches are permissively/GPL-2.0 licensed respectively, but copying large patch series creates maintenance debt with every Chromium update.

### 9.4 Approach assessment for Obsidian

- **Upstream M160 with `is_desktop_android=true`** is the only choice that keeps Obsidian close to upstream; it provides a tested MV3 core and platform hooks, but the phone product layer (toolbar UI, CRX/unpacked UI, MV2 policy, popup UX, background keepalive, DevTools) is not turnkey. Expect to write and maintain **~10–20 Chromium patches** (mostly Android UI/toolbar/process/picker glue) rather than Aerium's 52 / Bare's 524 / Titanium+Vanadium's hundreds.
- **Brave Android** proves demand and shows the realistic maturity curve: Phase 1 landed **Nov 19, 2026** behind an off-by-default flag, only tablets/foldables have a UI entry point, and the follow-up bug list in December 2026 (MV2 renderer crash, popup sheet closing, context menu gestures, click handling, notification names, incognito access, side panels, internal pages, uBlock in private tabs, missing CRX install button) shows how much phone UX work remains. It is not an embeddable engine for Obsidian, and its public source does not ship a reproducible free-CI build for third parties.
- **Aerium, Bare, Titanium** demonstrate the full patch recipe for phone extensions, but all three fork Chromium's UI; adopting them wholesale is the wrong architecture for Obsidian and (for Aerium/Titanium) licensing-incompatible.
- **Recommendation:** build Chromium with `is_desktop_android=true` (which enables `enable_desktop_android_extensions`), keep upstream extension core, add an Obsidian `ExtensionsApi`/UI behind a feature flag, and **defer desktop-extension shipping until the core browser migration (sections 2, 12) is stable** unless extensions are a launch requirement. If extensions are mandatory for v1, treat the items in §9.3 as a separate workstream with its own device test matrix and an explicit Chromium-patch budget.

---

## 10. Licensing (Task 7)

### 10.1 Five-project license matrix (VERIFIED SOURCE)

| Project | Own code license | Patch/derived code | Notable bundled/3rd-party terms | Reusable in a permissive Obsidian? | Obligations if reused |
|---|---|---|---|---|---|
| **Upstream Chromium** (`160.0.8195.60`) | BSD-3-Clause | — | Third-party licenses (Apache-2.0, MIT, LGPL, MPL, etc.); Chrome-branded codecs/FFmpeg bring patent/royalty considerations; Google APIs/branding absent in Chromium builds | **Yes** | Retain BSD copyright/conditions/disclaimer in source and binary; ship Chromium's third-party notices/credits; no endorsement use of names; evaluate codecs separately |
| **Brave** (`brave-core` `1.104.32`) | MPL-2.0 | Patches to Chromium files: Brave's changes MPL-2.0; underlying Chromium BSD-3 | Brave trademarks, proprietary services/API keys (dummy values allowed for non-official builds), Widevine/codecs in official release config | Only MPL-compatible pieces with file-level notice; not a useful code source for Obsidian | MPL-2.0: keep notices, publish source of modified MPL files; trademarks not granted |
| **Aerium Core** (`fe3d179…`, pin `160.0.8195.84`) | **GPL-3.0-only** (SPDX headers, LICENSE/NOTICE) | Aerium's changes inside patches GPL-3.0-only; Chromium code in patches stays BSD-3; `crl_set.bin` BSD-3 | `NOTICE` explicitly excludes "Aerium" name/logo and `com.aeriumbrowser.android` from GPL grant | **No** for a non-GPL-3.0 distribution; studying/architectural patterns only (clean-room). **Yes** only if entire combined APK distributed under GPL-3.0 | GPL-3.0: complete corresponding source of combined work under GPLv3, notices, installation information (anti-tivoization), no extra restrictions; trademarks excluded |
| **Bare** (`4cf0cd3…`, v2.3.0) | BSD-3-Clause | Chromium-derived patches remain BSD-3; new files mostly Apache-2.0 (~50 files) | Bundled unmodified uBlock Origin 1.75.0 CRX **GPL-3.0** (mere aggregation); vendored ZXing 3.5.4 Apache-2.0 | **Yes** for per-patch reuse with per-file provenance audit and notices | BSD-3: retain copyright/conditions/disclaimer; Apache-2.0: license/NOTICE, mark modified files, patent grant; keep uBlock unmodified and aggregated with its GPL-3.0 license/source offer; keep `NOTICE` |
| **Titanium** (`d81aa66…`) + **Vanadium** (`112d89e…`, 313 patches) | **GPL-2.0** (Titanium LICENSE) | Vanadium patches **GPL-2.0-only** (with Apache-2.0/FTL/WebView notes) | Bundled extensions at build time carry their own licenses; GrapheneOS hardening assumptions | **No** — GPL-2.0-only is incompatible with GPL-3.0 and with permissive/Apache-2.0-style distribution; re-implement concepts independently | GPL-2.0-only: complete corresponding source under GPLv2-only, no additional terms |
| **Obsidian** (target; `00f0eea…`) | **No root LICENSE file** | — | `native/obsidian-adblock` wraps `brave/adblock-rust` v0.13.5 **MPL-2.0**; prebuilt `.so` binaries; runtime filter lists EasyList/EasyPrivacy dual GPL-3.0+/CC-BY-SA-3.0 | Needs a root license decision | MPL-2.0: keep `NOTICE`, make MPL-covered source (including modifications) available; add `LICENSE`/`NOTICE`; publish Chromium third-party notices |

### 10.2 Recommended licensing architecture

1. **Do not copy GPL-3.0 (Aerium) or GPL-2.0-only (Titanium/Vanadium) code** into Obsidian unless Obsidian deliberately relicenses: GPL-3.0-only for Aerium-derived work (which also forces release of Obsidian's Compose app, bridge and build scripts), or GPL-2.0-only for Titanium/Vanadium (incompatible with GPL-3.0 and with permissive components). Architectural study is fine; write the `//obsidian/api` and `//obsidian/bridge` code from scratch and document provenance.
2. **Use upstream Chromium (BSD-3) as the base**, pinned by tag/commit. Reuse **Bare patches only selectively** after per-patch provenance review (files with Apache-2.0 headers require Apache-2.0 compliance; Chromium-derived hunks remain BSD-3). Prefer writing small original patches over importing large series.
3. **Obsidian's own code:** add a root `LICENSE` (e.g., Apache-2.0 or BSD-3-Clause) and `NOTICE`; keep `native/obsidian-adblock` MPL-2.0 notices and source availability obligations; include Chromium's generated third-party license/credits screen (`about:credits`/LICENSES).
4. **Extensions/licensing:** if bundling uBlock Origin CRX, ship it unmodified as an aggregate with GPL-3.0 license and source offer (as Bare does); if bundling other extensions, check each license. Allowing arbitrary CWS extensions at runtime is a user-installed aggregate, but review store policy and trademark rules.
5. **Codecs and branding:** `proprietary_codecs=true` / `ffmpeg_branding="Chrome"` raises H.264/AAC patent/royalty questions (Bare, Aerium, Titanium enable them; Obsidian's current `args.gn`/pin disables them, which breaks much site video). Keep Obsidian's name/icon/`applicationId`; avoid Google/Aerium/other trademarks. `is_official_build=true` for release builds.
6. **No license contamination from Obsidian's existing scaffolding:** its `chromium/patches/README.md` already prohibits GPL-2.0/GPL-3.0 code from Titanium/Vanadium/Aerium; the current claimed patches are unbuilt reference text and should be replaced with real, provenance-tracked patches.

---

## 11. Chromium update strategy

1. **Single source of truth:** `chromium.pin` (tag + commit) and a small `args.gn`/patch series in the build repo (public). Use the same structure Aerium (`chromium.pin`, `apply.sh`, `refresh.py`) and Bare (`VERSION`/documented patch series) use, written clean-room.
2. **Pin choice:** move off Obsidian's unbuilt M147 (`147.0.7727.137`) to a newer verified tag. Candidates: **`160.0.8195.60`** (upstream source inspected and partially built in this report: checkout + Android arm64 GN + `//base:base` compile), `160.0.8195.84` (Aerium's pin, built by Aerium), and `159.0.8154.112` (Bare/Titanium/Vanadium base, built by those projects). This feasibility experiment targets `160.0.8195.60`.
3. **Watcher:** a scheduled workflow (daily/weekly) compares `chromium.pin` against chromiumdash's latest Android stable; when a new stable tag appears, open a PR that bumps the pin, rebases patches (`git am -3`/`git apply --index`), and runs build + smoke tests. Aerium has an `upstream-watch.yml` doing this; replicate the idea cleanly.
4. **Cadence:** Chromium ships a stable major about every 4 weeks plus security patches. Budget one rebuild cycle per major (using the staged pipeline) and a hotfix path for critical CVEs (keep the previous pin buildable and a fast-tracked security rebuild job). With ~12–24+ h staged CI per build, start the bump immediately when a tag lands.
5. **Patch discipline:** keep Obsidian's patch series minimal (engine wiring, manifest package/label/versionCode, UI/Activity hooks, optional extension phone UX, adblock native hook, branding removals). Each patch gets an owner, a reason, and a rebase test. Avoid the 52–524 patch scale of the fork projects.
6. **Testing on each bump:** compile-only CI on PR; device smoke test (browse, tabs, downloads, private mode, adblock, data clearing, extensions if enabled, upgrade over previous APK); track KPI: time from upstream tag to Obsidian release; keep a rollback build on the previous pin.
7. **Version code/name:** verify `android_override_version_code`/`_name` support on the chosen pin (Bare uses it on M159 via plain `declare_args`; Aerium needed patch `0038` on M160 for version-code override). Ensure monotonically increasing versionCode for APK updates.
8. **Upstream engagement:** where Obsidian's needs align with upstream (desktop-Android extension UX, MV2 policy, phone toolbars), prefer upstreaming small fixes (crbug `546631276` tracks extension consolidation) to reduce future rebase cost; keep local patches as thin as possible.

---

## 12. Recommended implementation roadmap

Phases assume a build-capable public repo and free GitHub-hosted runners with the staged design in §7; durations are ESTIMATES and should be validated in Phase 0.

| # | Stage | Work / dependencies | Risks | Exit criteria |
|---|---|---|---|---|
| 0 | **Spikes (2–4 weeks)** | (a) Reproduce a full pinned `chrome_public_apk` arm64 build through the staged public CI pipeline; (b) prove Obsidian's Compose/Room/DataStore module can be built by Gradle into AAR(s), linked into `chrome_java`, and hosted around a Chromium tab surface in a Chromium Activity; (c) minimal extension spike on a device if extensions are a launch requirement | Compose-in-GN integration; Activity/window ownership; CI storage/time; unknown RAM limits at `-j2` | Signed arm64 APK with Obsidian identity opens a Chromium tab and shows an Obsidian Compose screen |
| 1 | **Repository & licensing prep** | Decide license (permissive vs GPL-3.0), add root `LICENSE`/`NOTICE`, create public build repo, pin Chromium (`160.0.8195.60` or newer verified), generate release keystore + secrets (never committed), clean up stale Obsidian `chromium/` docs | License decision gates code reuse; debug-signed installs need key transition; public repo visibility | Written license decision; `LICENSE`; pin + keystore + public repo ready |
| 2 | **Staged CI build pipeline** | Implement own checkpoint workflow: `maximize-build-space`, manual root cleanup, `autoninja -j2`, ≤350 min stages, two-slot artifact checkpointing, deterministic-failure marker, auto-resume with attempt cap, release artifact retention ~30 days, symbol/R8 archive | OOM/runner termination; ~20+ GB artifacts; retention expiry; no-payment limits | Two consecutive clean rebuilds of the pinned tree complete hands-off and publish a signed APK |
| 3 | **Clean-room engine bridge** | Add `//obsidian/api` (Java interfaces) and `//obsidian/bridge` (Java impls calling Chromium `Tab`/`TabModelSelector`/`Profile`/`ChromeActivity`), `@ServiceImpl`/ServiceLoader entry, one GN wiring patch, R8 keep rules; compile into `chrome_public_apk` | Chromium Java API churn each bump; R8/ServiceLoader stripping; JNI registration | Bridge methods callable from a test Activity inside the Chromium APK; staged build green |
| 4 | **Obsidian SPI v2 + adapter** | Reshape `BrowserEngineController` to engine-neutral handles/events (no `View`, `ValueCallback`, WebChromeClient types); implement Chromium controller + Kotlin facade; update `ObsidianBrowserApp`, `ChromiumEngineLoader`, `BrowserViewModel` call sites; keep WebView flavor behind a flag during transition | ~40 SPI methods; main-thread/Compose coroutine bridging; behavior drift from WebView | Both flavors compile; domain unit tests pass; Chromium flavor has no `android.webkit` imports in UI |
| 5 | **Rendering, navigation & UI hosting** | Host Chromium tab content in Compose/Chromium Activity; URL/title/progress/favicon callbacks; back/forward/reload/stop; homepage/Quick Access surface; desktop mode; zoom/find-in-page; suppress Chromium's own browser chrome where needed | Window/insets/keyboard/accessibility; NTP/startup interactions; Compose navigation shell | User can browse arbitrary sites with Obsidian address bar, homepage/Quick Access and desktop mode |
| 6 | **Tabs, profiles & lifecycle** | Map Obsidian tab IDs to Chromium tabs; tab strip/switcher/close/restore; private/incognito OTR profiles; process-death restore; foreground/background hooks; multi-window/config changes; orphan profile cleanup; decide Room `saved_tabs` vs Chromium `TabPersistentStore` ownership | Double restore; OTR cleanup; memory/backgrounding | Multi-tab, restore, private tabs, rotation/background/foreground pass device tests |
| 7 | **Downloads, files & permissions** | Chromium download delegates → Obsidian download path/SAF; Room download records/UI; media saving; notifications; file chooser; JS dialogs; HTTP auth; popups/new-window routing; fullscreen | Scoped storage/SAF; content URIs; background download service; MIME handling | Download/upload, file chooser, media save, notifications work inside Obsidian UI |
| 8 | **Privacy, security & adblock** | Phase A: `CookieSettings`, OTR profiles, `BrowsingDataRemover`/history clearing, HTTPS upgrades, WebRTC policy, user scripts for fingerprint/zoom/viewport/cosmetic rules, SSL error handling, DNS monitor. Phase B: native `URLLoaderThrottle`/network component calling Rust adblock via JNI; popup/redirect/service-worker parity; safe-browsing substitute | Highest effort: Rust↔C++ integration in Chromium network stack, performance, parity gaps | Agreed privacy/adblock test matrix passes on device; no WebView hooks in Chromium flavor |
| 9 | **Extensions (optional/flagged)** | If required: `ExtensionsApi` + bridge, Compose management UI, SAF CRX/ZIP/unpacked install, popup/toolbar host, policies for CWS/MV2/off-store, background keepalive, and any minimal Chromium patches; else keep upstream feature disabled | Phone UX gaps; Chromium patch creep; security of arbitrary extensions; licensing of bundled extensions | Feature-flagged extension matrix passes: CRX, unpacked, CWS, MV3 service worker, content scripts, popup, private mode, uninstall/disable |
| 10 | **Compatibility testing** | Automated + manual matrix: all Obsidian features, video/codecs, upload/download, popups, permissions, zoom/find, dark mode, accessibility, multi-tab stress, in-place upgrade from WebView build (Room/DataStore preserved, cookies not), Android 10–16 arm64 + x64 emulator | Regressions; cookie/session loss; minSdk floor; codec gaps; signing continuity | Sign-off matrix with no P0 regressions; migration notes published |
| 11 | **Production release & update process** | Release signing, APK/AAB, R8 mapping + native symbols, versionCode scheme, GitHub release workflow, third-party license/credits screen, privacy/trademark notices, pin watcher + bump runbook + security rebuild playbook | Key custody; store review of browser/extension capabilities; rebuild turnaround for CVEs | First production release shipped; one end-to-end Chromium bump rehearsal complete |

**Open decisions for the Obsidian team**

- Is Obsidian willing to be GPL-3.0 (Aerium code reuse) or must it stay permissive/proprietary (clean-room only)?
- Are desktop Chrome extensions (CWS / uBlock Origin / MV2) required at launch, or is the Rust adblock sufficient for v1?
- Is Android 7–9 support required (Chromium desktop-Android expects Android 10+/API 29)?
- Is H.264/AAC video playback required (proprietary codecs)?
- Can the Chromium build repo be public, and who owns ongoing rebuilds/security patching?
- What is the acceptable UX for losing WebView cookies/sessions on upgrade, and how is the signing key transition handled?

---

## 13. Reproducibility & source index

### 13.1 This repository

| File | Purpose |
|---|---|
| [`README.md`](README.md) | Overview and workflow table |
| [`scripts/resource_probe.sh`](scripts/resource_probe.sh) | Runner CPU/RAM/disk/swap/download/compile/cleanup probe |
| [`scripts/chromium_feasibility.sh`](scripts/chromium_feasibility.sh) | Bounded depot_tools + pinned checkout + Android arm64 `gn gen` + time-boxed `//base:base` compile |
| [`.github/workflows/resource-probe.yml`](.github/workflows/resource-probe.yml) | Manual probe workflow (`workflow_dispatch`) |
| [`.github/workflows/chromium-feasibility.yml`](.github/workflows/chromium-feasibility.yml) | Manual feasibility workflow (`workflow_dispatch`, 360-min timeout, `maximize-build-space`) |
| [`results/resource-probe.json`](results/resource-probe.json) | Raw measurement JSON from run `52368061482` |
| [`results/feasibility-52370648314/`](results/feasibility-52370648314/) | Definitive feasibility artifact: JSON, phase logs (`compile_base_attempt1.log`, `gn_gen.log`, `gclient_runhooks.log`, `checkout_chromium.log`, `install_build_deps.log`), `commit.env` |
| [`results/feasibility-run1-52368066595.json`](results/feasibility-run1-52368066595.json) | First feasibility attempt JSON (depot_tools bootstrap failure, retained for transparency) |

### 13.2 Primary sources inspected

**Obsidian (read-only audit, commit `00f0eeaf098e30c0c2ffbe95f5b4ad135bd4786e`):** `app/build.gradle.kts`, `obsidian_core/build.gradle.kts`, `obsidian_core/src/main/java/com/example/engine/BrowserEngine.kt`, `.../ChromiumEngineLoader.kt`, `.../WebViewController.kt`, `app/.../ObsidianBrowserApp.kt`, `app/.../ui/BrowserScreen.kt`, `app/.../ui/BrowserViewModel.kt`, `chromium/chromium.pin`, `chromium/args.gn`, `chromium/patches/0001..0003`, `chromium/bridge/README.md`, `chromium/bridge/BUILD.gn.template`, `CURRENT_STATE.md`, `.github/workflows/build-apk.yml`, `native/obsidian-adblock/`.

**Upstream Chromium tag `160.0.8195.60` (commit `c63758ea9983d2ff472db32bdb71892d3cae06c5`):**

- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/extensions/buildflags/buildflags.gni>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/chrome/browser/extensions/desktop_android_extensions_browsertest.cc>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/chrome/browser/ui/android/extensions/BUILD.gn>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/chrome/browser/ui/android/extensions/java/src/org/chromium/chrome/browser/ui/extensions/ExtensionUi.java>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/chrome/browser/extensions/api/developer_private/developer_private_functions.cc>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/chrome/browser/download/download_crx_util.cc>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/extensions/browser/manifest_v2_handler.cc>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/extensions/common/extension_features.cc>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/extensions/common/api/_api_features.json>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/extensions/common/api/_permission_features.json>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/docs/android_build_instructions.md>
- <https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/docs/linux/build_instructions.md>
- Crbugs referenced in source: `356905053` (experimental desktop Android extensions), `546631276` (extension buildflag consolidation), `474161414` (Android install prompt fallback TODO).

**Aerium Core (`aerium-browser/aerium-browser-core`, commit `fe3d179481c8726ab8556c293025756b6a6d40d9`):** <https://github.com/aerium-browser/aerium-browser-core> — `chromium.pin` (`160.0.8195.84`), `args.gn`, `api/`, `bridge/`, `patches/0001`, `0008`–`0013`, `.github/workflows/build.yml`, `auto-resume.yml`, `.github/actions/stage/action.yml`, `.github/scripts/pack-checkpoint.sh`, `checkpoint-slot.sh`, `build.sh`, `LICENSE`, `NOTICE`. Observed CI run `51555654076` (12.09 h wall; 22.72 GB checkpoint artifact) and 90 successful `Build` runs via public GitHub API during the prior audit.

**Brave:** <https://github.com/brave/brave-core> (commit `77d2de02334ce45708ae98c4fbb5d88781742c1c` inspected), <https://github.com/brave/brave-browser>; issue <https://github.com/brave/brave-browser/issues/59354> ("[Android] Enable extensions on Android behind the BraveAndroidExtensions flag", closed 2026-11-19; comments through 2026-12-18), PRs <https://github.com/brave/brave-core/pull/40242>, <https://github.com/brave/brave-core/pull/40844>, issues <https://github.com/brave/brave-browser/issues/62519>, <https://github.com/brave/brave-browser/issues/62592>, <https://github.com/brave/brave-browser/issues/62118>, <https://github.com/brave/brave-browser/issues/62412>, <https://github.com/brave/brave-browser/issues/62711>, <https://github.com/brave/brave-browser/issues/62949>, <https://github.com/brave/brave-browser/issues/62999>, <https://github.com/brave/brave-browser/issues/63155>; files inspected: `package.json`, `README.md`, `build/commands/scripts/buildChromiumRelease.ts`, `build/commands/lib/config.ts`, `browser/extensions/android/*`, `browser/ui/android/extensions/*`, `android/java/org/chromium/chrome/browser/settings/BraveExtensionsPreferences.java`, `patches/*`.

**Bare Browser (`BareBrowser/bare-browser`, commit `4cf0cd34d67f4e7b4a75a612439c6f3454526015`, v2.3.0):** <https://github.com/BareBrowser/bare-browser> — `README.md`, `BUILDING.md`, `docs/build-from-source.md`, `docs/build-constraints.md`, `patches/0000054.patch` (MV2), extension/UI patches (`0000094`, `0000118`, `0000151`, `0000157`, `0000170`, `0000181`, `0000196`, `0000242`, `0000259`, `0000278`, `0000288`, `0000292`, `0000350`, `0000357`, `0000364`, `0000579`, `0000614`), `third_party/ublock_origin/`, `LICENSE`, `NOTICE`.

**Titanium (`jqssun/android-titanium-browser`, commit `d81aa6627983aa72d9213d5e886ac306753decf1`) + Vanadium (`112d89e35f651ac4d3b46d59cca592cb63f26e75`):** <https://github.com/jqssun/android-titanium-browser>, <https://github.com/GrapheneOS/Vanadium> — `README.md`, `patch.sh`, `build.sh`, `args.gn`, `.github/workflows/build.yml`, `extensions/`, `LICENSE`; Vanadium `LICENSE`, `patches/` (313).

**GitHub platform docs at time of writing:**

- <https://docs.github.com/en/actions/reference/limits> (6-hour hosted job limit; storage limits table)
- <https://docs.github.com/en/billing/concepts/product-billing/github-actions> (free standard runners on public repos; cache 10 GB/repo; overage rates)
- <https://docs.github.com/en/actions/how-tos/manage-workflow-runs/remove-workflow-artifacts> (90-day default retention, deletion)
- <https://github.com/actions/upload-artifact#retention-period> (retention 1–90 days)
- <https://github.com/actions/cache#cache-limits> (10 GB/repo; 7-day unused eviction)
- <https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching>

**External storage pricing (evaluated, not used):** <https://developers.cloudflare.com/r2/pricing/> (10 GB-month free tier), <https://www.backblaze.com/cloud-storage/pricing> (first 10 GB free).

---

*All measurements are from the run IDs and artifact files cited above. Anything labeled CLAIM or ESTIMATE has not been reproduced end-to-end and should be re-validated before production commitments.*
