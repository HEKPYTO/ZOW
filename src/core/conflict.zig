const std = @import("std");
const ZowError = @import("../util/error.zig").ZowError;

pub const ConflictType = enum {
    target_exists,
    target_is_different_link,
    target_is_file_not_dir,
    target_is_dir_not_file,
    link_not_owned,
    absolute_link_in_package,
};

pub const Conflict = struct {
    type: ConflictType,
    path: []const u8,
    message: []const u8,

    pub fn deinit(self: *Conflict, allocator: std.mem.Allocator) void {
        allocator.free(self.path);
        allocator.free(self.message);
    }
};

pub const ConflictList = struct {
    allocator: std.mem.Allocator,
    conflicts: std.ArrayList(Conflict),

    pub fn init(allocator: std.mem.Allocator) ConflictList {
        return .{
            .allocator = allocator,
            .conflicts = .empty,
        };
    }

    pub fn deinit(self: *ConflictList) void {
        for (self.conflicts.items) |*conflict| {
            conflict.deinit(self.allocator);
        }
        self.conflicts.deinit(self.allocator);
    }

    pub fn add(
        self: *ConflictList,
        conflict_type: ConflictType,
        path: []const u8,
        message: []const u8,
    ) !void {
        const path_copy = try self.allocator.dupe(u8, path);
        errdefer self.allocator.free(path_copy);
        const message_copy = try self.allocator.dupe(u8, message);
        errdefer self.allocator.free(message_copy);

        try self.conflicts.append(self.allocator, .{
            .type = conflict_type,
            .path = path_copy,
            .message = message_copy,
        });
    }

    pub fn addTargetExists(self: *ConflictList, path: []const u8, existing: []const u8) !void {
        const msg = try std.fmt.allocPrint(
            self.allocator,
            "target exists and is not a symlink: {s}",
            .{existing},
        );
        defer self.allocator.free(msg);
        try self.add(.target_exists, path, msg);
    }

    pub fn addDifferentLink(self: *ConflictList, path: []const u8, current: []const u8, wanted: []const u8) !void {
        const msg = try std.fmt.allocPrint(
            self.allocator,
            "existing link points to {s}, want {s}",
            .{ current, wanted },
        );
        defer self.allocator.free(msg);
        try self.add(.target_is_different_link, path, msg);
    }

    pub fn addTypeMismatch(self: *ConflictList, path: []const u8, is_file: bool) !void {
        const msg = if (is_file)
            "cannot stow directory over file"
        else
            "cannot stow file over directory";
        try self.add(if (is_file) .target_is_file_not_dir else .target_is_dir_not_file, path, msg);
    }

    pub fn addNotOwned(self: *ConflictList, path: []const u8, target: []const u8) !void {
        const msg = try std.fmt.allocPrint(
            self.allocator,
            "link not owned by stow: points to {s}",
            .{target},
        );
        defer self.allocator.free(msg);
        try self.add(.link_not_owned, path, msg);
    }

    pub fn addAbsoluteLink(self: *ConflictList, path: []const u8) !void {
        try self.add(.absolute_link_in_package, path, "absolute symlinks cannot be managed by stow");
    }

    pub fn hasConflicts(self: *const ConflictList) bool {
        return self.conflicts.items.len > 0;
    }

    pub fn print(self: *const ConflictList) void {
        if (!self.hasConflicts()) return;

        std.debug.print("\nConflicts detected:\n", .{});
        for (self.conflicts.items) |conflict| {
            std.debug.print("  {s}: {s}\n", .{ conflict.path, conflict.message });
        }
        std.debug.print("\nOperation aborted due to conflicts.\n", .{});
    }
};

test "conflict list operations" {
    const allocator = std.testing.allocator;

    var conflicts = ConflictList.init(allocator);
    defer conflicts.deinit();

    try std.testing.expect(!conflicts.hasConflicts());

    try conflicts.addTargetExists("bin/foo", "/usr/bin/foo");
    try std.testing.expect(conflicts.hasConflicts());
    try std.testing.expectEqual(@as(usize, 1), conflicts.conflicts.items.len);

    try conflicts.addDifferentLink("bin/bar", "old_target", "new_target");
    try std.testing.expectEqual(@as(usize, 2), conflicts.conflicts.items.len);

    try std.testing.expectEqual(ConflictType.target_exists, conflicts.conflicts.items[0].type);
    try std.testing.expectEqualStrings("bin/foo", conflicts.conflicts.items[0].path);
}

test "conflict message formatting" {
    const allocator = std.testing.allocator;

    var conflicts = ConflictList.init(allocator);
    defer conflicts.deinit();

    try conflicts.addTypeMismatch("test/path", true);
    try std.testing.expect(std.mem.indexOf(u8, conflicts.conflicts.items[0].message, "cannot stow directory over file") != null);

    try conflicts.addAbsoluteLink("abs/link");
    try std.testing.expect(std.mem.indexOf(u8, conflicts.conflicts.items[1].message, "absolute symlinks") != null);
}
