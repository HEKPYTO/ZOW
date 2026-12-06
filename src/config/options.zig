const std = @import("std");
const debug = @import("../util/debug.zig");

pub const Action = enum {
    stow,
    unstow,
    restow,

    pub fn toString(self: Action) []const u8 {
        return switch (self) {
            .stow => "stow",
            .unstow => "unstow",
            .restow => "restow",
        };
    }
};

pub const PackageAction = struct {
    action: Action,
    name: []const u8,
};

pub const Options = struct {
    allocator: std.mem.Allocator,
    stow_dir: ?[]const u8 = null,
    environ_map: ?*const std.process.Environ.Map = null,
    target_dir: ?[]const u8 = null,
    verbosity: debug.VerbosityLevel = .silent,
    simulate: bool = false,
    no_folding: bool = false,
    adopt: bool = false,
    dotfiles: bool = false,
    compat: bool = false,
    paranoid: bool = false,
    ignore_patterns: std.ArrayList([]const u8),
    defer_patterns: std.ArrayList([]const u8),
    override_patterns: std.ArrayList([]const u8),
    packages: std.ArrayList(PackageAction),

    pub fn init(allocator: std.mem.Allocator) Options {
        return .{
            .allocator = allocator,
            .ignore_patterns = .empty,
            .defer_patterns = .empty,
            .override_patterns = .empty,
            .packages = .empty,
        };
    }

    pub fn deinit(self: *Options) void {
        for (self.ignore_patterns.items) |pattern| {
            self.allocator.free(pattern);
        }
        self.ignore_patterns.deinit(self.allocator);

        for (self.defer_patterns.items) |pattern| {
            self.allocator.free(pattern);
        }
        self.defer_patterns.deinit(self.allocator);

        for (self.override_patterns.items) |pattern| {
            self.allocator.free(pattern);
        }
        self.override_patterns.deinit(self.allocator);

        for (self.packages.items) |pkg| {
            self.allocator.free(pkg.name);
        }
        self.packages.deinit(self.allocator);

        if (self.stow_dir) |dir| self.allocator.free(dir);
        if (self.target_dir) |dir| self.allocator.free(dir);
    }

    pub fn addPackage(self: *Options, action: Action, name: []const u8) !void {
        const name_dupe = try self.allocator.dupe(u8, name);
        try self.packages.append(self.allocator, .{
            .action = action,
            .name = name_dupe,
        });
    }

    pub fn addIgnorePattern(self: *Options, pattern: []const u8) !void {
        const pattern_dupe = try self.allocator.dupe(u8, pattern);
        try self.ignore_patterns.append(self.allocator, pattern_dupe);
    }

    pub fn addDeferPattern(self: *Options, pattern: []const u8) !void {
        const pattern_dupe = try self.allocator.dupe(u8, pattern);
        try self.defer_patterns.append(self.allocator, pattern_dupe);
    }

    pub fn addOverridePattern(self: *Options, pattern: []const u8) !void {
        const pattern_dupe = try self.allocator.dupe(u8, pattern);
        try self.override_patterns.append(self.allocator, pattern_dupe);
    }

    pub fn setStowDir(self: *Options, dir: []const u8) !void {
        if (self.stow_dir) |old| self.allocator.free(old);
        self.stow_dir = try self.allocator.dupe(u8, dir);
    }

    pub fn setTargetDir(self: *Options, dir: []const u8) !void {
        if (self.target_dir) |old| self.allocator.free(old);
        self.target_dir = try self.allocator.dupe(u8, dir);
    }

    pub fn getStowDir(self: *const Options, io: std.Io) ![]const u8 {
        if (self.stow_dir) |dir| return dir;
        if (self.environ_map) |env_map| {
            if (env_map.get("STOW_DIR")) |dir| return try self.allocator.dupe(u8, dir);
        }
        return @import("../fs/path.zig").currentPathAlloc(self.allocator, io);
    }

    pub fn getTargetDir(self: *const Options, io: std.Io) ![]const u8 {
        if (self.target_dir) |dir| return dir;
        const stow_dir = try self.getStowDir(io);
        defer if (self.stow_dir == null) self.allocator.free(stow_dir);
        const path = @import("../fs/path.zig");
        return try self.allocator.dupe(u8, path.parent(stow_dir));
    }
};

test "options initialization" {
    const allocator = std.testing.allocator;
    var opts = Options.init(allocator);
    defer opts.deinit();

    try std.testing.expect(opts.verbosity == .silent);
    try std.testing.expect(!opts.simulate);
    try std.testing.expect(!opts.no_folding);
    try std.testing.expect(opts.packages.items.len == 0);
}

test "add packages" {
    const allocator = std.testing.allocator;
    var opts = Options.init(allocator);
    defer opts.deinit();

    try opts.addPackage(.stow, "pkg1");
    try opts.addPackage(.unstow, "pkg2");

    try std.testing.expectEqual(@as(usize, 2), opts.packages.items.len);
    try std.testing.expectEqual(Action.stow, opts.packages.items[0].action);
    try std.testing.expectEqualStrings("pkg1", opts.packages.items[0].name);
    try std.testing.expectEqual(Action.unstow, opts.packages.items[1].action);
    try std.testing.expectEqualStrings("pkg2", opts.packages.items[1].name);
}

test "add patterns" {
    const allocator = std.testing.allocator;
    var opts = Options.init(allocator);
    defer opts.deinit();

    try opts.addIgnorePattern("\\.git");
    try opts.addDeferPattern("local-.*");
    try opts.addOverridePattern("override-.*");

    try std.testing.expectEqual(@as(usize, 1), opts.ignore_patterns.items.len);
    try std.testing.expectEqual(@as(usize, 1), opts.defer_patterns.items.len);
    try std.testing.expectEqual(@as(usize, 1), opts.override_patterns.items.len);
}
