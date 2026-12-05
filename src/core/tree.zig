const std = @import("std");
const path_util = @import("../fs/path.zig");
const symlink_util = @import("../fs/symlink.zig");
const operations = @import("../fs/operations.zig");
const ownership = @import("ownership.zig");

pub const FoldableResult = struct {
    foldable: bool,
    target: ?[]const u8,

    pub fn deinit(self: *FoldableResult, allocator: std.mem.Allocator) void {
        if (self.target) |t| allocator.free(t);
    }
};

pub fn isFoldable(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    sub_path: []const u8,
    stow_dir: []const u8,
) !FoldableResult {
    var target_dir = std.Io.Dir.openDir(dir, io, sub_path, .{ .iterate = true }) catch {
        return .{ .foldable = false, .target = null };
    };
    defer target_dir.close(io);

    var common_parent: ?[]const u8 = null;
    defer if (common_parent) |p| allocator.free(p);

    var it = std.Io.Dir.iterate(target_dir);
    var entry_count: usize = 0;

    while (try it.next(io)) |entry| {
        entry_count += 1;

        const is_link = try symlink_util.isSymlink(io, target_dir, entry.name);
        if (!is_link) {
            return .{ .foldable = false, .target = null };
        }

        const link_target = try symlink_util.readLink(allocator, io, target_dir, entry.name);
        defer allocator.free(link_target);

        if (path_util.isAbsolute(link_target)) {
            return .{ .foldable = false, .target = null };
        }

        const entry_path = try std.fs.path.join(allocator, &[_][]const u8{ sub_path, entry.name });
        defer allocator.free(entry_path);

        if (!try ownership.linkOwnedByStow(allocator, io, dir, entry_path, stow_dir)) {
            return .{ .foldable = false, .target = null };
        }

        const parent = path_util.dirname(link_target);

        if (common_parent) |cp| {
            if (!std.mem.eql(u8, cp, parent)) {
                return .{ .foldable = false, .target = null };
            }
        } else {
            common_parent = try allocator.dupe(u8, parent);
        }
    }

    if (entry_count == 0 or common_parent == null) {
        return .{ .foldable = false, .target = null };
    }

    return .{
        .foldable = true,
        .target = try allocator.dupe(u8, common_parent.?),
    };
}

pub fn canFold(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    sub_path: []const u8,
    stow_dir: []const u8,
    no_folding: bool,
) !bool {
    if (no_folding) return false;

    const result = try isFoldable(allocator, io, dir, sub_path, stow_dir);
    defer if (result.target) |t| allocator.free(t);

    return result.foldable;
}

test "empty directory not foldable" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try std.Io.Dir.createDir(test_dir.dir, io, "empty", .default_dir);

    const stow_path = try path_util.realpathAlloc(allocator, io, test_dir.dir, ".");
    defer allocator.free(stow_path);

    var result = try isFoldable(allocator, io, test_dir.dir, "empty", stow_path);
    defer result.deinit(allocator);

    try std.testing.expect(!result.foldable);
}

test "directory with non-links not foldable" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try std.Io.Dir.createDir(test_dir.dir, io, "dir", .default_dir);
    {
        var d = try std.Io.Dir.openDir(test_dir.dir, io, "dir", .{});
        defer d.close(io);
        const f = try std.Io.Dir.createFile(d, io, "regular_file", .{});
        f.close(io);
    }

    const stow_path = try path_util.realpathAlloc(allocator, io, test_dir.dir, ".");
    defer allocator.free(stow_path);

    var result = try isFoldable(allocator, io, test_dir.dir, "dir", stow_path);
    defer result.deinit(allocator);

    try std.testing.expect(!result.foldable);
}

test "directory with links to different parents not foldable" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try std.Io.Dir.createDir(test_dir.dir, io, "stow", .default_dir);
    try std.Io.Dir.createDir(test_dir.dir, io, "stow/pkg1", .default_dir);
    try std.Io.Dir.createDir(test_dir.dir, io, "stow/pkg2", .default_dir);

    try std.Io.Dir.createDir(test_dir.dir, io, "target", .default_dir);
    {
        var target = try std.Io.Dir.openDir(test_dir.dir, io, "target", .{});
        defer target.close(io);
        if (!try symlink_util.tryCreateSymlinkDir(io, target, "../stow/pkg1/file1", "file1")) return;
        if (!try symlink_util.tryCreateSymlinkDir(io, target, "../stow/pkg2/file2", "file2")) return;
    }

    const stow_path = try path_util.realpathAlloc(allocator, io, test_dir.dir, "stow");
    defer allocator.free(stow_path);

    var result = try isFoldable(allocator, io, test_dir.dir, "target", stow_path);
    defer result.deinit(allocator);

    try std.testing.expect(!result.foldable);
}

test "directory with links to same parent is foldable" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try std.Io.Dir.createDir(test_dir.dir, io, "stow", .default_dir);
    try std.Io.Dir.createDir(test_dir.dir, io, "stow/pkg", .default_dir);
    try std.Io.Dir.createDir(test_dir.dir, io, "stow/pkg/bin", .default_dir);
    {
        var pkg_bin = try std.Io.Dir.openDir(test_dir.dir, io, "stow/pkg/bin", .{});
        defer pkg_bin.close(io);
        const f1 = try std.Io.Dir.createFile(pkg_bin, io, "file1", .{});
        f1.close(io);
        const f2 = try std.Io.Dir.createFile(pkg_bin, io, "file2", .{});
        f2.close(io);
    }

    try std.Io.Dir.createDir(test_dir.dir, io, "target", .default_dir);
    {
        var target = try std.Io.Dir.openDir(test_dir.dir, io, "target", .{});
        defer target.close(io);
        if (!try symlink_util.tryCreateSymlinkDir(io, target, "../stow/pkg/bin/file1", "file1")) return;
        if (!try symlink_util.tryCreateSymlinkDir(io, target, "../stow/pkg/bin/file2", "file2")) return;
    }

    const stow_path = try path_util.realpathAlloc(allocator, io, test_dir.dir, "stow");
    defer allocator.free(stow_path);

    var result = try isFoldable(allocator, io, test_dir.dir, "target", stow_path);
    defer result.deinit(allocator);

    try std.testing.expect(result.foldable);
    if (result.target) |t| {
        try std.testing.expect(std.mem.endsWith(u8, t, "stow/pkg/bin") or std.mem.endsWith(u8, t, "stow\\pkg\\bin"));
    }
}
