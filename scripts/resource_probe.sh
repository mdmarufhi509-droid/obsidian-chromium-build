#!/usr/bin/env bash
# Measures the resources of the disposable GitHub-hosted runner before and
# after safe disk cleanup. This script only collects data; it never calls a
# paid service and never uploads anything except the workflow artifact.
set -uo pipefail

OUT_DIR="${1:-results}"
mkdir -p "$OUT_DIR"
OUT_JSON="$OUT_DIR/resource-probe.json"
START_TS=$(date +%s)
START_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)

echo "== Resource probe on ${RUNNER_NAME:-unknown} (${ImageOS:-unknown} ${ImageVersion:-unknown}) =="
echo "UTC start: $START_UTC"
echo "--- CPU ---"
nproc
lscpu | grep -E '^(Model name|Architecture|CPU\(s\)|Thread\(s\) per core|Core\(s\) per socket|Socket\(s\)|BogoMIPS|Virtualization|Hypervisor|Flags):' || true

echo "--- Memory ---"
free -b
grep -E '^(MemTotal|MemFree|MemAvailable|Buffers|Cached|SwapTotal|SwapFree|SwapCached):' /proc/meminfo || true
for f in /sys/fs/cgroup/memory.max /sys/fs/cgroup/memory.current /sys/fs/cgroup/cpu.max; do
  if [ -r "$f" ]; then echo "$f=$(cat "$f")"; fi
done

echo "--- Disk before cleanup ---"
df -B1 / "$PWD" || true
df -hT / || true
df -i / || true
lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS 2>/dev/null | head -40 || true
swapon --show --bytes 2>/dev/null || true

# --- Download speed: 100 MB ranged/full GET, capped at 120 s per endpoint. ---
NET_JSON=$(python3 - <<'PY'
import json, subprocess
endpoints = [
    ("google-android-ndk-r28-range", "https://dl.google.com/android/repository/android-ndk-r28-linux.zip", ["-r", "0-104857599"]),
    ("ovh-100mb", "https://proof.ovh.net/files/100Mb.dat", []),
]
results = []
chosen = None
for name, url, extra in endpoints:
    cmd = ["curl", "-L", "-sS", "--max-time", "120", "-o", "/dev/null", *extra,
           "-w", '{"http_code":%{http_code},"size_download":%{size_download},"time_total":%{time_total},"time_namelookup":%{time_namelookup},"time_connect":%{time_connect},"time_starttransfer":%{time_starttransfer},"speed_download":%{speed_download}}',
           url]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=130)
        out = p.stdout.strip()
        d = json.loads(out) if out else {}
        d["exit_code"] = p.returncode
        d["stderr"] = p.stderr.strip()[-500:]
        d["url"] = url
        d["name"] = name
        d["megabytes_per_second"] = round(d.get("speed_download", 0) / 1_000_000, 3)
        d["gigabits_per_second"] = round(d.get("speed_download", 0) * 8 / 1e9, 3)
        results.append(d)
        if p.returncode == 0 and d.get("http_code") in (200, 206) and d.get("size_download", 0) >= 50_000_000:
            chosen = d
            break
    except Exception as e:
        results.append({"name": name, "url": url, "error": str(e)})
out = {"chosen": chosen, "attempts": results,
       "note": "Byte download speed measured inside the GitHub-hosted runner via curl; endpoints are external test files and may vary over time."}
print(json.dumps(out))
PY
)
echo "--- Network ---"
echo "$NET_JSON"

# --- Synthetic compile benchmark (NOT Chromium; a repeatable host-speed probe). ---
BENCH_DIR=$(mktemp -d)
BENCH_START=$(date +%s)
python3 - "$BENCH_DIR" <<'PY'
import os, sys
d = sys.argv[1]
for i in range(64):
    with open(os.path.join(d, f"t{i}.cc"), "w") as f:
        f.write(f"""#include <array>
#include <cstdint>
#include <numeric>
#include <vector>
template <int N> constexpr uint64_t mix(uint64_t x) {{
  for (int i = 0; i < N; ++i) x = x * 6364136223846793005ULL + 1442695040888963407ULL ^ (x >> 17);
  return x;
}}
uint64_t bench_{i}(uint64_t seed) {{
  std::array<uint64_t, 256> a{{}};
  for (int j = 0; j < 256; ++j) a[j] = mix<64>(seed + j + {i});
  std::vector<uint64_t> v(a.begin(), a.end());
  return std::accumulate(v.begin(), v.end(), 0ULL) ^ mix<128>(seed);
}}
""")
PY
BENCH_ERR=0
if command -v g++ >/dev/null 2>&1; then
  (
    cd "$BENCH_DIR"
    ls t*.cc | xargs -P "$(nproc)" -I{} g++ -O2 -std=c++17 -c {} -o {}.o
  ) >/tmp/bench-build.log 2>&1 || BENCH_ERR=$?
  BENCH_ELAPSED=$(( $(date +%s) - BENCH_START ))
  GXX_VERSION=$(g++ --version | head -1)
  BENCH_FILES=$(find "$BENCH_DIR" -name 't*.cc' | wc -l)
  BENCH_OBJECTS=$(find "$BENCH_DIR" -name 't*.o' | wc -l)
