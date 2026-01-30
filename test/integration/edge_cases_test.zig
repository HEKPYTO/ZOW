const std = @import("std");
const builtin = @import("builtin");
const zow = @import("zow");
const testutil = @import("testutil");

const is_windows = builtin.os.tag == .windows;

fn tryCreateSymlink(dir: std.fs.Dir, target: []const u8, link_name: []const u8) bool {
    dir.symLink(target, link_name, .{}) catch return false;
    return true;
}

test "stow with conflicting file" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{"bin/app"});

    var target_bin = try env.tmp_dir.dir.openDir("target", .{});
    defer target_bin.close();
    try target_bin.makeDir("bin");
    var bin_dir = try target_bin.openDir("bin", .{});
    defer bin_dir.close();
    const conflict_file = try bin_dir.createFile("app", .{});
    conflict_file.close();

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    const result = zow.stowPackage(allocator, "pkg1", opts);
    try std.testing.expectError(error.ConflictDetected, result);
}

test "stow with symlink to different location" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{"bin/app"});

    var target_bin = try env.tmp_dir.dir.openDir("target", .{});
    defer target_bin.close();
    try target_bin.makeDir("bin");
    var bin_dir = try target_bin.openDir("bin", .{});
    defer bin_dir.close();

    const other_file = try bin_dir.createFile("other", .{});
    other_file.close();
    if (!tryCreateSymlink(bin_dir, "other", "app")) return;

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    const result = zow.stowPackage(allocator, "pkg1", opts);
    try std.testing.expectError(error.ConflictDetected, result);
}

test "stow multiple packages same directory" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{"bin/app1"});
    try env.createPackage("pkg2", &[_][]const u8{"bin/app2"});

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);
    try zow.stowPackage(allocator, "pkg2", opts);

    try testutil.expectSymlinkExists(&env, "bin/app1");
    try testutil.expectSymlinkExists(&env, "bin/app2");
}

test "unstow non-existent package" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    const result = zow.unstowPackage(allocator, "nonexistent", opts);
    try std.testing.expectError(error.FileNotFound, result);
}

test "stow with deep nested directories" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{
        "share/doc/pkg1/subdir1/subdir2/file.txt",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, "share/doc/pkg1/subdir1/subdir2/file.txt");
}

test "stow with empty directories" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    var stow_pkg = try env.tmp_dir.dir.openDir("stow", .{});
    defer stow_pkg.close();
    try stow_pkg.makeDir("pkg1");
    var pkg1 = try stow_pkg.openDir("pkg1", .{});
    defer pkg1.close();
    try pkg1.makeDir("emptydir");

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);
    const exists = try env.dirExists("emptydir");
    try std.testing.expect(!exists);
}

test "restow with file changes" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{
        "bin/app1",
        "bin/app2",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);

    var stow_pkg = try env.tmp_dir.dir.openDir("stow/pkg1/bin", .{});
    defer stow_pkg.close();
    const new_file = try stow_pkg.createFile("app3", .{});
    new_file.close();

    try zow.restowPackage(allocator, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, "bin/app1");
    try testutil.expectSymlinkExists(&env, "bin/app2");
    try testutil.expectSymlinkExists(&env, "bin/app3");
}

test "stow with no-folding creates individual symlinks" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{
        "share/doc/file1.txt",
        "share/doc/file2.txt",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .no_folding = true,
    };

    try zow.stowPackage(allocator, "pkg1", opts);

    const is_dir = try env.dirExists("share/doc");
    try std.testing.expect(is_dir);
    try testutil.expectSymlinkExists(&env, "share/doc/file1.txt");
    try testutil.expectSymlinkExists(&env, "share/doc/file2.txt");
}

test "stow simulation does not modify filesystem" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{"bin/app"});

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .simulate = true,
    };

    try zow.stowPackage(allocator, "pkg1", opts);

    const exists = try env.symlinkExists("bin/app");
    try std.testing.expect(!exists);

    const dir_exists = try env.fileExists("bin");
    try std.testing.expect(!dir_exists);
}

test "stow with special characters in filenames" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{
        "bin/app-with-dash",
        "bin/app_with_underscore",
        "bin/app.with.dots",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, "bin/app-with-dash");
    try testutil.expectSymlinkExists(&env, "bin/app_with_underscore");
    try testutil.expectSymlinkExists(&env, "bin/app.with.dots");
}

test "unstow only removes owned symlinks" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{"bin/app1"});
    try env.createPackage("pkg2", &[_][]const u8{"bin/app2"});

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .no_folding = true,
    };

    try zow.stowPackage(allocator, "pkg1", opts);
    try zow.stowPackage(allocator, "pkg2", opts);

    try zow.unstowPackage(allocator, "pkg1", opts);

    try testutil.expectSymlinkNotExists(&env, "bin/app1");
    try testutil.expectSymlinkExists(&env, "bin/app2");
}
