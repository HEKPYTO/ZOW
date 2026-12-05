const std = @import("std");
const path_util = @import("../fs/path.zig");
const symlink_util = @import("../fs/symlink.zig");
const ZowError = @import("../util/error.zig").ZowError;

pub fn linkOwnedByPackage(
    allocator: std.mem.Allocator,
    io: std.Io,
    target_dir: std.Io.Dir,
    link_path: []const u8,
    stow_dir: []const u8,
    package_name: []const u8,
) !bool {
    const target = symlink_util.readLink(allocator, io, target_dir, link_path) catch return false;
    defer allocator.free(target);

    if (path_util.isAbsolute(target)) {
        return false;
    }

    const stow_path = try findStowedPath(allocator, io, target_dir, link_path, target, stow_dir);
    defer if (stow_path) |p| allocator.free(p);

    if (stow_path) |p| {
        const real_stow_dir = path_util.realpathAlloc(allocator, io, std.Io.Dir.cwd(), stow_dir) catch stow_dir;
        defer if (real_stow_dir.ptr != stow_dir.ptr) allocator.free(real_stow_dir);

        const expected_prefix = try std.fs.path.join(allocator, &[_][]const u8{ real_stow_dir, package_name });
        defer allocator.free(expected_prefix);

        return std.mem.startsWith(u8, p, expected_prefix);
    }

    return false;
}

pub fn linkOwnedByStow(
    allocator: std.mem.Allocator,
    io: std.Io,
    target_dir: std.Io.Dir,
    link_path: []const u8,
    stow_dir: []const u8,
) !bool {
    const target = symlink_util.readLink(allocator, io, target_dir, link_path) catch return false;
    defer allocator.free(target);

    if (path_util.isAbsolute(target)) {
        return false;
    }

    const stow_path = try findStowedPath(allocator, io, target_dir, link_path, target, stow_dir);
    defer if (stow_path) |p| allocator.free(p);

    return stow_path != null;
}

pub fn getPackageFromLink(
    allocator: std.mem.Allocator,
    io: std.Io,
    target_dir: std.Io.Dir,
    link_path: []const u8,
    stow_dir: []const u8,
) !?[]const u8 {
    const target = symlink_util.readLink(allocator, io, target_dir, link_path) catch return null;
    defer allocator.free(target);

    if (path_util.isAbsolute(target)) {
        return null;
    }

    const stow_path = try findStowedPath(allocator, io, target_dir, link_path, target, stow_dir) orelse return null;
    defer allocator.free(stow_path);

    const real_stow_dir = path_util.realpathAlloc(allocator, io, std.Io.Dir.cwd(), stow_dir) catch stow_dir;
    defer if (real_stow_dir.ptr != stow_dir.ptr) allocator.free(real_stow_dir);

    const rel_to_stow = if (std.mem.startsWith(u8, stow_path, real_stow_dir))
        stow_path[real_stow_dir.len..]
    else
        return null;

    var it = std.mem.splitScalar(u8, rel_to_stow, path_util.sep);
    _ = it.next();
    const pkg_name = it.next() orelse return null;

    return try allocator.dupe(u8, pkg_name);
}

fn findStowedPath(
    allocator: std.mem.Allocator,
    io: std.Io,
    target_dir: std.Io.Dir,
    link_path: []const u8,
    target: []const u8,
    stow_dir: []const u8,
) !?[]const u8 {
    if (path_util.isAbsolute(target)) {
        return null;
    }

    const link_parent = path_util.dirname(link_path);
    const resolved = try path_util.join(allocator, &[_][]const u8{ link_parent, target });
    defer allocator.free(resolved);

    const normalized = try path_util.normalize(allocator, resolved);
    defer allocator.free(normalized);

    const abs_path = path_util.realpathAlloc(allocator, io, target_dir, normalized) catch {
        return null;
    };
    defer allocator.free(abs_path);

    const real_stow_dir = path_util.realpathAlloc(allocator, io, std.Io.Dir.cwd(), stow_dir) catch stow_dir;
    defer if (real_stow_dir.ptr != stow_dir.ptr) allocator.free(real_stow_dir);

    if (std.mem.startsWith(u8, abs_path, real_stow_dir)) {
        return try allocator.dupe(u8, abs_path);
    }

    if (try isMarkedStowDir(io, target_dir, link_path)) {
        return try allocator.dupe(u8, abs_path);
    }

    return null;
}

fn isMarkedStowDir(io: std.Io, dir: std.Io.Dir, sub_path: []const u8) !bool {
    const parent = path_util.dirname(sub_path);
    var parent_dir = std.Io.Dir.openDir(dir, io, parent, .{}) catch return false;
    defer parent_dir.close(io);

    std.Io.Dir.access(parent_dir, io, ".stow", .{}) catch return false;
    return true;
}

test "link ownership detection" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try std.Io.Dir.createDir(test_dir.dir, io, "stow", .default_dir);
    try std.Io.Dir.createDir(test_dir.dir, io, "stow/perl", .default_dir);
    try std.Io.Dir.createDir(test_dir.dir, io, "stow/perl/bin", .default_dir);
    {
        var perl_bin = try std.Io.Dir.openDir(test_dir.dir, io, "stow/perl/bin", .{});
        defer perl_bin.close(io);
        const f = try std.Io.Dir.createFile(perl_bin, io, "perl", .{});
        f.close(io);
    }

    try std.Io.Dir.createDir(test_dir.dir, io, "target", .default_dir);
    try std.Io.Dir.createDir(test_dir.dir, io, "target/bin", .default_dir);
    {
        var target_bin = try std.Io.Dir.openDir(test_dir.dir, io, "target/bin", .{});
        defer target_bin.close(io);
        try symlink_util.createSymlinkDir(io, target_bin, "../../stow/perl/bin/perl", "perl");
    }

    const stow_path = try path_util.realpathAlloc(allocator, io, test_dir.dir, "stow");
    defer allocator.free(stow_path);

    var target = try std.Io.Dir.openDir(test_dir.dir, io, "target", .{});
    defer target.close(io);

    const owned = try linkOwnedByPackage(allocator, io, target, "bin/perl", stow_path, "perl");
    try std.testing.expect(owned);

    const owned_by_stow = try linkOwnedByStow(allocator, io, target, "bin/perl", stow_path);
    try std.testing.expect(owned_by_stow);

    const pkg = try getPackageFromLink(allocator, io, target, "bin/perl", stow_path);
    if (pkg) |p| {
        defer allocator.free(p);
        try std.testing.expectEqualStrings("perl", p);
    }
}
