# Obsidian Chromium Migration — Concise Report

**Repository:** <https://github.com/mdmarufhi509-droid/obsidian-chromium-build> (public) · **Target:** [Obsidian](https://github.com/jacj90021-sys/Obsidian) commit `00f0eeaf…` (read-only audit) · **Measured:** 2026-12-28 UTC

**Scope:** research, measurements and feasibility only. No full Chromium/APK production build, no paid runner/service, no changes to Obsidian.

**Labels:** **Measured** = produced by this repo's free public GitHub-hosted workflow runs (raw JSON in [`results/`](results/)). **Verified source** = read from pinned source/git/API. **Claim/Estimate** = project docs or extrapolation, not reproduced end-to-end.

## 1. Five-project comparison

| Project (revision inspected) | Architecture | Build / CI | Extensions & licensing | Fit for Obsidian |
|---|---|---|---|---|
| **Upstream Chromium** (`160.0.8195.60`, `c63758ea…`) | Chromium Java/Android UI; no third-party engine API | Standard GN/Ninja `chrome_public_apk`; measured partial run below | Experimental desktop-Android extensions; **BSD-3-Clause** + third-party notices | **Recommended base** |
| **Brave** (`brave-core` `77d2de0…`, v1.104.32) | Brave-branded Chromium UI; no engine API | `pnpm run init/sync/build --target_os=android`; no public hosted build workflow in `brave-core` | Android extensions behind off-by-default `brave-android-extensions` flag; **MPL-2.0** | Not a practical base; useful evidence |
| **Aerium Core** (`fe3d179…`, pin `160.0.8195.84`) | 52-patch Chromium + `api/`/`bridge/` engine layer, optional private UI | 24 staged `ubuntu-24.04` jobs × 350 min, `-j2`, checkpoint artifacts, auto-resume | Patches `0008`–`0013`: catalogue/CRX, phone toolbar/popups, process priority, unpacked via SAF, DevTools; **GPL-3.0-only** | Best **architecture blueprint**, not reusable code unless Obsidian is GPL-3.0 |
| **Bare** (`4cf0cd3…`, v2.3.0) | 524-patch Chromium UI fork; no engine API | Local Docker only, no build CI | CRX/unpacked/CWS UI, bundled uBlock Origin 1.75.0, MV2 patch; **BSD-3-Clause**, ~50 Apache-2.0 files, aggregated **GPL-3.0** uBlock CRX | Permissive patch reference; wrong architecture |
| **Titanium** (`d81aa66…`) + **Vanadium** (`112d89e…`) | `sed`-patched Chromium UI; no engine API | Single self-hosted-default workflow; no timeout/disk/checkpoint handling | CWS/Opera/Edge + CRX/ZIP/unpacked, MV2 patches; **GPL-2.0** + Vanadium **GPL-2.0-only** (313 patches) | Avoid code; incompatible licenses |

**Obsidian baseline (verified source):** Kotlin 2.2.10, Compose, AGP 9.1.1, Room v5 (`obsidian_browser.db`), DataStore, minSdk 24, target 36. Engine SPI `BrowserEngine.kt` is WebView-shaped; `ChromiumEngineLoader.kt` expects missing `com.obsidian.chromium.ObsidianChromiumEngineFactory` and pins unbuilt **M147 `147.0.7727.137`**. WebView types leak into `BrowserScreen.kt`/`BrowserViewModel.kt`. `chromium/` has only scaffolding (`args.gn`, claimed patches `0001..0003`, bridge template); no root `LICENSE`. `native/obsidian-adblock` wraps `brave/adblock-rust` v0.13.5 (**MPL-2.0**).

## 2. Recommended architecture

**Architecture B — clean-room Obsidian bridge on pinned upstream Chromium (`chrome_public_apk`/`chrome_public_bundle`).** Keep Obsidian's Compose UI, ViewModel, Room, DataStore, branding and Rust adblock. No standalone full-Chromium AAR exists; Obsidian's Gradle-built UI must be consumed as AAR(s) by Chromium's GN build (least-proven step; needs a spike).

