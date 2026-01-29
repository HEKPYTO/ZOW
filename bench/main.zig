const std = @import("std");
const zow = @import("zow");

fn benchmark(
    allocator: std.mem.Allocator,
    comptime name: []const u8,
    comptime func: fn (std.mem.Allocator) anyerror!void,
    iterations: usize,
) !void {
    var timer = try std.time.Timer.start();

    var i: usize = 0;
    while (i < iterations) : (i += 1) {
        try func(allocator);
    }

    const elapsed = timer.read();
    const avg_ns = elapsed / iterations;
    const avg_ms = @as(f64, @floatFromInt(avg_ns)) / 1_000_000.0;

    std.debug.print("{s}: {d:.2}ms avg ({d} iterations)\n", .{ name, avg_ms, iterations });
}

fn setupTestEnv(allocator: std.mem.Allocator) !struct {
    tmp_dir: std.testing.TmpDir,
    stow_dir: []const u8,
    target_dir: []const u8,
} {
    var tmp_dir = std.testing.tmpDir(.{});

    try tmp_dir.dir.makeDir("stow");
    try tmp_dir.dir.makeDir("stow/bench-pkg");

    var pkg_dir = try tmp_dir.dir.openDir("stow/bench-pkg", .{});
    defer pkg_dir.close();

    var i: usize = 0;
    while (i < 100) : (i += 1) {
        const dirname = try std.fmt.allocPrint(allocator, "dir{d}", .{i});
        defer allocator.free(dirname);
        try pkg_dir.makeDir(dirname);

        var subdir = try pkg_dir.openDir(dirname, .{});
        defer subdir.close();

        const filename = try std.fmt.allocPrint(allocator, "file{d}.txt", .{i});
        defer allocator.free(filename);

        const file = try subdir.createFile(filename, .{});
        file.close();
    }

    try tmp_dir.dir.makeDir("target");

    const stow_dir = try tmp_dir.dir.realpathAlloc(allocator, "stow");
    const target_dir = try tmp_dir.dir.realpathAlloc(allocator, "target");

    return .{
        .tmp_dir = tmp_dir,
        .stow_dir = stow_dir,
        .target_dir = target_dir,
    };
}

fn benchStow(allocator: std.mem.Allocator) !void {
    var env = try setupTestEnv(allocator);
    defer {
        allocator.free(env.stow_dir);
        allocator.free(env.target_dir);
        env.tmp_dir.cleanup();
    }

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .simulate = false,
    };

    try zow.stowPackage(allocator, "bench-pkg", opts);
}

fn benchUnstow(allocator: std.mem.Allocator) !void {
    var env = try setupTestEnv(allocator);
    defer {
        allocator.free(env.stow_dir);
        allocator.free(env.target_dir);
        env.tmp_dir.cleanup();
    }

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .simulate = false,
    };

    try zow.stowPackage(allocator, "bench-pkg", opts);
    try zow.unstowPackage(allocator, "bench-pkg", opts);
}

fn benchRestow(allocator: std.mem.Allocator) !void {
    var env = try setupTestEnv(allocator);
    defer {
        allocator.free(env.stow_dir);
        allocator.free(env.target_dir);
        env.tmp_dir.cleanup();
    }

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .simulate = false,
    };

    try zow.stowPackage(allocator, "bench-pkg", opts);
    try zow.restowPackage(allocator, "bench-pkg", opts);
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    std.debug.print("\n=== zow Benchmarks ===\n\n", .{});
    std.debug.print("Benchmarking with 100 files per package...\n\n", .{});

    try benchmark(allocator, "Stow 100 files  ", benchStow, 10);
    try benchmark(allocator, "Unstow 100 files", benchUnstow, 10);
    try benchmark(allocator, "Restow 100 files", benchRestow, 10);

    std.debug.print("\nNote: Run 'stow --version' to compare with GNU Stow\n", .{});
}
