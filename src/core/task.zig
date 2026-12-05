const std = @import("std");
const debug_mod = @import("../util/debug.zig");
const symlink_util = @import("../fs/symlink.zig");
const operations = @import("../fs/operations.zig");

pub const TaskType = enum {
    create_link,
    remove_link,
    create_dir,
    remove_dir,
    move_file,
};

pub const Task = struct {
    type: TaskType,
    source: ?[]const u8,
    target: []const u8,

    pub fn deinit(self: *Task, allocator: std.mem.Allocator) void {
        if (self.source) |s| allocator.free(s);
        allocator.free(self.target);
    }
};

pub const TaskQueue = struct {
    allocator: std.mem.Allocator,
    tasks: std.ArrayList(Task),
    debug_ctx: ?*debug_mod.DebugContext,

    pub fn init(allocator: std.mem.Allocator, debug_ctx: ?*debug_mod.DebugContext) TaskQueue {
        return .{
            .allocator = allocator,
            .tasks = .empty,
            .debug_ctx = debug_ctx,
        };
    }

    pub fn deinit(self: *TaskQueue) void {
        for (self.tasks.items) |*task| {
            task.deinit(self.allocator);
        }
        self.tasks.deinit(self.allocator);
    }

    pub fn addCreateLink(self: *TaskQueue, source: []const u8, target: []const u8) !void {
        const source_copy = try self.allocator.dupe(u8, source);
        const target_copy = try self.allocator.dupe(u8, target);
        try self.tasks.append(self.allocator, .{
            .type = .create_link,
            .source = source_copy,
            .target = target_copy,
        });
    }

    pub fn addRemoveLink(self: *TaskQueue, target: []const u8) !void {
        const target_copy = try self.allocator.dupe(u8, target);
        try self.tasks.append(self.allocator, .{
            .type = .remove_link,
            .source = null,
            .target = target_copy,
        });
    }

    pub fn addCreateDir(self: *TaskQueue, target: []const u8) !void {
        const target_copy = try self.allocator.dupe(u8, target);
        try self.tasks.append(self.allocator, .{
            .type = .create_dir,
            .source = null,
            .target = target_copy,
        });
    }

    pub fn addRemoveDir(self: *TaskQueue, target: []const u8) !void {
        const target_copy = try self.allocator.dupe(u8, target);
        try self.tasks.append(self.allocator, .{
            .type = .remove_dir,
            .source = null,
            .target = target_copy,
        });
    }

    pub fn addMoveFile(self: *TaskQueue, source: []const u8, target: []const u8) !void {
        const source_copy = try self.allocator.dupe(u8, source);
        const target_copy = try self.allocator.dupe(u8, target);
        try self.tasks.append(self.allocator, .{
            .type = .move_file,
            .source = source_copy,
            .target = target_copy,
        });
    }

    pub fn execute(self: *TaskQueue, io: std.Io, simulate: bool) !void {
        for (self.tasks.items) |*task| {
            if (simulate) {
                try self.printTask(task);
                continue;
            }

            try self.executeTask(io, task);
        }
    }

    fn executeTask(self: *TaskQueue, io: std.Io, task: *Task) !void {
        switch (task.type) {
            .create_link => {
                if (task.source) |source| {
                    if (self.debug_ctx) |ctx| {
                        ctx.logOperation(.link, task.target);
                    }
                    try symlink_util.createSymlink(io, source, task.target);
                }
            },
            .remove_link => {
                if (self.debug_ctx) |ctx| {
                    ctx.logOperation(.unlink, task.target);
                }
                try symlink_util.removeSymlink(io, task.target);
            },
            .create_dir => {
                const cwd = std.Io.Dir.cwd();
                const parent = std.fs.path.dirname(task.target) orelse ".";
                var parent_dir = try std.Io.Dir.openDir(cwd, io, parent, .{});
                defer parent_dir.close(io);
                const name = std.fs.path.basename(task.target);
                try operations.createDirectory(io, parent_dir, name, self.debug_ctx);
            },
            .remove_dir => {
                const cwd = std.Io.Dir.cwd();
                const parent = std.fs.path.dirname(task.target) orelse ".";
                var parent_dir = try std.Io.Dir.openDir(cwd, io, parent, .{});
                defer parent_dir.close(io);
                const name = std.fs.path.basename(task.target);
                try operations.removeDirectory(io, parent_dir, name, self.debug_ctx);
            },
            .move_file => {
                if (task.source) |source| {
                    const cwd = std.Io.Dir.cwd();
                    try operations.moveFile(io, cwd, source, task.target, self.debug_ctx);
                }
            },
        }
    }

    fn printTask(self: *TaskQueue, task: *Task) !void {
        _ = self;
        switch (task.type) {
            .create_link => {
                if (task.source) |source| {
                    std.debug.print("LINK {s} -> {s}\n", .{ task.target, source });
                }
            },
            .remove_link => {
                std.debug.print("UNLINK {s}\n", .{task.target});
            },
            .create_dir => {
                std.debug.print("MKDIR {s}\n", .{task.target});
            },
            .remove_dir => {
                std.debug.print("RMDIR {s}\n", .{task.target});
            },
            .move_file => {
                if (task.source) |source| {
                    std.debug.print("MV {s} -> {s}\n", .{ source, task.target });
                }
            },
        }
    }

    pub fn isEmpty(self: *const TaskQueue) bool {
        return self.tasks.items.len == 0;
    }

    pub fn clear(self: *TaskQueue) void {
        for (self.tasks.items) |*task| {
            task.deinit(self.allocator);
        }
        self.tasks.clearRetainingCapacity();
    }
};

test "task queue operations" {
    const allocator = std.testing.allocator;

    var queue = TaskQueue.init(allocator, null);
    defer queue.deinit();

    try queue.addCreateLink("source", "target");
    try queue.addRemoveLink("link");
    try queue.addCreateDir("dir");

    try std.testing.expectEqual(@as(usize, 3), queue.tasks.items.len);
    try std.testing.expect(!queue.isEmpty());

    try std.testing.expectEqual(TaskType.create_link, queue.tasks.items[0].type);
    try std.testing.expectEqual(TaskType.remove_link, queue.tasks.items[1].type);
    try std.testing.expectEqual(TaskType.create_dir, queue.tasks.items[2].type);
}
