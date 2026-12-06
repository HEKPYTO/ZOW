const std = @import("std");
const zow = @import("zow");

pub const TestEnv = struct {
    allocator: std.mem.Allocator,
    tmp_dir: std.testing.TmpDir,
    stow_dir: []const u8,
    target_dir: []const u8,

    pub fn init(allocator: std.mem.Allocator, io: std.Io) !TestEnv {
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();

        try std.Io.Dir.createDir(tmp.dir, io, "stow", .default_dir);
        try std.Io.Dir.createDir(tmp.dir, io, "target", .default_dir);

        const stow_path = try zow.realpathAlloc(allocator, io, tmp.dir, "stow");
        errdefer allocator.free(stow_path);
        const target_path = try zow.realpathAlloc(allocator, io, tmp.dir, "target");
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

    pub fn createPackage(self: *TestEnv, io: std.Io, name: []const u8, files: []const []const u8) !void {
        const pkg_path = try std.fs.path.join(self.allocator, &[_][]const u8{ "stow", name });
        defer self.allocator.free(pkg_path);

        try std.Io.Dir.createDirPath(self.tmp_dir.dir, io, pkg_path);

        for (files) |file| {
            const full_path = try std.fs.path.join(self.allocator, &[_][]const u8{ pkg_path, file });
            defer self.allocator.free(full_path);

            const dir_path = std.fs.path.dirname(full_path);
            if (dir_path) |dir| {
                try std.Io.Dir.createDirPath(self.tmp_dir.dir, io, dir);
            }

            var f = try std.Io.Dir.createFile(self.tmp_dir.dir, io, full_path, .{});
            defer f.close(io);
            try std.Io.File.writeStreamingAll(f, io, "test content\n");
        }
    }

    pub fn symlinkExists(self: *TestEnv, io: std.Io, path: []const u8) !bool {
        const full_path = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir, path });
        defer self.allocator.free(full_path);

        var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        _ = std.Io.Dir.readLinkAbsolute(io, full_path, &buf) catch |err| {
            if (err == error.FileNotFound) return false;
            _ = std.Io.Dir.statFile(std.Io.Dir.cwd(), io, full_path, .{}) catch |stat_err| {
                if (stat_err == error.FileNotFound) return false;
                if (stat_err == error.IsDir) return true;
                var dir = std.Io.Dir.openDir(std.Io.Dir.cwd(), io, full_path, .{}) catch return false;
                dir.close(io);
                return true;
            };
            return true;
        };
        return true;
    }

    pub fn fileExists(self: *TestEnv, io: std.Io, path: []const u8) !bool {
        const full_path = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir, path });
        defer self.allocator.free(full_path);

        std.Io.Dir.accessAbsolute(io, full_path, .{}) catch return false;
        return true;
    }

    pub fn dirExists(self: *TestEnv, io: std.Io, path: []const u8) !bool {
        const full_path = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir, path });
        defer self.allocator.free(full_path);

        var dir = std.Io.Dir.openDir(std.Io.Dir.cwd(), io, full_path, .{}) catch return false;
        dir.close(io);
        return true;
    }

    pub fn readLink(self: *TestEnv, io: std.Io, path: []const u8) ![]const u8 {
        const full_path = try std.fs.path.join(self.allocator, &[_][]const u8{ self.target_dir, path });
        defer self.allocator.free(full_path);

        var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const link_target = try std.Io.Dir.readLinkAbsolute(io, full_path, &buf);
        return self.allocator.dupe(u8, link_target);
    }
};

pub fn expectSymlinkExists(env: *TestEnv, io: std.Io, path: []const u8) !void {
    const exists = try env.symlinkExists(io, path);
    if (!exists) {
        std.debug.print("Expected symlink to exist: {s}\n", .{path});
        return error.TestExpectedEqual;
    }
}

pub fn expectSymlinkNotExists(env: *TestEnv, io: std.Io, path: []const u8) !void {
    const exists = try env.symlinkExists(io, path);
    if (exists) {
        std.debug.print("Expected symlink to NOT exist: {s}\n", .{path});
        return error.TestExpectedEqual;
    }
}

pub fn expectFileExists(env: *TestEnv, io: std.Io, path: []const u8) !void {
    const exists = try env.fileExists(io, path);
    if (!exists) {
        std.debug.print("Expected file to exist: {s}\n", .{path});
        return error.TestExpectedEqual;
    }
}

pub fn expectDirExists(env: *TestEnv, io: std.Io, path: []const u8) !void {
    const exists = try env.dirExists(io, path);
    if (!exists) {
        std.debug.print("Expected directory to exist: {s}\n", .{path});
        return error.TestExpectedEqual;
    }
}
