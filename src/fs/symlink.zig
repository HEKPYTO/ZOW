const std = @import("std");
const builtin = @import("builtin");
const path_util = @import("path.zig");
const ZowError = @import("../util/error.zig").ZowError;

pub fn isSymlink(dir: std.fs.Dir, sub_path: []const u8) !bool {
    const ops = @import("operations.zig");
    const file_type = ops.getFileType(dir, sub_path) catch |err| switch (err) {
        ZowError.FileNotFound => return false,
        else => return err,
    };
    return file_type == .symlink;
}

pub fn readLink(allocator: std.mem.Allocator, dir: std.fs.Dir, sub_path: []const u8) ![]u8 {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const target = dir.readLink(sub_path, &buf) catch |err| switch (err) {
        error.FileNotFound => return ZowError.SymlinkTargetNotFound,
        error.NotLink => return ZowError.NotASymlink,
        else => return ZowError.CannotReadLink,
    };
    return allocator.dupe(u8, target);
}

pub fn readLinkAbsolute(allocator: std.mem.Allocator, abs_path: []const u8) ![]u8 {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const target = std.fs.readLinkAbsolute(abs_path, &buf) catch |err| switch (err) {
        error.FileNotFound => return ZowError.SymlinkTargetNotFound,
        error.NotLink => return ZowError.NotASymlink,
        else => return ZowError.CannotReadLink,
    };
    return allocator.dupe(u8, target);
}

fn isTargetDirectory(dir: std.fs.Dir, target: []const u8) bool {
    const stat = dir.statFile(target) catch return false;
    return stat.kind == .directory;
}

pub fn createSymlink(target: []const u8, link_path: []const u8) !void {
    if (path_util.isAbsolute(target)) {
        return ZowError.AbsoluteSymlink;
    }

    const parent_path = path_util.dirname(link_path);
    const link_name = std.fs.path.basename(link_path);

    var parent_dir = std.fs.cwd().openDir(parent_path, .{}) catch |err| switch (err) {
        error.FileNotFound => return ZowError.FileNotFound,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.CannotCreateLink,
    };
    defer parent_dir.close();

    const is_dir = isTargetDirectory(parent_dir, target);
    parent_dir.symLink(target, link_name, .{ .is_directory = is_dir }) catch |err| switch (err) {
        error.PathAlreadyExists => return ZowError.FileExists,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.CannotCreateLink,
    };
}

pub fn createSymlinkDir(dir: std.fs.Dir, target: []const u8, link_name: []const u8) !void {
    if (path_util.isAbsolute(target)) {
        return ZowError.AbsoluteSymlink;
    }

    const is_dir = isTargetDirectory(dir, target);
    dir.symLink(target, link_name, .{ .is_directory = is_dir }) catch |err| switch (err) {
        error.PathAlreadyExists => return ZowError.FileExists,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.CannotCreateLink,
    };
}

fn deleteSymlink(dir: std.fs.Dir, sub_path: []const u8) !void {
    if (builtin.os.tag == .windows) {
        const stat = dir.statFile(sub_path) catch |err| switch (err) {
            error.FileNotFound => return,
            else => return ZowError.CannotRemoveLink,
        };
        if (stat.kind == .directory) {
            dir.deleteDir(sub_path) catch |err| switch (err) {
                error.FileNotFound => return,
                error.AccessDenied => return ZowError.PermissionDenied,
                else => return ZowError.CannotRemoveLink,
            };
            return;
        }
    }
    dir.deleteFile(sub_path) catch |err| switch (err) {
        error.FileNotFound => return,
        error.AccessDenied => return ZowError.PermissionDenied,
        error.IsDir => return ZowError.IsDirectory,
        else => return ZowError.CannotRemoveLink,
    };
}

pub fn removeSymlink(link_path: []const u8) !void {
    const parent_path = path_util.dirname(link_path);
    const link_name = std.fs.path.basename(link_path);

    var parent_dir = std.fs.cwd().openDir(parent_path, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.CannotRemoveLink,
    };
    defer parent_dir.close();

    try deleteSymlink(parent_dir, link_name);
}

pub fn removeSymlinkDir(dir: std.fs.Dir, sub_path: []const u8) !void {
    try deleteSymlink(dir, sub_path);
}

pub fn targetExists(dir: std.fs.Dir, link_path: []const u8) !bool {
    const target = readLink(std.testing.allocator, dir, link_path) catch return false;
    defer std.testing.allocator.free(target);

    const parent_path = path_util.dirname(link_path);
    var parent_dir = dir.openDir(parent_path, .{}) catch return false;
    defer parent_dir.close();

    parent_dir.access(target, .{}) catch return false;
    return true;
}

pub fn resolveSymlink(allocator: std.mem.Allocator, dir: std.fs.Dir, link_path: []const u8) ![]u8 {
    const target = try readLink(allocator, dir, link_path);
    defer allocator.free(target);

    if (path_util.isAbsolute(target)) {
        return allocator.dupe(u8, target);
    }

    const parent_path = path_util.dirname(link_path);
    const parts = [_][]const u8{ parent_path, target };
    return path_util.join(allocator, &parts);
}

pub fn makeRelative(allocator: std.mem.Allocator, from_dir: []const u8, to_path: []const u8) ![]u8 {
    return path_util.relative(allocator, from_dir, to_path);
}

test "symlink creation and reading" {
    const allocator = std.testing.allocator;

    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    {
        const f = try test_dir.dir.createFile("target.txt", .{});
        f.close();
    }

    try createSymlinkDir(test_dir.dir, "target.txt", "link.txt");

    try std.testing.expect(try isSymlink(test_dir.dir, "link.txt"));

    const target = try readLink(allocator, test_dir.dir, "link.txt");
    defer allocator.free(target);
    try std.testing.expectEqualStrings("target.txt", target);

    try removeSymlinkDir(test_dir.dir, "link.txt");
}

test "absolute symlink rejection" {
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    const result = createSymlinkDir(test_dir.dir, "/absolute/path", "link");
    try std.testing.expectError(ZowError.AbsoluteSymlink, result);
}

test "relative path from symlink location" {
    const allocator = std.testing.allocator;

    const rel = try makeRelative(allocator, "usr/local/bin", "usr/local/stow/pkg/bin/foo");
    defer allocator.free(rel);
    try std.testing.expectEqualStrings("../stow/pkg/bin/foo", rel);
}

test "directory symlink creation and removal" {
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try test_dir.dir.makeDir("target_dir");
    {
        var target = try test_dir.dir.openDir("target_dir", .{});
        defer target.close();
        const f = try target.createFile("file.txt", .{});
        f.close();
    }

    try createSymlinkDir(test_dir.dir, "target_dir", "link_dir");
    try std.testing.expect(try isSymlink(test_dir.dir, "link_dir"));

    try removeSymlinkDir(test_dir.dir, "link_dir");
    try std.testing.expect(!try isSymlink(test_dir.dir, "link_dir"));
}
