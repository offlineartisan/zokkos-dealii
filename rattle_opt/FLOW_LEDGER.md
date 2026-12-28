# deal.II Rattlecage Flow Ledger (`rattle_opt/FLOW_LEDGER.md`)

## 1. Environment, Proof Corpus & Gate Verdict
- **Upstream:** `dealii/dealii` (`122238d5`, elected `Apache-2.0 WITH LLVM-exception`)
- **Host:** AMD Ryzen 9 7900X3D (Zen 4, AVX-512), GCC 16.2.1, Clang 23.1.5, Zig 0.17.1, `qemu-aarch64-static`, Rattle + AnTT
- **Proof Library:** `@rattle_dsp_proofs` (`3721009d4`, 2026-12-27)
- **Proved Crate:** `//dealii_kernels:dealii_kernels` (`#![total]`, `proved = True`, **0 axioms**, **0 `unproved`**, **0 `unsafe { ... }`**, **0 duplicates** vs `@rattle_dsp_proofs//dsp_core` and all sibling `zokkos-13/*/rattle_opt` crates via `dup_scan.py --min 2`, **0 `ud2`** across all **8** exported `dealii_rattle_*` C ABI symbols and all **48** disassembled `dealii_rattle_*` / `dealii_kernels::*` / `dealii_bridge::*` bodies; `2392` `%ymm` refs (`2350` in crate/bridge syms), `793` FMA insns)
- **Static Stack Audit (`<= 1024 B` enforced in `scripts/check.sh`):**
  - `tp_1d_q4_opt`: **`0 B`**
  - `tp_1d_evenodd_q4_opt` (`f64x2`): **`0 B`** (down from `184 B` with 8 stack spills at `4597219f`)
  - `sadd_dot_f64_opt` (4-acc 16-wide + 4-wide rem + `hsum4_f64x4`): **`0 B`**
  - `tp_mass_3d_q4_opt`: **`632 B`** frame (`912 B` max call-chain with `stage12/34/56` max `280 B`, `<= 1024 B`)
  - `tp_mass_3d_evenodd_q4_opt`: **`752 B`** frame (`904 B` max call-chain with 7 `#[inline(never)]` stages max `152 B` + `128 B` `eot` table, `<= 1024 B`)
  - *Pareto note:* Prior `HEAD` (`4597219f`) reported `65.455 ns/el` for `tp_mass_3d_evenodd_q4_opt` only because all three fused stages were `#[inline(always)]` with 16 live `f64x4` registers + `512 B` `buf`, creating an unaudited **`~1960 B` static stack frame** (`~2×` over the `1024 B` budget). Splitting into 7 `#[inline(never)]` stages brings both per-function and call-chain stack strictly under `1 KB` (`752 B` / `904 B`) while `tp_mass_3d_q4_opt` improved from `90.7 ns/el` to **`72.5 ns/el`** (`632 B` frame) and `tp_1d_evenodd_q4_opt` improved from `1.289 ns/line` (`184 B`) to **`1.203 ns/line`** (`0 B`).
- **`@rattle_dsp_proofs//dsp_core` Reuse & Deduplication (0 `DUPLICATE`, 0 same-name collisions):**
  - Resolved previous cross-repo `dup_scan.py` collisions (`half64`, `mul_f64x4-returns`).
  - Reuses `dsp_core.specs.Dot.{dot4_fma64, dot4_spec_q, dot4_spec_r}`, `dsp_core.specs.Lanes.zero64`, `dsp_core.specs.R2cFft.q_half`, `dsp_core.specs.Lemmas.DotAlgebra.dot16_eq_seq_q`, `dsp_core.specs.Lemmas.SimdLanes64.{elem_lane_f64, v_lane_add_f64, v_lane_sub_f64, v_lane_mul_f64, v_lane_fma_f64}`, `dsp_core.specs.Lemmas.ErrorExamples.{dot4_fma64_near, hsum4_f64_near, fir_mac_fma64_near}`, and `dsp_core::{add64, sub64, mul64, dot4_fma64, dot4_fma_f64x4, fir_mac_fma_f64x4, hsum4_f64x4, load_f64x4, store_f64x4}`.

