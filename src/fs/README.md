# src/fs

Owns filesystem work: path math, file type probes, traversal, and symlink lifecycle.
`path.zig`: `normalize`, `join`, `relative`, `canonicalize`. `operations.zig`: `getFileType`, `createDirectory`, `moveFile`. `traverse.zig`: `traverse` drives an ignore-aware visitor. `symlink.zig` centralizes link reads, creates, and removals.
Gotcha: created links must be relative; `createSymlink` rejects absolute targets. On macOS, pass absolute stow and target paths because `/tmp` resolves to `/private/tmp`.
