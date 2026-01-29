const std = @import("std");

pub const ZowError = error{
    InvalidPath,
    PathTooLong,
    NotADirectory,
    NotASymlink,
    SymlinkTargetNotFound,
    SymlinkPointsOutsideStow,
    CircularSymlink,
    CannotReadLink,
    CannotCreateLink,
    CannotRemoveLink,
    CannotCreateDirectory,
    CannotRemoveDirectory,
    PermissionDenied,
    FileExists,
    FileNotFound,
    NotEmpty,
    IsDirectory,
    NotSupported,
    StowDirNotFound,
    TargetDirNotFound,
    StowDirInsideTarget,
    TargetDirInsideStow,
    PackageNotFound,
    InvalidOption,
    InvalidPattern,
    ConflictDetected,
    OperationFailed,
    AbsoluteSymlink,
};

pub const AllErrors = ZowError || std.mem.Allocator.Error || std.fs.File.OpenError || std.fs.File.ReadError || std.fs.File.WriteError || std.fs.Dir.MakeError || std.fs.Dir.DeleteDirError || std.fs.Dir.DeleteFileError || std.posix.SymLinkError || std.posix.ReadLinkError || std.posix.RealPathError;

pub fn formatError(err: anyerror, writer: anytype) !void {
    const msg = switch (err) {
        error.InvalidPath => "Invalid path specified",
        error.PathTooLong => "Path exceeds maximum length",
        error.NotADirectory => "Expected directory, found file",
        error.NotASymlink => "Expected symbolic link",
        error.SymlinkTargetNotFound => "Symbolic link points to non-existent target",
        error.SymlinkPointsOutsideStow => "Symbolic link points outside stow directory",
        error.CircularSymlink => "Circular symbolic link detected",
        error.CannotReadLink => "Cannot read symbolic link",
        error.CannotCreateLink => "Cannot create symbolic link",
        error.CannotRemoveLink => "Cannot remove symbolic link",
        error.CannotCreateDirectory => "Cannot create directory",
        error.CannotRemoveDirectory => "Cannot remove directory",
        error.PermissionDenied => "Permission denied",
        error.FileExists => "File already exists",
        error.FileNotFound => "File not found",
        error.NotEmpty => "Directory not empty",
        error.IsDirectory => "Is a directory",
        error.NotSupported => "Operation not supported on this platform",
        error.StowDirNotFound => "Stow directory not found",
        error.TargetDirNotFound => "Target directory not found",
        error.StowDirInsideTarget => "Stow directory cannot be inside target directory",
        error.TargetDirInsideStow => "Target directory cannot be inside stow directory",
        error.PackageNotFound => "Package not found",
        error.InvalidOption => "Invalid command-line option",
        error.InvalidPattern => "Invalid pattern syntax",
        error.ConflictDetected => "Conflicts detected, operation aborted",
        error.OperationFailed => "Operation failed",
        error.AbsoluteSymlink => "Absolute symbolic links cannot be managed",
        error.OutOfMemory => "Out of memory",
        error.AccessDenied => "Access denied",
        error.Unexpected => "Unexpected error occurred",
        else => @errorName(err),
    };
    try writer.writeAll(msg);
}

pub fn fatalError(err: anyerror, comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print("zow: error: ", .{});
    std.debug.print(fmt, args);
    std.debug.print(": ", .{});
    var buf: [256]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    formatError(err, fbs.writer()) catch {};
    std.debug.print("{s}\n", .{fbs.getWritten()});
    std.process.exit(1);
}

test "error formatting" {
    var buf: [256]u8 = undefined;
    var fbs = std.io.fixedBufferStream(&buf);
    const writer = fbs.writer();

    try formatError(error.InvalidPath, writer);
    try std.testing.expectEqualStrings("Invalid path specified", fbs.getWritten());

    fbs.reset();
    try formatError(error.ConflictDetected, writer);
    try std.testing.expectEqualStrings("Conflicts detected, operation aborted", fbs.getWritten());
}
