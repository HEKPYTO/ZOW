const std = @import("std");
const zow = @import("zow");

const sample_count = 22;
const warmup = 2;
const package_name = "bench-pkg";

const Operation = enum { stow, unstow, restow };

const Env = struct {
    tmp_dir: std.Io.Dir,
    tmp_dir_path: []const u8,
    stow_dir: []const u8,
    target_dir: []const u8,

    fn deinit(self: *Env, allocator: std.mem.Allocator, io: std.Io) void {
        allocator.free(self.stow_dir);
        allocator.free(self.target_dir);
        self.tmp_dir.close(io);
        std.Io.Dir.deleteTree(std.Io.Dir.cwd(), io, self.tmp_dir_path) catch {};
        allocator.free(self.tmp_dir_path);
    }
};

fn setupEnv(allocator: std.mem.Allocator, io: std.Io) !Env {
    const tmp_dir_path = try allocator.print(".zig-cache/bench-{d}", .{std.Io.Clock.real.now(io).nanoseconds});
    const tmp_dir = try std.Io.Dir.createDirPathOpen(std.Io.Dir.cwd(), io, tmp_dir_path, .{});

    try std.Io.Dir.createDir(tmp_dir, io, "stow", .default_dir);
    try std.Io.Dir.createDir(tmp_dir, io, "stow/bench-pkg", .default_dir);

    var pkg_dir = try std.Io.Dir.openDir(tmp_dir, io, "stow/bench-pkg", .{});
    defer pkg_dir.close(io);

    var i: usize = 0;
    while (i < 100) : (i += 1) {
        const dirname = try allocator.print("dir{d}", .{i});
        defer allocator.free(dirname);
        try std.Io.Dir.createDir(pkg_dir, io, dirname, .default_dir);

        var subdir = try std.Io.Dir.openDir(pkg_dir, io, dirname, .{});
        defer subdir.close(io);

        const filename = try allocator.print("file{d}.txt", .{i});
        defer allocator.free(filename);

        const file = try std.Io.Dir.createFile(subdir, io, filename, .{});
        file.close(io);
    }

    try std.Io.Dir.createDir(tmp_dir, io, "target", .default_dir);

    return .{
        .tmp_dir = tmp_dir,
        .tmp_dir_path = tmp_dir_path,
        .stow_dir = try zow.realpathAlloc(allocator, io, tmp_dir, "stow"),
        .target_dir = try zow.realpathAlloc(allocator, io, tmp_dir, "target"),
    };
}

fn resetTarget(allocator: std.mem.Allocator, io: std.Io, opts: zow.StowOptions, pre_stow: bool) !void {
    try std.Io.Dir.deleteTree(std.Io.Dir.cwd(), io, opts.target_dir);
    var target_dir = try std.Io.Dir.createDirPathOpen(std.Io.Dir.cwd(), io, opts.target_dir, .{});
    target_dir.close(io);

    if (pre_stow) try zow.stowPackage(allocator, io, package_name, opts);
}

fn runOperation(allocator: std.mem.Allocator, io: std.Io, opts: zow.StowOptions, op: Operation) !void {
    switch (op) {
        .stow => try zow.stowPackage(allocator, io, package_name, opts),
        .unstow => try zow.unstowPackage(allocator, io, package_name, opts),
        .restow => try zow.restowPackage(allocator, io, package_name, opts),
    }
}

fn benchmark(
    allocator: std.mem.Allocator,
    io: std.Io,
    comptime name: []const u8,
    opts: zow.StowOptions,
    op: Operation,
) !void {
    var samples: [sample_count]u64 = undefined;

    var i: usize = 0;
    while (i < sample_count) : (i += 1) {
        try resetTarget(allocator, io, opts, op != .stow);

        const timer = std.Io.Clock.awake.now(io);
        try runOperation(allocator, io, opts, op);
        samples[i] = @intCast(timer.untilNow(io, .awake).toNanoseconds());
    }

    const measured = samples[warmup..];
    std.mem.sort(u64, measured, {}, std.sort.asc(u64));

    const count = measured.len;
    const median_ns = (measured[count / 2 - 1] + measured[count / 2]) / 2;
    const median_ms = @as(f64, @floatFromInt(median_ns)) / 1_000_000.0;

    std.debug.print("{s}: {d:.2}ms median ({d} runs)\n", .{ name, median_ms, count });
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    var threaded: std.Io.Threaded = .init(allocator, .{ .environ = init.minimal.environ });
    defer threaded.deinit();
    const io = threaded.io();

    var env = try setupEnv(allocator, io);
    defer env.deinit(allocator, io);
    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .simulate = false,
    };

    std.debug.print("\n=== zow Benchmarks ===\n\n", .{});
    std.debug.print("Benchmarking with 100 files per package...\n\n", .{});

    try benchmark(allocator, io, "Stow 100 files  ", opts, .stow);
    try benchmark(allocator, io, "Unstow 100 files", opts, .unstow);
    try benchmark(allocator, io, "Restow 100 files", opts, .restow);
}
