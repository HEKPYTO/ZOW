const std = @import("std");
const Options = @import("options.zig").Options;
const Action = @import("options.zig").Action;
const debug = @import("../util/debug.zig");
const ZowError = @import("../util/error.zig").ZowError;

const version = "1.0.0";

pub const Parser = struct {
    allocator: std.mem.Allocator,
    options: *Options,
    current_action: Action = .stow,

    pub fn init(allocator: std.mem.Allocator, options: *Options) Parser {
        return .{
            .allocator = allocator,
            .options = options,
        };
    }

    pub fn parse(self: *Parser, args: []const []const u8) !void {
        var i: usize = 0;
        while (i < args.len) : (i += 1) {
            const arg = args[i];

            if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
                printHelp();
                std.process.exit(0);
            } else if (std.mem.eql(u8, arg, "--version") or std.mem.eql(u8, arg, "-V")) {
                printVersion();
                std.process.exit(0);
            } else if (std.mem.eql(u8, arg, "--stow") or std.mem.eql(u8, arg, "-S")) {
                self.current_action = .stow;
            } else if (std.mem.eql(u8, arg, "--delete") or std.mem.eql(u8, arg, "-D")) {
                self.current_action = .unstow;
            } else if (std.mem.eql(u8, arg, "--restow") or std.mem.eql(u8, arg, "-R")) {
                self.current_action = .restow;
            } else if (std.mem.eql(u8, arg, "--simulate") or std.mem.eql(u8, arg, "-n") or std.mem.eql(u8, arg, "--no")) {
                self.options.simulate = true;
            } else if (std.mem.eql(u8, arg, "--verbose") or std.mem.eql(u8, arg, "-v")) {
                const level = self.options.verbosity.toInt();
                self.options.verbosity = debug.VerbosityLevel.fromInt(level + 1);
            } else if (std.mem.startsWith(u8, arg, "--verbose=")) {
                const level_str = arg["--verbose=".len..];
                const level = std.fmt.parseInt(u8, level_str, 10) catch {
                    return ZowError.InvalidOption;
                };
                self.options.verbosity = debug.VerbosityLevel.fromInt(level);
            } else if (std.mem.eql(u8, arg, "--no-folding")) {
                self.options.no_folding = true;
            } else if (std.mem.eql(u8, arg, "--adopt")) {
                self.options.adopt = true;
            } else if (std.mem.eql(u8, arg, "--dotfiles")) {
                self.options.dotfiles = true;
            } else if (std.mem.eql(u8, arg, "--compat")) {
                self.options.compat = true;
            } else if (std.mem.eql(u8, arg, "--paranoid") or std.mem.eql(u8, arg, "-p")) {
                self.options.paranoid = true;
            } else if (std.mem.eql(u8, arg, "--dir") or std.mem.eql(u8, arg, "-d")) {
                i += 1;
                if (i >= args.len) return ZowError.InvalidOption;
                try self.options.setStowDir(args[i]);
            } else if (std.mem.startsWith(u8, arg, "--dir=")) {
                try self.options.setStowDir(arg["--dir=".len..]);
            } else if (std.mem.eql(u8, arg, "--target") or std.mem.eql(u8, arg, "-t")) {
                i += 1;
                if (i >= args.len) return ZowError.InvalidOption;
                try self.options.setTargetDir(args[i]);
            } else if (std.mem.startsWith(u8, arg, "--target=")) {
                try self.options.setTargetDir(arg["--target=".len..]);
            } else if (std.mem.eql(u8, arg, "--ignore")) {
                i += 1;
                if (i >= args.len) return ZowError.InvalidOption;
                try self.options.addIgnorePattern(args[i]);
            } else if (std.mem.startsWith(u8, arg, "--ignore=")) {
                try self.options.addIgnorePattern(arg["--ignore=".len..]);
            } else if (std.mem.eql(u8, arg, "--defer")) {
                i += 1;
                if (i >= args.len) return ZowError.InvalidOption;
                try self.options.addDeferPattern(args[i]);
            } else if (std.mem.startsWith(u8, arg, "--defer=")) {
                try self.options.addDeferPattern(arg["--defer=".len..]);
            } else if (std.mem.eql(u8, arg, "--override")) {
                i += 1;
                if (i >= args.len) return ZowError.InvalidOption;
                try self.options.addOverridePattern(args[i]);
            } else if (std.mem.startsWith(u8, arg, "--override=")) {
                try self.options.addOverridePattern(arg["--override=".len..]);
            } else if (std.mem.startsWith(u8, arg, "-")) {
                std.debug.print("Unknown option: {s}\n", .{arg});
                return ZowError.InvalidOption;
            } else {
                try self.options.addPackage(self.current_action, arg);
            }
        }
    }
};

