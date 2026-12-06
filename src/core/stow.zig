const std = @import("std");
const Options = @import("../config/options.zig").Options;
const Action = @import("../config/options.zig").Action;
const PackageAction = @import("../config/options.zig").PackageAction;
const ConflictList = @import("conflict.zig").ConflictList;
const TaskQueue = @import("task.zig").TaskQueue;
const PatternList = @import("../ignore/patterns.zig").PatternList;
const builtin_ignore = @import("../ignore/builtin.zig");
const path_util = @import("../fs/path.zig");
const symlink_util = @import("../fs/symlink.zig");
const operations = @import("../fs/operations.zig");
const ownership = @import("ownership.zig");
const tree = @import("tree.zig");
const debug_mod = @import("../util/debug.zig");
const ZowError = @import("../util/error.zig").ZowError;

pub const StowEngine = struct {
    allocator: std.mem.Allocator,
    options: *const Options,
    conflicts: ConflictList,
    tasks: TaskQueue,
    ignore_patterns: PatternList,
    defer_patterns: PatternList,
    override_patterns: PatternList,
    debug_ctx: debug_mod.DebugContext,
    stow_dir_path: []const u8,
    target_dir_path: []const u8,
    force_traverse: bool,
    fold_candidates: std.ArrayList([]const u8),

    pub fn init(allocator: std.mem.Allocator, io: std.Io, options: *const Options) !StowEngine {
        var self = StowEngine{
            .allocator = allocator,
            .force_traverse = false,
            .fold_candidates = std.ArrayList([]const u8).empty,
            .options = options,
            .conflicts = ConflictList.init(allocator),
            .tasks = undefined,
            .ignore_patterns = PatternList.init(allocator),
            .defer_patterns = PatternList.init(allocator),
            .override_patterns = PatternList.init(allocator),
            .debug_ctx = debug_mod.DebugContext.init(options.verbosity),
            .stow_dir_path = undefined,
            .target_dir_path = undefined,
        };

        self.tasks = TaskQueue.init(allocator, &self.debug_ctx);

        const stow_dir = try options.getStowDir(io);
        defer if (options.stow_dir == null) allocator.free(stow_dir);
        self.stow_dir_path = try allocator.dupe(u8, stow_dir);
        errdefer allocator.free(self.stow_dir_path);

        const target_dir = try options.getTargetDir(io);
        defer if (options.target_dir == null) allocator.free(target_dir);
        self.target_dir_path = try allocator.dupe(u8, target_dir);
        errdefer allocator.free(self.target_dir_path);

        for (options.ignore_patterns.items) |pattern| {
            try self.ignore_patterns.add(pattern);
        }
        for (options.defer_patterns.items) |pattern| {
            try self.defer_patterns.add(pattern);
        }
        for (options.override_patterns.items) |pattern| {
            try self.override_patterns.add(pattern);
        }

        return self;
    }

    pub fn deinit(self: *StowEngine) void {
        self.conflicts.deinit();
        self.tasks.deinit();
        self.ignore_patterns.deinit();
        self.defer_patterns.deinit();
        self.override_patterns.deinit();
        for (self.fold_candidates.items) |path| {
            self.allocator.free(path);
        }
        self.fold_candidates.deinit(self.allocator);
        self.allocator.free(self.stow_dir_path);
        self.allocator.free(self.target_dir_path);
    }

    pub fn execute(self: *StowEngine, io: std.Io) !void {
        var stow_dir = try std.Io.Dir.openDir(std.Io.Dir.cwd(), io, self.stow_dir_path, .{});
        defer stow_dir.close(io);

        var target_dir = try std.Io.Dir.openDir(std.Io.Dir.cwd(), io, self.target_dir_path, .{});
        defer target_dir.close(io);

        for (self.options.packages.items) |pkg_action| {
            try self.processPackage(io, stow_dir, target_dir, pkg_action);
        }

        if (self.conflicts.hasConflicts()) {
            self.conflicts.print();
            return ZowError.ConflictDetected;
        }

        try self.tasks.execute(io, self.options.simulate);
        self.tasks.clear();

        if (self.fold_candidates.items.len > 0) {
            try self.processFoldCandidates(io);
            try self.tasks.execute(io, self.options.simulate);
            self.tasks.clear();
        }
    }

    fn processPackage(
        self: *StowEngine,
        io: std.Io,
        stow_dir: std.Io.Dir,
        target_dir: std.Io.Dir,
        pkg_action: PackageAction,
    ) !void {
        self.debug_ctx.logTrace("Processing package: {s} ({s})", .{ pkg_action.name, @tagName(pkg_action.action) });

        switch (pkg_action.action) {
            .stow => try self.stowPackage(io, stow_dir, target_dir, pkg_action.name),
            .unstow => {
                try self.unstowPackage(io, stow_dir, target_dir, pkg_action.name);
            },
            .restow => {
                for (self.fold_candidates.items) |path| {
                    self.allocator.free(path);
                }
                self.fold_candidates.clearRetainingCapacity();

                try self.unstowPackage(io, stow_dir, target_dir, pkg_action.name);
                if (!self.conflicts.hasConflicts()) {
                    try self.tasks.execute(io, self.options.simulate);
                    self.tasks.clear();

                    self.force_traverse = true;
                    defer self.force_traverse = false;
                    try self.stowPackage(io, stow_dir, target_dir, pkg_action.name);
                }
            },
        }
    }

    fn stowPackage(
        self: *StowEngine,
        io: std.Io,
        stow_dir: std.Io.Dir,
        target_dir: std.Io.Dir,
        package_name: []const u8,
    ) !void {
        var pkg_dir = std.Io.Dir.openDir(stow_dir, io, package_name, .{ .iterate = true }) catch |err| switch (err) {
            error.FileNotFound => return ZowError.FileNotFound,
            else => return err,
        };
        defer pkg_dir.close(io);

        try self.stowContents(io, stow_dir, target_dir, pkg_dir, package_name, "");
    }

    fn stowContents(
        self: *StowEngine,
        io: std.Io,
        stow_dir: std.Io.Dir,
        target_dir: std.Io.Dir,
        pkg_dir: std.Io.Dir,
        package_name: []const u8,
        rel_path: []const u8,
    ) anyerror!void {
        var it = std.Io.Dir.iterate(pkg_dir);
        while (try it.next(io)) |entry| {
            if (self.shouldIgnore(entry.name)) continue;

            const pkg_path = if (rel_path.len > 0)
                try std.fs.path.join(self.allocator, &[_][]const u8{ rel_path, entry.name })
            else
                try self.allocator.dupe(u8, entry.name);
            defer self.allocator.free(pkg_path);

            try self.stowNode(io, stow_dir, target_dir, pkg_dir, package_name, pkg_path, entry.name);
        }
    }

    fn stowNode(
        self: *StowEngine,
        io: std.Io,
        stow_dir: std.Io.Dir,
        target_dir: std.Io.Dir,
        pkg_dir: std.Io.Dir,
        package_name: []const u8,
        pkg_path: []const u8,
        node_name: []const u8,
    ) anyerror!void {
        self.debug_ctx.logTrace("stow_node: {s}", .{pkg_path});

        const pkg_is_dir = operations.isDirectory(io, pkg_dir, node_name);
        if (pkg_is_dir) {
            var check_dir = try std.Io.Dir.openDir(pkg_dir, io, node_name, .{ .iterate = true });
            defer check_dir.close(io);
            var it = std.Io.Dir.iterate(check_dir);
            const first = try it.next(io);
            if (first == null) {
                self.debug_ctx.logException("skipping empty directory: {s}", .{pkg_path});
                return;
            }
        }

        const target_exists = operations.exists(io, target_dir, node_name);

        if (!target_exists) {
            if ((self.force_traverse or self.options.no_folding) and pkg_is_dir) {
                const target_full = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir_path, pkg_path });
                defer self.allocator.free(target_full);

                try self.tasks.addCreateDir(target_full);

                var sub_pkg_dir = try std.Io.Dir.openDir(pkg_dir, io, node_name, .{ .iterate = true });
                defer sub_pkg_dir.close(io);

                std.Io.Dir.createDirPath(std.Io.Dir.cwd(), io, target_full) catch {};
                var sub_target_dir = try std.Io.Dir.openDir(std.Io.Dir.cwd(), io, target_full, .{});
                defer sub_target_dir.close(io);

                try self.stowContents(io, stow_dir, sub_target_dir, sub_pkg_dir, package_name, pkg_path);
                return;
            }

            const link_dest = try self.calculateLinkTarget(pkg_path, package_name);
            defer self.allocator.free(link_dest);

            const target_full = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir_path, pkg_path });
            defer self.allocator.free(target_full);

            try self.tasks.addCreateLink(link_dest, target_full);
            return;
        }

        const target_type = try operations.getFileType(io, target_dir, node_name);

        if (target_type == .symlink) {
            try self.handleExistingLink(io, stow_dir, target_dir, pkg_dir, package_name, pkg_path, node_name);
        } else if (target_type == .directory) {
            if (!pkg_is_dir) {
                try self.conflicts.addTypeMismatch(pkg_path, false);
                return;
            }

            var sub_pkg_dir = try std.Io.Dir.openDir(pkg_dir, io, node_name, .{ .iterate = true });
            defer sub_pkg_dir.close(io);

            var sub_target_dir = try std.Io.Dir.openDir(target_dir, io, node_name, .{});
            defer sub_target_dir.close(io);

            try self.stowContents(io, stow_dir, sub_target_dir, sub_pkg_dir, package_name, pkg_path);
        } else {
            try self.conflicts.addTargetExists(pkg_path, pkg_path);
        }
    }

    fn handleExistingLink(
        self: *StowEngine,
        io: std.Io,
        stow_dir: std.Io.Dir,
        target_dir: std.Io.Dir,
        pkg_dir: std.Io.Dir,
        package_name: []const u8,
        pkg_path: []const u8,
        node_name: []const u8,
    ) !void {
        const owned = try ownership.linkOwnedByPackage(
            self.allocator,
            io,
            target_dir,
            node_name,
            self.stow_dir_path,
            package_name,
        );

        if (owned) {
            self.debug_ctx.logException("already stowed: {s}", .{pkg_path});
            return;
        }

        const owned_by_stow = try ownership.linkOwnedByStow(
            self.allocator,
            io,
            target_dir,
            node_name,
            self.stow_dir_path,
        );

        if (owned_by_stow) {
            try self.unfoldAndStow(io, stow_dir, target_dir, pkg_dir, package_name, pkg_path, node_name);
        } else {
            const link_target = try symlink_util.readLink(self.allocator, io, target_dir, node_name);
            defer self.allocator.free(link_target);
            try self.conflicts.addNotOwned(pkg_path, link_target);
        }
    }

    fn unfoldAndStow(
        self: *StowEngine,
        io: std.Io,
        stow_dir: std.Io.Dir,
        target_dir: std.Io.Dir,
        pkg_dir: std.Io.Dir,
        package_name: []const u8,
        pkg_path: []const u8,
        node_name: []const u8,
    ) !void {
        const old_pkg_name = try ownership.getPackageFromLink(
            self.allocator,
            io,
            target_dir,
            node_name,
            self.stow_dir_path,
        );
        defer if (old_pkg_name) |p| self.allocator.free(p);

        const target_full = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir_path, pkg_path });
        defer self.allocator.free(target_full);

        if (!self.options.simulate) {
            self.debug_ctx.logOperation(.unlink, target_full);
            try symlink_util.removeSymlink(io, target_full);

            const parent_path = path_util.dirname(target_full);
            var parent_dir = try std.Io.Dir.openDir(std.Io.Dir.cwd(), io, parent_path, .{});
            defer parent_dir.close(io);
            const basename = std.fs.path.basename(target_full);
            try operations.createDirectory(io, parent_dir, basename, &self.debug_ctx);
        }

        var sub_target_dir = try std.Io.Dir.openDir(std.Io.Dir.cwd(), io, target_full, .{});
        defer sub_target_dir.close(io);

        const old_force_traverse = self.force_traverse;
        self.force_traverse = true;
        defer self.force_traverse = old_force_traverse;

        if (old_pkg_name) |old_pkg| {
            var old_pkg_dir = std.Io.Dir.openDir(stow_dir, io, old_pkg, .{}) catch |err| {
                self.debug_ctx.logException("cannot open old package {s}: {}", .{ old_pkg, err });
                return;
            };
            defer old_pkg_dir.close(io);

            var old_sub_dir = std.Io.Dir.openDir(old_pkg_dir, io, node_name, .{ .iterate = true }) catch |err| {
                self.debug_ctx.logException("cannot open old package subdir: {}", .{err});
                return;
            };
            defer old_sub_dir.close(io);

            try self.stowContents(io, stow_dir, sub_target_dir, old_sub_dir, old_pkg, pkg_path);
            try self.tasks.execute(io, self.options.simulate);
            self.tasks.clear();
        }

        var sub_pkg_dir = try std.Io.Dir.openDir(pkg_dir, io, node_name, .{ .iterate = true });
        defer sub_pkg_dir.close(io);

        try self.stowContents(io, stow_dir, sub_target_dir, sub_pkg_dir, package_name, pkg_path);
    }

    fn unstowPackage(
        self: *StowEngine,
        io: std.Io,
        stow_dir: std.Io.Dir,
        target_dir: std.Io.Dir,
        package_name: []const u8,
    ) !void {
        var pkg_dir = std.Io.Dir.openDir(stow_dir, io, package_name, .{ .iterate = true }) catch |err| switch (err) {
            error.FileNotFound => return ZowError.FileNotFound,
            else => return err,
        };
        defer pkg_dir.close(io);

        try self.unstowContents(io, stow_dir, target_dir, pkg_dir, package_name, "");
    }

    fn unstowContents(
        self: *StowEngine,
        io: std.Io,
        stow_dir: std.Io.Dir,
        target_dir: std.Io.Dir,
        pkg_dir: std.Io.Dir,
        package_name: []const u8,
        rel_path: []const u8,
    ) anyerror!void {
        var it = std.Io.Dir.iterate(pkg_dir);
        while (try it.next(io)) |entry| {
            if (self.shouldIgnore(entry.name)) continue;

            const pkg_path = if (rel_path.len > 0)
                try std.fs.path.join(self.allocator, &[_][]const u8{ rel_path, entry.name })
            else
                try self.allocator.dupe(u8, entry.name);
            defer self.allocator.free(pkg_path);

            try self.unstowNode(io, stow_dir, target_dir, pkg_dir, package_name, pkg_path, entry.name);
        }

        if (rel_path.len > 0 and !self.options.no_folding) {
            const path_copy = try self.allocator.dupe(u8, rel_path);
            try self.fold_candidates.append(self.allocator, path_copy);
        }
    }

    fn unstowNode(
        self: *StowEngine,
        io: std.Io,
        stow_dir: std.Io.Dir,
        target_dir: std.Io.Dir,
        pkg_dir: std.Io.Dir,
        package_name: []const u8,
        pkg_path: []const u8,
        node_name: []const u8,
    ) anyerror!void {
        self.debug_ctx.logTrace("unstow_node: {s}", .{pkg_path});

        const target_exists = operations.exists(io, target_dir, node_name);
        if (!target_exists) {
            self.debug_ctx.logException("not stowed: {s}", .{pkg_path});
            return;
        }

        const target_type = try operations.getFileType(io, target_dir, node_name);

        if (target_type == .symlink) {
            const owned = try ownership.linkOwnedByPackage(
                self.allocator,
                io,
                target_dir,
                node_name,
                self.stow_dir_path,
                package_name,
            );

            if (owned) {
                const target_full = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir_path, pkg_path });
                defer self.allocator.free(target_full);
                try self.tasks.addRemoveLink(target_full);
            } else {
                self.debug_ctx.logException("not owned by package: {s}", .{pkg_path});
            }
        } else if (target_type == .directory) {
            const pkg_is_dir = operations.isDirectory(io, pkg_dir, node_name);
            if (!pkg_is_dir) {
                try self.conflicts.addTypeMismatch(pkg_path, false);
                return;
            }

            var sub_pkg_dir = try std.Io.Dir.openDir(pkg_dir, io, node_name, .{ .iterate = true });
            defer sub_pkg_dir.close(io);

            var sub_target_dir = try std.Io.Dir.openDir(target_dir, io, node_name, .{});
            defer sub_target_dir.close(io);

            try self.unstowContents(io, stow_dir, sub_target_dir, sub_pkg_dir, package_name, pkg_path);

            const is_empty = try operations.isEmpty(io, target_dir, node_name);
            if (is_empty) {
                const target_full = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir_path, pkg_path });
                defer self.allocator.free(target_full);
                try self.tasks.addRemoveDir(target_full);
            }
        }
    }

    fn attemptFold(self: *StowEngine, io: std.Io, target_dir: std.Io.Dir, dir_path: []const u8) !void {
        const can_fold = try tree.canFold(
            self.allocator,
            io,
            target_dir,
            dir_path,
            self.stow_dir_path,
            self.options.no_folding,
        );

        if (can_fold) {
            var result = try tree.isFoldable(self.allocator, io, target_dir, dir_path, self.stow_dir_path);
            defer result.deinit(self.allocator);

            if (result.foldable and result.target != null) {
                const target_full = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir_path, dir_path });
                defer self.allocator.free(target_full);

                var dir_to_fold = try std.Io.Dir.openDir(target_dir, io, dir_path, .{ .iterate = true });
                defer dir_to_fold.close(io);

                var it = std.Io.Dir.iterate(dir_to_fold);
                while (try it.next(io)) |entry| {
                    const entry_full = try std.fs.path.join(self.allocator, &[_][]const u8{ target_full, entry.name });
                    defer self.allocator.free(entry_full);
                    try self.tasks.addRemoveLink(entry_full);
                }

                try self.tasks.addRemoveDir(target_full);

                const adjusted_target = if (std.mem.startsWith(u8, result.target.?, "../"))
                    result.target.?[3..]
                else
                    result.target.?;

                try self.tasks.addCreateLink(adjusted_target, target_full);
            }
        }
    }

    fn calculateLinkTarget(self: *StowEngine, target_path: []const u8, package_name: []const u8) ![]const u8 {
        const pkg_file = try std.fs.path.join(self.allocator, &[_][]const u8{ package_name, target_path });
        defer self.allocator.free(pkg_file);

        const full_pkg_path = try std.fs.path.join(self.allocator, &[_][]const u8{ self.stow_dir_path, pkg_file });
        defer self.allocator.free(full_pkg_path);

        const full_target = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir_path, target_path });
        defer self.allocator.free(full_target);

        const target_parent = path_util.dirname(full_target);

        return path_util.relative(self.allocator, target_parent, full_pkg_path);
    }

    fn processFoldCandidates(self: *StowEngine, io: std.Io) !void {
        var target_cwd = try std.Io.Dir.openDir(std.Io.Dir.cwd(), io, self.target_dir_path, .{});
        defer target_cwd.close(io);

        for (self.fold_candidates.items) |dir_path| {
            try self.attemptFold(io, target_cwd, dir_path);
        }

        for (self.fold_candidates.items) |path| {
            self.allocator.free(path);
        }
        self.fold_candidates.clearRetainingCapacity();
    }

    fn shouldIgnore(self: *const StowEngine, name: []const u8) bool {
        if (self.override_patterns.matches(name)) return false;
        return self.ignore_patterns.matches(name) or
            self.defer_patterns.matches(name) or
            builtin_ignore.isBuiltinIgnored(name);
    }
};

test "stow engine initialization" {
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const allocator = std.testing.allocator;

    var options = Options.init(allocator);
    defer options.deinit();

    var engine = try StowEngine.init(allocator, io, &options);
    defer engine.deinit();

    try std.testing.expect(!engine.conflicts.hasConflicts());
    try std.testing.expect(engine.tasks.isEmpty());
}
