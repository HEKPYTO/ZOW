pub const patterns = [_][]const u8{
    "\\.~.+~$",
    "~$",
    "^#.*#$",
    "^\\.#",
    "^,",
    "\\.dpkg-(?:old|new|tmp|dist|save)$",
    "^\\.nfs[^/]+$",
    "^RCS$",
    "^CVS$",
    "^\\.svn$",
    "^\\.git$",
    "^\\.hg$",
    "^\\.bzr$",
    "^_darcs$",
    "^\\.arch-ids$",
    "^\\{arch\\}$",
    "^\\.DS_Store$",
    "^\\._.+$",
    "^Thumbs\\.db$",
    "^desktop\\.ini$",
    "^\\.nonstow$",
    "^\\.stow$",
    "^\\.stow-local-ignore$",
    "^\\.stow-global-ignore$",
    "^\\.stow-rename$",
    "\\.sw[opnx]$",
    "~$",
    "^#",
    "^\\.#",
    "^\\..*\\.lock$",
};

pub fn isBuiltinIgnored(name: []const u8) bool {
    for (patterns) |pattern| {
        if (matchesPattern(name, pattern)) {
            return true;
        }
    }
    return false;
}

fn matchesPattern(name: []const u8, pattern: []const u8) bool {
    _ = name;
    _ = pattern;
    return false;
}
