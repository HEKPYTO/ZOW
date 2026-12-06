const std = @import("std");
const builtin = @import("builtin");
const mem = std.mem;

pub const sep = std.fs.path.sep;
pub const sep_str = std.fs.path.sep_str;

pub fn readFileAlloc(allocator: mem.Allocator, io: std.Io, file: std.Io.File, max_bytes: usize) ![]u8 {
    var reader = file.reader(io, &.{});
    return reader.interface.allocRemaining(allocator, .limited(max_bytes));
}
const is_windows = builtin.os.tag == .windows;

pub fn isAbsolute(path: []const u8) bool {
    return std.fs.path.isAbsolute(path);
}

pub fn basename(path: []const u8) []const u8 {
    return std.fs.path.basename(path);
}

pub fn dirname(path: []const u8) []const u8 {
    return std.fs.path.dirname(path) orelse ".";
}

fn isSep(c: u8) bool {
    return c == '/' or (is_windows and c == '\\');
}

pub fn parent(path: []const u8) []const u8 {
    if (path.len == 0) return ".";
    if (mem.eql(u8, path, ".")) return "..";
    if (mem.eql(u8, path, "..")) return if (is_windows) "..\\.." else "../..";
    if (path.len == 1 and isSep(path[0])) return path;

    var end = path.len;
    while (end > 0 and isSep(path[end - 1])) : (end -= 1) {}
    if (end == 0) return path[0..1];

    while (end > 0 and !isSep(path[end - 1])) : (end -= 1) {}
    if (end == 0) return ".";

    while (end > 1 and isSep(path[end - 1])) : (end -= 1) {}

    return path[0..end];
}

pub fn normalize(allocator: mem.Allocator, path: []const u8) ![]u8 {
    if (path.len == 0) return try allocator.dupe(u8, ".");

    const is_abs = isAbsolute(path);
    var components: std.ArrayList([]const u8) = .empty;
    defer components.deinit(allocator);

    var start: usize = 0;
    while (start < path.len) {
        var end = start;
        while (end < path.len and !isSep(path[end])) : (end += 1) {}
        const component = path[start..end];
        start = end + 1;

        if (component.len == 0 or mem.eql(u8, component, ".")) {
            continue;
        }

        if (mem.eql(u8, component, "..")) {
            if (components.items.len > 0 and !mem.eql(u8, components.items[components.items.len - 1], "..")) {
                _ = components.pop();
            } else if (!is_abs) {
                try components.append(allocator, "..");
            }
        } else {
            try components.append(allocator, component);
        }
    }

    if (components.items.len == 0) {
        if (is_abs) {
            var result = try allocator.alloc(u8, 1);
            result[0] = sep;
            return result;
        }
        return try allocator.dupe(u8, ".");
    }

    var total_len: usize = if (is_abs) 1 else 0;
    for (components.items) |comp| {
        total_len += comp.len + 1;
    }
    if (total_len > 0) total_len -= 1;

    const result = try allocator.alloc(u8, total_len);
    var offset: usize = 0;

    if (is_abs) {
        result[0] = sep;
        offset = 1;
    }

    for (components.items, 0..) |comp, i| {
        @memcpy(result[offset..][0..comp.len], comp);
        offset += comp.len;
        if (i < components.items.len - 1) {
            result[offset] = sep;
            offset += 1;
        }
    }

    return result;
}

pub fn join(allocator: mem.Allocator, parts: []const []const u8) ![]u8 {
    if (parts.len == 0) return try allocator.dupe(u8, ".");
    if (parts.len == 1) return try allocator.dupe(u8, parts[0]);

    var total_len: usize = 0;
    for (parts) |part| {
        if (part.len > 0) {
            total_len += part.len + 1;
        }
    }
    if (total_len > 0) total_len -= 1;

    const buf = try allocator.alloc(u8, total_len);
    var offset: usize = 0;

    for (parts, 0..) |part, i| {
        if (part.len == 0) continue;

        if (offset > 0 and !isSep(buf[offset - 1])) {
            buf[offset] = sep;
            offset += 1;
        }

        @memcpy(buf[offset..][0..part.len], part);
        offset += part.len;

        if (i < parts.len - 1) {
            while (offset > 0 and isSep(buf[offset - 1])) : (offset -= 1) {}
        }
    }

    const result = buf[0..offset];
    if (result.len == 0) {
        allocator.free(buf);
        return try allocator.dupe(u8, ".");
    }

    const normalized = try normalize(allocator, result);
    allocator.free(buf);
    return normalized;
}

