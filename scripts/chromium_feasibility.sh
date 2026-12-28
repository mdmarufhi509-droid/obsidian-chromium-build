#!/usr/bin/env bash
# Chromium Android arm64 feasibility experiment on a free GitHub-hosted runner.
# Scope: depot_tools + pinned checkout + GN generation + compile one small
# target (//base:base). It deliberately does NOT build chrome_public_apk.
set -uo pipefail

ROOT="${GITHUB_WORKSPACE:-$(pwd)}"
RESULTS_DIR="$ROOT/results"
mkdir -p "$RESULTS_DIR"
PHASES_TSV="$RESULTS_DIR/.phases.tsv"
SNAPSHOTS="$RESULTS_DIR/.snapshots.jsonl"
: > "$PHASES_TSV"
: > "$SNAPSHOTS"

VERSION="${CHROMIUM_VERSION:-160.0.8195.60}"
CHROMIUM_URL="https://chromium.googlesource.com/chromium/src.git"
BUILD_ROOT="$ROOT/chromium"
SRC="$BUILD_ROOT/src"
OUT="$SRC/out/Feasibility"
mkdir -p "$BUILD_ROOT" "$OUT" "$RESULTS_DIR"

START_TS=$(date +%s)
START_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)
FINALIZED=0
GN_TARGET=""
COMPILE_RC=255
SUMMARY_JSON="$RESULTS_DIR/chromium-feasibility.json"

echo "== Chromium feasibility experiment =="
echo "Runner: ${RUNNER_NAME:-unknown} image=${ImageOS:-unknown}/${ImageVersion:-unknown}"
echo "Pin: $VERSION"
echo "Workspace: $ROOT; build root: $BUILD_ROOT"

snapshot() {
  local label="$1"
  python3 - "$label" >> "$SNAPSHOTS" <<'PY'
import json, os, subprocess, sys, time

def run(cmd):
    p = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=90)
    return p.stdout.strip()

def df(path):
    if not os.path.exists(path):
        return None
    p = subprocess.run(['df', '-B1', '--output=size,used,avail,pcent', path], capture_output=True, text=True, timeout=30)
    lines = p.stdout.strip().splitlines()
    if len(lines) < 2:
        return None
    v = lines[-1].split()
    return {'size_bytes': int(v[0]), 'used_bytes': int(v[1]), 'available_bytes': int(v[2]), 'use_percent': v[3]}

def mem():
    out = {}
    for line in open('/proc/meminfo'):
        k, v = line.split(':', 1)
        p = v.split()
        if p and p[0].isdigit():
            out[k] = int(p[0]) * 1024
    return {k: out.get(k) for k in ['MemTotal', 'MemFree', 'MemAvailable', 'SwapTotal', 'SwapFree', 'Cached', 'Buffers']}

root = os.environ.get('GITHUB_WORKSPACE', os.getcwd())
build_root = os.path.join(root, 'chromium')
src = os.path.join(build_root, 'src')
out_dir = os.path.join(src, 'out', 'Feasibility')
du = {}
for name, path in [('chromium_root', build_root), ('chromium_src', src), ('out', out_dir)]:
    if os.path.exists(path):
        val = run(f"timeout 60 du -sB1 '{path}' 2>/dev/null | awk '{{print $1}}'")
        du[name] = int(val) if val.isdigit() else None
rec = {
    'label': sys.argv[1],
    'at_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
    'epoch': int(time.time()),
    'disk_root': df('/'),
    'disk_build_mount': df(build_root),
    'disk_workspace': df(root),
    'memory_bytes': mem(),
    'du_bytes': du,
    'loadavg': open('/proc/loadavg').read().strip(),
}
print(json.dumps(rec, sort_keys=True))
PY
  echo "[snapshot] $label"
}

run_phase() {
  local name="$1"; shift
  local log="$RESULTS_DIR/${name}.log"
  local t0 t1 rc
  echo "===== PHASE ${name}: $* ====="
  t0=$(date +%s)
  "$@" 2>&1 | tee "$log"
  rc=${PIPESTATUS[0]}
  t1=$(date +%s)
  printf '%s\t%s\t%s\t%s\n' "$name" "$((t1 - t0))" "$rc" "$*" >> "$PHASES_TSV"
  echo "[phase] ${name} rc=${rc} elapsed=$((t1 - t0))s"
  return "$rc"
}

