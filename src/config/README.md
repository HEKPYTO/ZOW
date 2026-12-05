# src/config

Parses CLI arguments and `.stowrc` into the shared `Options` record.
`parser.zig`: `Parser.parse` handles flags, actions, and package names. `options.zig`: `Options` owns every setting and its default. `rcfile.zig`: `loadRcFiles` reads `$HOME/.stowrc` then `.stowrc`.
Gotcha: `getStowDir` and `getTargetDir` resolve unset paths lazily (via `$STOW_DIR`, cwd, and its parent); they do not store defaults back into `Options`.