pub fn relative(allocator: mem.Allocator, from: []const u8, to: []const u8) ![]u8 {
    const from_norm = try normalize(allocator, from);
    defer allocator.free(from_norm);
    const to_norm = try normalize(allocator, to);
    defer allocator.free(to_norm);

    if (isAbsolute(from_norm) != isAbsolute(to_norm)) {
        return try allocator.dupe(u8, to_norm);
    }

    var from_parts: std.ArrayList([]const u8) = .empty;
    defer from_parts.deinit(allocator);
    var to_parts: std.ArrayList([]const u8) = .empty;
    defer to_parts.deinit(allocator);

    var from_start: usize = 0;
    while (from_start < from_norm.len) {
        var from_end = from_start;
        while (from_end < from_norm.len and !isSep(from_norm[from_end])) : (from_end += 1) {}
        const part = from_norm[from_start..from_end];
        if (part.len > 0) try from_parts.append(allocator, part);
        from_start = from_end + 1;
    }

    var to_start: usize = 0;
    while (to_start < to_norm.len) {
        var to_end = to_start;
        while (to_end < to_norm.len and !isSep(to_norm[to_end])) : (to_end += 1) {}
        const part = to_norm[to_start..to_end];
        if (part.len > 0) try to_parts.append(allocator, part);
        to_start = to_end + 1;
    }

    var common: usize = 0;
    while (common < from_parts.items.len and
        common < to_parts.items.len and
        mem.eql(u8, from_parts.items[common], to_parts.items[common]))
    {
        common += 1;
    }

    var result: std.ArrayList(u8) = .empty;
    defer result.deinit(allocator);

    const up_count = from_parts.items.len - common;
    for (0..up_count) |i| {
        if (i > 0) try result.append(allocator, sep);
        try result.appendSlice(allocator, "..");
    }

    for (to_parts.items[common..]) |part| {
        if (result.items.len > 0) try result.append(allocator, sep);
        try result.appendSlice(allocator, part);
    }

    if (result.items.len == 0) {
        return try allocator.dupe(u8, ".");
    }

    return result.toOwnedSlice(allocator);
}

pub fn currentPathAlloc(allocator: mem.Allocator, io: std.Io) ![]u8 {
    var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const len = try std.process.currentPath(io, &buf);
    return allocator.dupe(u8, buf[0..len]);
}

pub fn realpathAlloc(allocator: mem.Allocator, io: std.Io, dir: std.Io.Dir, sub_path: []const u8) ![]u8 {
    var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const len = try std.Io.Dir.realPathFile(dir, io, sub_path, &buf);
    return allocator.dupe(u8, buf[0..len]);
}

pub fn canonicalize(allocator: mem.Allocator, io: std.Io, path: []const u8) ![]u8 {
    const cwd = try currentPathAlloc(allocator, io);
    defer allocator.free(cwd);

    if (isAbsolute(path)) {
        return normalize(allocator, path);
    }

    const joined = try join(allocator, &[_][]const u8{ cwd, path });
    defer allocator.free(joined);

    return normalize(allocator, joined);
}

fn expectPath(actual: []const u8, expected_unix: []const u8) !void {
    if (is_windows) {
        var expected_buf: [256]u8 = undefined;
        var len: usize = 0;
        for (expected_unix) |c| {
            expected_buf[len] = if (c == '/') '\\' else c;
            len += 1;
        }
        try std.testing.expectEqualStrings(expected_buf[0..len], actual);
    } else {
        try std.testing.expectEqualStrings(expected_unix, actual);
    }
}

