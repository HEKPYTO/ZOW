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

pub fn getFileType(io: std.Io, dir: std.Io.Dir, sub_path: []const u8) !FileType {
    var link_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;

    _ = std.Io.Dir.readLink(dir, io, sub_path, &link_buf) catch {
        return getFileTypeNonSymlink(io, dir, sub_path);
    };
    return .symlink;
}

fn getFileTypeNonSymlink(io: std.Io, dir: std.Io.Dir, sub_path: []const u8) !FileType {
    var sub_dir = std.Io.Dir.openDir(dir, io, sub_path, .{}) catch |open_err| {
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
            return getFileTypeWindowsFallback(io, dir, sub_path);
        }
        return open_err;
    };
    sub_dir.close(io);
    return .directory;
}

fn getFileTypeWindowsFallback(io: std.Io, dir: std.Io.Dir, sub_path: []const u8) FileType {
    const stat = std.Io.Dir.statFile(dir, io, sub_path, .{}) catch |stat_err| {
        if (stat_err == error.IsDir) return .directory;
        std.Io.Dir.access(dir, io, sub_path, .{}) catch return .other;
        return .file;
    };
    return switch (stat.kind) {
        .directory => .directory,
        .file => .file,
        .sym_link => .symlink,
        else => .other,
    };
}

pub fn exists(io: std.Io, dir: std.Io.Dir, sub_path: []const u8) bool {
    std.Io.Dir.access(dir, io, sub_path, .{}) catch return false;
    return true;
}

pub fn isDirectory(io: std.Io, dir: std.Io.Dir, sub_path: []const u8) bool {
    const stat = std.Io.Dir.statFile(dir, io, sub_path, .{}) catch |err| {
        if (err == error.IsDir) return true;
        var sub_dir = std.Io.Dir.openDir(dir, io, sub_path, .{}) catch return false;
        sub_dir.close(io);
        return true;
    };
    return stat.kind == .directory;
}

pub fn createDirectory(io: std.Io, dir: std.Io.Dir, sub_path: []const u8, debug_ctx: ?*debug_mod.DebugContext) !void {
    if (debug_ctx) |ctx| {
        ctx.logOperation(.mkdir, sub_path);
    }

    std.Io.Dir.createDir(dir, io, sub_path, .default_dir) catch |err| switch (err) {
        error.PathAlreadyExists => return,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.CannotCreateDirectory,
    };
}

pub fn removeDirectory(io: std.Io, dir: std.Io.Dir, sub_path: []const u8, debug_ctx: ?*debug_mod.DebugContext) !void {
    if (debug_ctx) |ctx| {
        ctx.logOperation(.rmdir, sub_path);
    }

    std.Io.Dir.deleteDir(dir, io, sub_path) catch |err| switch (err) {
        error.FileNotFound => return,
        error.DirNotEmpty => return ZowError.NotEmpty,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.CannotRemoveDirectory,
    };
}

pub fn isEmpty(io: std.Io, dir: std.Io.Dir, sub_path: []const u8) !bool {
    var target_dir = std.Io.Dir.openDir(dir, io, sub_path, .{ .iterate = true }) catch |err| switch (err) {
        error.FileNotFound => return true,
        error.NotDir => return ZowError.NotADirectory,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => {
            if (builtin.os.tag == .windows) return ZowError.NotADirectory;
            return err;
        },
    };
    defer target_dir.close(io);

    var it = std.Io.Dir.iterate(target_dir);
    const first = it.next(io) catch |err| {
        if (builtin.os.tag == .windows) return false;
        return err;
    };
    return first == null;
}

pub fn cleanupOrphanedLinks(allocator: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, sub_path: []const u8, stow_dir: []const u8) !void {
    if (!try symlink.isSymlink(io, dir, sub_path)) return;

    const target = try symlink.readLink(allocator, io, dir, sub_path);
    defer allocator.free(target);

    const resolved = try symlink.resolveSymlink(allocator, io, dir, sub_path);
    defer allocator.free(resolved);

    if (!path_util.isAbsolute(resolved)) {
        const parent = path_util.dirname(sub_path);
        var parent_dir = try std.Io.Dir.openDir(dir, io, parent, .{});
        defer parent_dir.close(io);

        std.Io.Dir.access(parent_dir, io, target, .{}) catch {
            if (isInStowDir(resolved, stow_dir)) {
                try symlink.removeSymlinkDir(io, dir, sub_path);
            }
            return;
        };
    }
}

fn isInStowDir(path: []const u8, stow_dir: []const u8) bool {
    return std.mem.startsWith(u8, path, stow_dir);
}

pub fn moveFile(io: std.Io, dir: std.Io.Dir, from: []const u8, to: []const u8, debug_ctx: ?*debug_mod.DebugContext) !void {
    if (debug_ctx) |ctx| {
        ctx.logTrace("MV {s} -> {s}", .{ from, to });
    }

    std.Io.Dir.rename(dir, from, dir, to, io) catch |err| switch (err) {
        error.FileNotFound => return ZowError.FileNotFound,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.OperationFailed,
    };
}

test "file type detection" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    {
        const f = try std.Io.Dir.createFile(test_dir.dir, io, "test.txt", .{});
        f.close(io);
    }

    try std.Io.Dir.createDir(test_dir.dir, io, "subdir", .default_dir);

    const file_type = try getFileType(io, test_dir.dir, "test.txt");
    try std.testing.expectEqual(FileType.file, file_type);

    const dir_type = try getFileType(io, test_dir.dir, "subdir");
    try std.testing.expectEqual(FileType.directory, dir_type);

    symlink.createSymlinkDir(io, test_dir.dir, "test.txt", "link.txt") catch |err| switch (err) {
        ZowError.PermissionDenied, ZowError.CannotCreateLink => return,
        else => return err,
    };

    const link_type = try getFileType(io, test_dir.dir, "link.txt");
    try std.testing.expectEqual(FileType.symlink, link_type);
}

test "directory operations" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try createDirectory(io, test_dir.dir, "newdir", null);
    try std.testing.expect(exists(io, test_dir.dir, "newdir"));
    try std.testing.expect(isDirectory(io, test_dir.dir, "newdir"));

    try std.testing.expect(try isEmpty(io, test_dir.dir, "newdir"));

    {
        var subdir = try std.Io.Dir.openDir(test_dir.dir, io, "newdir", .{});
        defer subdir.close(io);
        const f = try std.Io.Dir.createFile(subdir, io, "file.txt", .{});
        f.close(io);
    }

    try std.testing.expect(!try isEmpty(io, test_dir.dir, "newdir"));
}
