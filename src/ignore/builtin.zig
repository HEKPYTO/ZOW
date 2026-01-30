const std = @import("std");

pub const patterns = [_][]const u8{
    "*.~*~",
    "*~",
    "#*#",
    ".#*",
    ",*",
    "*.dpkg-old",
    "*.dpkg-new",
    "*.dpkg-tmp",
    "*.dpkg-dist",
    "*.dpkg-save",
    ".nfs*",
    "RCS",
    "CVS",
    ".svn",
    ".git",
    ".hg",
    ".bzr",
    "_darcs",
    ".arch-ids",
    "{arch}",
    ".DS_Store",
    "._*",
    "Thumbs.db",
    "desktop.ini",
    ".nonstow",
    ".stow",
    ".stow-local-ignore",
    ".stow-global-ignore",
    ".stow-rename",
    "*.swp",
    "*.swo",
    "*.swn",
    "*.swx",
    ".*.lock",
};

pub fn isBuiltinIgnored(name: []const u8) bool {
    for (patterns) |pattern| {
        if (matchWildcard(pattern, name)) {
            return true;
        }
    }
    return false;
}

fn matchWildcard(pattern: []const u8, text: []const u8) bool {
    var p: usize = 0;
    var t: usize = 0;
    var star: ?usize = null;
    var star_match: usize = 0;

    while (t < text.len) {
        if (p < pattern.len and (pattern[p] == text[t] or pattern[p] == '?')) {
            p += 1;
            t += 1;
        } else if (p < pattern.len and pattern[p] == '*') {
            star = p;
            star_match = t;
            p += 1;
        } else if (star) |s| {
            p = s + 1;
            star_match += 1;
            t = star_match;
        } else {
            return false;
        }
    }

    while (p < pattern.len and pattern[p] == '*') : (p += 1) {}

    return p == pattern.len;
}

test "builtin ignore patterns" {
    try std.testing.expect(isBuiltinIgnored(".git"));
    try std.testing.expect(isBuiltinIgnored(".svn"));
    try std.testing.expect(isBuiltinIgnored(".DS_Store"));
    try std.testing.expect(isBuiltinIgnored("file.swp"));
    try std.testing.expect(isBuiltinIgnored("file~"));
    try std.testing.expect(isBuiltinIgnored(".stow"));
    try std.testing.expect(isBuiltinIgnored("._hidden"));
    try std.testing.expect(!isBuiltinIgnored("normal.txt"));
    try std.testing.expect(!isBuiltinIgnored("README.md"));
}
