const std = @import("std");
const zow = @import("zow");
const testutil = @import("testutil");

test "stow single package with single file" {
    const allocator = std.testing.allocator;

    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{"bin/app"});

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
        .simulate = false,
    };

    try zow.stowPackage(allocator, "pkg1", opts);

    try testutil.expectSymlinkExists(&env, "bin/app");
}

test "stow package with multiple files" {
    const allocator = std.testing.allocator;

    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{
        "bin/app1",
        "bin/app2",
        "lib/libfoo.so",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);

    try testutil.expectSymlinkExists(&env, "bin/app1");
    try testutil.expectSymlinkExists(&env, "bin/app2");
    try testutil.expectSymlinkExists(&env, "lib/libfoo.so");
}

test "stow with tree folding" {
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
    };

    try zow.stowPackage(allocator, "pkg1", opts);

    try testutil.expectSymlinkExists(&env, "share/doc");
}

test "stow simulation mode does not create files" {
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
}

test "stow with no-folding option" {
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

    try testutil.expectSymlinkExists(&env, "share/doc/file1.txt");
    try testutil.expectSymlinkExists(&env, "share/doc/file2.txt");

    const is_dir = try env.dirExists("share/doc");
    try std.testing.expect(is_dir);
}