test "parent extraction" {
    try std.testing.expectEqualStrings(".", parent("foo"));
    try std.testing.expectEqualStrings("foo", parent(if (is_windows) "foo\\bar" else "foo/bar"));
    try std.testing.expectEqualStrings("..", parent("."));
}

test "normalize paths" {
    const allocator = std.testing.allocator;

    {
        const result = try normalize(allocator, if (is_windows) "foo\\bar" else "foo/bar");
        defer allocator.free(result);
        try expectPath(result, "foo/bar");
    }

    {
        const result = try normalize(allocator, if (is_windows) "foo\\\\bar" else "foo//bar");
        defer allocator.free(result);
        try expectPath(result, "foo/bar");
    }

    {
        const result = try normalize(allocator, if (is_windows) "foo\\.\\bar" else "foo/./bar");
        defer allocator.free(result);
        try expectPath(result, "foo/bar");
    }

    {
        const result = try normalize(allocator, if (is_windows) "foo\\..\\bar" else "foo/../bar");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("bar", result);
    }

    {
        const result = try normalize(allocator, if (is_windows) ".\\foo" else "./foo");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("foo", result);
    }

    {
        const result = try normalize(allocator, if (is_windows) "foo\\.." else "foo/..");
        defer allocator.free(result);
        try std.testing.expectEqualStrings(".", result);
    }

    {
        const result = try normalize(allocator, if (is_windows) "..\\foo" else "../foo");
        defer allocator.free(result);
        try expectPath(result, "../foo");
    }
}

test "join paths" {
    const allocator = std.testing.allocator;

    {
        const result = try join(allocator, &[_][]const u8{ "foo", "bar" });
        defer allocator.free(result);
        try expectPath(result, "foo/bar");
    }

    {
        const result = try join(allocator, &[_][]const u8{ "foo", "bar", "baz" });
        defer allocator.free(result);
        try expectPath(result, "foo/bar/baz");
    }

    {
        const result = try join(allocator, &[_][]const u8{ "foo", "..", "bar" });
        defer allocator.free(result);
        try std.testing.expectEqualStrings("bar", result);
    }

    {
        const result = try join(allocator, &[_][]const u8{ "foo", "", "bar" });
        defer allocator.free(result);
        try expectPath(result, "foo/bar");
    }
}

test "relative paths" {
    const allocator = std.testing.allocator;

    {
        const result = try relative(allocator, if (is_windows) "foo\\bar" else "foo/bar", if (is_windows) "foo\\baz" else "foo/baz");
        defer allocator.free(result);
        try expectPath(result, "../baz");
    }

    {
        const result = try relative(allocator, if (is_windows) "foo\\bar" else "foo/bar", if (is_windows) "foo\\bar\\baz" else "foo/bar/baz");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("baz", result);
    }

    {
        const result = try relative(allocator, if (is_windows) "foo\\bar\\baz" else "foo/bar/baz", "foo");
        defer allocator.free(result);
        try expectPath(result, "../..");
    }

    {
        const result = try relative(allocator, if (is_windows) "foo\\bar" else "foo/bar", if (is_windows) "foo\\bar" else "foo/bar");
        defer allocator.free(result);
        try std.testing.expectEqualStrings(".", result);
    }
}

test "absolute path detection" {
    try std.testing.expect(isAbsolute("/foo/bar"));
    try std.testing.expect(isAbsolute("/"));
    try std.testing.expect(!isAbsolute("foo/bar"));
    try std.testing.expect(!isAbsolute("./foo"));
    try std.testing.expect(!isAbsolute("../foo"));
    if (is_windows) {
        try std.testing.expect(isAbsolute("C:\\foo"));
        try std.testing.expect(isAbsolute("C:/foo"));
    }
}

test "basename extraction" {
    try std.testing.expectEqualStrings("bar", basename("foo/bar"));
    try std.testing.expectEqualStrings("foo", basename("foo"));
    try std.testing.expectEqualStrings("baz", basename("/foo/bar/baz"));
    if (is_windows) {
        try std.testing.expectEqualStrings("bar", basename("foo\\bar"));
        try std.testing.expectEqualStrings("baz", basename("C:\\foo\\bar\\baz"));
    }
}
