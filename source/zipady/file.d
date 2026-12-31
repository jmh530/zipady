/// One retained handle. Explicit offsets make cursor position independent of other reads.
module zipady.file;

import zipady.types;
import std.algorithm.comparison : min;
version (Windows)
{
    import core.sys.windows.windows;
    import std.utf : toUTF16z;
}
else version (Posix)
{
    import core.sys.posix.fcntl : open, O_RDONLY;
    // Darwin's sys/fcntl.h defines this flag, but the D binding omits it.
    version (OSX) private enum O_CLOEXEC = 0x0100_0000;
    else import core.sys.posix.fcntl : O_CLOEXEC;
    import core.sys.posix.unistd : pread, close;
    import core.sys.posix.sys.stat : stat_t, fstat;
    import core.stdc.errno : errno, EINTR;
    import std.string : toStringz;
}
else static assert(false, "Windows or POSIX required");

static assert(size_t.sizeof == 8, "zipady requires a 64-bit target");

package final class Source
{
    version (Windows) private HANDLE handle = INVALID_HANDLE_VALUE;
    else private int handle = -1;
    ulong length, bytesRead;
    bool closed = true;

    // OS APIs receive terminated strings and write only to local scalars.
    this(string path) @trusted
    {
        import std.algorithm.searching : canFind;
        check(!(cast(immutable(ubyte)[]) path).canFind(ubyte(0)), "NUL in path");
        version (Windows)
        {
            import core.exception : UnicodeException;
            const(wchar)* nativePath;
            try nativePath = path.toUTF16z;
            catch (UnicodeException)
                throw new ZipException(ZipStatus.invalid, "Invalid UTF-8 in Windows path");
            handle = CreateFileW(nativePath, GENERIC_READ, FILE_SHARE_READ,
                null, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, null);
            check(handle != INVALID_HANDLE_VALUE, "Cannot open ZIP file", ZipStatus.io);
        }
        else
        {
            handle = open(path.toStringz, O_RDONLY | O_CLOEXEC);
            check(handle >= 0, "Cannot open ZIP file", ZipStatus.io);
        }
        closed = false;
        scope(failure) release();
        version (Windows)
        {
            LARGE_INTEGER size;
            check(GetFileSizeEx(handle, &size) && size.QuadPart >= 0,
                "Cannot size ZIP file", ZipStatus.io);
            length = size.QuadPart;
        }
        else
        {
            stat_t info;
            check(fstat(handle, &info) == 0 && info.st_size >= 0,
                "Cannot size ZIP file", ZipStatus.io);
            length = info.st_size;
        }
    }

    ~this() { release(); }

    void release() @trusted nothrow @nogc
    {
        if (closed) return;
        closed = true;
        version (Windows) CloseHandle(handle);
        else close(handle);
    }

    // Synchronous calls borrow only dst[0 .. n]. The handle is never asynchronous.
    bool readAt(ulong pos, scope ubyte[] dst) @trusted nothrow @nogc
    {
        if (closed || pos > length || dst.length > length - pos) return false;
        while (dst.length)
        {
            auto n = cast(uint) min(dst.length, 1U << 30);
            version (Windows)
            {
                OVERLAPPED at;
                at.Offset = cast(uint) pos;
                at.OffsetHigh = cast(uint)(pos >> 32);
                DWORD got;
                if (!ReadFile(handle, dst.ptr, n, &got, &at) || !got) return false;
            }
            else
            {
                auto got = pread(handle, dst.ptr, n, cast(long) pos);
                if (got < 0 && errno == EINTR) continue;
                if (got <= 0) return false;
            }
            bytesRead += got;
            pos += got;
            dst = dst[got .. $];
        }
        return true;
    }

    immutable(ubyte)[] fetch(ulong pos, size_t count) @safe
    {
        import std.exception : assumeUnique;
        check(pos <= length && count <= length - pos, "Record outside file");
        auto data = new ubyte[count];
        check(readAt(pos, data), "Short archive read", ZipStatus.io);
        // Fresh allocation, borrowed only for the synchronous read.
        return (() @trusted => assumeUnique(data))();
    }
}

version (Posix) unittest
{
    import core.sys.posix.fcntl : fcntl, F_GETFD, FD_CLOEXEC;
    auto file = new Source("/dev/null");
    scope(exit) file.release();
    auto flags = fcntl(file.handle, F_GETFD);
    assert(flags >= 0 && (flags & FD_CLOEXEC), "ZIP descriptor would survive exec");
}
