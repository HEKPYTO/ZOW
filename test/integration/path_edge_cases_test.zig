const std = @import("std");
const zow = @import("zow");
const testutil = @import("testutil");

test "stow with absolute paths" {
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
    try testutil.expectSymlinkNotExists(&env, io, "bin/app");
}

test "stow with multiple directory levels" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{
        "a/b/c/d/e/file.txt",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, io, "a/b/c/d/e/file.txt");
}

test "stow with same package name in different stow dirs" {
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

    try zow.stowPackage(allocator, io, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, io, "bin/app");
}

test "stow with dotfiles" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "dotfiles", &[_][]const u8{
        ".config/app/config.txt",
        ".bashrc",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "dotfiles", opts);
    try testutil.expectSymlinkExists(&env, io, ".config/app/config.txt");
    try testutil.expectSymlinkExists(&env, io, ".bashrc");
}

test "restow preserves other packages" {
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

    try zow.restowPackage(allocator, io, "pkg1", opts);

    try testutil.expectSymlinkExists(&env, io, "bin/app1");
    try testutil.expectSymlinkExists(&env, io, "bin/app2");
}

test "unstow with partially broken symlinks" {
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

    const app1_source = try std.fs.path.join(allocator, &[_][]const u8{ env.stow_dir, "pkg1/bin/app1" });
    defer allocator.free(app1_source);
    try std.Io.Dir.deleteFileAbsolute(io, app1_source);

    try zow.unstowPackage(allocator, io, "pkg1", opts);

    try testutil.expectSymlinkNotExists(&env, io, "bin/app1");
    try testutil.expectSymlinkNotExists(&env, io, "bin/app2");
}

test "stow creates parent directories" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{
        "new/path/to/file.txt",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);

    const dir_exists = try env.dirExists(io, "new/path/to");
    try std.testing.expect(dir_exists);
    try testutil.expectSymlinkExists(&env, io, "new/path/to/file.txt");
}

test "stow with files at different levels" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var env = try testutil.TestEnv.init(allocator, io);
    defer env.deinit();

    try env.createPackage(io, "pkg1", &[_][]const u8{
        "bin/app",
        "bin/subdir/tool",
        "lib/libfoo.so",
    });

    const opts = zow.StowOptions{
        .stow_dir = env.stow_dir,
        .target_dir = env.target_dir,
    };

    try zow.stowPackage(allocator, io, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, io, "bin/app");
    try testutil.expectSymlinkExists(&env, io, "bin/subdir/tool");
    try testutil.expectSymlinkExists(&env, io, "lib/libfoo.so");
}
