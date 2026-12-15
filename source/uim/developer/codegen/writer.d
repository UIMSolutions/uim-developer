module uim.developer.codegen.writer;
import uim.developer.scaffolding.plan : PlannedFile;
import std.exception : enforce;

// Existing trusted local project only. Refuse symlink path components.
// POSIX exclusive creation prevents replacing a preexisting destination.
// Parent directories must not be concurrently replaced by another process.
void writeEntity(PlannedFile file) {
    import std.file : exists, isDir, isSymlink;
    import std.string : split;
    import std.path : dirName, buildPath;
    import std.algorithm : canFind;
    enforce(file.path.length && !file.path.canFind('\\') && !file.path.canFind('\0'), "Invalid path");
    string current = ".";
    foreach (part; dirName(file.path).split("/")) {
        enforce(part.length && part != "." && part != ".." && !part.canFind(':'), "Invalid directory");
        current = buildPath(current, part);
        enforce(exists(current) && !isSymlink(current) && isDir(current),
            "Expected existing non-symlink project directory: " ~ current);
    }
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
