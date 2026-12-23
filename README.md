# fresh-eda-suite

The open-source chip design tools at their **latest upstream commits**, built together from one
lock file, with a small queue of fixes on top, and tested together on every change.

It is a new project, not a fork of YosysHQ's OSS CAD Suite: everything is built from source
with Nix, every tool is pinned to an exact upstream commit in [`suite.lock`](suite.lock), and
every fix we carry is a patch file that points to its upstream pull request.

## What is in it

| Area | Tools |
|---|---|
| Synthesis | Yosys (with its built-in SystemVerilog front end sv-elab, formerly yosys-slang), ABC |
| Simulation | Icarus Verilog, Verilator |
| Formal | SymbiYosys, EQY, Bitwuzla, Boolector, Yices 2, Z3 |
| SystemVerilog conversion | sv2v |

Physical design (OpenROAD with OpenSTA, KLayout, Magic, Netgen) and LibreLane follow. Versions,
upstreams and licences: [`docs/inventory.md`](docs/inventory.md).

## Variants and channels

Every build comes in two variants, side by side:

- **`baseline`**: each tool at its locked upstream commit, no patches. The reference.
- **`patched`**: the same commits plus our patch queue (`patches/<tool>/`). What projects use.

A tool without patches is the same build in both variants. The difference between the two is
exactly the patch queue, and CI builds and tests both on every push.

Two release channels are planned (release automation is phase P5):

- **edge**: nightly; every tool moved to its upstream head, plus the patches. Early warning.
- **stable**: monthly; an edge build that passed the integration tests. What projects pin.

Until then, the build of `main` is the edge channel.

## Using it

### With Nix

```sh
nix build github:Johannes-ece/fresh-eda-suite#suite            # patched variant, all tools
nix build github:Johannes-ece/fresh-eda-suite#baseline-suite   # pure upstream
nix shell github:Johannes-ece/fresh-eda-suite#yosys            # one tool
```

Packages: `<variant>-<tool>`, `<variant>-suite`, `<variant>-tarball`, `<variant>-image`; the
plain names (`yosys`, `suite`, `tarball`, `image`) are the patched variant.

### The tarball

For machines without Nix or containers. Each CI run uploads one tarball per variant as a
workflow artifact (`fresh-eda-suite-<variant>-x86_64-linux`); releases will carry them later.

```sh
tar -I zstd -xf fresh-eda-suite-patched-x86_64-linux.tar.zst
export PATH="$PWD/fresh-eda-suite/bin:$PATH"
yosys -V
```

The tarball holds the tools' Nix store closure under `nix/store` and one launcher per program in
`bin/`. The launcher runs the program in a private mount namespace (bubblewrap) that shows the
bundled store at `/nix`; on hosts without unprivileged user namespaces it falls back to proot,
and where the store path already exists (a Nix machine) it runs the program directly. Set
`FES_RUNNER=direct|bwrap|proot` to choose and `FES_DEBUG=1` to see the choice. Verilator needs a
host C++ compiler and `make` to build models, as with any Verilator install.

### The OCI image

```sh
nix build github:Johannes-ece/fresh-eda-suite#image   # a script that streams the image
./result | docker load                                  # or: | podman load
docker run --rm -it -v "$PWD:/work" fresh-eda-suite:patched
```

The image adds bash, coreutils, make and a C++ compiler to the suite. Apptainer can build a
SIF from the loaded image (`apptainer build fes.sif docker-daemon://fresh-eda-suite:patched`).

### Per-tool bundles

For machines that fetch tools per job: one relocatable `.tar.xz` per tool and version, with
`bin/` and every library except glibc, libgcc_s and libstdc++ (in `lib/`, found through
`$ORIGIN` RUNPATHs). They are built in the manylinux_2_28 image (AlmaLinux 8, glibc 2.28), not
from the Nix build; OpenROAD is built with Bazel on the CI runner and needs glibc 2.28 as well.
Each bundle is smoke-tested in clean `ubuntu:20.04` and `ubuntu:22.04` containers. Tools: Icarus
(patched, PGO), Verilator, Yosys with its slang front end, Magic, Netgen, KLayout (batch use:
Ruby and Python, no Qt script binding), OpenROAD with OpenSTA (without and with
`patches/openroad` and `patches/opensta`). `openroad -version` prints the locked commit and the
patch level, for example `c69772094-fes35-sta7-experimental` for 35 OpenROAD and seven OpenSTA
patches. The patched OpenROAD bundle is **experimental, not for production layouts**, until the
layout work that owns its patches clears them; use the baseline OpenROAD bundle. The release
notes and `tumgrid-tool-builds.yaml` (`experimental: true`) say the same.

