# Patch queue

One directory per tool; files `NNNN-<subject>.patch` in `git format-patch` form, applied in the
order `suite.lock` lists them, in the `patched` variant only.

Every patch carries an `Upstream-PR:` header with the URL of its upstream pull request. The
policy (see the README): patches apply to the latest upstream head, never to old releases, and a
patch is dropped as soon as upstream merges it.

| Tool | Patch | Upstream PR | Taken from |
|---|---|---|---|
| iverilog | 0001 sdf: index scope children by name during annotation | [steveicarus/iverilog#2131](https://github.com/steveicarus/iverilog/pull/2131) | branch `claude/gifted-allen-02kwkh` of Johannes-ece/iverilog, commit `825d0121e7d6` |
| iverilog | 0002 vvp: avoid heap allocations in module path and INTERCONNECT events | [steveicarus/iverilog#2131](https://github.com/steveicarus/iverilog/pull/2131) | same branch, commit `d571d54078b2` |