else
  BENCH_ELAPSED=-1; GXX_VERSION="not installed"; BENCH_FILES=0; BENCH_OBJECTS=0; BENCH_ERR=1
fi
echo "--- Synthetic compile benchmark ---"
echo "g++: $GXX_VERSION; files=$BENCH_FILES objects=$BENCH_OBJECTS elapsed_s=$BENCH_ELAPSED exit=$BENCH_ERR"
rm -rf "$BENCH_DIR"

# --- Safe cleanup of preinstalled toolchains and package caches. ---
CLEAN_CANDIDATES=(
  /usr/local/lib/android
  /usr/share/dotnet
  /opt/ghc
  /usr/local/.ghcup
  /opt/hostedtoolcache/CodeQL
  /opt/hostedtoolcache
  /usr/local/share/powershell
  /usr/share/swift
  /opt/microsoft/msedge
)
echo "--- Disk cleanup ---"
BEFORE_DF_ROOT=$(df -B1 --output=size,used,avail,pcent / | tail -1 | xargs)
BEFORE_AVAIL=$(echo "$BEFORE_DF_ROOT" | awk '{print $3}')
declare -A REMOVED
for d in "${CLEAN_CANDIDATES[@]}"; do
  if [ -e "$d" ]; then
    sz=$(du -sB1 "$d" 2>/dev/null | awk '{print $1}')
    echo "removing $d (${sz:-unknown} bytes)"
    sudo rm -rf --one-file-system "$d" || echo "warning: failed to remove $d"
    REMOVED["$d"]=${sz:-0}
  fi
done
sudo apt-get clean >/dev/null 2>&1 || true
sudo rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* 2>/dev/null || true
sync
AFTER_DF_ROOT=$(df -B1 --output=size,used,avail,pcent / | tail -1 | xargs)
AFTER_AVAIL=$(echo "$AFTER_DF_ROOT" | awk '{print $3}')
echo "root available before=$BEFORE_AVAIL after=$AFTER_AVAIL freed=$((AFTER_AVAIL - BEFORE_AVAIL))"
df -B1 / || true
df -hT / || true

END_TS=$(date +%s)
END_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)
TOTAL_ELAPSED=$((END_TS - START_TS))

# Assemble JSON with Python so escaping is exact.
export OUT_JSON START_UTC END_UTC TOTAL_ELAPSED NET_JSON GXX_VERSION BENCH_FILES BENCH_OBJECTS BENCH_ELAPSED BENCH_ERR BEFORE_AVAIL AFTER_AVAIL BENCH_JOBS BEFORE_DF_ROOT AFTER_DF_ROOT
export BENCH_JOBS="${BENCH_JOBS:-$(nproc)}"
python3 - <<'PY'
import json, os, re, subprocess, glob, shutil

def run(cmd):
    p = subprocess.run(cmd, shell=True, capture_output=True, text=True)
    return p.stdout.strip()

def meminfo():
    out = {}
    for line in open('/proc/meminfo'):
        k, v = line.split(':', 1)
        parts = v.split()
        if parts and parts[0].isdigit():
            out[k] = int(parts[0]) * 1024
    return out

def df(path):
    p = subprocess.run(['df', '-B1', '--output=size,used,avail,pcent', path], capture_output=True, text=True)
    lines = p.stdout.strip().splitlines()
    if len(lines) < 2:
        return None
    vals = lines[-1].split()
    return {'size_bytes': int(vals[0]), 'used_bytes': int(vals[1]), 'available_bytes': int(vals[2]), 'use_percent': vals[3]}

lscpu = run("lscpu")
cpu = {}
for key, pat in {
    'model': r'^Model name:\s*(.*)$',
    'architecture': r'^Architecture:\s*(.*)$',
    'cpus': r'^CPU\(s\):\s*(.*)$',
    'threads_per_core': r'^Thread\(s\) per core:\s*(.*)$',
    'cores_per_socket': r'^Core\(s\) per socket:\s*(.*)$',
    'sockets': r'^Socket\(s\):\s*(.*)$',
    'bogomips': r'^BogoMIPS:\s*(.*)$',
    'hypervisor': r'^Hypervisor vendor:\s*(.*)$',
}.items():
    m = re.search(pat, lscpu, re.M)
    cpu[key] = m.group(1).strip() if m else None

