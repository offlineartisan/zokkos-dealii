# deal.II Rattlecage Target Sheet (`rattle_opt/TARGET_SHEET.md`)

## 1. Repository & Upstream Policy
- **Upstream URL:** `https://github.com/dealii/dealii` (shallow clone `122238d5`, branch `master`)
- **Root License:** Dual-licensed `Apache-2.0 WITH LLVM-exception OR LGPL-2.1-or-later` (`dealii/LICENSE.md`).
- **Elected License:** **`Apache-2.0 WITH LLVM-exception`** (verified on `include/deal.II/matrix_free/tensor_product_kernels.h`, `include/deal.II/matrix_free/portable_tensor_product_kernels.h`, `include/deal.II/lac/vector_operations_internal.h`, `include/deal.II/lac/vector.templates.h`, and `include/deal.II/base/tensor.h`: `SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception OR LGPL-2.1-or-later`).
- **Note:** Zero LGPL-only files are touched; `$RATTLE_DSP` (`/home/offlineartisan/rattle`) is strictly read-only.

## 2. Target Kernels & Numerical Contract

### A. Formally Verified Rattle Kernels (`feature/rattle-opt`, `rattle_opt/dealii_kernels`)
| Kernel | Upstream Counterpart | Regime | Contract | Workload |
|---|---|---|---|---|
| `tp_1d_q4` | `Portable::internal::apply_1d` (`q=4`) | **Regime B/C** | `0 ULP` scalar≡`f64x4` (`base≡opt`); Regime C `dot4_fma64_near` (`10·ulp`) | `N = 16384` 1D lines (`65536` DOFs) |
| `tp_1d_evenodd_q4` | `tensor_product_kernels.h` (`evaluate_evenodd`, `q=4`) | **Regime B/C** | Exact `ℚ` algebraic equivalence (`tp1d_evenodd_eq_general_q`) vs general 4×4; Regime C `eo4_spec_{plus,minus}_near` (`28·ulp`); `<= 1e-14` rel vs general ref | `N = 16384` 1D lines (`65536` DOFs) |
| `tp_mass_3d_q4` | `Portable::internal::apply_3d` (3D Q3 mass, `4×4×4`) | **Regime B/C** | `0 ULP` scalar≡`f64x4` (`base≡opt`); `<= 1e-14` rel vs ref | `NE = 512` 3D elements (`32768` DOFs) |
| `tp_mass_3d_evenodd_q4` | `EvaluatorTensorProduct<evaluate_evenodd, 3, 4, 4>` | **Regime B/C** | Exact `ℚ` centrosymmetry + transpose invariance (`centrosym_transpose_q`); `<= 1e-14` rel vs general ref | `NE = 512` 3D elements (`32768` DOFs) |
| `sadd_dot_f64` | `Vector::add_and_dot` / `LinearAlgebra::distributed::Vector` (`sadd` + `inner_product`) | **Regime B/C** | `0 ULP` dst (`base≡opt≡ref`); `dot16_eq_seq_q` (`ℚ` 4-acc lane reduction); Regime C `sadd_elem_near` (`2·ulp`) + `hsum4_f64_near` (`4·ulp`) | `N = 65536` `f64` |

### B. Native C++ Cleanroom Backport (`perf/rattle-opt`, zero Rattle dependencies — NOT formally verified)
| Optimization | Modified Upstream Headers | Contract |
|---|---|---|
| Alias-specialized `AddAndDot` (`AddAndDotSelf` for `X==W`, `AddAndDotV` for `V==W`, `AddAndDotNoAliasW` for disjoint `X,W` via `std::less_equal`, fallback `AddAndDot` on partial overlap) | `include/deal.II/lac/vector_operations_internal.h`, `include/deal.II/lac/vector.templates.h` | **0 ULP bit-exact** parity vs `master` across `double`, `float`, `long double`, `std::complex<double>` (conjugate preserved), all 5 aliasing modes + partial overlap |
| Division-free direct `constexpr` `adjugate` overloads (`dim = 1, 2, 3`), accelerating both `adjugate` and `cofactor` | `include/deal.II/base/tensor.h` | Exact `2×2` and `3×3` cofactor formulas (`0.00e+00` rel error vs `long double` ref, `<= 1e-14` vs `master` on invertible tensors), finite exact results on singular tensors (eliminates `0/0 = NaN`) |

## 3. Execution Matrix & Stack Budget
- **Native:** x86-64 Linux (AMD Ryzen 9 7900X3D, Zen 4 AVX-512), GCC 16.2.1, Clang 23.1.5, Zig 0.17.1 (`aarch64-linux-musl` + `qemu-aarch64-static` correctness & FP-contraction check)
- **Proof Library:** `@rattle_dsp_proofs` (`3721009d4`, 2026-12-27): `//dsp_core` (`Dot`, `DotAlgebra`, `ErrorExamples`, `Lanes`, `R2cFft.q_half`, `SimdLanes64`)
- **Role of Rattle:** 0-axiom `#![total]` proved x86-64 AVX2 kernels (`libdealii_rattle.so`); zero `unsafe`, zero `ud2`, zero `dup_scan.py` duplicates.
- **Stack Budget:** `<= 1 KB` (`1024 B`) static stack frame per Rattle kernel and call-chain (enforced automatically in `rattle_opt/scripts/check.sh`).
