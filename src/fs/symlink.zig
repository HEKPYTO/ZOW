const std = @import("std");
const builtin = @import("builtin");
const path_util = @import("path.zig");
const ZowError = @import("../util/error.zig").ZowError;

const is_windows = builtin.os.tag == .windows;

pub fn isSymlink(io: std.Io, dir: std.Io.Dir, sub_path: []const u8) !bool {
    const ops = @import("operations.zig");
    const file_type = ops.getFileType(io, dir, sub_path) catch |err| switch (err) {
        ZowError.FileNotFound => return false,
        else => return err,
    };
    return file_type == .symlink;
}

pub fn readLink(allocator: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, sub_path: []const u8) ![]u8 {
    var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const len = std.Io.Dir.readLink(dir, io, sub_path, &buf) catch |err| switch (err) {
        error.FileNotFound => return ZowError.SymlinkTargetNotFound,
        error.NotLink => return ZowError.NotASymlink,
        error.Unexpected => {
            if (builtin.os.tag == .windows) return ZowError.NotASymlink;
            return ZowError.CannotReadLink;
        },
        else => return ZowError.CannotReadLink,
    };
    return allocator.dupe(u8, buf[0..len]);
}

pub fn readLinkAbsolute(allocator: std.mem.Allocator, io: std.Io, abs_path: []const u8) ![]u8 {
    var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const len = std.Io.Dir.readLinkAbsolute(io, abs_path, &buf) catch |err| switch (err) {
        error.FileNotFound => return ZowError.SymlinkTargetNotFound,
        error.NotLink => return ZowError.NotASymlink,
        error.Unexpected => {
            if (builtin.os.tag == .windows) return ZowError.NotASymlink;
            return ZowError.CannotReadLink;
        },
        else => return ZowError.CannotReadLink,
    };
    return allocator.dupe(u8, buf[0..len]);
}

fn isTargetDirectory(io: std.Io, dir: std.Io.Dir, target: []const u8) bool {
    var target_dir = std.Io.Dir.openDir(dir, io, target, .{}) catch {
        const stat = std.Io.Dir.statFile(dir, io, target, .{}) catch return false;
        return stat.kind == .directory;
    };
    target_dir.close(io);
    return true;
}

fn isTargetDirectoryAbsolute(io: std.Io, parent_path: []const u8, target: []const u8) bool {
    const target_abs = std.fs.path.resolve(std.heap.page_allocator, &[_][]const u8{ parent_path, target }) catch return false;
    defer std.heap.page_allocator.free(target_abs);

    var target_dir = std.Io.Dir.openDir(std.Io.Dir.cwd(), io, target_abs, .{}) catch {
        const stat = std.Io.Dir.statFile(std.Io.Dir.cwd(), io, target_abs, .{}) catch return false;
        return stat.kind == .directory;
    };
    target_dir.close(io);
    return true;
}

pub fn createSymlink(io: std.Io, target: []const u8, link_path: []const u8) !void {
    if (path_util.isAbsolute(target)) {
        return ZowError.AbsoluteSymlink;
    }

    const parent_path = path_util.dirname(link_path);
    const link_name = std.fs.path.basename(link_path);

    var parent_dir = std.Io.Dir.openDir(std.Io.Dir.cwd(), io, parent_path, .{}) catch |err| switch (err) {
        error.FileNotFound => return ZowError.FileNotFound,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.CannotCreateLink,
    };
    defer parent_dir.close(io);

    const is_dir = isTargetDirectoryAbsolute(io, parent_path, target);
    std.Io.Dir.symLink(parent_dir, io, target, link_name, .{ .is_directory = is_dir }) catch |err| switch (err) {
        error.PathAlreadyExists => return ZowError.FileExists,
        error.AccessDenied => return ZowError.PermissionDenied,
        error.Unexpected => return ZowError.PermissionDenied,
        else => return ZowError.CannotCreateLink,
    };
}

pub fn createSymlinkDir(io: std.Io, dir: std.Io.Dir, target: []const u8, link_name: []const u8) !void {
    if (path_util.isAbsolute(target)) {
        return ZowError.AbsoluteSymlink;
    }

    const is_dir = isTargetDirectory(io, dir, target);
    std.Io.Dir.symLink(dir, io, target, link_name, .{ .is_directory = is_dir }) catch |err| switch (err) {
        error.PathAlreadyExists => return ZowError.FileExists,
        error.AccessDenied => return ZowError.PermissionDenied,
        error.Unexpected => return ZowError.PermissionDenied,
        else => return ZowError.CannotCreateLink,
    };
}