finalize() {
  if [ "$FINALIZED" = "1" ]; then return; fi
  FINALIZED=1
  local end_ts end_utc total
  end_ts=$(date +%s)
  end_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  total=$((end_ts - START_TS))
  export RESULTS_DIR PHASES_TSV SNAPSHOTS START_UTC END_UTC="$end_utc" TOTAL_SECONDS="$total"
  export CHROMIUM_VERSION="$VERSION" GN_TARGET COMPILE_RC COMMIT="${COMMIT:-}"
  python3 - <<'PY'
import json, os, subprocess

res_dir = os.environ['RESULTS_DIR']
phases = []
try:
    for line in open(os.environ['PHASES_TSV']):
        parts = line.rstrip('\n').split('\t')
        if len(parts) >= 3:
            phases.append({'name': parts[0], 'seconds': int(parts[1]), 'exit_code': int(parts[2]), 'command': parts[3] if len(parts) > 3 else ''})
except FileNotFoundError:
    pass
snaps = []
try:
    for line in open(os.environ['SNAPSHOTS']):
        line = line.strip()
        if line:
            snaps.append(json.loads(line))
except FileNotFoundError:
    pass

def cmd_out(cmd):
    p = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=30)
    return p.stdout.strip()

compiled_objects = None
out_dir = os.path.join(os.environ.get('GITHUB_WORKSPACE', ''), 'chromium', 'src', 'out', 'Feasibility')
if os.path.isdir(out_dir):
    compiled_objects = int(cmd_out(f"find '{out_dir}' -name '*.o' | wc -l") or 0)

result = {
    'schema': 1,
    'kind': 'chromium-android-arm64-feasibility',
    'note': 'Partial experiment only: checkout, GN gen and compile of //base:base. No chrome_public_apk/full production build was started.',
    'chromium_version': os.environ['CHROMIUM_VERSION'],
    'chromium_commit': os.environ.get('COMMIT') or None,
    'started_at_utc': os.environ['START_UTC'],
    'finished_at_utc': os.environ['END_UTC'],
    'total_seconds': int(os.environ['TOTAL_SECONDS']),
    'runner': {
        'name': os.environ.get('RUNNER_NAME'),
        'os': os.environ.get('RUNNER_OS'),
        'arch': os.environ.get('RUNNER_ARCH'),
        'image_os': os.environ.get('ImageOS'),
        'image_version': os.environ.get('ImageVersion'),
        'run_id': os.environ.get('GITHUB_RUN_ID'),
        'run_attempt': os.environ.get('GITHUB_RUN_ATTEMPT'),
        'sha': os.environ.get('GITHUB_SHA'),
    },
    'phases': phases,
    'snapshots': snaps,
    'gn_args': {
        'target_os': 'android',
        'target_cpu': 'arm64',
        'is_debug': False,
        'is_official_build': False,
        'is_component_build': False,
        'symbol_level': 0,
        'use_siso': False,
        'proprietary_codecs': False,
        'ffmpeg_branding': 'Chromium',
    },
    'compile_target': os.environ.get('GN_TARGET') or 'base (attempted)',
    'compile_exit_code': int(os.environ.get('COMPILE_RC') or 255),
    'compiled_object_files_in_out': compiled_objects,
    'tool_versions': {
        'gcc': cmd_out('gcc --version | head -1'),
        'clang': cmd_out('clang --version | head -1'),
        'python3': cmd_out('python3 --version'),
        'ninja': cmd_out('ninja --version'),
        'gn': cmd_out('gn --version'),
        'gclient': cmd_out('gclient --version 2>&1 | head -1'),
    },
}
with open(os.path.join(res_dir, 'chromium-feasibility.json'), 'w') as f:
    json.dump(result, f, indent=2, sort_keys=True)
print(json.dumps({'phases': phases, 'total_seconds': result['total_seconds'], 'compiled_object_files_in_out': compiled_objects}, indent=2))
PY
  {
    echo "## Chromium Android arm64 feasibility experiment"
    echo
    echo "Chromium pin: \`${VERSION}\` — partial experiment (GN generation + small target), **not** a full browser build."
    echo
    echo '```json'
    cat "$SUMMARY_JSON"
    echo '```'
  } >> "${GITHUB_STEP_SUMMARY:-/dev/null}" 2>/dev/null || true
  echo "Wrote $SUMMARY_JSON"
}
trap finalize EXIT

snapshot baseline_after_maximize

# --- Toolchain and source acquisition -------------------------------------
# depot_tools lives on the large build mount. It needs a one-time
# ensure_bootstrap step so its python3/cipd payload exists before gn/autoninja
# are called (otherwise gn fails with "python3_bin_reldir.txt not found").
cd "$ROOT" || exit 1
DEPOT_TOOLS_DIR="$BUILD_ROOT/depot_tools"
if ! run_phase clone_depot_tools git clone --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git "$DEPOT_TOOLS_DIR"; then
  echo "FATAL: depot_tools clone failed"
  exit 1
