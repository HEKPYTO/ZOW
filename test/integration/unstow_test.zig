const std = @import("std");
const zow = @import("zow");
const testutil = @import("testutil");

test "unstow single package" {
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
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, io, "bin/app");

    try zow.unstowPackage(allocator, io, "pkg1", opts);
    try testutil.expectSymlinkNotExists(&env, io, "bin/app");
}

test "unstow removes empty directories" {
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
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);
    try zow.unstowPackage(allocator, io, "pkg1", opts);

    const dir_exists = try env.fileExists(io, "bin");
    try std.testing.expect(!dir_exists);
}

test "unstow with tree refolding" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;

    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{
        "share/doc/file1.txt",
    });
    try env.createPackage(io, "pkg2", &[_][]const u8{
        "share/doc/file2.txt",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);
    try zow.stowPackage(allocator, io, "pkg2", opts);

    try testutil.expectSymlinkExists(&env, io, "share/doc/file1.txt");
    try testutil.expectSymlinkExists(&env, io, "share/doc/file2.txt");

    try zow.unstowPackage(allocator, io, "pkg2", opts);

    const is_link = try env.symlinkExists(io, "share/doc");
    try std.testing.expect(is_link);
}
