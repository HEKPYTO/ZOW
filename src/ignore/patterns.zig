const std = @import("std");
const builtin = @import("builtin.zig");

pub const PatternType = enum {
    basename,
    path,
};

pub const Pattern = struct {
    pattern: []const u8,
    type: PatternType,

    pub fn init(pattern: []const u8) Pattern {
        const is_path = std.mem.indexOfScalar(u8, pattern, '/') != null;
        return .{
            .pattern = pattern,
            .type = if (is_path) .path else .basename,
        };
    }

    pub fn matches(self: *const Pattern, path: []const u8) bool {
        return switch (self.type) {
            .basename => {
                const name = std.fs.path.basename(path);
                return matchWildcard(self.pattern, name);
            },
            .path => matchWildcard(self.pattern, path),
        };
    }
};

pub const PatternList = struct {
    allocator: std.mem.Allocator,
    patterns: std.ArrayList(Pattern),

    pub fn init(allocator: std.mem.Allocator) PatternList {
        return .{
            .allocator = allocator,
            .patterns = .empty,
        };
    }

    pub fn deinit(self: *PatternList) void {
        for (self.patterns.items) |pattern| {
            self.allocator.free(pattern.pattern);
        }
        self.patterns.deinit(self.allocator);
    }

    pub fn add(self: *PatternList, pattern: []const u8) !void {
        const pattern_copy = try self.allocator.dupe(u8, pattern);
        try self.patterns.append(self.allocator, Pattern.init(pattern_copy));
    }

    pub fn matches(self: *const PatternList, path: []const u8) bool {
        for (self.patterns.items) |pattern| {
            if (pattern.matches(path)) return true;
        }
        return false;
    }
};

pub fn matchWildcard(pattern: []const u8, text: []const u8) bool {
    var p: usize = 0;
    var t: usize = 0;
    var star: ?usize = null;
    var star_match: usize = 0;

    while (t < text.len) {
        if (p < pattern.len and (pattern[p] == text[t] or pattern[p] == '?')) {
            p += 1;
            t += 1;
        } else if (p < pattern.len and pattern[p] == '*') {
            star = p;
            star_match = t;
            p += 1;
        } else if (star) |s| {
            p = s + 1;
            star_match += 1;
            t = star_match;
        } else {
            return false;
        }
    }

    while (p < pattern.len and pattern[p] == '*') : (p += 1) {}

    return p == pattern.len;
}

pub fn shouldIgnore(
    path: []const u8,
    ignore_patterns: *const PatternList,
    defer_patterns: *const PatternList,
    override_patterns: *const PatternList,
) bool {
    if (override_patterns.matches(path)) return false;
    if (defer_patterns.matches(path)) return true;
    if (ignore_patterns.matches(path)) return true;
    if (builtin.isBuiltinIgnored(std.fs.path.basename(path))) return true;
    return false;
}

test "pattern type detection" {
    const p1 = Pattern.init("*.txt");
    try std.testing.expectEqual(PatternType.basename, p1.type);

    const p2 = Pattern.init("foo/*.txt");
    try std.testing.expectEqual(PatternType.path, p2.type);
}

test "wildcard matching" {
    try std.testing.expect(matchWildcard("*.txt", "file.txt"));
    try std.testing.expect(matchWildcard("*.txt", "test.txt"));
    try std.testing.expect(!matchWildcard("*.txt", "file.doc"));

    try std.testing.expect(matchWildcard("test?", "test1"));
    try std.testing.expect(matchWildcard("test?", "testA"));
    try std.testing.expect(!matchWildcard("test?", "test12"));

    try std.testing.expect(matchWildcard("*.c", "main.c"));
    try std.testing.expect(matchWildcard("test*", "test123"));
    try std.testing.expect(matchWildcard("*test*", "prefix_test_suffix"));

    try std.testing.expect(matchWildcard("", ""));
    try std.testing.expect(matchWildcard("*", "anything"));
    try std.testing.expect(matchWildcard("**", "anything"));
}

test "pattern list matching" {
    const allocator = std.testing.allocator;

    var list = PatternList.init(allocator);
    defer list.deinit();

    try list.add("*.o");
    try list.add("*.tmp");
    try list.add("test_*");

    try std.testing.expect(list.matches("file.o"));
    try std.testing.expect(list.matches("data.tmp"));
    try std.testing.expect(list.matches("test_foo"));
    try std.testing.expect(!list.matches("file.c"));
}

test "basename vs path patterns" {
    const allocator = std.testing.allocator;

    var list = PatternList.init(allocator);
    defer list.deinit();

    try list.add("*.txt");
    try std.testing.expect(list.matches("foo/bar/test.txt"));
    try std.testing.expect(list.matches("test.txt"));

    var list2 = PatternList.init(allocator);
    defer list2.deinit();

    try list2.add("foo/*.txt");
    try std.testing.expect(list2.matches("foo/test.txt"));
    try std.testing.expect(!list2.matches("bar/test.txt"));
}
