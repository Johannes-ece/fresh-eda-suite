# Patch queue

One directory per tool; files `NNNN-<subject>.patch` in `git format-patch` form, applied in the
order `suite.lock` lists them, in the `patched` variant only.

Every patch comes from a branch of our fork of the tool, and its header names that branch
(`Patch-Branch:`), the commit (the `From <sha>` line) and the upstream pull request if there is
one (`Upstream-PR:`, or `none`). The policy (see the README): patches apply to the latest
upstream head, never to old releases, and a patch is dropped as soon as upstream has the change.

## iverilog

26 patches on upstream master `eb2f75a2a2dc` (the locked commit), linear, in `git
format-patch` form. The sha256 of their concatenation in order is
`711be22292db07bf25410e873a112e27111cc9ea3c0361e5561fe1bd645969e5`. Their commits are not on a
public branch: the files are the source, and their headers carry no `Patch-Branch:` or
`Upstream-PR:` line (patches 0001 and 0002 were proposed in
[steveicarus/iverilog#2131](https://github.com/steveicarus/iverilog/pull/2131), closed).
`-sdf-exact` (patch 0018) is a vvp option, off by default.

**Replaced queue.** Until 22 December 2026 the queue was the 19 commits of branch
`claude/sdf-speed-3` of [Johannes-ece/iverilog](https://github.com/Johannes-ece/iverilog), head
`aefa4cc4f006`; the Icarus bundles of releases `tg-bundles-20261221` and `tg-bundles-20261222`
were built from it. Its patch 0003, "elab: implement simple module path conditions as one UDP"
(`b2f7d1380967`), can give a conditional module path the wrong delay when the source of the
path is part of its own condition, or changes in the same time step as another input of the
condition. The new queue drops that patch; patch 0019 instead writes a path's condition as one
`.path_cond` statement that vvp evaluates only when the path asks for it, with the value the
condition's gates would have delivered.

| Patch | Subject |
|---|---|
| 0001 | sdf: index scope children by name during annotation |
| 0002 | vvp: avoid heap allocations in module path and INTERCONNECT events |
| 0003 | vvp: compile $realtime without arguments to an instruction |
| 0004 | vvp: look up timing check terminals once |
| 0005 | vvp: get a filter's signal value without dynamic_cast |
| 0006 | vvp: look up combinational UDP outputs in a table |
| 0007 | vvp: keep UDP inputs only as table masks |
| 0008 | vvp: add short paths for scalar nets |
| 0009 | vvp: improve memory locality of large netlists |
| 0010 | vvp: add +notimingchecks to turn timing checks off |
| 0011 | vvp: connect UDP inputs directly to the net of the UDP |
| 0012 | sdf: report an unappliable negative HOLD as a warning |
| 0013 | vvp: report the time of timing violations exactly |
| 0014 | vvp: add the pin times to violations of shifted timing checks |
| 0015 | Support pulse limits of module paths and INTERCONNECT delays |
| 0016 | sdf: do not leave timing checks weaker than requested |
| 0017 | docs: say when pulse limits apply |
| 0018 | sdf: add -sdf-exact for exact signed timing limits |
| 0019 | vvp: evaluate module path conditions only when a path needs them |
| 0020 | sdf: find the index of a scope with a hash table |
| 0021 | vvp: keep the symbol tables in hash tables |
| 0022 | vvp: allocate the events of path delays from a pool |
| 0023 | vvp: find near event times with an index |
| 0024 | vvp: link nets with many module paths in constant time |
| 0025 | vvp: share the inputs of module path conditions |
| 0026 | vvp: connect module paths with the same source only once |

The old queue's list, for the record:

| Patch | Commit | Upstream PR |
|---|---|---|
| 0001 sdf: index scope children by name during annotation | `d366a99d7a26` | [steveicarus/iverilog#2131](https://github.com/steveicarus/iverilog/pull/2131) (closed) |
| 0002 vvp: avoid heap allocations in module path and INTERCONNECT events | `9f046860c77b` | [steveicarus/iverilog#2131](https://github.com/steveicarus/iverilog/pull/2131) (closed) |
| 0003 elab: implement simple module path conditions as one UDP (the faulty patch) | `b2f7d1380967` | none |
| 0004 vvp: compile $realtime without arguments to an instruction | `d84d8915d3e7` | none |
| 0005 vvp: look up timing check terminals once | `ec756f966449` | none |
| 0006 vvp: get a filter's signal value without dynamic_cast | `b189266c8ec6` | none |
| 0007 vvp: look up combinational UDP outputs in a table | `c80747ab5437` | none |
| 0008 vvp: keep UDP inputs only as table masks | `b10db05ac746` | none |
| 0009 vvp: add short paths for scalar nets | `deac179d8b4d` | none |
| 0010 vvp: improve memory locality of large netlists | `cc2197d581e3` | none |
| 0011 vvp: add +notimingchecks to turn timing checks off | `d77a406d2c30` | none |
| 0012 vvp: connect UDP inputs directly to the net of the UDP | `c5a963c95ff6` | none |
| 0013 sdf: report an unappliable negative HOLD as a warning | `96b678d1d830` | none |
| 0014 vvp: report the time of timing violations exactly | `b104e05bb172` | none |
| 0015 vvp: add the pin times to violations of shifted timing checks | `0cd78b94e50c` | none |
| 0016 Support pulse limits of module paths and INTERCONNECT delays | `d3b16485f65c` | none |
| 0017 sdf: do not leave timing checks weaker than requested | `c2bf5df49677` | none |
| 0018 docs: say when pulse limits apply | `b9ebe3e72039` | none |
| 0019 sdf: add -sdf-exact for exact signed timing limits | `aefa4cc4f006` | none |

## yosys

One patch on upstream main `943f06f6a` (v0.72-45), the locked commit. 0001 builds the cell type
tables of `fsm_opt`, `fsm_expand` and `memory_dff` at most once per pass instead of once per
module, reads the thread count once, and lets `stat` walk the hierarchy without copying every
level's statistics. It is the patch for 0.69 (`contrib/yosys-0.69-celltypes.patch` of
[Johannes-ece/librelane](https://github.com/Johannes-ece/librelane), branch
`claude/gallant-euler-wdi9m1`) rebased: in 0.72 `memory_dff` already skips modules without
an asynchronous read port, and `stat` resolves submodules through the design's twines.

0002 lets a Yosys with Python support that carries its own Python library (`lib/python3.13`
beside `bin/`, as the bundle does) find that library after the installation was moved: the
installation becomes the interpreter's home unless `PYTHONHOME` is set. Without it the
embedded interpreter looks for a `python3` on PATH and every Yosys command stops at startup
with "Failed to import encodings module". No public branch; no upstream pull request yet.

## openroad and opensta

The queue of the variant `all13`, in three parts:

1. `patches` 0001 to 0005: the commits of branch `claude/speedup-next` of
   [Johannes-ece/OpenROAD](https://github.com/Johannes-ece/OpenROAD), head `40f3cb61bdc1`,
   eight commits on OpenROAD master `c697720943f0` of 21 December 2026 (the locked commit, for
   baseline and patched alike), linear. Its two sta-pointer commits move the `openroad/sta`
   submodule to branch `claude/build-sta3` of
   [Johannes-ece/OpenSTA](https://github.com/Johannes-ece/OpenSTA), head `c0aafa321ba8`, seven
   commits on OpenSTA `480a5f4e7f0c`, the submodule commit of the locked OpenROAD, linear.
2. `sta_patches` 0001 to 0007: those seven OpenSTA commits, applied inside the submodule.
3. `late_patches` 0006 to 0035: 30 plain diffs (no fork branch; the files are the source),
   applied from the top of the tree after the OpenSTA queue, because seven of them change files
   of the submodule. 0035 changes only a test.

The patched build stays **experimental**: it is not cleared for production layouts by this
repository. The late patches, one line each:

| Patch | What it does |
|---|---|
| 0006 route-tail3 | drt: drops variants of a tile that an earlier variant made useless, repairs stubborn tiles earlier, keeps the taper of non-default-rule wires read back from the database, reuses pin-access DRC results of pairs that look the same |
| 0007 skip-unchanged-v3 | sta: does not find required times again where nothing they depend on changed |
| 0008 setup-unread-v2 | rsz `repair_timing`: defers required times and updates only those a slack read needs |
| 0009 hold-unread-v2 | rsz: the same for hold repair |
| 0010 stall | rsz: leaves an endpoint after a number of passes without gain |
| 0011 threads | sta: a worker team for the breadth-first searches; worst slacks and required-time seeding on all threads |
| 0012 cone-threads | rsz: updates the required times of a fanout cone on all threads |
| 0013 cts-levels | cts: counts the levels for `-apply_ndr` through gaters without a tree of their own; visits nets in id order |
| 0014 cts-half-branch | cts: `-apply_ndr half_branch` |
| 0015 cts-dont-touch | cts: skips a `dont_touch` net with a warning instead of stopping (ODB-0372) |
| 0016 setup-target-paths | rsz: keeps the driver pins of a path before a move makes the path invalid |
| 0017 bulk-slacks | rsz: net slacks without a full timer update per net |
| 0018 sta-bug-fixes | sta: incremental delays of latches and multi-driver nets, previous paths and clock-group required times after a change |
| 0019 sta-fanout-paths-threads | sta: the same edges as `Levelize::searchThru` |
| 0020 sta-sdf-order | sta `write_sdf`: unconditional IOPATH before the conditional ones |
| 0021 sta-mode-loads | sta: `define_scene` keeps the port and net loads of its mode |
| 0022 rcx-layer-count | rcx: layer count |
| 0023 cts-undriven-root | cts: a clock on an undriven net without a port ([#12743](https://github.com/The-OpenROAD-Project/OpenROAD/issues/12743)) |
| 0024 cts-unreached-sinks | cts: skips sinks the balanced clock does not reach |
| 0025 dpl-abutting-macro | dpl: moves cells off abutting macros and out of the die margin |
| 0026 psm-open-strap | psm: a strap nothing connects to |
| 0027 psm-macro-blockage | psm: a strap across a macro blockage is not a short |
| 0028 drt-minstep | drt: MINSTEP with NOADJACENTEOL and MINADJACENTLENGTH |
| 0029 drt-changed-net-rule | drt: writes a wire with the rule it was routed with |
| 0030 sta-loop-dead-edges | sta: breaks loops at edges that constraints or constants disable |
| 0031 cts-delay-balance | cts: `-balanced_delay_buffers`, `-separate_only_macros`; `-delay_buffer_derate` takes effect; all off by default |
| 0032 rsz-clone-dont-touch | rsz: no clone of a gate with an input on a `dont_touch` net (ODB-0373) |
| 0033 rsz-buffer-dont-touch-loads | rsz: buffering and load splitting leave `dont_touch` loads on the driver (RSZ-3006) |
| 0034 grt-keep-slacks | grt: keeps the net slacks of the incremental routing until enough routes changed |
| 0035 grt-maze-test | test only: `TestMaze3D` no longer reads `in_region_`, which 0005 removes |

| Patch | Commit | Upstream PR |
|---|---|---|
| openroad 0001 drt: make the maze search do less work per step | `021a9ef81376` | none |
| openroad 0002 drc: use the route shape boxes to skip shorts between fixed shapes | `8960d4cd92fc` | none |
| openroad 0003 drt: start the slowest workers of a batch first | `3decbf4f2077` | none |
| not taken: sta: use the fork branch with the faster timing search | `79218325d6d9` | replaced by `patches/opensta` |
| not taken: ci: run the regression tests of the modules touched by the speed-ups | `9dbfde61b7e4` | the fork's own CI |
| openroad 0004 drt: search the maze on compact data | `c67c93e32926` | none |
| openroad 0005 grt: cheaper maze search for congested designs | `03061c56fbec` | none |
| not taken: sta: update to the version that looks up matching tags by number | `40f3cb61bdc1` | replaced by `patches/opensta` |
| openroad 0006 to 0035 (late, listed above) | none | none |
| opensta 0001 Genclks: queue each vertex once while waiting in the source path search | `702eca1c246b` | none |
| opensta 0002 Speed up arrival search tag-group building with CRPR | `d7d8819396d9` | none |
| opensta 0003 Fix CRPR tag-group speed-up for incremental updates | `449c45104481` | none |
| opensta 0004 Avoid repeated lookups in required search, CRPR pruning and CRPR search | `eafdbefbc667` | none |
| opensta 0005 TagGroupBldr::copyPaths: copy required times as before | `2e3fe3b0a646` | none |
| opensta 0006 PathVisitor: evaluate each arc of an edge once per visit | `8566efd46b5c` | none |
| opensta 0007 search: number the tags that match and look them up by number | `c0aafa321ba8` | none |

The identity check of the bundles workflow ([`bundles/identity.sh`](../bundles/identity.sh))
routes OpenROAD's `gcd_nangate45` flow test with the baseline and the patched build and requires
byte-identical routed DEF, DRC report and STA report.

## magic

One patch on Magic `053bb638b299` (8.3.718), the locked commit. It was written and measured on
8.3.677 (`3f1747b`); its two files, `drc/DRCextend.c` and `drc/DRCsubcell.c`, are unchanged
from there to the locked commit, other files of `drc/` are not. Its commit is not on a public
branch: the file is the source.

| Patch | Commit | Upstream PR |
|---|---|---|
| magic 0001 drc: stop interaction and maxwidth searches once the result is known | `f7c1c2570228` | none |

The reported errors stay the same: on a layout of about 38,000 cells the step that runs
`drc listall why` took 9:33 instead of 36:54 on 8.3.677, with the same list of errors.

## librelane

Two patches on the LibreLane tag `3.1.0rc2`, not on a head: an exception to the patch policy,
until the flow moves to a newer LibreLane. Their files are the source.

| Patch | What it does |
|---|---|
| 0001 openroad-26q4 | lets LibreLane run the OpenROAD of the locked commit (OpenSTA 3 scenes for the scripts' corners, defaults that changed passed explicitly and printed, detailed routing run once); prints `or26q4: compatibility layer active` in the log of the first OpenROAD step, and does nothing with an OpenROAD whose OpenSTA has no `define_scene` |
| 0002 dont-touch-blocks | matches `RSZ_DONT_TOUCH_RX` against blocks of names, one name per line, and splits only a block with a match: the same objects in the same order, faster for long expressions |

[`../librelane/librelane_plugin_parallel.py`](../librelane/librelane_plugin_parallel.py) is not
a patch but a plugin: copied into the project directory, it adds the flow `ParallelClassic`,
which runs the steps of `Classic` that do not need each other at the same time and commits their
results in the serial order. Part of LibreLane's `SequentialFlow.run` (Apache License 2.0) is
repeated in it.
