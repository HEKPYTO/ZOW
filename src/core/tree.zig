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
    dir: std.fs.Dir,
    sub_path: []const u8,
    stow_dir: []const u8,
) !FoldableResult {
    var target_dir = dir.openDir(sub_path, .{ .iterate = true }) catch {
        return .{ .foldable = false, .target = null };
    };
    defer target_dir.close();

    var common_parent: ?[]const u8 = null;
    defer if (common_parent) |p| allocator.free(p);

    var it = target_dir.iterate();
    var entry_count: usize = 0;

    while (try it.next()) |entry| {
        entry_count += 1;

        const is_link = try symlink_util.isSymlink(target_dir, entry.name);
        if (!is_link) {
            return .{ .foldable = false, .target = null };
        }

        const link_target = try symlink_util.readLink(allocator, target_dir, entry.name);
        defer allocator.free(link_target);

        if (path_util.isAbsolute(link_target)) {
            return .{ .foldable = false, .target = null };
        }

        const entry_path = try std.fs.path.join(allocator, &[_][]const u8{ sub_path, entry.name });
        defer allocator.free(entry_path);

        if (!try ownership.linkOwnedByStow(allocator, dir, entry_path, stow_dir)) {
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

pub fn shouldUnfold(
    allocator: std.mem.Allocator,
    target_dir: std.fs.Dir,
    target_path: []const u8,
    stow_dir: []const u8,
    package_name: []const u8,
) !bool {
    const is_link = try symlink_util.isSymlink(target_dir, target_path);
    if (!is_link) return false;

    const owned = try ownership.linkOwnedByPackage(
        allocator,
        target_dir,
        target_path,
        stow_dir,
        package_name,
    );
    return !owned;
}

pub fn canFold(
    allocator: std.mem.Allocator,
    dir: std.fs.Dir,
    sub_path: []const u8,
    stow_dir: []const u8,
    no_folding: bool,
) !bool {
    if (no_folding) return false;

    const result = try isFoldable(allocator, dir, sub_path, stow_dir);
    defer if (result.target) |t| allocator.free(t);

    return result.foldable;
}

test "empty directory not foldable" {
    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try test_dir.dir.makeDir("empty");

    const stow_path = try test_dir.dir.realpathAlloc(allocator, ".");
    defer allocator.free(stow_path);

    var result = try isFoldable(allocator, test_dir.dir, "empty", stow_path);
    defer result.deinit(allocator);

    try std.testing.expect(!result.foldable);
}

test "directory with non-links not foldable" {
    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try test_dir.dir.makeDir("dir");
    {
        var d = try test_dir.dir.openDir("dir", .{});
        defer d.close();
        const f = try d.createFile("regular_file", .{});
        f.close();
    }

    const stow_path = try test_dir.dir.realpathAlloc(allocator, ".");
    defer allocator.free(stow_path);

    var result = try isFoldable(allocator, test_dir.dir, "dir", stow_path);
    defer result.deinit(allocator);

    try std.testing.expect(!result.foldable);
}

test "directory with links to different parents not foldable" {
    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try test_dir.dir.makeDir("stow");
    try test_dir.dir.makeDir("stow/pkg1");
    try test_dir.dir.makeDir("stow/pkg2");

    try test_dir.dir.makeDir("target");
    {
        var target = try test_dir.dir.openDir("target", .{});
        defer target.close();
        if (!try symlink_util.tryCreateSymlinkDir(target, "../stow/pkg1/file1", "file1")) return;
        if (!try symlink_util.tryCreateSymlinkDir(target, "../stow/pkg2/file2", "file2")) return;
    }

    const stow_path = try test_dir.dir.realpathAlloc(allocator, "stow");
    defer allocator.free(stow_path);

    var result = try isFoldable(allocator, test_dir.dir, "target", stow_path);
    defer result.deinit(allocator);

    try std.testing.expect(!result.foldable);
}

test "directory with links to same parent is foldable" {
    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try test_dir.dir.makeDir("stow");
    try test_dir.dir.makeDir("stow/pkg");
    try test_dir.dir.makeDir("stow/pkg/bin");
    {
        var pkg_bin = try test_dir.dir.openDir("stow/pkg/bin", .{});
        defer pkg_bin.close();
        const f1 = try pkg_bin.createFile("file1", .{});
        f1.close();
        const f2 = try pkg_bin.createFile("file2", .{});
        f2.close();
    }

    try test_dir.dir.makeDir("target");
    {
        var target = try test_dir.dir.openDir("target", .{});
        defer target.close();
        if (!try symlink_util.tryCreateSymlinkDir(target, "../stow/pkg/bin/file1", "file1")) return;
        if (!try symlink_util.tryCreateSymlinkDir(target, "../stow/pkg/bin/file2", "file2")) return;
    }

    const stow_path = try test_dir.dir.realpathAlloc(allocator, "stow");
    defer allocator.free(stow_path);

    var result = try isFoldable(allocator, test_dir.dir, "target", stow_path);
    defer result.deinit(allocator);

    try std.testing.expect(result.foldable);
    if (result.target) |t| {
        try std.testing.expect(std.mem.endsWith(u8, t, "stow/pkg/bin") or std.mem.endsWith(u8, t, "stow\\pkg\\bin"));
    }
}
