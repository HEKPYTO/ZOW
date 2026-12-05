const std = @import("std");
const zow = @import("zow");

const Options = zow.Options;
const StowEngine = zow.StowEngine;
const ZowError = zow.ZowError;

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    var threaded: std.Io.Threaded = .init(allocator, .{ .environ = init.minimal.environ });
    defer threaded.deinit();
    const io = threaded.io();

    const raw_args = try init.minimal.args.toSlice(init.arena.allocator());
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(allocator);
    for (raw_args) |arg| try argv.append(allocator, arg);
    const args = argv.items;

    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "check")) {
            return runCheck(allocator, io, init.environ_map, args[2..]);
        }
    }

    try zow.runCli(allocator, io, init.environ_map, args[1..]);
}

fn runCheck(allocator: std.mem.Allocator, io: std.Io, env_map: *const std.process.Environ.Map, args: []const []const u8) !void {
    var stow_dir: ?[]const u8 = null;
    var target_dir: ?[]const u8 = null;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "-d") or std.mem.eql(u8, arg, "--dir")) {
            i += 1;
            if (i >= args.len) {
                std.debug.print("zow check: missing argument for {s}\n", .{arg});
                std.process.exit(1);
            }
            stow_dir = args[i];
        } else if (std.mem.eql(u8, arg, "-t") or std.mem.eql(u8, arg, "--target")) {
            i += 1;
            if (i >= args.len) {
                std.debug.print("zow check: missing argument for {s}\n", .{arg});
                std.process.exit(1);
            }
            target_dir = args[i];
        } else if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
            printCheckHelp();
            return;
        }
    }

    const stow_path = stow_dir orelse blk: {
        if (env_map.get("STOW_DIR")) |dir| {
            break :blk try allocator.dupe(u8, dir);
        }
        break :blk try zow.currentPathAlloc(allocator, io);
    };
    defer if (stow_dir == null) allocator.free(stow_path);

    const target_path = target_dir orelse blk: {
        const parent_path = std.fs.path.dirname(stow_path) orelse ".";
        break :blk try allocator.dupe(u8, parent_path);
    };
    defer if (target_dir == null) allocator.free(target_path);

    try checkStowDirectory(allocator, io, stow_path, target_path);
}

fn checkStowDirectory(allocator: std.mem.Allocator, io: std.Io, stow_path: []const u8, target_path: []const u8) !void {
    std.debug.print("Checking stow directory: {s}\n", .{stow_path});
    std.debug.print("Target directory: {s}\n\n", .{target_path});

    var stow_dir = std.Io.Dir.openDir(std.Io.Dir.cwd(), io, stow_path, .{ .iterate = true }) catch |err| {
        std.debug.print("Error: cannot open stow directory: {s}\n", .{@errorName(err)});
        std.process.exit(1);
    };
    defer stow_dir.close(io);

    var target_dir = std.Io.Dir.openDir(std.Io.Dir.cwd(), io, target_path, .{ .iterate = true }) catch |err| {
        std.debug.print("Error: cannot open target directory: {s}\n", .{@errorName(err)});
        std.process.exit(1);
    };
    defer target_dir.close(io);

    std.debug.print("Installed packages:\n", .{});
    var package_count: usize = 0;
    var it = std.Io.Dir.iterate(stow_dir);
    while (try it.next(io)) |entry| {
        if (entry.kind != .directory) continue;
        package_count += 1;
        std.debug.print("  - {s}\n", .{entry.name});
    }

    if (package_count == 0) {
        std.debug.print("  (none)\n", .{});
    }

    std.debug.print("\nChecking for broken symlinks...\n", .{});
    var broken_count: usize = 0;
    try findBrokenLinks(allocator, io, target_dir, "", &broken_count);

    if (broken_count == 0) {
        std.debug.print("  No broken symlinks found.\n", .{});
    } else {
        std.debug.print("\nFound {d} broken symlink(s).\n", .{broken_count});
    }
}

fn findBrokenLinks(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    path: []const u8,
    count: *usize,
) !void {
    var it = std.Io.Dir.iterate(dir);
    while (try it.next(io)) |entry| {
        const entry_path = if (path.len > 0)
            try std.fs.path.join(allocator, &[_][]const u8{ path, entry.name })
        else
            try allocator.dupe(u8, entry.name);
        defer allocator.free(entry_path);

        if (entry.kind == .sym_link) {
            std.Io.Dir.access(dir, io, entry.name, .{}) catch {
                count.* += 1;
                std.debug.print("  Broken: {s}\n", .{entry_path});
                continue;
            };
        }

        if (entry.kind == .directory) {
            var subdir = try std.Io.Dir.openDir(dir, io, entry.name, .{ .iterate = true });
            defer subdir.close(io);
            try findBrokenLinks(allocator, io, subdir, entry_path, count);
        }
    }
}

fn printCheckHelp() void {
    std.debug.print(
        \\zow check - verify stow directory integrity
        \\
        \\Usage: zow check [OPTIONS]
        \\
        \\Options:
        \\  -d, --dir=DIR       Set stow directory (default: current dir)
        \\  -t, --target=DIR    Set target directory (default: parent of stow dir)
        \\  -h, --help          Show this help
        \\
        \\Examples:
        \\  zow check                       Check current directory
        \\  zow check -d /usr/local/stow    Check specific stow directory
        \\
    , .{});
}

test "simple test" {
    const gpa = std.testing.allocator;
    var list: std.ArrayList(i32) = .empty;
    defer list.deinit(gpa);
    try list.append(gpa, 42);
    try std.testing.expectEqual(@as(i32, 42), list.pop());
}
