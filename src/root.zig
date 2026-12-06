const std = @import("std");

pub const Options = @import("config/options.zig").Options;
pub const Action = @import("config/options.zig").Action;
pub const StowEngine = @import("core/stow.zig").StowEngine;
pub const VerbosityLevel = @import("util/debug.zig").VerbosityLevel;
pub const ZowError = @import("util/error.zig").ZowError;
const path_util = @import("fs/path.zig");
pub const realpathAlloc = path_util.realpathAlloc;
pub const currentPathAlloc = path_util.currentPathAlloc;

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

pub fn stowPackage(allocator: std.mem.Allocator, io: std.Io, package_name: []const u8, opts: StowOptions) !void {
    var options = Options.init(allocator);
    defer options.deinit();

    try options.setStowDir(opts.stow_dir);
    try options.setTargetDir(opts.target_dir);
    options.verbosity = opts.verbosity;
    options.simulate = opts.simulate;
    options.no_folding = opts.no_folding;
    options.adopt = opts.adopt;

    try options.addPackage(.stow, package_name);

    var engine = try StowEngine.init(allocator, io, &options);
    defer engine.deinit();

    try engine.execute(io);
}

pub fn unstowPackage(allocator: std.mem.Allocator, io: std.Io, package_name: []const u8, opts: StowOptions) !void {
    var options = Options.init(allocator);
    defer options.deinit();

    try options.setStowDir(opts.stow_dir);
    try options.setTargetDir(opts.target_dir);
    options.verbosity = opts.verbosity;
    options.simulate = opts.simulate;
    options.no_folding = opts.no_folding;

    try options.addPackage(.unstow, package_name);

    var engine = try StowEngine.init(allocator, io, &options);
    defer engine.deinit();

    try engine.execute(io);
}

pub fn restowPackage(allocator: std.mem.Allocator, io: std.Io, package_name: []const u8, opts: StowOptions) !void {
    var options = Options.init(allocator);
    defer options.deinit();

    try options.setStowDir(opts.stow_dir);
    try options.setTargetDir(opts.target_dir);
    options.verbosity = opts.verbosity;
    options.simulate = opts.simulate;
    options.no_folding = opts.no_folding;

    try options.addPackage(.restow, package_name);

    var engine = try StowEngine.init(allocator, io, &options);
    defer engine.deinit();

    try engine.execute(io);
}

pub fn runCli(allocator: std.mem.Allocator, io: std.Io, env_map: *const std.process.Environ.Map, args: []const []const u8) !void {
    var options = Options.init(allocator);
    options.environ_map = env_map;
    defer options.deinit();

    try rcfile.loadRcFiles(allocator, io, &options);

    var parser = Parser.init(allocator, &options);
    parser.parse(args) catch |err| {
        error_util.fatalError(err, "invalid command-line arguments", .{});
    };

    if (options.packages.items.len == 0) {
        std.debug.print("zow: error: no packages specified\n", .{});
        std.debug.print("Try 'zow --help' for more information.\n", .{});
        std.process.exit(1);
    }

    var engine = StowEngine.init(allocator, io, &options) catch |err| {
        error_util.fatalError(err, "failed to initialize stow engine", .{});
    };
    defer engine.deinit();

    engine.execute(io) catch |err| {
        if (err == error.ConflictDetected) {
            std.process.exit(1);
        }
        error_util.fatalError(err, "operation failed", .{});
    };
}

test "library API stow package" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try std.Io.Dir.createDir(test_dir.dir, io, "stow", .default_dir);
    try std.Io.Dir.createDir(test_dir.dir, io, "stow/testpkg", .default_dir);
    try std.Io.Dir.createDir(test_dir.dir, io, "stow/testpkg/bin", .default_dir);
    {
        var bin = try std.Io.Dir.openDir(test_dir.dir, io, "stow/testpkg/bin", .{});
        defer bin.close(io);
        const f = try std.Io.Dir.createFile(bin, io, "testapp", .{});
        f.close(io);
    }

    try std.Io.Dir.createDir(test_dir.dir, io, "target", .default_dir);

    const stow_path = try path_util.realpathAlloc(allocator, io, test_dir.dir, "stow");
    defer allocator.free(stow_path);
    const target_path = try path_util.realpathAlloc(allocator, io, test_dir.dir, "target");
    defer allocator.free(target_path);

    const opts = StowOptions{
        .stow_dir = stow_path,
        .target_dir = target_path,
        .simulate = true,
    };

    try stowPackage(allocator, io, "testpkg", opts);
}