```
Obsidian Compose/Room/DataStore (Gradle → AAR)
  → //obsidian/api (Java engine-neutral interfaces)
  → //obsidian/bridge (Java in chrome_java; calls Chromium Tab/Profile/Activity APIs)
  → pinned upstream Chromium + one small GN wiring patch (+ optional native adblock JNI)
```

- **API/bridge:** engine-neutral tabs/navigation/profiles/downloads/history/settings/optional extensions APIs; no `android.webkit.*`, `View` or `ValueCallback` types. Reshape `BrowserEngine.kt`; remove WebView leaks; initialize Chromium before Profile/Tab use (separate flavors for WebView fallback).
- **GN args:** `target_os="android"`, `target_cpu="arm64"`, `is_desktop_android=true`, `is_official_build=true`, `is_debug=false`, `is_component_build=false`, `symbol_level=0`, `use_siso=false` initially; `chrome_public_manifest_package="com.aistudio.obsidianbrowser.kxmpzq"`; decide `proprietary_codecs` (currently `false` → H.264/AAC breakage).
- **Preserve:** app identity, Compose screens, Room entities/DAOs, DataStore keys, URL utilities, adblock crate/`.so` (keep MPL notice), policy classes, workers, filter-list management.
- **Replace:** `WebViewController`/`WebViewEngineAdapter`, WebView hooks/transport/SSL/JS/popup plumbing, `DataClearingBackend`, download glue, `ChromiumEngineLoader` reflection, WebView imports and stale `chromium/` scaffolding.
- **Data/update caveats:** Room/DataStore carry over; **WebView cookies/site storage cannot migrate** to Chromium's profile (users must re-login). In-place update needs the same signing key as the installed app.
- **Adblock:** Phase 1 = user scripts + Chromium cookie/HTTPS/WebRTC/content settings, OTR profile, `BrowsingDataRemover`; Phase 2 = Chromium native network component/`URLLoaderThrottle` calling Rust `adblock-rust` via JNI. Non-Google Chromium lacks Google Safe Browsing; choose a substitute.

## 3. Actual GitHub runner measurements

**Run [`52368061482`](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368061482) (success; raw [`results/resource-probe.json`](results/resource-probe.json)):** `ubuntu-latest` = Ubuntu 26.04.1 LTS, x86_64, 4 vCPU AMD EPYC 7763, 15.61 GiB RAM (14.19 GiB available), 3.0 GiB pre-existing swap, 144.35 GiB root disk (85.87 GiB free). Probe took 79 s.

| Measurement | Actual value |
|---|---|
| Safe cleanup | Freed **32.70 GiB** → **118.56 GiB free** (removed Android SDK 11.38 GiB, dotnet 6.27 GiB, hostedtoolcache 4.18 GiB + CodeQL 1.34 GiB, ghcup 3.71 GiB, swift 3.51 GiB, powershell 1.33 GiB, msedge 0.67 GiB, apt/tmp cleanup) |
| Download speed | **284.768 MB/s = 2.278 Gbit/s**: 100 MiB ranged GET from `dl.google.com`, HTTP 206, 0.368 s |
| Synthetic compile | **4 s** for 64 C++17 TUs (`-O2`, 4 parallel, g++ 15.2.0, exit 0) — sanity probe only, **not Chromium** |

**Interpretation (estimate):** RAM, not CPU/network, is binding. With ~14.2 GiB available, `-j2` is the realistic Chromium parallelism (`-j3` has been OOM-killed in Aerium comments). Default root disk is too small for a full build unless expanded/cleaned.

## 4. Chromium checkout results

