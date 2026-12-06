# src/ignore

Decides whether a package path is ignored, deferred, or forcibly included.
`patterns.zig`: `Pattern.init`, `PatternList.matches`, and `shouldIgnore` apply `*` / `?` wildcards. `parser.zig` loads `.stow-global-ignore` and `.stow-local-ignore`. `builtin.zig` holds default excludes.
Gotcha: patterns are wildcards, not regex; a pattern with `/` matches the full path, others match the basename only. Overrides win over defer, ignore, and built-ins.
