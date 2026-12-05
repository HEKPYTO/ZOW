const std = @import("std");
const Options = @import("options.zig").Options;
const Parser = @import("parser.zig").Parser;
const path_util = @import("../fs/path.zig");

pub fn loadRcFiles(allocator: std.mem.Allocator, io: std.Io, options: *Options) !void {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const arena_alloc = arena.allocator();

    var args: std.ArrayList([]const u8) = .empty;

    if (options.environ_map) |env_map| {
        if (env_map.get("HOME")) |home| {
            const home_rc = try std.fs.path.join(arena_alloc, &[_][]const u8{ home, ".stowrc" });
            try loadRcFile(arena_alloc, io, home_rc, &args, options.environ_map);
        }
    }

    try loadRcFile(arena_alloc, io, ".stowrc", &args, options.environ_map);

    if (args.items.len > 0) {
        var parser = Parser.init(allocator, options);
        try parser.parse(args.items);
    }
}

fn loadRcFile(allocator: std.mem.Allocator, io: std.Io, path: []const u8, args: *std.ArrayList([]const u8), env_map: ?*const std.process.Environ.Map) !void {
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

        const expanded = try expandVars(allocator, env_map, trimmed);
        try args.append(allocator, expanded);
    }
}

fn expandVars(allocator: std.mem.Allocator, env_map: ?*const std.process.Environ.Map, s: []const u8) ![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    defer result.deinit(allocator);

    var i: usize = 0;
    while (i < s.len) {
        if (s[i] == '~' and (i == 0 or s[i - 1] == ' ')) {
            const home = if (env_map) |map| map.get("HOME") else null;
            if (home) |h| {
                try result.appendSlice(allocator, h);
            } else {
                try result.append(allocator, '~');
            }
            i += 1;
        } else if (s[i] == '$') {
            if (i + 1 < s.len and s[i + 1] == '{') {
                const end = std.mem.findScalarPos(u8, s, i + 2, '}') orelse {
                    try result.append(allocator, '$');
                    i += 1;
                    continue;
                };
                const var_name = s[i + 2 .. end];
                if (env_map) |map| {
                    if (map.get(var_name)) |value| try result.appendSlice(allocator, value);
                }
                i = end + 1;
            } else if (i + 1 < s.len) {
                var end = i + 1;
                while (end < s.len and (std.ascii.isAlphanumeric(s[end]) or s[end] == '_')) : (end += 1) {}
                if (end > i + 1) {
                    const var_name = s[i + 1 .. end];
                    if (env_map) |map| {
                        if (map.get(var_name)) |value| try result.appendSlice(allocator, value);
                    }
                    i = end;
                } else {
                    try result.append(allocator, '$');
                    i += 1;
                }
            } else {
                try result.append(allocator, '$');
                i += 1;
            }
        } else {
            try result.append(allocator, s[i]);
            i += 1;
        }
    }

    return result.toOwnedSlice(allocator);
}

test "expand home directory" {
    const allocator = std.testing.allocator;

    var env_map = std.process.Environ.Map.init(allocator);
    defer env_map.deinit();
    try env_map.put("HOME", "/home/test");

    const expanded = try expandVars(allocator, &env_map, "~/foo");
    defer allocator.free(expanded);
    try std.testing.expectEqualStrings("/home/test/foo", expanded);
}

test "expand environment variables" {
    const allocator = std.testing.allocator;

    var env_map = std.process.Environ.Map.init(allocator);
    defer env_map.deinit();
    try env_map.put("TEST_VAR", "value");

    {
        const expanded = try expandVars(allocator, &env_map, "${TEST_VAR}");
        defer allocator.free(expanded);
        try std.testing.expectEqualStrings("value", expanded);
    }

    {
        const expanded = try expandVars(allocator, &env_map, "$TEST_VAR");
        defer allocator.free(expanded);
        try std.testing.expectEqualStrings("value", expanded);
    }

    {
        const expanded = try expandVars(allocator, &env_map, "prefix_${TEST_VAR}_suffix");
        defer allocator.free(expanded);
        try std.testing.expectEqualStrings("prefix_value_suffix", expanded);
    }
}

test "no expansion for missing vars" {
    const allocator = std.testing.allocator;

    const expanded = try expandVars(allocator, null, "${NONEXISTENT_VAR}");
    defer allocator.free(expanded);
    try std.testing.expectEqualStrings("", expanded);
}
