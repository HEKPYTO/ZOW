const std = @import("std");

pub const TestEnv = struct {
    allocator: std.mem.Allocator,
    tmp_dir: std.testing.TmpDir,
    stow_dir: []const u8,
    target_dir: []const u8,

    pub fn init(allocator: std.mem.Allocator) !TestEnv {
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();

        try tmp.dir.makeDir("stow");
        try tmp.dir.makeDir("target");

        const stow_path = try tmp.dir.realpathAlloc(allocator, "stow");
        errdefer allocator.free(stow_path);
        const target_path = try tmp.dir.realpathAlloc(allocator, "target");
        errdefer allocator.free(target_path);

        return .{
            .allocator = allocator,
            .tmp_dir = tmp,
            .stow_dir = stow_path,
            .target_dir = target_path,
        };
    }

    pub fn deinit(self: *TestEnv) void {
        self.allocator.free(self.stow_dir);
        self.allocator.free(self.target_dir);
        self.tmp_dir.cleanup();
    }

    pub fn createPackage(self: *TestEnv, name: []const u8, files: []const []const u8) !void {
        const pkg_path = try std.fs.path.join(self.allocator, &[_][]const u8{ "stow", name });
        defer self.allocator.free(pkg_path);

        try self.tmp_dir.dir.makePath(pkg_path);

        for (files) |file| {
            const full_path = try std.fs.path.join(self.allocator, &[_][]const u8{ pkg_path, file });
            defer self.allocator.free(full_path);

            const dir_path = std.fs.path.dirname(full_path);
            if (dir_path) |dir| {
                try self.tmp_dir.dir.makePath(dir);
            }

            var f = try self.tmp_dir.dir.createFile(full_path, .{});
            defer f.close();
            try f.writeAll("test content\n");
        }
    }

    pub fn symlinkExists(self: *TestEnv, path: []const u8) !bool {
        const full_path = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir, path });
        defer self.allocator.free(full_path);

        var buf: [std.fs.max_path_bytes]u8 = undefined;
        _ = std.fs.readLinkAbsolute(full_path, &buf) catch |err| {
            if (err == error.FileNotFound) return false;
            _ = std.fs.cwd().statFile(full_path) catch |stat_err| {
                if (stat_err == error.FileNotFound) return false;
                if (stat_err == error.IsDir) return true;
                var dir = std.fs.cwd().openDir(full_path, .{}) catch return false;
                dir.close();
                return true;
            };
            return true;
        };
        return true;
    }

    pub fn fileExists(self: *TestEnv, path: []const u8) !bool {
        const full_path = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir, path });
        defer self.allocator.free(full_path);

        std.fs.accessAbsolute(full_path, .{}) catch return false;
        return true;
    }

    pub fn dirExists(self: *TestEnv, path: []const u8) !bool {
        const full_path = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir, path });
        defer self.allocator.free(full_path);

        var dir = std.fs.cwd().openDir(full_path, .{}) catch return false;
        dir.close();
        return true;
    }

    pub fn readLink(self: *TestEnv, path: []const u8) ![]const u8 {
        const full_path = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir, path });
        defer self.allocator.free(full_path);

        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const link_target = try std.fs.readLinkAbsolute(full_path, &buf);
        return self.allocator.dupe(u8, link_target);
    }
};

pub fn expectSymlinkExists(env: *TestEnv, path: []const u8) !void {
    const exists = try env.symlinkExists(path);
    if (!exists) {
        std.debug.print("Expected symlink to exist: {s}\n", .{path});
        return error.TestExpectedEqual;
    }
}

pub fn expectSymlinkNotExists(env: *TestEnv, path: []const u8) !void {
    const exists = try env.symlinkExists(path);
    if (exists) {
        std.debug.print("Expected symlink to NOT exist: {s}\n", .{path});
        return error.TestExpectedEqual;
    }
}

pub fn expectFileExists(env: *TestEnv, path: []const u8) !void {
    const exists = try env.fileExists(path);
    if (!exists) {
        std.debug.print("Expected file to exist: {s}\n", .{path});
        return error.TestExpectedEqual;
    }
}

pub fn expectDirExists(env: *TestEnv, path: []const u8) !void {
    const exists = try env.dirExists(path);
    if (!exists) {
        std.debug.print("Expected directory to exist: {s}\n", .{path});
        return error.TestExpectedEqual;
    }
}
