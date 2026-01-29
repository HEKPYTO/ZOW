const std = @import("std");
const PatternList = @import("../ignore/patterns.zig").PatternList;
const shouldIgnore = @import("../ignore/patterns.zig").shouldIgnore;

pub const Entry = struct {
    name: []const u8,
    path: []const u8,
    is_dir: bool,
    is_symlink: bool,
};

pub const TraverseOptions = struct {
    ignore_patterns: *const PatternList,
    defer_patterns: *const PatternList,
    override_patterns: *const PatternList,
    follow_symlinks: bool = false,
};

pub fn traverse(
    allocator: std.mem.Allocator,
    dir: std.fs.Dir,
    base_path: []const u8,
    options: TraverseOptions,
    visitor: anytype,
) !void {
    var it = dir.iterate();
    while (try it.next()) |entry| {
        const entry_path = if (base_path.len > 0)
            try std.fs.path.join(allocator, &[_][]const u8{ base_path, entry.name })
        else
            try allocator.dupe(u8, entry.name);
        defer allocator.free(entry_path);

        if (shouldIgnore(
            entry_path,
            options.ignore_patterns,
            options.defer_patterns,
            options.override_patterns,
        )) {
            continue;
        }

        const is_dir = entry.kind == .directory or
            (options.follow_symlinks and entry.kind == .sym_link and isSymlinkToDir(dir, entry.name));
        const is_symlink = entry.kind == .sym_link;

        const e = Entry{
            .name = entry.name,
            .path = entry_path,
            .is_dir = is_dir,
            .is_symlink = is_symlink,
        };

        try visitor.visit(&e);

        if (is_dir and entry.kind == .directory) {
            var subdir = try dir.openDir(entry.name, .{ .iterate = true });
            defer subdir.close();
            try traverse(allocator, subdir, entry_path, options, visitor);
        }
    }
}

fn isSymlinkToDir(dir: std.fs.Dir, name: []const u8) bool {
    const stat = dir.statFile(name) catch return false;
    return stat.kind == .directory;
}

pub const CollectVisitor = struct {
    allocator: std.mem.Allocator,
    entries: *std.ArrayList([]const u8),

    pub fn visit(self: *CollectVisitor, entry: *const Entry) !void {
        const path_copy = try self.allocator.dupe(u8, entry.path);
        try self.entries.append(allocator, path_copy);
    }
};

test "directory traversal" {
    const allocator = std.testing.allocator;
    const test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try test_dir.dir.makeDir("dir1");
    try test_dir.dir.makeDir("dir2");
    {
        var dir1 = try test_dir.dir.openDir("dir1", .{});
        defer dir1.close();
        const f = try dir1.createFile("file1.txt", .{});
        f.close();
    }
    {
        var dir2 = try test_dir.dir.openDir("dir2", .{});
        defer dir2.close();
        const f = try dir2.createFile("file2.txt", .{});
        f.close();
    }

    var ignore = PatternList.init(allocator);
    defer ignore.deinit(allocator);
    var defer_pat = PatternList.init(allocator);
    defer defer_pat.deinit(allocator);
    var override = PatternList.init(allocator);
    defer override.deinit(allocator);

    var entries: std.ArrayList([]const u8) = .empty;
    defer {
        for (entries.items) |entry| allocator.free(entry);
        entries.deinit(allocator);
    }

    var visitor = CollectVisitor{
        .allocator = allocator,
        .entries = &entries,
    };

    const options = TraverseOptions{
        .ignore_patterns = &ignore,
        .defer_patterns = &defer_pat,
        .override_patterns = &override,
    };

    try traverse(allocator, test_dir.dir, "", options, &visitor);

    try std.testing.expect(entries.items.len >= 4);
}

test "traversal with ignore patterns" {
    const allocator = std.testing.allocator;
    const test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    {
        const f1 = try test_dir.dir.createFile("file.txt", .{});
        f1.close();
        const f2 = try test_dir.dir.createFile("file.o", .{});
        f2.close();
        const f3 = try test_dir.dir.createFile("test.tmp", .{});
        f3.close();
    }

    var ignore = PatternList.init(allocator);
    defer ignore.deinit(allocator);
    try ignore.add("*.o");
    try ignore.add("*.tmp");

    var defer_pat = PatternList.init(allocator);
    defer defer_pat.deinit(allocator);
    var override = PatternList.init(allocator);
    defer override.deinit(allocator);

    var entries: std.ArrayList([]const u8) = .empty;
    defer {
        for (entries.items) |entry| allocator.free(entry);
        entries.deinit(allocator);
    }

    var visitor = CollectVisitor{
        .allocator = allocator,
        .entries = &entries,
    };

    const options = TraverseOptions{
        .ignore_patterns = &ignore,
        .defer_patterns = &defer_pat,
        .override_patterns = &override,
    };

    try traverse(allocator, test_dir.dir, "", options, &visitor);

    try std.testing.expectEqual(@as(usize, 1), entries.items.len);
    try std.testing.expect(std.mem.endsWith(u8, entries.items[0], "file.txt"));
}