**Run [`52370648314`](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52370648314) (success; commit `ffc3fe8`; raw [`results/feasibility-52370648314/`](results/feasibility-52370648314/)):** pinned tag **`160.0.8195.60`** → commit `c63758ea9983d2ff472db32bdb71892d3cae06c5`. Job 26m41s; experiment 1,474 s (24m34s).

| Phase | Time | Exit | Evidence |
|---|---:|---:|---|
| Clone `depot_tools` + `ensure_bootstrap` | 1 s + 10 s | 0 | Bootstraps pinned Python/CIPD payload |
| `checkout_chromium` (shallow tag fetch + `.gclient`) | 196 s | 0 | `chromium/` = 8.12 GiB |
| `gclient sync -D --no-history --nohooks` (Android) | 474 s | 0 | `chromium/` = **43.54 GiB** (~80 MB/s effective) |
| `install-build-deps.sh --no-prompt --unsupported` | 58 s | 0 | Ubuntu 26.04 accepted with `--unsupported` |
| `gclient runhooks` | 25 s | 0 | `chromium/` = 44.68 GiB |
| `gn gen out/Feasibility` (Android arm64) | 12 s | 0 | **72,203 targets** from 4,836 files in **10,894 ms**; `out/` 0.61 GiB |

- Build mount created by `maximize-build-space@v10` (`root-reserve-mb: 16384`, `temp-reserve-mb: 2048`, `swap-size-mb: 6144`): **98.23 GiB total**; root kept ~10.4–11.1 GiB free.
- After compile: build mount **45.79 GiB used / 52.42 GiB free**; `chromium/` 45.79 GiB; `out/` 1.12 GiB; `MemAvailable` 14.23 GiB and swap total 6.0 GiB (snapshot; peak memory not captured).
- Tool versions: GN 2660, Ninja 1.12.1, Python 3.14.4.
- **First run [`52368066595`](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368066595) failed** in `gn gen` after 622 s because `depot_tools` was not bootstrapped (`python3_bin_reldir.txt not found`); fixed with `ensure_bootstrap` in `ffc3fe8`. All earlier phases exited 0. Retained at [`results/feasibility-run1-52368066595.json`](results/feasibility-run1-52368066595.json).

## 5. Build experiment results

Command: `timeout 2700 autoninja -C out/Feasibility -j 2 base` with `target_os="android"`, `target_cpu="arm64"`, `is_debug=false`, `is_official_build=false`, `is_component_build=false`, `symbol_level=0`, `use_siso=false`, `proprietary_codecs=false`, `ffmpeg_branding="Chromium"`.

- **Measured:** target `base` resolved first try; **630 s (10m30s)**, exit **0**, **3,225/3,225 Ninja steps** (2,650 CXX, 501 `obj/base/base/*`, 85 RUST, 123 ASM, 195 ACTION, 107 AR, 35 CC, 21 COPY, 7 LINK, 2 CXX_MODULE), **2,808 `.o` files**, **0 errors**, final `obj/base/libbase.a`. Phase sum 1,406 s; extra 68 s is snapshot overhead. `out/` grew 0.61 → **1.12 GiB**; build mount free 52.42 GiB.
- **Proves:** on a free runner, depot_tools + pinned M160 + Android sync + GN + real compile works at `-j2` with no OOM/timeout at phase snapshots.
- **Does not prove:** `chrome_public_apk`/bundle compile/link/package/sign, peak RAM during Chrome/Blink/V8 builds, Gradle/Compose AAR integration, device runtime, or extension behavior. **No APK/full build was started.** Staged timing in §§6–8 is an **estimate**.

## 6. RAM / disk requirements

**Verified upstream guidance:** x86-64 Linux, ≥8 GB RAM but **>16 GB highly recommended**, ≥16 GB swap for 16 GB RAM (Linux doc), **≥100 GB free disk** (HDD ~50–80 GB for build), Git + Python 3.9+ + depot_tools, `chrome_public_apk`/`chrome_public_bundle` target ([Android](https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/docs/android_build_instructions.md), [Linux](https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/docs/linux/build_instructions.md)).