## 2. Formal Theorems (0 Axioms)
- **Exact `ℚ` Algebraic Theorems (`ring`):**
  - `tp1d_evenodd_eq_general_q`: for every centrosymmetric 4×4 matrix `S` (`S (3 - q) (3 - i) ≡ S q i`), every `x : ℕ → ℚ`, and every `q < 4`, `tp1d_evenodd_q S x q ≡ tp1d_general_q S x q`.
  - `centrosym_transpose_q`: centrosymmetry is preserved under `S^T`, justifying the transpose passes in `tp_mass_3d_evenodd_q4_opt`.
  - `sadd_dot16_eq_seq_q`: 4-accumulator 16-wide SIMD reduction in `sadd_dot_f64_opt` equals exact sequential `ℚ` sum (via `DotAlgebra.dot16_eq_seq_q`).
- **Regime C `ℝ` Forward Error Bounds (`Near`/`Estimate`):**
  - `dot4_fma64_near` (reused from `dsp_core.specs.Lemmas.ErrorExamples`): `10·ulp` bound for 1 `mul` + 3 FMAs.
  - `hsum4_f64_near` & `fir_mac_fma64_near` (reused from `dsp_core.specs.Lemmas.ErrorExamples`): `4·ulp` horizontal sum and FMA MAC bounds.
  - `sadd_elem_near`: `2·ulp` bound for `a * d + b * s`.
  - `eo4_ye_near`, `eo4_yo_near`, `eo4_spec_plus_near`, `eo4_spec_minus_near`: `28·ulp` forward error bounds for the full 4-point even-odd contraction (`(S_e · x_p) ± (S_o · x_m)`).

## 3. Planted-Bug Checks (RED → Restore → GREEN)

### Rattle Formal Proof Gate (`bazel test //dealii_kernels:all`)
1. **Code mutation (`dealii_kernels/src/lib.rt`, `eo4_contract_f64x2`):** flipped `let y0 = ye0 + yo0;` → `let y0 = ye0 - yo0;` → **REJECTED RED** (`//dealii_kernels:dealii_kernels_test FAILED TO BUILD`) → restored → **GREEN**.
2. **Regime C bound mutation (`dealii_kernels/proofs/Lib.antt`, `eo4_spec_plus_near`):** tightened bound coefficient `whole 28` → `whole 27` → **REJECTED RED** (`NotByTheseFacts`) → restored → **GREEN**.

### Native C++ Parity & Constexpr Gate (`perf/rattle-opt`)
1. **`AddAndDotSelf::do_vectorized` (`vector_operations_internal.h`):** mutated `return x * x;` → `return x * v;` → compiled and **FAILED RED** at runtime (`FAIL: add_and_dot_f64 dot mismatch (expected 0 ULP bit-exact)`) → restored → **GREEN**.
2. **`AddAndDotNoAliasW::operator()` (`vector_operations_internal.h`):** dropped `numbers::NumberTraits<Number>::conjugate(wi)` → compiled and **FAILED RED** at runtime (`FAIL: add_and_dot_c64 dot mismatch`) → restored → **GREEN**.
3. **`adjugate(Tensor<2, 3>)` (`base/tensor.h`):** flipped sign of `[0][1]` (and separately `[2][0]`) → **REJECTED RED** at compile time (`static assertion failed: constexpr adjugate/cofactor failed`) → restored → **GREEN**.

## 4. Native C++ Backport (`perf/rattle-opt`, commit `2df61290`)
> **Scope & Verification Disclaimer:** The native C++ backport on clean topic branch `perf/rattle-opt` (off `master` `122238d5`, zero `rattle_opt/` files, zero Rattle dependencies) is **NOT formally verified**. It is validated via multi-compiler parity tests, strict `-ffp-contract=off`, ASan+UBSan, ARM64 cross-compilation under QEMU, planted-bug checks, and `-fstack-usage`/`size` audits.

