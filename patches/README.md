# Patch queue

One directory per tool; files `NNNN-<subject>.patch` in `git format-patch` form, applied in the
order `suite.lock` lists them, in the `patched` variant only.

Every patch comes from a branch of our fork of the tool, and its header names that branch
(`Patch-Branch:`), the commit (the `From <sha>` line) and the upstream pull request if there is
one (`Upstream-PR:`, or `none`). The policy (see the README): patches apply to the latest
upstream head, never to old releases, and a patch is dropped as soon as upstream has the change.

## iverilog

Source: branch `claude/sdf-speed-2` of
[Johannes-ece/iverilog](https://github.com/Johannes-ece/iverilog), head `b9d782eb1abf`, seven
commits on upstream master `eb2f75a2a2dc` (the locked commit). The queue is those seven
commits, in order.

| Patch | Commit | Upstream PR |
|---|---|---|
| 0001 sdf: index scope children by name during annotation | `825d0121e7d6` | [steveicarus/iverilog#2131](https://github.com/steveicarus/iverilog/pull/2131) |
| 0002 vvp: avoid heap allocations in module path and INTERCONNECT events | `d571d54078b2` | [steveicarus/iverilog#2131](https://github.com/steveicarus/iverilog/pull/2131) |
| 0003 elab: implement simple module path conditions as one UDP | `1614f2113ef0` | none |
| 0004 vvp: compile $realtime without arguments to an instruction | `2e231c4b4ec2` | none |
| 0005 vvp: look up timing check terminals once | `c0db474daf58` | none |
| 0006 vvp: get a filter's signal value without dynamic_cast | `56f7990fd3d4` | none |
| 0007 vvp: look up combinational UDP outputs in a table | `b9d782eb1abf` | none |

## openroad and opensta

Source: branch `claude/gallant-euler-wdi9m1` of
[Johannes-ece/OpenROAD](https://github.com/Johannes-ece/OpenROAD) (11 commits on OpenROAD
`dcf36133a369` of 17 February 2026, 12,012 commits behind master on 21 December 2026) and of
[Johannes-ece/OpenSTA](https://github.com/Johannes-ece/OpenSTA) (2 commits on OpenSTA
`857316ff001b`). Each speed-up commit was cherry-picked (`git cherry-pick -x`, rename
detection on) onto the locked OpenROAD commit `0e29bece2476` and its OpenSTA submodule
`480a5f4e7f0c`, one at a time. Conflicts were not resolved here: the commits that conflict wait
for the rebase of the branch onto current master, which happens in the branch's own session.

| Commit | Subject | Result on the locked head |
|---|---|---|
| OpenROAD `956fe7130eb4` | drt: reuse the spacing lookup per prl in modMinSpacingCostViaHelper | applied: `patches/openroad/0001` |
| OpenROAD `2ca1b180ac9f` | drt: keep only priority keys in the maze wavefront heap | conflict: `openroad/drt/src/dr/FlexWavefront.h` (1 hunk) |
| OpenROAD `f3dfc3bbbbc9` | drt: one byte per maze node back direction; prefetch the next node | conflict: `FlexGridGraph.cpp` (2), `FlexGridGraph.h` (3); `FlexGridGraph_maze.cpp` deleted upstream |
| OpenROAD `d66f6b6ef1f0` | drt: find fixed polygon vertices once per net and layer in GC init | conflict: `openroad/drc/src/gc/FlexGC_impl.h` (1), `FlexGC_init.cpp` (5) |
| OpenROAD `69a3e7d505ed` | drt: clear only the set maze back directions before each pin search | conflict: `FlexGridGraph.cpp` (2), `FlexGridGraph.h` (2) |
| OpenROAD `486e52ae54ff` | drt: cheaper skip tests first in checkMetalSpacing_short | conflict: `openroad/drc/src/gc/FlexGC_main.cpp` (1) |
| OpenROAD `d03c531311bf` | Point src/sta at OpenSTA with faster CRPR arrival search | not taken: the suite patches the submodule instead |
| OpenROAD `4422c22d2ad3`, `2a76825b5326`, `604e3b5d6071`, `f2e03c90f9d2` | ci: identity checks of the fork | not taken: the fork's own CI |
| OpenSTA `88db9131ac00` | Speed up arrival search tag-group building with CRPR | conflict: `search/ClkInfo.cc` (1), `ClkInfo.hh` (2), `Search.cc` (3), `TagGroup.cc` (10), `TagGroup.hh` (4) |
| OpenSTA `5676301efcd2` | TagGroupBldr::copyPaths: keep one call site for message 1351 | conflict: `search/TagGroup.cc` (1) |

Numbers in parentheses are conflict regions. `patches/openroad/0001` is the cherry-picked
commit; its `From` line is the scratch commit, the body names the fork commit it came from.
