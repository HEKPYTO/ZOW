# test

Holds shared test scaffolding and the integration suite run by `zig build test`.
`testutil.zig`: `TestEnv.init` creates real `stow/` and `target/` temp dirs; `createPackage` and `expect*` helpers assert symlinks, files, and directories. `integration/` covers stow, unstow, restow, edge cases, and path edge cases; each file is registered explicitly in `build.zig`.
Gotcha: `TestEnv` uses real symlinks and canonicalized paths; call `deinit` to remove the temp tree.
