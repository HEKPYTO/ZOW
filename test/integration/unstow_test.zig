const std = @import("std");
const zow = @import("zow");
const testutil = @import("testutil");

test "unstow single package" {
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
    try testutil.expectSymlinkNotExists(&env, "bin/app");
}

test "unstow removes empty directories" {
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

    const dir_exists = try env.fileExists("bin");
    try std.testing.expect(!dir_exists);
}

test "unstow with tree refolding" {
    const allocator = std.testing.allocator;

    var env = try testutil.TestEnv.init(allocator);
    defer env.deinit();

    try env.createPackage("pkg1", &[_][]const u8{
        "share/doc/file1.txt",
    });
    try env.createPackage("pkg2", &[_][]const u8{
        "share/doc/file2.txt",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, "pkg1", opts);
    try zow.stowPackage(allocator, "pkg2", opts);

    try testutil.expectSymlinkExists(&env, "share/doc/file1.txt");
    try testutil.expectSymlinkExists(&env, "share/doc/file2.txt");

    try zow.unstowPackage(allocator, "pkg2", opts);

    const is_link = try env.symlinkExists("share/doc");
    try std.testing.expect(is_link);
}
