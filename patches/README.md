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