fn deleteSymlinkFromDir(io: std.Io, dir: std.Io.Dir, sub_path: []const u8) !void {
    std.Io.Dir.deleteFile(dir, io, sub_path) catch |err| switch (err) {
        error.FileNotFound => return,
        error.IsDir, error.AccessDenied => {
            std.Io.Dir.deleteDir(dir, io, sub_path) catch |dir_err| switch (dir_err) {
                error.FileNotFound => return,
                error.AccessDenied => return ZowError.PermissionDenied,
                error.Unexpected => return ZowError.PermissionDenied,
                else => return ZowError.CannotRemoveLink,
            };
        },
        error.Unexpected => return ZowError.PermissionDenied,
        else => return ZowError.CannotRemoveLink,
    };
}

pub fn removeSymlink(io: std.Io, link_path: []const u8) !void {
    const parent_path = path_util.dirname(link_path);
    const link_name = std.fs.path.basename(link_path);

    var parent_dir = std.Io.Dir.openDir(std.Io.Dir.cwd(), io, parent_path, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        error.AccessDenied => return ZowError.PermissionDenied,
        else => return ZowError.CannotRemoveLink,
    };
    defer parent_dir.close(io);

    try deleteSymlinkFromDir(io, parent_dir, link_name);
}

pub fn removeSymlinkDir(io: std.Io, dir: std.Io.Dir, sub_path: []const u8) !void {
    try deleteSymlinkFromDir(io, dir, sub_path);
}

pub fn targetExists(io: std.Io, dir: std.Io.Dir, link_path: []const u8) !bool {
    const target = readLink(std.testing.allocator, io, dir, link_path) catch return false;
    defer std.testing.allocator.free(target);

    const parent_path = path_util.dirname(link_path);
    var parent_dir = std.Io.Dir.openDir(dir, io, parent_path, .{}) catch return false;
    defer parent_dir.close(io);

    std.Io.Dir.access(parent_dir, io, target, .{}) catch return false;
    return true;
}

pub fn resolveSymlink(allocator: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, link_path: []const u8) ![]u8 {
    const target = try readLink(allocator, io, dir, link_path);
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

pub fn tryCreateSymlinkDir(io: std.Io, dir: std.Io.Dir, target: []const u8, link_name: []const u8) !bool {
    createSymlinkDir(io, dir, target, link_name) catch |err| switch (err) {
        ZowError.PermissionDenied, ZowError.CannotCreateLink => return false,
        else => return err,
    };
    return true;
}

fn expectPath(actual: []const u8, expected_unix: []const u8) !void {
    if (is_windows) {
        var expected_buf: [256]u8 = undefined;
        var len: usize = 0;
        for (expected_unix) |c| {
            expected_buf[len] = if (c == '/') '\\' else c;
            len += 1;
        }
        try std.testing.expectEqualStrings(expected_buf[0..len], actual);
    } else {
        try std.testing.expectEqualStrings(expected_unix, actual);
    }
}

test "symlink creation and reading" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;

    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    {
        const f = try std.Io.Dir.createFile(test_dir.dir, io, "target.txt", .{});
        f.close(io);
    }

    createSymlinkDir(io, test_dir.dir, "target.txt", "link.txt") catch |err| switch (err) {
        ZowError.PermissionDenied => return,
        ZowError.CannotCreateLink => return,
        else => return err,
    };

    try std.testing.expect(try isSymlink(io, test_dir.dir, "link.txt"));

    const target = try readLink(allocator, io, test_dir.dir, "link.txt");
    defer allocator.free(target);
    try std.testing.expectEqualStrings("target.txt", target);

    try removeSymlinkDir(io, test_dir.dir, "link.txt");
}

test "absolute symlink rejection" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    const abs_path = if (is_windows) "C:\\absolute\\path" else "/absolute/path";
    const result = createSymlinkDir(io, test_dir.dir, abs_path, "link");
    try std.testing.expectError(ZowError.AbsoluteSymlink, result);
}

test "relative path from symlink location" {
    const allocator = std.testing.allocator;

    const from = if (is_windows) "usr\\local\\bin" else "usr/local/bin";
    const to = if (is_windows) "usr\\local\\stow\\pkg\\bin\\foo" else "usr/local/stow/pkg/bin/foo";
    const rel = try makeRelative(allocator, from, to);
    defer allocator.free(rel);
    try expectPath(rel, "../stow/pkg/bin/foo");
}

test "directory symlink creation and removal" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try std.Io.Dir.createDir(test_dir.dir, io, "target_dir", .default_dir);
    {
        var target = try std.Io.Dir.openDir(test_dir.dir, io, "target_dir", .{});
        defer target.close(io);
        const f = try std.Io.Dir.createFile(target, io, "file.txt", .{});
        f.close(io);
    }

    createSymlinkDir(io, test_dir.dir, "target_dir", "link_dir") catch |err| switch (err) {
        ZowError.PermissionDenied => return,
        ZowError.CannotCreateLink => return,
        else => return err,
    };

    try std.testing.expect(try isSymlink(io, test_dir.dir, "link_dir"));

    try removeSymlinkDir(io, test_dir.dir, "link_dir");
    try std.testing.expect(!try isSymlink(io, test_dir.dir, "link_dir"));
}