fi
export PATH="$DEPOT_TOOLS_DIR:$PATH"
export DEPOT_TOOLS_UPDATE=0
export DEPOT_TOOLS_WIN_TOOLCHAIN=0
if ! run_phase bootstrap_depot_tools timeout 900 "$DEPOT_TOOLS_DIR/ensure_bootstrap"; then
  echo "FATAL: depot_tools ensure_bootstrap failed"
  exit 1
fi
command -v gclient
gclient --version 2>&1 | head -1 || true
command -v gn
gn --version 2>&1 | head -1 || true

cd "$BUILD_ROOT" || exit 1
if ! run_phase checkout_chromium bash -c '
set -euo pipefail
mkdir -p "$0/src/out/Feasibility"
cd "$0"
gclient root
cd src
git init -q
git remote add origin "$1"
git fetch --depth 1 origin "+refs/tags/$2:refs/tags/$2"
git checkout -q "$2"
commit=$(git rev-parse HEAD)
cat > ../.gclient <<EOF
solutions = [
  {
    "name": "src",
    "url": "$1@$commit",
    "deps_file": "DEPS",
    "managed": False,
    "custom_vars": {
      "checkout_android_prebuilts_build_tools": True,
      "checkout_telemetry_dependencies": False,
      "codesearch": "Debug",
    },
  },
]
target_os = ["android"]
EOF
echo "COMMIT=$commit" > "$3/commit.env"
cat ../.gclient
' "$BUILD_ROOT" "$CHROMIUM_URL" "$VERSION" "$RESULTS_DIR"; then
  echo "FATAL: Chromium checkout failed"
  exit 1
fi
# shellcheck disable=SC1091
source "$RESULTS_DIR/commit.env"
echo "Checked out commit: $COMMIT"
[ -n "${COMMIT:-}" ] && export COMMIT
snapshot after_checkout_tag

if ! run_phase gclient_sync gclient sync -D --no-history --nohooks; then
  echo "FATAL: gclient sync failed"
  exit 1
fi
snapshot after_gclient_sync

cd "$SRC" || exit 1
if ! run_phase install_build_deps bash -c 'DEBIAN_FRONTEND=noninteractive timeout 1500 ./build/install-build-deps.sh --no-prompt --unsupported'; then
  echo "WARNING: install-build-deps failed; continuing to runhooks/GN to record exact outcome"
fi
snapshot after_install_build_deps

if ! run_phase gclient_runhooks timeout 1800 gclient runhooks; then
  echo "FATAL: gclient runhooks failed"
  exit 1
fi
snapshot after_gclient_runhooks

# --- GN generation ---------------------------------------------------------
cd "$SRC" || exit 1
mkdir -p "$OUT"
cat > "$OUT/args.gn" <<'EOF'
target_os = "android"
target_cpu = "arm64"
is_debug = false
is_official_build = false
is_component_build = false
symbol_level = 0
use_siso = false
proprietary_codecs = false
ffmpeg_branding = "Chromium"
EOF
echo "--- args.gn"; cat "$OUT/args.gn"
if ! run_phase gn_gen gn gen "$OUT"; then
  echo "FATAL: gn gen failed"
  exit 1
fi
snapshot after_gn_gen

# --- Small meaningful compilation: //base:base -----------------------------
# The goal is to exercise clang, sysroots and generated headers, not to build
# the browser. Time-boxed to 45 minutes and limited to two compile jobs.
TARGET=base
if ! ninja -C "$OUT" -t targets all 2>/dev/null | grep -qE '^base:'; then
  if ninja -C "$OUT" -t targets all 2>/dev/null | grep -qE '^base:base:'; then
    TARGET=base:base
  else
    TARGET=base
  fi
fi
GN_TARGET="$TARGET"
echo "Selected ninja target: $TARGET"
set +e
run_phase compile_base_attempt1 timeout 2700 autoninja -C "$OUT" -j 2 "$TARGET"
COMPILE_RC=$?
if [ "$COMPILE_RC" -ne 0 ] && grep -qi "unknown target" "$RESULTS_DIR/compile_base_attempt1.log" 2>/dev/null; then
  echo "Retrying with base:base target spelling"
  GN_TARGET="base:base"
  run_phase compile_base_attempt2 timeout 2700 autoninja -C "$OUT" -j 2 base:base
  COMPILE_RC=$?
fi
set -e
snapshot after_compile
echo "Compile exit code: $COMPILE_RC"
if [ "$COMPILE_RC" -ne 0 ] && [ "$COMPILE_RC" -ne 124 ]; then
  echo "Compile failed (not a timeout); see logs"
  exit 1
fi
# 124 means the 45-minute cap was reached: record it as a bounded partial
# experiment, not as a successful compile.
exit 0