- **Modified headers (3 files, `+241/-13` lines):**
  - `include/deal.II/lac/vector_operations_internal.h`: added `AddAndDotSelf` (`X == W`), `AddAndDotV` (`V == W`), `AddAndDotNoAliasW` (disjoint `X`, `W`), and `dispatch_add_and_dot` with UB-free `std::less_equal<const Number *>` non-overlap guard (falling back to `AddAndDot` on partial overlap); routed `functions<Number, Number, MemorySpace::Host>::add_and_dot`. Eliminates the AVX-512 store-to-load forwarding hazard and redundant `W` load hit by ~90% of deal.II's real Krylov call sites (`SolverCG`, `SolverBicgstab`, `SolverGMRES`, `PreconditionChebyshev`).
  - `include/deal.II/lac/vector.templates.h`: routed `Vector<Number>::add_and_dot` through `dispatch_add_and_dot`.
  - `include/deal.II/base/tensor.h`: added direct division-free `constexpr inline DEAL_II_ALWAYS_INLINE` `adjugate` overloads for `dim = 1, 2, 3`, accelerating both `adjugate` and `cofactor = transpose(adjugate)`, achieving `0.00e+00` relative error vs `long double`, and returning finite exact adjugates for singular tensors (no `0/0 = NaN`).
- **Rejected candidates (not shipped):** `evaluate_general` `n_rows==4`/`n_columns==4` branches (regressed `0.90×` on GCC) and 2-column unrolling in `evaluate_evenodd` (regressed `0.94×–0.95×` on Clang and added `+10 KB` code bloat).
- **Compiler / Sanitizer / Cross-Arch Matrix:**
  - **GCC 16.2.1** (`-O3 -std=c++20 -march=znver4 -fopenmp -fno-fast-math -DNDEBUG -Wall -Wextra`): 0 warnings (including `Vector<{double,float,complex<double>}>::add_and_dot` instantiation), PASS (`0 ULP` on `add_and_dot`, `0.00e+00` vs `long double` on `adjugate`/`cofactor`).
  - **GCC 16.2.1 `-ffp-contract=off`**: PASS (`0 ULP` across all `add_and_dot` types/sizes/aliases/partial-overlaps; `0.00e+00` on `adjugate`/`cofactor`).
  - **Clang 23.1.5** (`-O3 -std=c++20 -march=znver4 -fno-fast-math -DNDEBUG -Wall -Wextra`, serial Kokkos): 0 warnings, PASS.
  - **ASan + UBSan** (`g++ -O1 -g -fsanitize=address,undefined`): 0 errors, PASS.
  - **ARM64 cross-arch** (`zig c++ -target aarch64-linux-musl -O3 -std=c++20`, NEON 128-bit `VA<double>::size()==2`, run under `qemu-aarch64-static`, correctness only — no QEMU timing reported): both default FP-contraction (hardware `fmadd`/`fmla` verified via `llvm-objdump`) and `-ffp-contract=off` PASS (`0 ULP` on `add_and_dot`, `0.00e+00` on `adjugate`/`cofactor`).
  - **`-fstack-usage` & `size` diff (GCC 16):** `0 B` stack growth across all harness wrappers (`batch_adjugate_3d_va`: `704 B`→`704 B`, `run_add_and_dot_impl<double>`: `464 B`→`464 B`, scalar wrappers: `8 B`→`8 B`); object `.text` `66518 B`→`125238 B` (GCC) / `61736 B`→`111858 B` (Clang) across all 4 scalar/complex types instantiated together due to the 3 specialized `AddAndDot*` reduction functors.
- **Out-of-Scope Latent Upstream Bugs Observed (NOT modified in `perf/rattle-opt`):**
  - `include/deal.II/matrix_free/tensor_product_kernels.h:887` (`in[mm - 1 - ind]` vs `x[mm - 1 - ind]`).
  - `include/deal.II/matrix_free/tensor_product_kernels.h:2420` (`output2[i2]` vs `output2[i1]`).

## 5. Pinned CPU-0 Benchmarks (25 rounds, `taskset -c 0`, lower is better)