fn printVersion() void {
    std.debug.print("zow {s}\n", .{version});
    std.debug.print("Copyright (C) 2026\n", .{});
    std.debug.print("License GPLv3+: GNU GPL version 3 or later\n", .{});
}

fn printHelp() void {
    std.debug.print(
        \\zow - symlink farm manager (GNU Stow rewrite in Zig)
        \\
        \\Usage: zow [OPTIONS] PACKAGE...
        \\
        \\Actions:
        \\  -S, --stow          Stow packages (default)
        \\  -D, --delete        Unstow packages
        \\  -R, --restow        Restow packages (unstow then stow)
        \\
        \\Options:
        \\  -n, --simulate      Simulate operations (dry run)
        \\  -v, --verbose[=N]   Increase verbosity (0-5)
        \\  -d, --dir=DIR       Set stow directory (default: current dir)
        \\  -t, --target=DIR    Set target directory (default: parent of stow dir)
        \\
        \\Advanced Options:
        \\  --adopt             Move conflicting files into package
        \\  --no-folding        Disable tree folding optimization
        \\  --dotfiles          Enable dot-* to .* conversion
        \\  --ignore=REGEX      Ignore files matching regex
        \\  --defer=REGEX       Don't stow if already stowed elsewhere
        \\  --override=REGEX    Force stow even if linked elsewhere
        \\  --compat            Compatibility mode
        \\  -p, --paranoid      Paranoid mode
        \\
        \\Help:
        \\  -h, --help          Show this help
        \\  -V, --version       Show version
        \\
        \\Examples:
        \\  zow -S perl           Stow perl package
        \\  zow -D perl           Unstow perl package
        \\  zow -R perl           Restow perl package
        \\  zow -nv perl          Simulate stowing perl with verbose output
        \\  zow -t /usr/local perl  Stow perl to /usr/local
        \\
    , .{});
}

test "parse basic options" {
    const allocator = std.testing.allocator;
    var opts = Options.init(allocator);
    defer opts.deinit(allocator);

    var parser = Parser.init(allocator, &opts);

    const args = [_][]const u8{ "-S", "pkg1", "pkg2" };
    try parser.parse(&args);

    try std.testing.expectEqual(@as(usize, 2), opts.packages.items.len);
    try std.testing.expectEqualStrings("pkg1", opts.packages.items[0].name);
    try std.testing.expectEqualStrings("pkg2", opts.packages.items[1].name);
}

test "parse verbose flag" {
    const allocator = std.testing.allocator;
    var opts = Options.init(allocator);
    defer opts.deinit(allocator);

    var parser = Parser.init(allocator, &opts);

    const args = [_][]const u8{ "-v", "-v", "pkg" };
    try parser.parse(&args);

    try std.testing.expectEqual(debug.VerbosityLevel.exceptions, opts.verbosity);
}

test "parse simulate flag" {
    const allocator = std.testing.allocator;
    var opts = Options.init(allocator);
    defer opts.deinit(allocator);

    var parser = Parser.init(allocator, &opts);

    const args = [_][]const u8{ "-n", "pkg" };
    try parser.parse(&args);

    try std.testing.expect(opts.simulate);
}

test "parse action switches" {
    const allocator = std.testing.allocator;
    var opts = Options.init(allocator);
    defer opts.deinit(allocator);

    var parser = Parser.init(allocator, &opts);

    const args = [_][]const u8{ "-S", "pkg1", "-D", "pkg2", "-R", "pkg3" };
    try parser.parse(&args);

    try std.testing.expectEqual(@as(usize, 3), opts.packages.items.len);
    try std.testing.expectEqual(Action.stow, opts.packages.items[0].action);
    try std.testing.expectEqual(Action.unstow, opts.packages.items[1].action);
    try std.testing.expectEqual(Action.restow, opts.packages.items[2].action);
}
