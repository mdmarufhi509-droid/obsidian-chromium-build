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

## Important scope note

The Chromium feasibility experiment checks out a pinned upstream release,
generates Android arm64 build files and attempts one bounded library
compilation. It does **not** build `chrome_public_apk` or any production
browser. Full Chromium build requirements and staged-CI analysis are in
`REPORT.md`.
