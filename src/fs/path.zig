const std = @import("std");
const mem = std.mem;

pub const sep = std.fs.path.sep;
pub const sep_str = std.fs.path.sep_str;

pub fn isAbsolute(path: []const u8) bool {
    return std.fs.path.isAbsolute(path);
}

pub fn basename(path: []const u8) []const u8 {
    return std.fs.path.basename(path);
}

pub fn dirname(path: []const u8) []const u8 {
    return std.fs.path.dirname(path) orelse ".";
}

pub fn parent(path: []const u8) []const u8 {
    if (path.len == 0) return ".";
    if (mem.eql(u8, path, ".")) return "..";
    if (mem.eql(u8, path, "..")) return "../..";
    if (mem.eql(u8, path, "/")) return "/";

    var end = path.len;
    while (end > 0 and path[end - 1] == sep) : (end -= 1) {}
    if (end == 0) return "/";

    while (end > 0 and path[end - 1] != sep) : (end -= 1) {}
    if (end == 0) return ".";

    while (end > 1 and path[end - 1] == sep) : (end -= 1) {}

    return path[0..end];
}

pub fn normalize(allocator: mem.Allocator, path: []const u8) ![]u8 {
    if (path.len == 0) return try allocator.dupe(u8, ".");

    const is_abs = isAbsolute(path);
    var components: std.ArrayList([]const u8) = .empty;
    defer components.deinit(allocator);

    var it = mem.splitScalar(u8, path, sep);
    while (it.next()) |component| {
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
        return try allocator.dupe(u8, if (is_abs) "/" else ".");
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

        if (offset > 0 and buf[offset - 1] != sep) {
            buf[offset] = sep;
            offset += 1;
        }

        @memcpy(buf[offset..][0..part.len], part);
        offset += part.len;

        if (i < parts.len - 1) {
            while (offset > 0 and buf[offset - 1] == sep) : (offset -= 1) {}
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

    var from_it = mem.splitScalar(u8, from_norm, sep);
    while (from_it.next()) |part| {
        if (part.len > 0) try from_parts.append(allocator, part);
    }

    var to_it = mem.splitScalar(u8, to_norm, sep);
    while (to_it.next()) |part| {
        if (part.len > 0) try to_parts.append(allocator, part);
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

    for (to_parts.items[common..], 0..) |part, i| {
        if (result.items.len > 0) try result.append(allocator, sep);
        try result.appendSlice(allocator, part);
        _ = i;
    }

    if (result.items.len == 0) {
        return try allocator.dupe(u8, ".");
    }

    return result.toOwnedSlice(allocator);
}

pub fn canonicalize(allocator: mem.Allocator, path: []const u8) ![]u8 {
    const cwd = try std.process.getCwdAlloc(allocator);
    defer allocator.free(cwd);

    if (isAbsolute(path)) {
        return normalize(allocator, path);
    }

    const joined = try join(allocator, &[_][]const u8{ cwd, path });
    defer allocator.free(joined);

    return normalize(allocator, joined);
}

test "parent extraction" {
    const allocator = std.testing.allocator;

    try std.testing.expectEqualStrings(".", parent("foo"));
    try std.testing.expectEqualStrings(".", parent("foo/"));
    try std.testing.expectEqualStrings("foo", parent("foo/bar"));
    try std.testing.expectEqualStrings("foo/bar", parent("foo/bar/baz"));
    try std.testing.expectEqualStrings("..", parent("."));
    try std.testing.expectEqualStrings("../..", parent(".."));
    try std.testing.expectEqualStrings("/", parent("/"));
    try std.testing.expectEqualStrings("/", parent("/foo"));

    _ = allocator;
}

test "normalize paths" {
    const allocator = std.testing.allocator;

    {
        const result = try normalize(allocator, "foo/bar");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("foo/bar", result);
    }

    {
        const result = try normalize(allocator, "foo//bar");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("foo/bar", result);
    }

    {
        const result = try normalize(allocator, "foo/./bar");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("foo/bar", result);
    }

    {
        const result = try normalize(allocator, "foo/../bar");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("bar", result);
    }

    {
        const result = try normalize(allocator, "./foo");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("foo", result);
    }

    {
        const result = try normalize(allocator, "foo/..");
        defer allocator.free(result);
        try std.testing.expectEqualStrings(".", result);
    }

    {
        const result = try normalize(allocator, "../foo");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("../foo", result);
    }

    {
        const result = try normalize(allocator, "/foo/bar/../baz");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("/foo/baz", result);
    }
}

test "join paths" {
    const allocator = std.testing.allocator;

    {
        const result = try join(allocator, &[_][]const u8{ "foo", "bar" });
        defer allocator.free(result);
        try std.testing.expectEqualStrings("foo/bar", result);
    }

    {
        const result = try join(allocator, &[_][]const u8{ "foo/", "bar" });
        defer allocator.free(result);
        try std.testing.expectEqualStrings("foo/bar", result);
    }

    {
        const result = try join(allocator, &[_][]const u8{ "foo", "/bar" });
        defer allocator.free(result);
        try std.testing.expectEqualStrings("foo/bar", result);
    }

    {
        const result = try join(allocator, &[_][]const u8{ "foo", "bar", "baz" });
        defer allocator.free(result);
        try std.testing.expectEqualStrings("foo/bar/baz", result);
    }

    {
        const result = try join(allocator, &[_][]const u8{ "foo", "..", "bar" });
        defer allocator.free(result);
        try std.testing.expectEqualStrings("bar", result);
    }

    {
        const result = try join(allocator, &[_][]const u8{ "foo", "", "bar" });
        defer allocator.free(result);
        try std.testing.expectEqualStrings("foo/bar", result);
    }
}

test "relative paths" {
    const allocator = std.testing.allocator;

    {
        const result = try relative(allocator, "foo/bar", "foo/baz");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("../baz", result);
    }

    {
        const result = try relative(allocator, "foo/bar", "foo/bar/baz");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("baz", result);
    }

    {
        const result = try relative(allocator, "foo/bar/baz", "foo");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("../..", result);
    }

    {
        const result = try relative(allocator, "foo/bar", "foo/bar");
        defer allocator.free(result);
        try std.testing.expectEqualStrings(".", result);
    }

    {
        const result = try relative(allocator, "a/b/c", "d/e/f");
        defer allocator.free(result);
        try std.testing.expectEqualStrings("../../../d/e/f", result);
    }
}

test "absolute path detection" {
    try std.testing.expect(isAbsolute("/foo/bar"));
    try std.testing.expect(isAbsolute("/"));
    try std.testing.expect(!isAbsolute("foo/bar"));
    try std.testing.expect(!isAbsolute("./foo"));
    try std.testing.expect(!isAbsolute("../foo"));
}

test "basename extraction" {
    try std.testing.expectEqualStrings("bar", basename("foo/bar"));
    try std.testing.expectEqualStrings("foo", basename("foo"));
    try std.testing.expectEqualStrings("baz", basename("/foo/bar/baz"));
}
