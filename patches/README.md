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

Source: branch `claude/speedup-master` of
[Johannes-ece/OpenROAD](https://github.com/Johannes-ece/OpenROAD), head `9dbfde61b7e4`, five
commits on OpenROAD master `c697720943f0` of 21 December 2026 (the locked commit, for baseline
and patched alike). Its sta-pointer commit points the `openroad/sta` submodule at branch
`claude/speedup-openroad` of [Johannes-ece/OpenSTA](https://github.com/Johannes-ece/OpenSTA),
head `8566efd46b5c`, six commits on OpenSTA `480a5f4e7f0c`, the submodule commit of the locked
OpenROAD. Both branches are linear, without merges. The suite takes the OpenROAD commits as
`patches/openroad` and the OpenSTA commits as `patches/opensta`, applied inside the submodule;
the patched trees are the fork heads but for the submodule pointer and the CI workflow.

| Patch | Commit | Upstream PR |
|---|---|---|
| openroad 0001 drt: make the maze search do less work per step | `021a9ef81376` | none |
| openroad 0002 drc: use the route shape boxes to skip shorts between fixed shapes | `8960d4cd92fc` | none |
| openroad 0003 drt: start the slowest workers of a batch first | `3decbf4f2077` | none |
| not taken: sta: use the fork branch with the faster timing search | `79218325d6d9` | replaced by `patches/opensta` |
| not taken: ci: run the regression tests of the modules touched by the speed-ups | `9dbfde61b7e4` | the fork's own CI |
| opensta 0001 Genclks: queue each vertex once while waiting in the source path search | `702eca1c246b` | none |
| opensta 0002 Speed up arrival search tag-group building with CRPR | `d7d8819396d9` | none |
| opensta 0003 Fix CRPR tag-group speed-up for incremental updates | `449c45104481` | none |
| opensta 0004 Avoid repeated lookups in required search, CRPR pruning and CRPR search | `eafdbefbc667` | none |
| opensta 0005 TagGroupBldr::copyPaths: copy required times as before | `2e3fe3b0a646` | none |
| opensta 0006 PathVisitor: evaluate each arc of an edge once per visit | `8566efd46b5c` | none |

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