### A. Rattle FFI vs Shipped C++ Oracle (`gen_oracle`, quiet host `load average: 0.27–0.52`)
| Kernel | Workload | Shipped C++ (`gen_oracle`, `-O3 -march=znver4`) | Rattle-Base FFI | Rattle-Opt FFI (`libdealii_rattle.so`) | Stack Frame | Parity |
|---|---|---:|---:|---:|---:|---|
| `tp_1d_q4` | `N = 16384` lines | `1.2206 ns/line` | `2.075 ns/line` | **`0.983 ns/line`** (**`1.24×`** vs C++, **`2.11×`** vs base) | `0 B` | **0 ULP** `base≡opt`; `2.220e-16` max_rel vs ref (`fnv=c3a99696d8b0b533`) |
| `tp_1d_evenodd_q4` | `N = 16384` lines | `1.2206 ns/line` | `2.075 ns/line` | **`1.203 ns/line`** (**`1.01×`** vs C++, **`1.72×`** vs base) | `0 B` | `3.331e-16` max_abs/rel vs ref (`fnv=4b8f465b89966d86`) |
| `tp_mass_3d_q4` | `NE = 512` elems | `82.60 ns/el` | `202.588 ns/el` | **`72.461 ns/el`** (**`1.14×`** vs C++, **`2.80×`** vs base) | `632 B` (`912 B` chain) | **0 ULP** `base≡opt`; `4.276e-16` max_rel vs ref (`fnv=990552bc6a5244d9`) |
| `tp_mass_3d_evenodd_q4` | `NE = 512` elems | `82.60 ns/el` | `202.588 ns/el` | **`96.883 ns/el`** (`0.85×` vs C++, **`2.09×`** vs base) | `752 B` (`904 B` chain) | `6.661e-16` max_abs/rel vs ref (`fnv=3ac4bda72caee2a2`) |
| `sadd_dot_f64` | `N = 65536` elems | `0.7462 ns/e` | `0.780 ns/e` | **`0.215 ns/e`** (**`3.47×`** vs C++, **`3.62×`** vs base) | `0 B` | **0 ULP** dst; `0.000e+00` rel dot (`27406.4457208053`) |

### B. Native C++ Backport (`master` `122238d5` vs `perf/rattle-opt` `2df61290`, AVX-512 `VA_size=8`, `load average: 0.25–0.61`)
| Kernel | GCC 16 `master` | GCC 16 `perf/rattle-opt` | GCC Speedup | Clang 23 `master` | Clang 23 `perf/rattle-opt` | Clang Speedup |
|---|---:|---:|---:|---:|---:|---:|
| `add_and_dot` (`X==W`, `N=65536`, in-place) | `0.8268 ns/e` | **`0.1929 ns/e`** | **`4.29×`** | `0.9099 ns/e` | **`0.2067 ns/e`** | **`4.40×`** |
| `add_and_dot` (`X==W`, `N=65536`, w/reset) | `0.9434 ns/e` | **`0.3180 ns/e`** | **`2.97×`** | `1.0284 ns/e` | **`0.3232 ns/e`** | **`3.18×`** |
| `add_and_dot` (`X==W`, `N=4096`, L1/L2) | `1.0469 ns/e` | **`0.3938 ns/e`** | **`2.66×`** | `1.1667 ns/e` | **`0.4355 ns/e`** | **`2.68×`** |
| `add_and_dot` (`V==W`, `N=65536`, in-place) | `0.2851 ns/e` | **`0.2075 ns/e`** | **`1.37×`** | `0.2541 ns/e` | **`0.2088 ns/e`** | **`1.22×`** |
| `add_and_dot` (`X!=V!=W`, `N=65536`, in-place) | `0.2779 ns/e` | **`0.2529 ns/e`** | **`1.10×`** | `0.2993 ns/e` | **`0.2593 ns/e`** | **`1.15×`** |
| `adjugate<3, f64>` (`N=16384`) | `4.377 ns/t` | **`3.217 ns/t`** | **`1.36×`** | `6.686 ns/t` | **`5.897 ns/t`** | **`1.13×`** |
| `cofactor<3, f64>` (`N=16384`) | `4.983 ns/t` | **`2.878 ns/t`** | **`1.73×`** | `6.665 ns/t` | **`6.085 ns/t`** | **`1.10×`** |
| `adjugate<2, f64>` (`N=16384`) | `1.319 ns/t` | **`0.741 ns/t`** | **`1.78×`** | `1.216 ns/t` | **`0.890 ns/t`** | **`1.37×`** |
| `adjugate<3, VA<f64>>` (`N=2048`, 8-wide) | `13.379 ns/v` | **`10.616 ns/v`** | **`1.26×`** | `15.434 ns/v` | **`11.858 ns/v`** | **`1.30×`** |
