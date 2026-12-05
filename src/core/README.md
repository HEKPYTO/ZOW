# src/core

Owns the two-phase stow/unstow/restow pipeline: plan tasks, detect conflicts, then mutate the target.
`stow.zig`: `StowEngine.execute` is the entry point. `task.zig`: `TaskQueue` defers link, directory, and file operations. `conflict.zig`: `ConflictList` records blockers. `tree.zig` folds directories; `ownership.zig` resolves link ownership.
Invariant: conflicts are checked before each `TaskQueue.execute`, so a blocked plan never writes.