| Resource | Free runner measured | Verdict |
|---|---|---|
| 4 vCPU / 15.61 GiB RAM / 6.0 GiB swap with action | Eliminated 45.29 GiB on build mount for checkout+GN; `base` compile only 1.12 GiB | Below upstream's >16 GB RAM recommendation; use `-j2`, expect OOM risk above |
| 98.23 GiB build mount | 52.42 GiB free after `base` compile | Requires cleanup/expansion; lean official/no-symbol args needed; full `out/` will consume much more |
| 6 h job limit | Bounded run 26m41s | Full build cannot fit one job; staged design required |

**Other data points:** Aerium uses `is_official_build=true`, `symbol_level=0`, `use_siso=true`, `-j2`; observed full build ~12.09 h wall and 22.72 GB checkpoint. Bare docs claim **≥32 GB RAM** ("at 16 GB reliably OOM-killed"), **~100 GB disk**, local Docker only. **Estimate for Obsidian:** ~12–24+ h staged runner time, ~20–25 GB per checkpoint, ≥3–6 stages of ≤350 min, plus Compose/Kotlin build and link overhead.

## 7. Checkpoint storage recommendation

**Verified GitHub limits:** hosted job max **6 h**; workflow 35 days; 50 re-runs; 256 matrix jobs. Standard hosted runners are free for **public** repos; larger runners are billed. Artifacts default 90 days (settable 1–90); Actions cache is **10 GB/repo** with 7-day unused eviction; Free plan documents **500 MB** artifact storage and says support cannot raise limits, yet Aerium's public repo held a **22.72 GB** checkpoint artifact. External free tiers (Cloudflare R2 **10 GB-month**, Backblaze B2 **10 GB**) are smaller than one checkpoint and usually need a card.

**Recommendation:** use **GitHub Actions artifacts in the public repo** with two alternating slots (`build-artifact-obsidian-<arch>-a`/`-b`), explicit `retention-days: 10`, and delete the old slot only after the new upload succeeds. Pack with posix tar + `zstd -T0 -3` (upload `compression-level: 0`); preserve nanosecond mtimes if using `siso`, or use `use_siso=false` initially. Sequential ≤350-min jobs restore the newest checkpoint (`actions/download-artifact` with `run-id` for cross-run recovery), compile for a time slice, save to the other slot, and delete the prior slot. Add `auto-resume` on failure/cancel with attempt cap (~5) and a deterministic-error marker to stop loops. Never use Actions cache for a ~20 GB tree. No-payment caveat: do not assume unlimited public artifact storage — keep ≤2 live slots and clean up promptly; a private repo would require self-hosted runners or paid storage.

## 8. Free GitHub Actions feasibility

- **Public standard runners:** compute is free; **6 h/job** and ~98 GiB build volume mean a full Chromium release needs staged checkpointing. Staged feasibility is demonstrated by **Aerium** (24 × `ubuntu-24.04` jobs, `-j2`, two-slot 10-day artifacts, auto-resume): 90 successful Build runs; observed run `51555654076` = **12.09 h wall / 12.07 stage-hours**, checkpoint artifact **22.72 GB**.
- **Aerium vs Brave strategy:** Aerium slices stages, resumes across runs, budgets restore time (30–45 min for ~20 GB), and keeps checkpoints in artifacts. Brave has no public hosted staged workflow; `pnpm` builds assume a persistent workstation/Brave-internal environment. Bare has no build CI (and 16 GB OOMs); Titanium defaults to self-hosted with no checkpoint/disk handling.
- **No-payment realism:** Obsidian can follow the staged pattern clean-room on a public repo with its own signing key and workflow. This work used only free public runners and incurred no charges. Estimate: one rebuild cycle takes ~12–24+ h CI wall time per release; private repos, larger runners, cloud VMs or large external storage would break the no-payment constraint.

