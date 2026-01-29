const std = @import("std");
const zow = @import("zow");
const testutil = @import("testutil");

test "stow with absolute paths" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{"bin/app"});

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);
    try zow.unstowPackage(allocator, "pkg1", opts);
    try testutil.expectSymlinkNotExists(&env, "bin/app");
}

test "stow with multiple directory levels" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{
        "a/b/c/d/e/file.txt",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, "a/b/c/d/e/file.txt");
}

test "stow with same package name in different stow dirs" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{"bin/app"});

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, "bin/app");

    try zow.unstowPackage(allocator, "pkg1", opts);

    try zow.stowPackage(allocator, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, "bin/app");
}

test "stow with dotfiles" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("dotfiles", &[_][]const u8{
        ".config/app/config.txt",
        ".bashrc",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "dotfiles", opts);
    try testutil.expectSymlinkExists(&env, ".config/app/config.txt");
    try testutil.expectSymlinkExists(&env, ".bashrc");
}

test "restow preserves other packages" {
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

    try zow.restowPackage(allocator, "pkg1", opts);

    try testutil.expectSymlinkExists(&env, "bin/app1");
    try testutil.expectSymlinkExists(&env, "bin/app2");
}

test "unstow with partially broken symlinks" {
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

    const app1_source = try std.fs.path.join(allocator, &[_][]const u8{ env.stow_dir, "pkg1/bin/app1" });
    defer allocator.free(app1_source);
    try std.fs.deleteFileAbsolute(app1_source);

    try zow.unstowPackage(allocator, "pkg1", opts);

    try testutil.expectSymlinkNotExists(&env, "bin/app1");
    try testutil.expectSymlinkNotExists(&env, "bin/app2");
}

test "stow creates parent directories" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{
        "new/path/to/file.txt",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);

    const dir_exists = try env.dirExists("new/path/to");
    try std.testing.expect(dir_exists);
    try testutil.expectSymlinkExists(&env, "new/path/to/file.txt");
}

test "stow with files at different levels" {
    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{
        "bin/app",
        "bin/subdir/tool",
        "lib/libfoo.so",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, "bin/app");
    try testutil.expectSymlinkExists(&env, "bin/subdir/tool");
    try testutil.expectSymlinkExists(&env, "lib/libfoo.so");
}
