const std = @import("std");
const PatternList = @import("patterns.zig").PatternList;

pub fn loadIgnoreFile(allocator: std.mem.Allocator, path: []const u8, patterns: *PatternList) !void {
    const file = std.fs.cwd().openFile(path, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    defer file.close();

    const content = try file.readToEndAlloc(allocator, 1024 * 1024);
    defer allocator.free(content);

    var lines = std.mem.splitScalar(u8, content, '\n');
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, &std.ascii.whitespace);
        if (trimmed.len == 0 or trimmed[0] == '#') continue;
        try patterns.add(trimmed);
    }
}

pub fn loadLocalIgnore(allocator: std.mem.Allocator, package_dir: []const u8, patterns: *PatternList) !void {
    const path = try std.fs.path.join(allocator, &[_][]const u8{ package_dir, ".stow-local-ignore" });
    defer allocator.free(path);
    try loadIgnoreFile(allocator, path, patterns);
}

pub fn loadGlobalIgnore(allocator: std.mem.Allocator, patterns: *PatternList) !void {
    if (std.process.getEnvVarOwned(allocator, "HOME")) |home| {
        defer allocator.free(home);
        const path = try std.fs.path.join(allocator, &[_][]const u8{ home, ".stow-global-ignore" });
        defer allocator.free(path);
        try loadIgnoreFile(allocator, path, patterns);
    } else |_| {}
}

test "parse ignore file" {
    const allocator = std.testing.allocator;
    const test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    {
        const file = try test_dir.dir.createFile(".stow-local-ignore", .{});
        defer file.close();
        try file.writeAll(
            \\# Comment
            \\*.o
            \\*.tmp
            \\
            \\test_*
        );
    }

    var patterns = PatternList.init(allocator);
    defer patterns.deinit(allocator);

    const test_path = try test_dir.dir.realpathAlloc(allocator, ".stow-local-ignore");
    defer allocator.free(test_path);

    try loadIgnoreFile(allocator, test_path, &patterns);

    try std.testing.expectEqual(@as(usize, 3), patterns.patterns.items.len);
    try std.testing.expectEqualStrings("*.o", patterns.patterns.items[0].pattern);
    try std.testing.expectEqualStrings("*.tmp", patterns.patterns.items[1].pattern);
    try std.testing.expectEqualStrings("test_*", patterns.patterns.items[2].pattern);
}