The bundles workflow also runs OpenROAD's own regression tests of the modules the patches change
(grt, cts, rsz, drt, drc, psm, dpl, rcx and OpenSTA) on both builds. Known differences of the
present queue: the rsz tests `inferred_clock_gator_time_borrow` and `repair_design3_verbose`
differ from their `.ok` files with the patched build; both match without the four sta patches
0018, 0019, 0021 and 0030. Their `.ok` files are not changed. Any other failing test fails the
workflow.

#### OpenROAD: versions and measured gains

| Part | Version |
|---|---|
| OpenROAD | `c69772094` (master of 21 December 2026) with `patches/openroad` 0001 to 0005 and the late patches 0006 to 0035 (variant `all13`) |
| OpenSTA | `480a5f4e7f0c` (the submodule of that commit) with `patches/opensta` 0001 to 0007 |
| LibreLane | tag `3.1.0rc2` with `patches/librelane` 0001 and 0002, and the plugin `librelane/librelane_plugin_parallel.py` |

Measured by the layout work that owns the patches, on one design of about 36,000 cells, one run
each; not repeated here:

| What is compared | Before | After |
|---|---|---|
| `all13` against the queue without 0034 (`all12`), the steps from global routing on, from the same placement | about 2,300 s | about 1,600 s |
| Whole flow, 85 steps: the earlier flow against `all12` with the other tool patches of this suite and the LibreLane patches (the gain is not OpenROAD's alone) | 234 min | 57 min |
| `ParallelClassic` against `Classic`, flow steps 71 to 90 | about 860 s | about 680 s |
| Whole layout with `all13`, the other tool patches, the LibreLane patches and `ParallelClassic` | | 41 min |

The **formal** bundle (`fes-formal-<Yosys version>-<hash of the member commits>`, members in
`[bundles.formal]` of `suite.lock` and in its `share/fes-formal/VERSIONS`) holds Yosys,
SymbiYosys, EQY, Bitwuzla, Boolector (with `btormc`), Yices 2, Z3 and sv2v, built together so
their versions fit. SymbiYosys and EQY need Python 3.9 or newer and `make` on the host; Click
comes with the bundle. sv2v is built with Stack in `ubuntu:20.04` and linked statically. Its smoke test
proves a small property with every engine (`smtbmc` with Yices, Z3, Bitwuzla and Boolector,
`abc pdr`, `btor btormc`), finds a planted wrong property with each, and runs EQY on a correct
and a planted wrong netlist. **Compatibility file:** Yosys 0.72 has the slang front end built in
and no `slang.so`, so scripts written for the plugin builds (`yosys -m slang`, `plugin -i
slang`) would stop. The formal bundle carries an **empty** `share/yosys/plugins/slang.so` so
such scripts run unchanged; it adds nothing, and `read_slang` is always the built-in command.

Before a release, baseline and patched OpenROAD route the same public design, OpenROAD's own
`gcd_nangate45` flow test, twice each ([`bundles/identity.sh`](bundles/identity.sh)). The
routed DEF, the final DEF, the detailed-route DRC report and count and the STA report must be
byte-identical; a difference fails the workflow and nothing is published.

```sh
tar -xJf fes-yosys-<version>.tar.xz
export PATH="$PWD/fes-yosys-<version>/bin:$PATH"
```

The [bundles workflow](.github/workflows/bundles.yml) runs on request; given a tag it publishes
the bundles, their `.sha256` files and `tumgrid-tool-builds.yaml` (tool, version, sha256,
bin_dirs) as a prerelease. Verilator needs a host C++ compiler and `make` to build models.

## The lock file

[`suite.lock`](suite.lock) (TOML) lists per tool: the upstream repository, the tracked branch,
the commit, the NAR hash of the source tree, the patch list, whether the tool's own tests run,
and extra build flags. The flake reads it; nothing else pins a tool. To move tools to the
current upstream heads:

```sh
scripts/update_lock.py              # all tools
scripts/update_lock.py --tool yosys # one tool
scripts/update_lock.py --check      # only report which tools are behind
```

The Nix base (compilers, libraries, the recipes we start from) is the `nixpkgs` input in
`flake.lock`.

## Patch policy

- Every patch is a commit on a **branch of our fork** of the tool. Its header names the branch
  (`Patch-Branch:`), the commit and the upstream pull request if there is one (`Upstream-PR:`,
  or `none`); [`patches/README.md`](patches/README.md) lists them.
- Patches apply to the **latest upstream head only**. We never backport to old releases.
- A patch is **dropped as soon as upstream has the change**; the next lock update then picks
  up the upstream commit instead.
- A patch that stops applying to a new head is rebased on its fork branch first, then
  refreshed here.

Current queue: [`patches/iverilog`](patches/iverilog), 26 patches for SDF gate-level
simulation: speed-ups, timing check messages, pulse limits, `+notimingchecks` and the vvp
option `-sdf-exact` (the first two were also proposed in
[steveicarus/iverilog#2131](https://github.com/steveicarus/iverilog/pull/2131), closed). It
replaces the 19 commits of the fork branch `claude/sdf-speed-3`, whose patch "elab: implement
simple module path conditions as one UDP" gave conditional module paths a wrong delay. The
commits of the new queue are not yet on a fork branch, so the patch files are the source (an
exception to the first rule above). And the OpenROAD queue of the variant `all13`:
[`patches/openroad`](patches/openroad) 0001 to 0005, the detailed-router, DRC and global-router
commits of the fork branch `claude/speedup-next`, which sits on the locked OpenROAD commit;
[`patches/opensta`](patches/opensta), the seven timing-search commits of the OpenSTA fork
branch `claude/build-sta3`, which sits on that commit's OpenSTA submodule; and
`patches/openroad` 0006 to 0035, 30 plain diffs applied last (`late_patches`; no fork branch,
another exception). [`patches/magic`](patches/magic) holds one DRC speed-up (the file is the
source), [`patches/librelane`](patches/librelane) the two patches that let LibreLane 3.1.0rc2
run this OpenROAD, and [`librelane/`](librelane) a LibreLane plugin that runs independent
steps side by side. The list is in [`patches/README.md`](patches/README.md).

### Icarus with PGO and LTO

The patched variant builds Icarus with profile-guided and link-time optimisation
([`pgo/build_pgo.sh`](pgo/build_pgo.sh)): an instrumented build is trained on a synthetic,
public SDF gate-level workload ([`pgo/gen_gls.py`](pgo/gen_gls.py) with the cell library
[`pgo/cells.v`](pgo/cells.v): conditional module paths, UDPs, timing checks, `$realtime`
monitors, INTERCONNECT delays), then rebuilt with `-fprofile-use -flto`. `suite.lock` switches
it (`pgo = true`); `<variant>-iverilog-nopgo` and `-pgo` are there for comparison. CI's
`gls-bench` job times the builds on a larger workload of the same generator (another seed) and
requires equal checksums.

## Tests

[`tests/smoke/run.sh`](tests/smoke/run.sh) prints every program's version and runs one tiny job
per tool: an Icarus simulation of a two-gate netlist with an SDF file (IOPATH and INTERCONNECT
delays), a Verilator lint, a Yosys synthesis with both front ends, an sv2v conversion, a
SymbiYosys proof with each solver and an EQY equivalence check. CI runs it against the Nix
build, inside the Nix sandbox, from the tarball in a container without Nix, and in the image.
Cross-tool flows on open designs follow in phase P3.

## Licence

The files of this repository are under the [MIT licence](LICENSE). Each tool keeps its own
licence; only tools under free licences are included (see the inventory).
