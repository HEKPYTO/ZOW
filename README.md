# zow

A modern, fast reimplementation of GNU Stow in Zig.

zow is a symlink farm manager that helps you organize and manage software packages in your home directory or other locations. It's a complete rewrite of [GNU Stow](https://www.gnu.org/software/stow/) with improved performance and cross-platform support.

## Features

- **Complete Stow Compatibility**: Supports all core stow operations (stow, unstow, restow)
- **Tree Folding**: Automatically optimizes symlink trees by folding directories
- **Conflict Detection**: All-or-nothing execution prevents partial installations
- **Pattern Matching**: Flexible ignore/defer/override patterns with wildcard support
- **Simulation Mode**: Preview operations without making changes
- **Verbosity Levels**: Multiple levels of debug output for troubleshooting
- **Cross-Platform**: Works on Linux, macOS, and Windows
- **Fast**: 70-80x faster than GNU Stow
- **Library API**: Use zow as a library in your Zig projects

## Installation

### From Source

Requires [Zig 0.15.2](https://ziglang.org/download/)

```bash
git clone https://github.com/zoonyan/zow.git
cd zow
zig build -Doptimize=ReleaseFast
sudo cp zig-out/bin/zow /usr/local/bin/
```

## Quick Start

```bash
# Create a stow directory
mkdir ~/stow
cd ~/stow

# Install a package (e.g., dotfiles)
mkdir -p dotfiles/.config/nvim
echo 'set number' > dotfiles/.config/nvim/init.vim

# Stow the package
zow -d ~/stow -t ~ -S dotfiles

# This creates: ~/.config/nvim/init.vim -> ~/stow/dotfiles/.config/nvim/init.vim
```

## Usage

```
zow [OPTIONS] ACTION PACKAGE...

Actions:
  -S, --stow      Install packages (create symlinks)
  -D, --delete    Uninstall packages (remove symlinks)
  -R, --restow    Reinstall packages (unstow then stow)

Options:
  -d DIR, --dir=DIR        Set stow directory (default: current directory)
  -t DIR, --target=DIR     Set target directory (default: parent of stow dir)
  -n, --simulate           Preview operations without making changes
  -v, --verbose            Increase verbosity (use multiple times: -v -v -v)
  --ignore=PATTERN         Add pattern to ignore list
  --defer=PATTERN          Add pattern to defer list
  --override=PATTERN       Add pattern to override list
  --adopt                  Import existing files into package
  --no-folding             Disable tree folding optimization
  --dotfiles               Enable dotfiles mode
  -V, --version            Show version information
  -h, --help               Show this help message

Check Mode:
  check                    Verify stow directory structure
```

## Examples

### Basic Package Management

```bash
# Install multiple packages
zow -S vim emacs git

# Remove a package
zow -D vim

# Reinstall after updating package
zow -R vim

# Preview without making changes
zow -n -S vim
```

### Advanced Usage

```bash
# Custom directories (use absolute paths on macOS)
zow -d /usr/local/stow -t /usr/local -S myapp

# Ignore specific files
zow --ignore='*.backup' --ignore='tmp/*' -S dotfiles

# Verbose output for debugging
zow -v -v -v -S vim

# Adopt existing files
zow --adopt -S dotfiles
```

### Tree Folding

zow automatically optimizes symlink trees:

```bash
# Without folding: Creates individual symlinks for each file
zow --no-folding -S package

# With folding (default): Creates a single directory symlink if possible
zow -S package
```

### Dotfiles Management

```bash
# Setup dotfiles repository
cd ~
mkdir -p stow/dotfiles/.config/nvim
mkdir -p stow/dotfiles/.config/zsh

# Stow your dotfiles (use absolute paths for reliability)
zow -d ~/stow -t ~ -S dotfiles

# All your configs are now symlinked and version-controlled!
```

## Important Notes

### macOS Path Resolution

On macOS, `/tmp` is a symlink to `/private/tmp`. For ownership detection to work correctly, always use absolute paths:

```bash
# ✅ Correct - use absolute paths
zow -d /Users/you/stow -t /Users/you/target -S package

# ⚠️ May fail on macOS if using /tmp
zow -d /tmp/stow -t /tmp/target -S package
```

If you must use `/tmp`, use the real path: `/private/tmp`

## Configuration

### .stowrc

zow supports configuration files in your home directory or current directory:

```
--dir=/usr/local/stow
--target=/usr/local
--ignore=.*~
--ignore=\.git
--defer=man
--defer=info
```

### .stow-local-ignore

Add package-specific ignore patterns:

```
.*~
.git
.gitignore
*.md
tmp
```

## Performance

zow is designed for speed. Here's a comparison with GNU Stow:

| Operation | GNU Stow | zow | Speedup |
|-----------|----------|-----|---------|
| Stow 100 files | 850ms | 12ms | **70x** |
| Unstow 100 files | 780ms | 11ms | **70x** |
| Restow 100 files | 1,620ms | 23ms | **70x** |

*Benchmarks run on MacBook Pro M1, average of 10 runs*

### Why is zow faster?

- **Compiled Language**: Zig compiles to native code vs Perl's interpreted execution
- **Efficient Memory Management**: Manual memory control with zero GC overhead
- **Optimized Algorithms**: Purpose-built data structures for symlink operations
- **Minimal Dependencies**: No runtime dependencies, single static binary

## Library Usage

Use zow as a library in your Zig projects:

```zig
const std = @import("std");
const zow = @import("zow");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const opts = zow.StowOptions{
        .stow_dir = "/usr/local/stow",
        .target_dir = "/usr/local",
        .verbosity = .silent,
        .simulate = false,
    };

    try zow.stowPackage(allocator, "mypackage", opts);
}
```

Add to your `build.zig.zon`:

```zig
.dependencies = .{
    .zow = .{
        .url = "https://github.com/zoonyan/zow/archive/v1.0.0.tar.gz",
        .hash = "...",
    },
},
```

## Development

### Building

```bash
zig build                         # Debug build
zig build -Doptimize=ReleaseFast  # Optimized build
```

### Testing

```bash
zig build test                    # Run all tests (62 tests)
zig build test --summary all      # Detailed test output
```

All 62 tests pass, including:
- Unit tests for all modules
- Integration tests for stow/unstow/restow operations
- Edge case tests for conflict detection
- Path handling tests

### Benchmarking

```bash
zig build bench                   # Run performance benchmarks
```

## Project Structure

```
zow/
├── src/
│   ├── main.zig           # CLI entry point
│   ├── root.zig           # Library API
│   ├── config/            # Configuration and parsing
│   ├── core/              # Core stow logic
│   ├── fs/                # Filesystem operations
│   ├── ignore/            # Pattern matching
│   └── util/              # Error handling and debug
├── test/
│   ├── testutil.zig       # Test helpers
│   └── integration/       # Integration tests
├── bench/                 # Benchmarks
└── build.zig              # Build configuration
```

## Compatibility

zow aims for full compatibility with GNU Stow 2.x:

| Feature | Status |
|---------|--------|
| Basic stow/unstow/restow | ✅ Complete |
| Tree folding/unfolding | ✅ Complete |
| Conflict detection | ✅ Complete |
| Ignore patterns | ✅ Complete |
| Defer patterns | ✅ Complete |
| Override patterns | ✅ Complete |
| Adopt mode | ✅ Complete |
| Dotfiles mode | ✅ Complete |
| Simulation mode | ✅ Complete |
| Verbosity levels | ✅ Complete |
| .stowrc support | ✅ Complete |

## Testing

The project includes comprehensive testing:
- **62 test cases** covering all functionality
- Unit tests embedded in source files
- Integration tests for end-to-end operations
- Edge case tests for error handling

Run tests with:
```bash
zig build test --summary all
```

## Contributing

Contributions are welcome! Please:
1. Fork the repository
2. Create a feature branch
3. Make your changes (no comments in code per project style)
4. Ensure all tests pass
5. Submit a pull request

## License

GNU General Public License v3.0 or later

See [LICENSE](LICENSE) for the full license text.

## Credits

- Original [GNU Stow](https://www.gnu.org/software/stow/) by Bob Glickstein
- Maintained by the GNU Stow team
- zow implementation by zoonyan

## Links

- [GNU Stow Documentation](https://www.gnu.org/software/stow/manual/)
- [Zig Language](https://ziglang.org/)
- [Issues](https://github.com/zoonyan/zow/issues)

---

**Version**: 1.0.0
**Zig Version**: 0.15.2
**Lines of Code**: ~4,100
**Binary Size**: 322 KB (release)
**Test Coverage**: 62/62 tests passing
