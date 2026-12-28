# Obsidian Chromium Build — Research & Feasibility

Public research repository for migrating the **Obsidian** Android browser
(`https://github.com/jacj90021-sys/Obsidian`) from Android System WebView to a
real Chromium engine while keeping Obsidian's Compose UI, branding, Kotlin
code, Room database, DataStore settings, Rust ad blocker and existing features.

This repository does **not** modify the Obsidian app repository. It contains:

- GitHub-hosted runner measurements (`scripts/resource_probe.sh`).
- A bounded Chromium Android arm64 checkout + GN + small compilation
  feasibility experiment (`scripts/chromium_feasibility.sh`).
- The full investigation and recommendations in [`REPORT.md`](REPORT.md).
- Raw workflow result artifacts under [`results/`](results/).

## Workflows

| Workflow | Purpose | Runner |
|---|---|---|
| [`Resource probe`](.github/workflows/resource-probe.yml) | Measure CPU, RAM, disk, swap, download speed, synthetic compile duration, and disk reclaimed by safe cleanup. | `ubuntu-latest` (free public runner) |
| [`Chromium feasibility`](.github/workflows/chromium-feasibility.yml) | Install depot_tools, fetch pinned Chromium, run `gn gen` for Android arm64, compile a small target (`//base:base`, time-boxed 45 min, `-j2`), record resource use. **Not** a full browser build. | `ubuntu-latest` (free public runner) |

Both workflows are manual (`workflow_dispatch`) and use only free
GitHub-hosted runners for public repositories. No paid services, larger
runners, cloud VMs or chargeable storage are used.

## Measured results

| Run | Outcome | Raw data |
|---|---|---|
| [Resource probe #52368061482](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368061482) | **Success** — 4 vCPU (AMD EPYC 7763), 15.61 GiB RAM, 144.35 GiB root disk, 32.70 GiB reclaimed by safe cleanup, 284.77 MB/s ranged download, 4 s synthetic 64-TU compile | [`results/resource-probe.json`](results/resource-probe.json) |
| [Chromium feasibility #52370648314](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52370648314) | **Success** — checkout of Chromium `160.0.8195.60` (`c63758ea…`), Android arm64 `gn gen` (72,203 targets in 10.9 s), and `autoninja -j 2 base` finished in 630 s (exit 0, 3,225 Ninja steps, 2,808 `.o` files, 0 errors), 52.42 GiB free on the build mount. **No APK/full build was attempted.** | [`results/feasibility-52370648314/`](results/feasibility-52370648314/) |
| [Chromium feasibility first attempt #52368066595](https://github.com/mdmarufhi509-droid/obsidian-chromium-build/actions/runs/52368066595) | Failed in `gn gen` because `depot_tools` was not bootstrapped; fixed in commit `ffc3fe8`. Retained for transparency. | [`results/feasibility-run1-52368066595.json`](results/feasibility-run1-52368066595.json) |

The full five-project comparison, architecture recommendation, extension compatibility matrix, licensing analysis, Chromium update plan and roadmap are in [`REPORT.md`](REPORT.md).

## Important scope note

The Chromium feasibility experiment checks out a pinned upstream release,
generates Android arm64 build files and attempts one bounded library
compilation. It does **not** build `chrome_public_apk` or any production
browser. Full Chromium build requirements and staged-CI analysis are in
`REPORT.md`.
