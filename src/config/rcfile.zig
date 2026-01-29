const std = @import("std");
const Options = @import("options.zig").Options;
const Parser = @import("parser.zig").Parser;

pub fn loadRcFiles(allocator: std.mem.Allocator, options: *Options) !void {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const arena_alloc = arena.allocator();

    var args: std.ArrayList([]const u8) = .empty;

    if (std.process.getEnvVarOwned(arena_alloc, "HOME")) |home| {
        const home_rc = try std.fs.path.join(arena_alloc, &[_][]const u8{ home, ".stowrc" });
        try loadRcFile(arena_alloc, home_rc, &args);
    } else |_| {}

    try loadRcFile(arena_alloc, ".stowrc", &args);

    if (args.items.len > 0) {
        var parser = Parser.init(allocator, options);
        try parser.parse(args.items);
    }
}

fn loadRcFile(allocator: std.mem.Allocator, path: []const u8, args: *std.ArrayList([]const u8)) !void {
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

        const expanded = try expandVars(allocator, trimmed);
        try args.append(allocator, expanded);
    }
}

fn expandVars(allocator: std.mem.Allocator, s: []const u8) ![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    defer result.deinit(allocator);

    var i: usize = 0;
    while (i < s.len) {
        if (s[i] == '~' and (i == 0 or s[i - 1] == ' ')) {
            if (std.process.getEnvVarOwned(allocator, "HOME")) |home| {
                defer allocator.free(home);
                try result.appendSlice(allocator, home);
            } else |_| {
                try result.append(allocator, '~');
            }
            i += 1;
        } else if (s[i] == '$') {
            if (i + 1 < s.len and s[i + 1] == '{') {
                const end = std.mem.indexOfScalarPos(u8, s, i + 2, '}') orelse {
                    try result.append(allocator, '$');
                    i += 1;
                    continue;
                };
                const var_name = s[i + 2 .. end];
                if (std.process.getEnvVarOwned(allocator, var_name)) |value| {
                    defer allocator.free(value);
                    try result.appendSlice(allocator, value);
                } else |_| {}
                i = end + 1;
            } else if (i + 1 < s.len) {
                var end = i + 1;
                while (end < s.len and (std.ascii.isAlphanumeric(s[end]) or s[end] == '_')) : (end += 1) {}
                if (end > i + 1) {
                    const var_name = s[i + 1 .. end];
                    if (std.process.getEnvVarOwned(allocator, var_name)) |value| {
                        defer allocator.free(value);
                        try result.appendSlice(allocator, value);
                    } else |_| {}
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

    if (std.process.getEnvVarOwned(allocator, "HOME")) |home| {
        defer allocator.free(home);

        const expanded = try expandVars(allocator, "~/foo");
        defer allocator.free(expanded);

        const expected = try std.fmt.allocPrint(allocator, "{s}/foo", .{home});
        defer allocator.free(expected);

        try std.testing.expectEqualStrings(expected, expanded);
    } else |_| {}
}

test "expand environment variables" {
    const allocator = std.testing.allocator;

    try std.process.putEnv("TEST_VAR", "value");
    defer std.process.unsetEnv("TEST_VAR");

    {
        const expanded = try expandVars(allocator, "${TEST_VAR}");
        defer allocator.free(expanded);
        try std.testing.expectEqualStrings("value", expanded);
    }

    {
        const expanded = try expandVars(allocator, "$TEST_VAR");
        defer allocator.free(expanded);
        try std.testing.expectEqualStrings("value", expanded);
    }

    {
        const expanded = try expandVars(allocator, "prefix_${TEST_VAR}_suffix");
        defer allocator.free(expanded);
        try std.testing.expectEqualStrings("prefix_value_suffix", expanded);
    }
}

test "no expansion for missing vars" {
    const allocator = std.testing.allocator;

    const expanded = try expandVars(allocator, "${NONEXISTENT_VAR}");
    defer allocator.free(expanded);
    try std.testing.expectEqualStrings("", expanded);
}
