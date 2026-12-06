# bench

Holds the benchmark executable that measures stow, unstow, and restow against a generated 100-file package.
`main.zig` is the only source file: `main` builds a temporary tree, times the library entry points, and prints median milliseconds. Run it with `zig build bench`; wiring lives in `build.zig`.
Gotcha: each of the 22 runs resets the target first, and the first two runs are warmups excluded from the reported median.
