const std = @import("std");
const zow = @import("zow");
const testutil = @import("testutil");

test "restow updates package links" {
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

    try zow.restowPackage(allocator, io, "pkg1", opts);
    try testutil.expectSymlinkExists(&env, io, "bin/app");
}

test "restow cleans up orphaned links" {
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

    const app2_path = try std.fs.path.join(allocator, &[_][]const u8{ env.stow_dir, "pkg1/bin/app2" });
    defer allocator.free(app2_path);
    try std.Io.Dir.deleteFileAbsolute(io, app2_path);

    try zow.restowPackage(allocator, io, "pkg1", opts);

    try testutil.expectSymlinkExists(&env, io, "bin/app1");
    try testutil.expectSymlinkNotExists(&env, io, "bin/app2");
}
