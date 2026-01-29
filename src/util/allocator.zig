const std = @import("std");

pub fn dupeString(allocator: std.mem.Allocator, s: []const u8) ![]u8 {
    const dupe = try allocator.alloc(u8, s.len);
    @memcpy(dupe, s);
    return dupe;
}

pub fn dupeStringZ(allocator: std.mem.Allocator, s: []const u8) ![:0]u8 {
    const dupe = try allocator.allocSentinel(u8, s.len, 0);
    @memcpy(dupe, s);
    return dupe;
}

pub fn joinStrings(allocator: std.mem.Allocator, separator: []const u8, strings: []const []const u8) ![]u8 {
    if (strings.len == 0) return try allocator.alloc(u8, 0);
    if (strings.len == 1) return dupeString(allocator, strings[0]);

    var total_len: usize = 0;
    for (strings, 0..) |s, i| {
        total_len += s.len;
        if (i < strings.len - 1) total_len += separator.len;
    }

    const result = try allocator.alloc(u8, total_len);
    var offset: usize = 0;

    for (strings, 0..) |s, i| {
        @memcpy(result[offset..][0..s.len], s);
        offset += s.len;
        if (i < strings.len - 1) {
            @memcpy(result[offset..][0..separator.len], separator);
            offset += separator.len;
        }
    }

    return result;
}

pub fn splitString(allocator: std.mem.Allocator, s: []const u8, delimiter: u8) ![][]const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    errdefer list.deinit(allocator);

    var it = std.mem.splitScalar(u8, s, delimiter);
    while (it.next()) |part| {
        try list.append(allocator, part);
    }

    return list.toOwnedSlice();
}

pub const StringBuffer = struct {
    allocator: std.mem.Allocator,
    buffer: std.ArrayList(u8),

    pub fn init(allocator: std.mem.Allocator) StringBuffer {
        return .{
            .allocator = allocator,
            .buffer = std.ArrayList(u8){ .items = &.{}, .capacity = 0, .allocator = allocator },
        };
    }

    pub fn deinit(self: *StringBuffer) void {
        self.buffer.deinit(allocator);
    }

    pub fn append(self: *StringBuffer, s: []const u8) !void {
        try self.buffer.appendSlice(allocator, s);
    }

    pub fn appendByte(self: *StringBuffer, c: u8) !void {
        try self.buffer.append(allocator, c);
    }

    pub fn toOwnedSlice(self: *StringBuffer) ![]u8 {
        return self.buffer.toOwnedSlice();
    }

    pub fn items(self: *const StringBuffer) []const u8 {
        return self.buffer.items;
    }

    pub fn clear(self: *StringBuffer) void {
        self.buffer.clearRetainingCapacity();
    }
};

test "dupe string" {
    const allocator = std.testing.allocator;
    const s = "hello world";
    const dupe = try dupeString(allocator, s);
    defer allocator.free(dupe);
    try std.testing.expectEqualStrings(s, dupe);
}

test "dupe string with sentinel" {
    const allocator = std.testing.allocator;
    const s = "hello";
    const dupe = try dupeStringZ(allocator, s);
    defer allocator.free(dupe);
    try std.testing.expectEqualStrings(s, dupe);
    try std.testing.expectEqual(@as(u8, 0), dupe[dupe.len]);
}

test "join strings" {
    const allocator = std.testing.allocator;

    {
        const result = try joinStrings(allocator, "/", &[_][]const u8{});
        defer allocator.free(result);
        try std.testing.expectEqualStrings("", result);
    }

    {
        const result = try joinStrings(allocator, "/", &[_][]const u8{"hello"});
        defer allocator.free(result);
        try std.testing.expectEqualStrings("hello", result);
    }

    {
        const result = try joinStrings(allocator, "/", &[_][]const u8{ "hello", "world" });
        defer allocator.free(result);
        try std.testing.expectEqualStrings("hello/world", result);
    }

    {
        const result = try joinStrings(allocator, ", ", &[_][]const u8{ "a", "b", "c" });
        defer allocator.free(result);
        try std.testing.expectEqualStrings("a, b, c", result);
    }
}

test "split string" {
    const allocator = std.testing.allocator;

    {
        const result = try splitString(allocator, "hello/world/foo", '/');
        defer allocator.free(result);
        try std.testing.expectEqual(@as(usize, 3), result.len);
        try std.testing.expectEqualStrings("hello", result[0]);
        try std.testing.expectEqualStrings("world", result[1]);
        try std.testing.expectEqualStrings("foo", result[2]);
    }

    {
        const result = try splitString(allocator, "single", '/');
        defer allocator.free(result);
        try std.testing.expectEqual(@as(usize, 1), result.len);
        try std.testing.expectEqualStrings("single", result[0]);
    }
}

test "string buffer" {
    const allocator = std.testing.allocator;

    var buf = StringBuffer.init(allocator);
    defer buf.deinit(allocator);

    try buf.append(allocator, "hello");
    try buf.appendByte(' ');
    try buf.append(allocator, "world");

    try std.testing.expectEqualStrings("hello world", buf.items());

    const owned = try buf.toOwnedSlice();
    defer allocator.free(owned);
    try std.testing.expectEqualStrings("hello world", owned);
}