mi = meminfo()
cgroup = {}
for f in ['/sys/fs/cgroup/memory.max', '/sys/fs/cgroup/memory.current', '/sys/fs/cgroup/cpu.max', '/sys/fs/cgroup/cpu.stat']:
    if os.path.exists(f):
        try: cgroup[f] = open(f).read().strip()
        except Exception: pass

net = json.loads(os.environ['NET_JSON'])
removed = {}
# Recompute what disappeared is not possible after deletion; the workflow log
# has per-directory sizes. Record the known-freeing candidates here.
for d in ['/usr/local/lib/android', '/usr/share/dotnet', '/opt/ghc', '/usr/local/.ghcup',
          '/opt/hostedtoolcache/CodeQL', '/opt/hostedtoolcache', '/usr/local/share/powershell',
          '/usr/share/swift', '/opt/microsoft/msedge']:
    removed[d] = 'removed' if not os.path.exists(d) else 'still-present'

result = {
    'schema': 1,
    'kind': 'github-hosted-resource-probe',
    'collected_at_utc': os.environ['START_UTC'],
    'finished_at_utc': os.environ['END_UTC'],
    'total_probe_seconds': int(os.environ['TOTAL_ELAPSED']),
    'runner': {
        'name': os.environ.get('RUNNER_NAME'),
        'os': os.environ.get('RUNNER_OS'),
        'arch': os.environ.get('RUNNER_ARCH'),
        'image_os': os.environ.get('ImageOS'),
        'image_version': os.environ.get('ImageVersion'),
        'workflow_ref': os.environ.get('GITHUB_WORKFLOW_REF'),
        'run_id': os.environ.get('GITHUB_RUN_ID'),
        'run_attempt': os.environ.get('GITHUB_RUN_ATTEMPT'),
        'sha': os.environ.get('GITHUB_SHA'),
        'uname': run('uname -a'),
        'os_release': run(". /etc/os-release; echo \"$PRETTY_NAME\""),
    },
    'cpu': cpu,
    'memory_bytes': {
        'mem_total': mi.get('MemTotal'),
        'mem_free': mi.get('MemFree'),
        'mem_available': mi.get('MemAvailable'),
        'swap_total': mi.get('SwapTotal'),
        'swap_free': mi.get('SwapFree'),
        'cgroup': cgroup,
    },
    'disk_before_cleanup_root': {
        'size_bytes': int(os.environ['BEFORE_DF_ROOT'].split()[0]),
        'used_bytes': int(os.environ['BEFORE_DF_ROOT'].split()[1]),
        'available_bytes': int(os.environ['BEFORE_AVAIL']),
        'use_percent': os.environ['BEFORE_DF_ROOT'].split()[3],
    },
    'disk_after_cleanup_root': {
        'before_available_bytes': int(os.environ['BEFORE_AVAIL']),
        'after_available_bytes': int(os.environ['AFTER_AVAIL']),
        'freed_bytes': int(os.environ['AFTER_AVAIL']) - int(os.environ['BEFORE_AVAIL']),
        'size_bytes': int(os.environ['AFTER_DF_ROOT'].split()[0]),
        'used_bytes': int(os.environ['AFTER_DF_ROOT'].split()[1]),
        'available_bytes': int(os.environ['AFTER_AVAIL']),
        'use_percent': os.environ['AFTER_DF_ROOT'].split()[3],
    },
    'cleanup': {
        'candidates_removed': removed,
        'apt_clean': True,
        'note': 'Sizes removed are printed in the workflow log; candidates are standard preinstalled SDK/toolchain caches on GitHub-hosted Ubuntu images.',
    },
    'download_speed': net,
    'synthetic_compile_benchmark': {
        'note': 'Synthetic host CPU/compiler benchmark, not a Chromium build.',
        'compiler': os.environ.get('GXX_VERSION'),
        'translation_units': int(os.environ['BENCH_FILES']),
        'objects_built': int(os.environ['BENCH_OBJECTS']),
        'elapsed_seconds': int(os.environ['BENCH_ELAPSED']),
        'exit_code': int(os.environ['BENCH_ERR']),
        'parallelism': int(os.environ.get('BENCH_JOBS') or 0) or None,
        'flags': ['-O2', '-std=c++17', '-c'],
    },
}
with open(os.environ['OUT_JSON'], 'w') as f:
    json.dump(result, f, indent=2, sort_keys=True)
print(json.dumps(result, indent=2, sort_keys=True))
PY

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "## GitHub-hosted runner resource probe"
    echo
    echo '```json'
    cat "$OUT_JSON"
    echo '```'
  } >> "$GITHUB_STEP_SUMMARY"
fi

echo "Wrote $OUT_JSON"
