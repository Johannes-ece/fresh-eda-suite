# Inventory (P0)

Status: taken 21 December 2026. The core tools and their pins; the physical tools follow in P2.

## 1. What our reference project uses today

The reference project is a private chip design that consumes this suite. Before the suite it ran
on two snapshots:

| Tool | Version in use | Source of the binary |
|---|---|---|
| Yosys | 0.70+370 (git `0865903d9`) | OSS CAD Suite release 2026-11-11 |
| ABC (`yosys-abc`) | 1.01, built 2026-11-11 | OSS CAD Suite 2026-11-11 |
| yosys-slang (now sv-elab) | the plugin of OSS CAD Suite 2026-11-11 | OSS CAD Suite 2026-11-11 |
| Icarus Verilog | 14.0 (devel) `s20260301-964-g3c970ad81` | OSS CAD Suite 2026-11-11 |
| Verilator | 5.055 devel, rev `v5.054-205-gf536f24e7` | OSS CAD Suite 2026-11-11 |
| SymbiYosys | `v0.70-9-g79fc9ed` | OSS CAD Suite 2026-11-11 |
| EQY | v0.71 | OSS CAD Suite 2026-11-11 |
| Bitwuzla | 0.9.1 | OSS CAD Suite 2026-11-11 |
| Boolector | 3.2.4 | OSS CAD Suite 2026-11-11 |
| Yices 2 | 2.7.0 | OSS CAD Suite 2026-11-11 |
| Z3 | 4.15.5 | OSS CAD Suite 2026-11-11 |
| sv2v | v0.0.13 | upstream release binary |
| Yosys (flow) | 0.69 (`9f75ca1f`) with the slang front end | LibreLane image 3.1.0.dev4 |
| Verilator (flow lint) | 5.046 | LibreLane image 3.1.0.dev4 |
| OpenROAD, OpenSTA | commit `dcf36133` | LibreLane image 3.1.0.dev4 |
| KLayout | 0.30.8 | Tiny Tapeout precheck Nix shell |
| Magic | the version of the Tiny Tapeout precheck Nix shell | Tiny Tapeout precheck Nix shell |

Two Yosys and two Verilator versions were in use at the same time, one for simulation and formal
work and one inside the flow image. The suite replaces the first set now (P1) and the flow set
in P2.

## 2. The core tools: upstream and pinned head

Pinned in `suite.lock` on 21 December 2026, each at the head of its default branch. "Ahead"
counts the commits after the newest release tag.

| Tool | Upstream | Branch | Pinned commit | Commit date | Describe | Newest release |
|---|---|---|---|---|---|---|
| Yosys | YosysHQ/yosys | main | `943f06f6aa3d` | 2026-12-21 | v0.72-45 | v0.72 (2026-12-15) |
| ABC | YosysHQ/abc (Yosys submodule) | yosys-experimental | `87a6f1a1462d` | 2026-12-16 | - | none |
| sv-elab (was yosys-slang) | povik/sv-elab (Yosys submodule) | master | `14669eadab04` | 2026-12-08 | - | 2026-11-24 |
| slang | MikePopoloski/slang (Yosys submodule) | - | `42710c788ce7` | - | - | - |
| Icarus Verilog | steveicarus/iverilog | master | `eb2f75a2a2dc` | 2026-12-20 | v13_0-1709 | v13_0 (2026-03-02) |
| Verilator | verilator/verilator | master | `25f59c615039` | 2026-12-21 | v5.054-674 | v5.054 |
| sv2v | zachjs/sv2v | master | `493a88f93080` | 2026-08-18 | v0.0.13-13 | v0.0.13 (2025-03-20) |
| SymbiYosys | YosysHQ/sby | main | `b21f778333ef` | 2026-11-16 | v0.72 | v0.72 |
| EQY | YosysHQ/eqy | main | `d35005d5a794` | 2026-11-20 | v0.72 | v0.72 |
| Bitwuzla | bitwuzla/bitwuzla | main | `6a42ec66190b` | 2026-12-18 | 0.11.1-7 | 0.11.1 (2026-12-02) |
| Boolector | Boolector/boolector (archived) | master | `43dae91c1070` | 2024-08-23 | 3.2.4-1 | 3.2.4 (2024-08-23) |
| Yices 2 | SRI-CSL/yices2 | master | `1141324edba9` | 2026-12-21 | yices-2.8.0-60 | 2.8.0 (2026-11-17) |
| Z3 | Z3Prover/z3 | master | `b79f20fc61d0` | 2026-12-19 | z3-5.5.0-110 | 5.5.0 (2026-12-05) |

