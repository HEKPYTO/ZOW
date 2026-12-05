const std = @import("std");
const builtin = @import("builtin");
const zow = @import("zow");
const testutil = @import("testutil");

const is_windows = builtin.os.tag == .windows;

fn tryCreateSymlink(io: std.Io, dir: std.Io.Dir, target: []const u8, link_name: []const u8) bool {
    std.Io.Dir.symLink(dir, io, target, link_name, .{}) catch return false;
    return true;
}

test "stow with conflicting file" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{"bin/app"});

    var target_bin = try std.Io.Dir.openDir(env.tmp_dir.dir, io, "target", .{});
    defer target_bin.close(io);
    try std.Io.Dir.createDir(target_bin, io, "bin", .default_dir);
    var bin_dir = try std.Io.Dir.openDir(target_bin, io, "bin", .{});
    defer bin_dir.close(io);
    const conflict_file = try std.Io.Dir.createFile(bin_dir, io, "app", .{});
    conflict_file.close(io);

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    const result = zow.stowPackage(allocator, io, "pkg1", opts);
    try std.testing.expectError(error.ConflictDetected, result);
}

test "stow with symlink to different location" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{"bin/app"});

    var target_bin = try std.Io.Dir.openDir(env.tmp_dir.dir, io, "target", .{});
    defer target_bin.close(io);
    try std.Io.Dir.createDir(target_bin, io, "bin", .default_dir);
    var bin_dir = try std.Io.Dir.openDir(target_bin, io, "bin", .{});
    defer bin_dir.close(io);

    const other_file = try std.Io.Dir.createFile(bin_dir, io, "other", .{});
    other_file.close(io);
    if (!tryCreateSymlink(io, bin_dir, "other", "app")) return;

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    const result = zow.stowPackage(allocator, io, "pkg1", opts);
    try std.testing.expectError(error.ConflictDetected, result);
}

test "stow multiple packages same directory" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{"bin/app1"});
    try env.createPackage(io, "pkg2", &[_][]const u8{"bin/app2"});

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);
    try zow.stowPackage(allocator, io, "pkg2", opts);

    try testutil.expectSymlinkExists(&env, io, "bin/app1");
    try testutil.expectSymlinkExists(&env, io, "bin/app2");
}

test "unstow non-existent package" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    const result = zow.unstowPackage(allocator, io, "nonexistent", opts);
    try std.testing.expectError(error.FileNotFound, result);
}

test "stow with deep nested directories" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{
        "share/doc/pkg1/subdir1/subdir2/file.txt",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, io, "share/doc/pkg1/subdir1/subdir2/file.txt");
}

test "stow with empty directories" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    var stow_pkg = try std.Io.Dir.openDir(env.tmp_dir.dir, io, "stow", .{});
    defer stow_pkg.close(io);
    try std.Io.Dir.createDir(stow_pkg, io, "pkg1", .default_dir);
    var pkg1 = try std.Io.Dir.openDir(stow_pkg, io, "pkg1", .{});
    defer pkg1.close(io);
    try std.Io.Dir.createDir(pkg1, io, "emptydir", .default_dir);

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);
    const exists = try env.dirExists(io, "emptydir");
    try std.testing.expect(!exists);
}

test "restow with file changes" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{
        "bin/app1",
        "bin/app2",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);

    var stow_pkg = try std.Io.Dir.openDir(env.tmp_dir.dir, io, "stow/pkg1/bin", .{});
    defer stow_pkg.close(io);
    const new_file = try std.Io.Dir.createFile(stow_pkg, io, "app3", .{});
    new_file.close(io);

    try zow.restowPackage(allocator, io, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, io, "bin/app1");
    try testutil.expectSymlinkExists(&env, io, "bin/app2");
    try testutil.expectSymlinkExists(&env, io, "bin/app3");
}

test "stow with no-folding creates individual symlinks" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{
        "share/doc/file1.txt",
        "share/doc/file2.txt",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .no_folding = true,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);

    const is_dir = try env.dirExists(io, "share/doc");
    try std.testing.expect(is_dir);
    try testutil.expectSymlinkExists(&env, io, "share/doc/file1.txt");
    try testutil.expectSymlinkExists(&env, io, "share/doc/file2.txt");
}

test "stow simulation does not modify filesystem" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{"bin/app"});

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .simulate = true,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);

    const exists = try env.symlinkExists(io, "bin/app");
    try std.testing.expect(!exists);

    const dir_exists = try env.fileExists(io, "bin");
    try std.testing.expect(!dir_exists);
}

test "stow with special characters in filenames" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{
        "bin/app-with-dash",
        "bin/app_with_underscore",
        "bin/app.with.dots",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, io, "bin/app-with-dash");
    try testutil.expectSymlinkExists(&env, io, "bin/app_with_underscore");
    try testutil.expectSymlinkExists(&env, io, "bin/app.with.dots");
}

test "unstow only removes owned symlinks" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{"bin/app1"});
    try env.createPackage(io, "pkg2", &[_][]const u8{"bin/app2"});

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .no_folding = true,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);
    try zow.stowPackage(allocator, io, "pkg2", opts);

    try zow.unstowPackage(allocator, io, "pkg1", opts);

    try testutil.expectSymlinkNotExists(&env, io, "bin/app1");
    try testutil.expectSymlinkExists(&env, io, "bin/app2");
}
