# Patch queue

One directory per tool; files `NNNN-<subject>.patch` in `git format-patch` form, applied in the
order `suite.lock` lists them, in the `patched` variant only.

Every patch comes from a branch of our fork of the tool, and its header names that branch
(`Patch-Branch:`), the commit (the `From <sha>` line) and the upstream pull request if there is
one (`Upstream-PR:`, or `none`). The policy (see the README): patches apply to the latest
upstream head, never to old releases, and a patch is dropped as soon as upstream has the change.

| Tool | Patch | Branch and commit | Upstream PR |
|---|---|---|---|
| iverilog | 0001 sdf: index scope children by name during annotation | `claude/gifted-allen-02kwkh` `825d0121e7d6` | [steveicarus/iverilog#2131](https://github.com/steveicarus/iverilog/pull/2131) |
| iverilog | 0002 vvp: avoid heap allocations in module path and INTERCONNECT events | `claude/gifted-allen-02kwkh` `d571d54078b2` | [steveicarus/iverilog#2131](https://github.com/steveicarus/iverilog/pull/2131) |
| iverilog | 0003 elab: implement simple module path conditions as one UDP | `claude/sdf-speed-2` `1614f2113ef0` | none |
| iverilog | 0004 vvp: compile $realtime without arguments to an instruction | `claude/sdf-speed-2` `2e231c4b4ec2` | none |
| iverilog | 0005 vvp: look up timing check terminals once | `claude/sdf-speed-2` `c0db474daf58` | none |

Branches are on [Johannes-ece/iverilog](https://github.com/Johannes-ece/iverilog);
`claude/sdf-speed-2` builds on `claude/gifted-allen-02kwkh`, so 0001 to 0005 are the commits of
`claude/sdf-speed-2` on top of the locked upstream commit, in order.
