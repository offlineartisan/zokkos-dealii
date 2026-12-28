#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE="${RATTLE_BAZEL_DISK_CACHE:-$HOME/.cache/rattle-bazel-disk-cache}"
RATTLE_DSP="${RATTLE_DSP:-$HOME/rattle}"
cd "$ROOT"
mkdir -p "$ROOT/build"
if [ -f "$ROOT/oracle/gen_oracle.cpp" ] && [ -f "$ROOT/oracle/SHA256SUMS.txt" ]; then
  MISSING_ORACLE=0
  while read -r _ fname; do
    if [ -n "$fname" ] && [ ! -f "$ROOT/oracle/$fname" ]; then
      MISSING_ORACLE=1
      break
    fi
  done < "$ROOT/oracle/SHA256SUMS.txt"
  if [ "$MISSING_ORACLE" -eq 1 ]; then
    echo "Generating missing oracle fixtures from oracle/gen_oracle.cpp..."
    g++ -O3 -std=c++20 -march=znver4 -fno-fast-math -ffp-contract=off \
        "$ROOT/oracle/gen_oracle.cpp" -lm -o "$ROOT/build/gen_oracle"
    (cd "$ROOT/oracle" && "$ROOT/build/gen_oracle")
  fi
fi
bazel test --jobs=4 --override_module=rattle="$RATTLE_DSP/rattle" --override_module=rattle_dsp_proofs="$RATTLE_DSP/proofs" --disk_cache="$CACHE" --nocache_test_results @rattle_dsp_proofs//dsp_core:dsp_core_test @rattle_dsp_proofs//linalg_hpc/dealii:all
bazel build --jobs=4 --override_module=rattle="$RATTLE_DSP/rattle" --override_module=rattle_dsp_proofs="$RATTLE_DSP/proofs" --disk_cache="$CACHE" //:dealii_bridge //:libdealii_rattle.so
cp -f bazel-bin/libdealii_rattle.so build/libdealii_rattle.so
if rg -n '^\s*axiom\b|\bunproved\b|proved\s*=\s*False' src proofs BUILD.bazel "$RATTLE_DSP/proofs/dsp_core" "$RATTLE_DSP/proofs/linalg_hpc/dealii"; then exit 1; fi
if rg -n '\bunsafe\s*\{' src "$RATTLE_DSP/proofs/linalg_hpc/dealii/src"; then exit 1; fi
if python3 "$RATTLE_DSP/docs/dsp/tools/dup_scan.py" --min 2 --extra "$ROOT" | grep -q "DUPLICATE"; then exit 1; fi

# Exported symbol + ud2 == 0 + <= 1 KB static stack audit across all 8 C ABI symbols and all dealii_kernels/dealii_bridge bodies.
EXPECTED_SYMS=(
    dealii_rattle_tp_1d_q4_base
    dealii_rattle_tp_1d_q4_opt
    dealii_rattle_tp_1d_evenodd_q4_opt
    dealii_rattle_tp_mass_3d_q4_base
    dealii_rattle_tp_mass_3d_q4_opt
    dealii_rattle_tp_mass_3d_evenodd_q4_opt
    dealii_rattle_sadd_dot_f64_base
    dealii_rattle_sadd_dot_f64_opt
)
DYN_SYMS="$(nm -D --defined-only build/libdealii_rattle.so | awk '$2 == "T" {print $3}')"
for sym in "${EXPECTED_SYMS[@]}"; do
    if ! grep -qx "$sym" <<< "$DYN_SYMS"; then
        echo "ERROR: missing exported symbol $sym in build/libdealii_rattle.so" >&2
        exit 1
    fi
done
python3 - <<'PY'
import re, subprocess, sys
out = subprocess.check_output(
    ["objdump", "-d", "--demangle", "build/libdealii_rattle.so"],
    text=True,
)
cur = None
ud2 = {}
stack = {}
for line in out.splitlines():
    m = re.match(r"^[0-9a-f]+ <(.+)>:$", line)
    if m:
        cur = m.group(1)
        ud2.setdefault(cur, 0)
        stack.setdefault(cur, 0)
    elif cur:
        if re.search(r"\bud2\b", line):
            ud2[cur] += 1
        ms = re.search(r"sub\s+\$0x([0-9a-f]+),%rsp", line)
        if ms:
            stack[cur] = max(stack[cur], int(ms.group(1), 16))
        ml = re.search(r"lea\s+-0x([0-9a-f]+)\(%rsp\),%rsp", line)
        if ml:
            stack[cur] = max(stack[cur], int(ml.group(1), 16))
checked = 0
bad_ud2 = []
bad_stack = []
max_stack = 0
for sym, count in sorted(ud2.items()):
    if any(p in sym for p in ("dealii_rattle_", "dealii_kernels::", "dealii_bridge::")):
        checked += 1
        if count != 0:
            bad_ud2.append((sym, count))
        if "dealii_kernels::" in sym:
            st = stack[sym]
            max_stack = max(max_stack, st)
            if st > 1024:
                bad_stack.append((sym, st))
if checked == 0:
    print("ERROR: no dealii symbols found in disassembly", file=sys.stderr)
    sys.exit(1)
if bad_ud2:
    for sym, count in bad_ud2:
        print(f"ERROR: {sym} has ud2={count}", file=sys.stderr)
    sys.exit(1)
if bad_stack:
    for sym, st in bad_stack:
        print(f"ERROR: {sym} stack={st} B > 1024 B budget", file=sys.stderr)
    sys.exit(1)
print(f"AUDIT OK: 8 exported C ABI symbols, ud2 == 0 across {checked} disassembled dealii symbols, max kernel frame={max_stack} B <= 1024 B")
PY

g++ -O3 -std=c++20 -march=znver4 -fno-fast-math -ffp-contract=off -Wall -Wextra -Werror \
    -Iinclude c_harness/test_rattle_ffi.cpp -Lbuild -Wl,-rpath,"$ROOT/build" -ldealii_rattle -lm \
    -o build/test_rattle_ffi
taskset -c 0 ./build/test_rattle_ffi --oracle-dir oracle --rounds 5
echo "DEALII RATTLECAGE ALL GATES PASSED"
