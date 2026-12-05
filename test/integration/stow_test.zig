const std = @import("std");
const zow = @import("zow");
const testutil = @import("testutil");

test "stow single package with single file" {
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
        .simulate = false,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);

    try testutil.expectSymlinkExists(&env, io, "bin/app");
}

test "stow package with multiple files" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;

    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{
        "bin/app1",
        "bin/app2",
        "lib/libfoo.so",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);

    try testutil.expectSymlinkExists(&env, io, "bin/app1");
    try testutil.expectSymlinkExists(&env, io, "bin/app2");
    try testutil.expectSymlinkExists(&env, io, "lib/libfoo.so");
}

test "stow with tree folding" {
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
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);

    try testutil.expectSymlinkExists(&env, io, "share/doc");
}

test "stow simulation mode does not create files" {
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
}

test "stow with no-folding option" {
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

    try testutil.expectSymlinkExists(&env, io, "share/doc/file1.txt");
    try testutil.expectSymlinkExists(&env, io, "share/doc/file2.txt");

    const is_dir = try env.dirExists(io, "share/doc");
    try std.testing.expect(is_dir);
}