Notes:

- **yosys-slang is part of Yosys.** The project was renamed sv-elab and has been built into
  Yosys since v0.67 (`read_slang`). The suite builds Yosys with its submodules, so ABC, sv-elab
  and slang come in at the commits the Yosys head pins. On 21 December 2026 these equal the
  heads of YosysHQ/abc and povik/sv-elab.
- **Boolector is archived** upstream (final release 3.2.4) and was removed from nixpkgs. The
  suite keeps it with its own recipe because SymbiYosys and EQY still offer it as a back end.
- **Recipes.** Yosys is built with the recipe in its own tree (`nix/pkgs/yosys.nix`). Icarus,
  Verilator, sv2v, SymbiYosys, Bitwuzla, Yices and Z3 use the nixpkgs recipe with the source
  moved to the pinned head; nixpkgs (`nixos-unstable` of 2026-12-16) carried older releases of
  all of them (Yosys 0.72, Icarus 13.0, Verilator 5.054, sv2v 0.0.13.1, SBY 0.71, Bitwuzla
  0.10.0, Yices 2.7.0, Z3 5.4.1). EQY and Boolector have their own recipes.
- **Tests.** `check = false` for every tool in P1: the tools' own test suites run in P3. The
  smoke tests in `tests/smoke` run in CI on every push.

## 3. Licence check

Only free licences go in. OSS CVC is excluded: its modified Artistic licence is not an OSI
approved licence. Read from each tool's licence file at the pinned commit on 21 December 2026.

| Tool | Licence (from the source tree) | OSI approved | Free | In |
|---|---|---|---|---|
| Yosys | ISC | yes | yes | yes |
| ABC | Berkeley permissive notice (BSD style) | not a listed text | yes | yes |
| sv-elab | ISC | yes | yes | yes |
| slang | MIT | yes | yes | yes |
| Icarus Verilog | GPL-2.0-or-later | yes | yes | yes |
| Verilator | LGPL-3.0-only or Artistic-2.0 | yes | yes | yes |
| sv2v | BSD-3-Clause | yes | yes | yes |
| SymbiYosys | ISC | yes | yes | yes |
| EQY | ISC | yes | yes | yes |
| Bitwuzla | MIT | yes | yes | yes |
| Boolector | MIT | yes | yes | yes |
| Yices 2 | BSD-3-Clause (relicensed from GPL-3.0; nixpkgs metadata still says GPL) | yes | yes | yes |
| Z3 | MIT | yes | yes | yes |
| OSS CVC | modified Artistic licence | no | no | **no** |

The suite's own files (recipes, scripts, tests, docs) are under the MIT licence; each tool keeps
its own. The tarball and the image carry each tool's licence files in its store path.

## 4. Next tools (P2)

Heads on 21 December 2026, for the physical part:

| Tool | Upstream | Head | Licence | nixpkgs has |
|---|---|---|---|---|
| OpenROAD | The-OpenROAD-Project/OpenROAD | `7c0726632181` | BSD-3-Clause | 26Q4 |
| OpenSTA | The-OpenROAD-Project/OpenSTA | `cff148051c1a` | GPL-3.0 | inside OpenROAD |
| KLayout | KLayout/klayout | `9fe280328619` | GPL-3.0 | 0.30.14 |
| Magic | RTimothyEdwards/magic | `053bb638b299` | permissive University of California notice (HPND style) | 8.3.711 |
| Netgen | RTimothyEdwards/netgen | `91972c787d8a` | GPL-1.0 text in `Copying` | 1.5.336 |
| LibreLane | librelane/librelane | `2ff4595bd57f` | Apache-2.0 | - |
