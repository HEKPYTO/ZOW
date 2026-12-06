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
    io: std.Io,
    dir: std.Io.Dir,
    base_path: []const u8,
    options: TraverseOptions,
    visitor: anytype,
) !void {
    var it = std.Io.Dir.iterate(dir);
    while (try it.next(io)) |entry| {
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
            (options.follow_symlinks and entry.kind == .sym_link and isSymlinkToDir(io, dir, entry.name));
        const is_symlink = entry.kind == .sym_link;

        const e = Entry{
            .name = entry.name,
            .path = entry_path,
            .is_dir = is_dir,
            .is_symlink = is_symlink,
        };

        try visitor.visit(io, &e);

        if (is_dir and entry.kind == .directory) {
            var subdir = try std.Io.Dir.openDir(dir, io, entry.name, .{ .iterate = true });
            defer subdir.close(io);
            try traverse(allocator, subdir, entry_path, options, visitor);
        }
    }
}

fn isSymlinkToDir(io: std.Io, dir: std.Io.Dir, name: []const u8) bool {
    const stat = std.Io.Dir.statFile(dir, io, name, .{}) catch return false;
    return stat.kind == .directory;
}

pub const CollectVisitor = struct {
    allocator: std.mem.Allocator,
    entries: *std.ArrayList([]const u8),

    pub fn visit(self: *CollectVisitor, io: std.Io, entry: *const Entry) !void {
        const path_copy = try self.allocator.dupe(u8, entry.path);
        try self.entries.append(self.allocator, path_copy);
    }
};

test "directory traversal" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    try std.Io.Dir.createDir(test_dir.dir, io, "dir1", .default_dir);
    try std.Io.Dir.createDir(test_dir.dir, io, "dir2", .default_dir);
    {
        var dir1 = try std.Io.Dir.openDir(test_dir.dir, io, "dir1", .{});
        defer dir1.close(io);
        const f = try std.Io.Dir.createFile(dir1, io, "file1.txt", .{});
        f.close(io);
    }
    {
        var dir2 = try std.Io.Dir.openDir(test_dir.dir, io, "dir2", .{});
        defer dir2.close(io);
        const f = try std.Io.Dir.createFile(dir2, io, "file2.txt", .{});
        f.close(io);
    }

    var ignore = PatternList.init(allocator);
    defer ignore.deinit();
    var defer_pat = PatternList.init(allocator);
    defer defer_pat.deinit();
    var override = PatternList.init(allocator);
    defer override.deinit();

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
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;
    var test_dir = std.testing.tmpDir(.{});
    defer test_dir.cleanup();

    {
        const f1 = try std.Io.Dir.createFile(test_dir.dir, io, "file.txt", .{});
        f1.close(io);
        const f2 = try std.Io.Dir.createFile(test_dir.dir, io, "file.o", .{});
        f2.close(io);
        const f3 = try std.Io.Dir.createFile(test_dir.dir, io, "test.tmp", .{});
        f3.close(io);
    }

    var ignore = PatternList.init(allocator);
    defer ignore.deinit();
    try ignore.add("*.o");
    try ignore.add("*.tmp");

    var defer_pat = PatternList.init(allocator);
    defer defer_pat.deinit();
    var override = PatternList.init(allocator);
    defer override.deinit();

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
