# src/util

Small cross-cutting helpers used by every layer: allocation, verbosity-controlled logging, and error reporting.
`allocator.zig`: `dupeString`, `joinStrings`, `splitString`, `StringBuffer`. `debug.zig`: `VerbosityLevel`, `DebugContext`. `error.zig`: `ZowError`, `formatError`, `fatalError`.
Gotcha: `StringBuffer.toOwnedSlice` transfers ownership; free the returned slice with the same allocator.
