const std = @import("std");

pub const VerbosityLevel = enum(u8) {
    silent = 0,
    operations = 1,
    exceptions = 2,
    trace = 3,
    helpers = 4,
    ignore_lists = 5,

    pub fn fromInt(level: u8) VerbosityLevel {
        return @fromBackingInt(@intCast(@min(level, 5)));
    }

    pub fn toInt(self: VerbosityLevel) u8 {
        return @backingInt(self);
    }
};

pub const DebugContext = struct {
    level: VerbosityLevel,

    pub fn init(level: VerbosityLevel) DebugContext {
        return .{
            .level = level,
        };
    }

    pub fn setLevel(self: *DebugContext, level: VerbosityLevel) void {
        self.level = level;
    }

    pub fn shouldLog(self: *const DebugContext, level: VerbosityLevel) bool {
        return self.level.toInt() >= level.toInt();
    }

    pub fn log(self: *DebugContext, level: VerbosityLevel, comptime fmt: []const u8, args: anytype) void {
        if (!self.shouldLog(level)) return;

        std.debug.print(fmt, args);
        std.debug.print("\n", .{});
    }

    pub fn logOperation(self: *DebugContext, op: Operation, path: []const u8) void {
        if (!self.shouldLog(.operations)) return;
        self.log(.operations, "{s} {s}", .{ op.toString(), path });
    }

    pub fn logException(self: *DebugContext, comptime fmt: []const u8, args: anytype) void {
        self.log(.exceptions, fmt, args);
    }

    pub fn logTrace(self: *DebugContext, comptime fmt: []const u8, args: anytype) void {
        self.log(.trace, fmt, args);
    }

    pub fn logHelper(self: *DebugContext, comptime fmt: []const u8, args: anytype) void {
        self.log(.helpers, fmt, args);
    }

    pub fn logIgnoreList(self: *DebugContext, comptime fmt: []const u8, args: anytype) void {
        self.log(.ignore_lists, fmt, args);
    }
};

pub const Operation = enum {
    link,
    unlink,
    mkdir,
    rmdir,
    mv,
    adopt,

    pub fn toString(self: Operation) []const u8 {
        return switch (self) {
            .link => "LINK",
            .unlink => "UNLINK",
            .mkdir => "MKDIR",
            .rmdir => "RMDIR",
            .mv => "MV",
            .adopt => "ADOPT",
        };
    }
};

test "verbosity level conversion" {
    try std.testing.expectEqual(VerbosityLevel.silent, VerbosityLevel.fromInt(0));
    try std.testing.expectEqual(VerbosityLevel.operations, VerbosityLevel.fromInt(1));
    try std.testing.expectEqual(VerbosityLevel.ignore_lists, VerbosityLevel.fromInt(5));
    try std.testing.expectEqual(VerbosityLevel.ignore_lists, VerbosityLevel.fromInt(10));
}

test "debug context logging levels" {
    var ctx = DebugContext.init(.operations);
    try std.testing.expect(ctx.shouldLog(.silent));
    try std.testing.expect(ctx.shouldLog(.operations));
    try std.testing.expect(!ctx.shouldLog(.exceptions));
    try std.testing.expect(!ctx.shouldLog(.trace));

    ctx.setLevel(.trace);
    try std.testing.expect(ctx.shouldLog(.operations));
    try std.testing.expect(ctx.shouldLog(.exceptions));
    try std.testing.expect(ctx.shouldLog(.trace));
    try std.testing.expect(!ctx.shouldLog(.helpers));
}

test "operation to string" {
    try std.testing.expectEqualStrings("LINK", Operation.link.toString());
    try std.testing.expectEqualStrings("UNLINK", Operation.unlink.toString());
    try std.testing.expectEqualStrings("MKDIR", Operation.mkdir.toString());
    try std.testing.expectEqualStrings("RMDIR", Operation.rmdir.toString());
}