## 9. Extension compatibility

**Upstream Chromium M160 (verified source):** `is_desktop_android=true` enables `enable_desktop_android_extensions` and `enable_extensions_core` (`extensions/buildflags/buildflags.gni`), but upstream labels it **experimental** (crbug `356905053`; buildflag consolidation crbug `546631276`). `desktop_android_extensions_browsertest.cc` tests MV3 parse/validate, extension page navigation, **service-worker background**, **declarativeNetRequest**, **content-script injection**, `storage.local`/`session`, property reads and messaging. Android UI/bridge code exists under `chrome/browser/ui/android/extensions/` (menus, toolbar, actions, popups, install dialog, developer-private, side panel/windowing helpers). CRX/unpacked install code paths exist in `developer_private_functions.cc`; `download_crx_util.cc` respects off-store/webstore policy with an Android Browser-fallback TODO (`474161414`). Core APIs have no `desktop_android` exclusion, while app.*, automation, serial/socket*, fileSystem, mimeHandler*, audio, feedbackPrivate and some `management.*` sub-APIs do. MV2 deprecation logic still applies upstream (`manifest_v2_handler.cc`). Upstream does **not** ship a turnkey phone UX for CWS, MV2 catalogs, popup sizing, background keepalive or DevTools.

| Capability | Upstream M160 | Brave Android (Dec 2026) | Aerium / Bare / Titanium |
|---|---|---|---|
| CRX install | Developer-private dropped-file `.crx` + download handler; no dedicated phone picker UI evidenced | Drag/drop onto `brave://extensions`; dedicated Install CRX planned | Patched: catalogue/download/watch + file pickers |
| Unpacked | `loadUnpacked` Android content-URI path | Supported | Patched: SAF picker fixes |
| CWS | Webstore navigation/off-store policy paths; phone UX unproven | Behind flag; desktop-mode layout | Trusted catalogues / CWS phone UI / CWS+Opera+Edge |
| MV2 | Code present; deprecation still applies | Supported; MV2 action crash fixed (#62592); MV2 catalog request open (#62519) | Aerium relies on M160; Bare patches MV2; Titanium patches MV2/browserAction |
| MV3 + service worker + content scripts + storage/DNR/messaging | Covered by upstream browsertests | Works via Chromium; many phone bug fixes ongoing | Chromium core + UI/process patches |
| Permissions/popups/management/DevTools | Android bridges exist; phone toolbar not default | `brave://extensions` + Settings; phones have no toolbar entry point in Phase 1; popup/manager/DevTools bugs open | Patched phone toolbars/popups/manager; Aerium adds DevTools |

**Brave evidence:** issue [`#59354`](https://github.com/brave/brave-browser/issues/59354) landed **2026-11-19** behind off-by-default `brave://flags/#brave-android-extensions`; Phase 1 covers tablets/foldables with upstream toolbar UI, while phones have extensions but no toolbar entry point. Follow-up bugs include popup sheet, Remove button (#62118), context menu (#62711), sidebar panels (#62949), internal pages (#62999), private-tab uBlock (#63155), notifications/incognito/popup issues. Four fork projects had to patch heavily.

**Obsidian must still implement:** an `ExtensionsApi` + bridge (list/enable/disable/private/pin/remove/install from CRX/ZIP/unpacked/open options/popup/observe), Compose management UI, toolbar/popup host, permission prompts, CWS/MV2/off-store policy, background/process lifecycle policy, and device testing. **Recommendation:** keep upstream extension core behind a feature flag and **defer extension shipping until core migration is stable** unless launch-required (then budget ~10–20 Chromium patches for phone UX).

## 10. Licensing

| Project | License | Key obligations / notes |
|---|---|---|
| Upstream Chromium `160.0.8195.60` | **BSD-3-Clause** + third-party licenses | Keep copyright/conditions/disclaimer and credits; codec/patent decision separate |
| Brave `brave-core` v1.104.32 | **MPL-2.0** | File-level notice/source for modified MPL files; trademarks not granted; no real engine API |
| Aerium Core | **GPL-3.0-only** (own code/patches; Chromium remains BSD-3) | Combined APK must be GPL-3.0; name/logo/package trademark excluded; avoid for permissive Obsidian |
| Bare v2.3.0 | **BSD-3-Clause**, some **Apache-2.0**, uBlock Origin CRX **GPL-3.0** aggregated | BSD/Apache notices; keep uBlock unmodified with GPL-3.0 notice/source offer; per-patch provenance audit |
| Titanium + Vanadium | **GPL-2.0** + **GPL-2.0-only** | Incompatible with permissive/Apache or GPL-3.0 plans; avoid code |
| Obsidian target | **No root LICENSE**; adblock-rust **MPL-2.0**; EasyList/EasyPrivacy GPL-3.0+/CC-BY-SA-3.0 | Add `LICENSE` + `NOTICE`; satisfy MPL/source obligations; include Chromium credits |

**Recommendation:** clean-room permissive implementation (e.g. Apache-2.0/BSD-3); reuse only upstream Chromium and selectively Bare patches after per-file provenance review; do not copy Aerium/Titanium/Vanadium code unless deliberately relicensing (GPL-3.0 or GPL-2.0-only); ship Chromium third-party notices and Obsidian's root license.

## 11. Chromium update strategy

- One public source of truth: `chromium.pin` (tag + commit), compact `args.gn` and a small Obsidian-owned patch series; replace M147 scaffolding with a verified pin (`160.0.8195.60` partially built here; `160.0.8195.84`/`159.0.8154.112` built by Aerium/Bare/Titanium).
- Scheduled watcher compares the pin with chromiumdash's latest Android stable, opens a bump PR, rebases patches and runs staged build + smoke tests (blueprint: Aerium `upstream-watch.yml`).
- Cadence: Chromium ships a major about every 4 weeks plus security fixes; budget one staged rebuild per major and a fast-track CVE rebuild path; start bumps immediately, keep the previous pin buildable.
- Keep patches minimal (engine wiring, package/label/versionCode, UI/Activity hooks, optional extension phone UX, adblock hook); require owner/reason/rebase test per patch.
- Verify versionCode override support on the chosen pin; ensure monotonic versionCode and release signing continuity. Where useful (e.g. crbug `546631276`), upstream fixes to reduce rebase burden.

## 12. Recommended implementation roadmap

Estimates assume a public build repo and free hosted runners with §7 staging.

| Phase | Work | Exit criteria |
|---|---|---|
| 0. Spikes (2–4 w) | Full pinned `chrome_public_apk` arm64 build via staged CI; Gradle-built Compose/Room AAR linked into `chrome_java` and hosted with a Chromium tab surface; optional device extension spike | Signed arm64 APK with Obsidian identity opens a Chromium tab and shows a Compose screen |
| 1. Repo/licensing | License decision, root `LICENSE`/`NOTICE`, pin + keystore secrets, replace stale `chromium/` scaffolding | Written decision; public repo/pin/keystore ready |
| 2. Staged CI | `maximize-build-space`, cleanup, ≤350-min stages, `-j2`, two-slot checkpoints, failure marker, auto-resume cap, release/symbol archive | Two hands-off rebuilds publish a signed APK |
| 3. Bridge | `//obsidian/api` + `//obsidian/bridge`, one GN wiring patch, `@ServiceImpl`/ServiceLoader, R8 keep rules | Bridge callable inside Chromium APK; staged build green |
| 4. SPI v2 | Engine-neutral handles/events; Chromium controller + Kotlin facade; remove WebView leaks; keep WebView flavor flag | Both flavors compile; no `android.webkit` in Chromium UI |
| 5. Rendering/navigation | Compose/Chromium tab hosting, URL/title/progress/favicon, back/forward/reload, homepage/Quick Access, desktop mode, zoom/find | Browse arbitrary sites with Obsidian UI |
| 6. Tabs/profiles/lifecycle | Map tab IDs, restore, private OTR profiles, process-death/config changes, background policy, decide Room vs Chromium tab persistence | Multi-tab/restore/private/rotation device tests pass |
| 7. Downloads/files/permissions | Chromium download delegates → Obsidian storage UI, SAF, notifications, file chooser, dialogs, auth, popups/fullscreen | Download/upload/file/media flows pass |
| 8. Privacy/adblock | Phase A settings/user scripts/OTR/data clearing/HTTPS/WebRTC/SSL; Phase B native Rust adblock hook; safe-browsing substitute | Agreed privacy/adblock matrix passes; no WebView hooks |
| 9. Extensions (optional/flagged) | `ExtensionsApi`, Compose manager UI, SAF CRX/ZIP/unpacked, popup/toolbar host, CWS/MV2/off-store policy, keepalive patches | Feature-flagged extension matrix passes |
| 10. Compatibility + release | Device/emulator matrix, migrate notes (cookies lost), video/codec checks, release signing, APK/AAB, license/credits, pin-watcher rehearsal | First production release + one end-to-end bump rehearsal |

**Open decisions:** permissive vs GPL-3.0 licensing; extensions required at v1; Android 7–9 support (desktop-Android expects API 29+); H.264/AAC codecs; public build repo ownership/security patching; cookie-loss UX and signing-key transition.

## Primary sources

- This repo: [`README.md`](README.md), [`scripts/chromium_feasibility.sh`](scripts/chromium_feasibility.sh), [`scripts/resource_probe.sh`](scripts/resource_probe.sh), [`results/resource-probe.json`](results/resource-probe.json), [`results/feasibility-52370648314/`](results/feasibility-52370648314/), [`results/feasibility-run1-52368066595.json`](results/feasibility-run1-52368066595.json); runs [probe](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368061482), [feasibility success](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52370648314), [first attempt](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368066595).
- Chromium M160: [`buildflags.gni`](https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/extensions/buildflags/buildflags.gni), [`desktop_android_extensions_browsertest.cc`](https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/chrome/browser/extensions/desktop_android_extensions_browsertest.cc), [`ui/android/extensions/BUILD.gn`](https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/chrome/browser/ui/android/extensions/BUILD.gn), [`developer_private_functions.cc`](https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/chrome/browser/extensions/api/developer_private/developer_private_functions.cc), [`download_crx_util.cc`](https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/chrome/browser/download/download_crx_util.cc), [`manifest_v2_handler.cc`](https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/extensions/browser/manifest_v2_handler.cc), [Android build docs](https://chromium.googlesource.com/chromium/src/+/refs/tags/160.0.8195.60/docs/android_build_instructions.md).
- Projects: [Aerium Core](https://github.com/aerium-browser/aerium-browser-core), [Brave Core](https://github.com/brave/brave-core), [Brave issue #59354](https://github.com/brave/brave-browser/issues/59354), [Bare](https://github.com/BareBrowser/bare-browser), [Titanium](https://github.com/jqssun/android-titanium-browser), [Vanadium](https://github.com/GrapheneOS/Vanadium), [Obsidian](https://github.com/jacj90021-sys/Obsidian).
- GitHub docs: [Actions limits](https://docs.github.com/en/actions/reference/limits), [Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions), [removing artifacts](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/remove-workflow-artifacts), [upload-artifact retention](https://github.com/actions/upload-artifact#retention-period), [cache limits](https://github.com/actions/cache#cache-limits); external storage evaluated: [Cloudflare R2](https://developers.cloudflare.com/r2/pricing/), [Backblaze B2](https://www.backblaze.com/cloud-storage/pricing).
