const std = @import("std");
const PatternList = @import("patterns.zig").PatternList;
const path_util = @import("../fs/path.zig");

pub fn loadIgnoreFile(allocator: std.mem.Allocator, io: std.Io, path: []const u8, patterns: *PatternList) !void {
    const file = std.Io.Dir.openFile(std.Io.Dir.cwd(), io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    defer file.close(io);

    const content = try path_util.readFileAlloc(allocator, io, file, 1024 * 1024);
    defer allocator.free(content);

    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, &std.ascii.whitespace);
        if (trimmed.len == 0 or trimmed[0] == '#') continue;
        try patterns.add(trimmed);
    }
}

pub fn loadLocalIgnore(allocator: std.mem.Allocator, io: std.Io, package_dir: []const u8, patterns: *PatternList) !void {
    const path = try std.fs.path.join(allocator, &[_][]const u8{ package_dir, ".stow-local-ignore" });
    defer allocator.free(path);
    try loadIgnoreFile(allocator, io, path, patterns);
}

pub fn loadGlobalIgnore(allocator: std.mem.Allocator, io: std.Io, env_map: ?*const std.process.Environ.Map, patterns: *PatternList) !void {
    if (env_map) |map| {
        if (map.get("HOME")) |home| {
            const path = try std.fs.path.join(allocator, &[_][]const u8{ home, ".stow-global-ignore" });
            defer allocator.free(path);
            try loadIgnoreFile(allocator, io, path, patterns);
        }
    }
}

test "parse ignore file" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    const test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    {
        const file = try std.Io.Dir.createFile(test_dir.dir, io, ".stow-local-ignore", .{});
        defer file.close(io);
        try std.Io.File.writeStreamingAll(file, io,
            \\# Comment
            \\*.o
            \\*.tmp
            \\
            \\test_*
        );
    }

    var patterns = PatternList.init(allocator);
    defer patterns.deinit(allocator);

    const test_path = try path_util.realpathAlloc(allocator, io, test_dir.dir, ".stow-local-ignore");
    defer allocator.free(test_path);

    try loadIgnoreFile(allocator, io, test_path, &patterns);

    try std.testing.expectEqual(@as(usize, 3), patterns.patterns.items.len);
    try std.testing.expectEqualStrings("*.o", patterns.patterns.items[0].pattern);
    try std.testing.expectEqualStrings("*.tmp", patterns.patterns.items[1].pattern);
    try std.testing.expectEqualStrings("test_*", patterns.patterns.items[2].pattern);
}
