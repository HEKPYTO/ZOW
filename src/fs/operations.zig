const std = @import("std");
const builtin = @import("builtin");
const symlink = @import("symlink.zig");
const path_util = @import("path.zig");
const debug_mod = @import("../util/debug.zig");
const ZowError = @import("../util/error.zig").ZowError;

pub const FileType = enum {
    file,
    directory,
    symlink,
    other,
};

pub fn getFileType(dir: std.fs.Dir, sub_path: []const u8) !FileType {
    var link_buf: [std.fs.max_path_bytes]u8 = undefined;
    if (dir.readLink(sub_path, &link_buf)) |_| {
        return .symlink;
    } else |read_err| {
        if (read_err == error.FileNotFound) return ZowError.FileNotFound;
        if (read_err == error.AccessDenied) return ZowError.PermissionDenied;
    }

    const stat = dir.statFile(sub_path) catch |stat_err| {
        if (stat_err == error.FileNotFound) return ZowError.FileNotFound;
        if (stat_err == error.AccessDenied) return ZowError.PermissionDenied;
        if (stat_err == error.IsDir) return .directory;
        var sub_dir = dir.openDir(sub_path, .{}) catch return .other;
        sub_dir.close();
        return .directory;
    };

    return switch (stat.kind) {
        .directory => .directory,
        .file => .file,
        .sym_link => .symlink,
        else => .other,
    };
}

fn getFileTypeNonSymlink(dir: std.fs.Dir, sub_path: []const u8) !FileType {
    var sub_dir = dir.openDir(sub_path, .{}) catch |open_err| {
        if (open_err == error.NotDir) {
            return .file;
        }
        if (open_err == error.FileNotFound) {
            return ZowError.FileNotFound;
        }
        if (open_err == error.AccessDenied) {
            return ZowError.PermissionDenied;
        }
        if (builtin.os.tag == .windows) {
            return getFileTypeWindowsFallback(dir, sub_path);
        }
        return open_err;
    };
    sub_dir.close();
    return .directory;
}

fn getFileTypeWindowsFallback(dir: std.fs.Dir, sub_path: []const u8) FileType {
    const stat = dir.statFile(sub_path) catch |stat_err| {
        if (stat_err == error.IsDir) return .directory;
        dir.access(sub_path, .{}) catch return .other;
        return .file;
    };
    return switch (stat.kind) {
        .directory => .directory,
        .file => .file,
        .sym_link => .symlink,
        else => .other,
    };
}

pub fn exists(dir: std.fs.Dir, sub_path: []const u8) bool {
    dir.access(sub_path, .{}) catch return false;
    return true;
}

pub fn isDirectory(dir: std.fs.Dir, sub_path: []const u8) bool {
    const stat = dir.statFile(sub_path) catch |err| {
        if (err == error.IsDir) return true;
        var sub_dir = dir.openDir(sub_path, .{}) catch return false;
        sub_dir.close();
        return true;
    };
    return stat.kind == .directory;
}

pub fn createDirectory(dir: std.fs.Dir, sub_path: []const u8, debug_ctx: ?*debug_mod.DebugContext) !void {
    if (debug_ctx) |ctx| {
        ctx.logOperation(.mkdir, sub_path);
    }

    dir.makeDir(sub_path) catch |err| switch (err) {
        error.PathAlreadyExists => return,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.CannotCreateDirectory,
    };
}

pub fn removeDirectory(dir: std.fs.Dir, sub_path: []const u8, debug_ctx: ?*debug_mod.DebugContext) !void {
    if (debug_ctx) |ctx| {
        ctx.logOperation(.rmdir, sub_path);
    }

    dir.deleteDir(sub_path) catch |err| switch (err) {
        error.FileNotFound => return,
        error.DirNotEmpty => return ZowError.NotEmpty,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.CannotRemoveDirectory,
    };
}

pub fn isEmpty(dir: std.fs.Dir, sub_path: []const u8) !bool {
    var target_dir = dir.openDir(sub_path, .{ .iterate = true }) catch |err| switch (err) {
        error.FileNotFound => return true,
        error.NotDir => return ZowError.NotADirectory,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => {
            if (builtin.os.tag == .windows) return ZowError.NotADirectory;
            return err;
        },
    };
    defer target_dir.close();

    var it = target_dir.iterate();
    const first = it.next() catch |err| {
        if (builtin.os.tag == .windows) return true;
        return err;
    };
    return first == null;
}

pub fn cleanupOrphanedLinks(allocator: std.mem.Allocator, dir: std.fs.Dir, sub_path: []const u8, stow_dir: []const u8) !void {
    if (!try symlink.isSymlink(dir, sub_path)) return;

    const target = try symlink.readLink(allocator, dir, sub_path);
    defer allocator.free(target);

    const resolved = try symlink.resolveSymlink(allocator, dir, sub_path);
    defer allocator.free(resolved);

    if (!path_util.isAbsolute(resolved)) {
        const parent = path_util.dirname(sub_path);
        var parent_dir = try dir.openDir(parent, .{});
        defer parent_dir.close();

        parent_dir.access(target, .{}) catch {
            if (isInStowDir(resolved, stow_dir)) {
                try symlink.removeSymlinkDir(dir, sub_path);
            }
            return;
        };
    }
}

fn isInStowDir(path: []const u8, stow_dir: []const u8) bool {
    return std.mem.startsWith(u8, path, stow_dir);
}

pub fn moveFile(dir: std.fs.Dir, from: []const u8, to: []const u8, debug_ctx: ?*debug_mod.DebugContext) !void {
    if (debug_ctx) |ctx| {
        ctx.logTrace("MV {s} -> {s}", .{ from, to });
    }

    dir.rename(from, to) catch |err| switch (err) {
        error.FileNotFound => return ZowError.FileNotFound,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.OperationFailed,
    };
}

test "file type detection" {
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    {
        const f = try test_dir.dir.createFile("test.txt", .{});
        f.close();
    }

    try test_dir.dir.makeDir("subdir");

    const file_type = try getFileType(test_dir.dir, "test.txt");
    try std.testing.expectEqual(FileType.file, file_type);

    const dir_type = try getFileType(test_dir.dir, "subdir");
    try std.testing.expectEqual(FileType.directory, dir_type);

    symlink.createSymlinkDir(test_dir.dir, "test.txt", "link.txt") catch |err| switch (err) {
        ZowError.PermissionDenied, ZowError.CannotCreateLink => return,
        else => return err,
    };

    const link_type = try getFileType(test_dir.dir, "link.txt");
    try std.testing.expectEqual(FileType.symlink, link_type);
}

test "directory operations" {
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try createDirectory(test_dir.dir, "newdir", null);
    try std.testing.expect(exists(test_dir.dir, "newdir"));
    try std.testing.expect(isDirectory(test_dir.dir, "newdir"));

    try std.testing.expect(try isEmpty(test_dir.dir, "newdir"));

    {
        var subdir = try test_dir.dir.openDir("newdir", .{});
        defer subdir.close();
        const f = try subdir.createFile("file.txt", .{});
        f.close();
    }

    try std.testing.expect(!try isEmpty(test_dir.dir, "newdir"));
}
