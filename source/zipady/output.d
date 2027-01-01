/// Exclusive, synchronous output. Never reopen a path for patching or cleanup.
module zipady.output;

import zipady.types;
import std.algorithm.comparison : min;

version (Windows)
{
    import core.sys.windows.windows;
    import std.utf : toUTF16z;
}
else version (Posix)
{
    import core.sys.posix.fcntl : open, O_WRONLY, O_CREAT, O_EXCL;
    version (OSX) private enum O_CLOEXEC = 0x0100_0000;
    else import core.sys.posix.fcntl : O_CLOEXEC;
    import core.sys.posix.unistd : write, lseek, close;
    import core.stdc.stdio : SEEK_SET;
    import core.stdc.errno : errno, EINTR;
    import std.string : toStringz;
}

package struct Output
{
    @disable this(this);
    version (Windows) private HANDLE handle = INVALID_HANDLE_VALUE;
    else private int handle = -1;
    private ulong position;
    version (unittest) string failAt;

    @property ulong tell() const @safe { return position; }

    @property bool closed() const @safe nothrow @nogc
    {
        version (Windows) return handle == INVALID_HANDLE_VALUE;
        else return handle == -1;
    }

    void create(string path) @trusted
    {
        import std.algorithm.searching : canFind;
        check(path.length && !(cast(immutable(ubyte)[]) path).canFind(ubyte(0)), "Invalid output path");
        version (Windows)
        {
            import core.exception : UnicodeException;
            const(wchar)* nativePath;
            try nativePath = path.toUTF16z;
            catch (UnicodeException)
                throw new ZipException(ZipStatus.invalid, "Invalid UTF-8 in Windows path");
            handle = CreateFileW(nativePath, GENERIC_WRITE, 0, null, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, null);
        }
        else handle = open(path.toStringz, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0x1b6); // 0666 & ~umask
        check(!closed, "Cannot create new ZIP file", ZipStatus.io);
        version (Windows)
        {
            scope(failure) release();
            check(GetFileType(handle) == FILE_TYPE_DISK, "Disk file required", ZipStatus.unsupported);
        }
    }

    // The OS borrows only the current slice and may accept a short write.
    void put(scope const(ubyte)[] bytes) @trusted
    {
        check(bytes.length <= long.max - position, "ZIP exceeds file offset range", ZipStatus.limit);
        while (bytes.length)
        {
            version (unittest) check(failAt != "write", "Injected write failure", ZipStatus.io);
            auto n = cast(uint) min(bytes.length, 1U << 30);
            version (Windows)
            {
                DWORD done;
                check(WriteFile(handle, bytes.ptr, n, &done, null) && done, "ZIP write failed", ZipStatus.io);
            }
            else
            {
                auto done = write(handle, bytes.ptr, n);
                if (done < 0 && errno == EINTR) continue;
                check(done > 0, "ZIP write failed", ZipStatus.io);
            }
            position += done;
            bytes = bytes[done .. $];
        }
    }

    void seek(ulong offset) @trusted
    {
        version (unittest) check(failAt != "seek", "Injected seek failure", ZipStatus.io);
        check(offset <= long.max, "ZIP offset out of range", ZipStatus.limit);
        version (Windows)
        {
            LARGE_INTEGER distance;
            distance.QuadPart = cast(long) offset;
            check(SetFilePointerEx(handle, distance, null, FILE_BEGIN) != 0, "ZIP seek failed", ZipStatus.io);
        }
        else check(lseek(handle, cast(long) offset, SEEK_SET) >= 0, "ZIP seek failed", ZipStatus.io);
        position = offset;
    }

    bool release() @trusted nothrow @nogc
    {
        if (closed) return true;
        version (Windows)
        {
            auto ok = CloseHandle(handle) != 0;
            handle = INVALID_HANDLE_VALUE;
        }
        else
        {
            auto ok = close(handle) == 0;
            handle = -1;
        }
        version (unittest) if (failAt == "close") return false;
        return ok;
    }
}
