module uim.developer.codegen.writer;
import uim.developer.scaffolding.plan : PlannedFile;
import std.exception : enforce;

// Existing trusted local project only. Refuse symlink path components.
// POSIX exclusive creation prevents replacing a preexisting destination.
// Parent directories must not be concurrently replaced by another process.
/// Validate every path component before inspecting or writing a project file.
void validateProjectPath(string path) {
    import std.file : exists, isDir, isSymlink;
    import std.string : split;
    import std.path : buildPath;
    import std.algorithm : canFind;
    enforce(path.length && !path.canFind('\\') && !path.canFind('\0'), "Invalid path");
    auto parts = path.split("/");
    string current = ".";
    foreach (i, part; parts) {
        enforce(part.length && part != "." && part != ".." && !part.canFind(':'), "Invalid path component");
        if (i == parts.length - 1) break;
        current = buildPath(current, part);
        enforce(exists(current) && !isSymlink(current) && isDir(current),
            "Expected existing non-symlink project directory: " ~ current);
    }
}

/// Check the actual directory entry, including dangling symlinks.
/// Only ENOENT is absence; permission and other errors must fail closed.
bool pathEntryExists(string path) {
    validateProjectPath(path);
    version (Posix) {
        import core.sys.posix.sys.stat : lstat, stat_t;
        import core.stdc.errno : errno, ENOENT;
        import std.string : toStringz;
        stat_t info;
        if (lstat(path.toStringz, &info) == 0) return true;
        enforce(errno == ENOENT, "Cannot inspect project path: " ~ path);
        return false;
    } else {
        throw new Exception("Project path inspection currently requires POSIX");
    }
}

void writeEntity(PlannedFile file) {
    validateProjectPath(file.path);
    version (Posix) {
        import core.sys.posix.fcntl : open, O_WRONLY, O_CREAT, O_EXCL;
        import core.sys.posix.unistd : write, close;
        import std.string : toStringz;
        auto fd = open(file.path.toStringz, O_WRONLY | O_CREAT | O_EXCL, 420);
        enforce(fd >= 0, "Cannot exclusively create file: " ~ file.path);
        scope(exit) close(fd);
        size_t offset;
        while (offset < file.content.length) {
            auto n = write(fd, file.content.ptr + offset, file.content.length - offset);
            enforce(n > 0, "Write failed; partial new file may remain");
            offset += cast(size_t)n;
        }
    } else {
        throw new Exception("Entity file creation currently requires POSIX");
    }
}
