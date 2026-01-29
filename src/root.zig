const std = @import("std");

pub const Options = @import("config/options.zig").Options;
pub const Action = @import("config/options.zig").Action;
pub const StowEngine = @import("core/stow.zig").StowEngine;
pub const VerbosityLevel = @import("util/debug.zig").VerbosityLevel;
pub const ZowError = @import("util/error.zig").ZowError;

const Parser = @import("config/parser.zig").Parser;
const rcfile = @import("config/rcfile.zig");
const error_util = @import("util/error.zig");

pub const StowOptions = struct {
    stow_dir: []const u8,
    target_dir: []const u8,
    verbosity: VerbosityLevel = .silent,
    simulate: bool = false,
    no_folding: bool = false,
    adopt: bool = false,
};

pub fn stowPackage(allocator: std.mem.Allocator, package_name: []const u8, opts: StowOptions) !void {
    var options = Options.init(allocator);
    defer options.deinit();

    try options.setStowDir(opts.stow_dir);
    try options.setTargetDir(opts.target_dir);
    options.verbosity = opts.verbosity;
    options.simulate = opts.simulate;
    options.no_folding = opts.no_folding;
    options.adopt = opts.adopt;

    try options.addPackage(.stow, package_name);

    var engine = try StowEngine.init(allocator, &options);
    defer engine.deinit();

    try engine.execute();
}

pub fn unstowPackage(allocator: std.mem.Allocator, package_name: []const u8, opts: StowOptions) !void {
    var options = Options.init(allocator);
    defer options.deinit();

    try options.setStowDir(opts.stow_dir);
    try options.setTargetDir(opts.target_dir);
    options.verbosity = opts.verbosity;
    options.simulate = opts.simulate;
    options.no_folding = opts.no_folding;

    try options.addPackage(.unstow, package_name);

    var engine = try StowEngine.init(allocator, &options);
    defer engine.deinit();

    try engine.execute();
}

pub fn restowPackage(allocator: std.mem.Allocator, package_name: []const u8, opts: StowOptions) !void {
    var options = Options.init(allocator);
    defer options.deinit();

    try options.setStowDir(opts.stow_dir);
    try options.setTargetDir(opts.target_dir);
    options.verbosity = opts.verbosity;
    options.simulate = opts.simulate;
    options.no_folding = opts.no_folding;

    try options.addPackage(.restow, package_name);

    var engine = try StowEngine.init(allocator, &options);
    defer engine.deinit();

    try engine.execute();
}

pub fn runCli(allocator: std.mem.Allocator, args: []const []const u8) !void {
    var options = Options.init(allocator);
    defer options.deinit();

    try rcfile.loadRcFiles(allocator, &options);

    var parser = Parser.init(allocator, &options);
    parser.parse(args) catch |err| {
        error_util.fatalError(err, "invalid command-line arguments", .{});
    };

    if (options.packages.items.len == 0) {
        std.debug.print("zow: error: no packages specified\n", .{});
        std.debug.print("Try 'zow --help' for more information.\n", .{});
        std.process.exit(1);
    }

    var engine = StowEngine.init(allocator, &options) catch |err| {
        error_util.fatalError(err, "failed to initialize stow engine", .{});
    };
    defer engine.deinit();

    engine.execute() catch |err| {
        if (err == error.ConflictDetected) {
            std.process.exit(1);
        }
        error_util.fatalError(err, "operation failed", .{});
    };
}

test "library API stow package" {
    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try test_dir.dir.makeDir("stow");
    try test_dir.dir.makeDir("stow/testpkg");
    try test_dir.dir.makeDir("stow/testpkg/bin");
    {
        var bin = try test_dir.dir.openDir("stow/testpkg/bin", .{});
        defer bin.close();
        const f = try bin.createFile("testapp", .{});
        f.close();
    }

    try test_dir.dir.makeDir("target");

    const stow_path = try test_dir.dir.realpathAlloc(allocator, "stow");
    defer allocator.free(stow_path);
    const target_path = try test_dir.dir.realpathAlloc(allocator, "target");
    defer allocator.free(target_path);

    const opts = StowOptions{
        .stow_dir = stow_path,
        .target_dir = target_path,
        .simulate = true,
    };

    try stowPackage(allocator, "testpkg", opts);
}
