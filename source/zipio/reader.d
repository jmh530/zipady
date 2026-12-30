/// Opening, exact name lookup and materialization.
module zipio.reader;

import zipio.types;
import zipio.file;
import zipio.format;
import zipio.cursor;
import std.algorithm : sort;

@safe:

/// Open a file snapshot and index its directory without opening individual records.
ZipArchive openZip(string path, ZipOptions options = ZipOptions.init)
{
    return new ZipArchive(path, options);
}

/// Keep the underlying file unchanged until close. Use from one thread at a time.
final class ZipArchive
{
    private Source file;
    private ZipOptions options;
    private ZipEntry[] ordered, byName;
    private immutable(ubyte)[] note;

    private this(string path, ZipOptions options)
    {
        this.options = options;
        file = new Source(path);
        scope(failure) close();
        ordered = indexDirectory(file, options, note);
        byName = ordered.dup;
        sort!((a, b) => a.rawName == b.rawName ? a.index < b.index :
            a.rawName < b.rawName)(byName);
    }

    /// All active cursors become unusable. Close those separately to free native state.
    void close() nothrow @nogc { file.release(); }

    @property bool closed() const nothrow @nogc { return file.closed; }
    /// Cumulative bytes returned by positioned reads, including overlap.
    @property ulong bytesRead() const nothrow @nogc { return file.bytesRead; }
    @property immutable(ubyte)[] comment() const nothrow @nogc { return note; }

    private void ensureOpen()
    {
        check(!closed, "Closed ZIP archive", ZipStatus.closed);
    }

    @property size_t length() { ensureOpen(); return ordered.length; }

    /// A shallow copy. Reordering it leaves the archive index intact.
    @property ZipEntry[] entries() { ensureOpen(); return ordered.dup; }

    ZipEntry entryAt(size_t index)
    {
        ensureOpen();
        check(index < ordered.length, "Entry index out of range", ZipStatus.missing);
        return ordered[index];
    }

    private size_t lowerBound(scope const(ubyte)[] key)
    {
        ensureOpen();
        size_t lo, hi = byName.length;
        while (lo < hi)
        {
            auto mid = lo + (hi - lo) / 2;
            if (byName[mid].rawName < key) lo = mid + 1;
            else hi = mid;
        }
        return lo;
    }

    /// Return null for a missing name. Duplicates are an error.
    ZipEntry find(scope const(char)[] name)
    {
        return find(cast(const(ubyte)[]) name);
    }

    /// ditto
    ZipEntry find(scope const(ubyte)[] key)
    {
        auto i = lowerBound(key);
        if (i == byName.length || byName[i].rawName != key) return null;
        check(i + 1 == byName.length || byName[i + 1].rawName != key,
            "Duplicate ZIP name", ZipStatus.ambiguous);
        return byName[i];
    }

    /// Return all byte-exact matches in central order.
    ZipEntry[] findAll(scope const(char)[] name)
    {
        return findAll(cast(const(ubyte)[]) name);
    }

    /// ditto
    ZipEntry[] findAll(scope const(ubyte)[] key)
    {
        auto first = lowerBound(key);
        auto end = first;
        while (end < byName.length && byName[end].rawName == key) ++end;
        return byName[first .. end].dup;
    }

    ZipEntry requireOne(scope const(char)[] name)
    {
        return requireOne(cast(const(ubyte)[]) name);
    }

    /// ditto
    ZipEntry requireOne(scope const(ubyte)[] name)
    {
        auto e = find(name);
        check(e !is null, "Missing ZIP entry", ZipStatus.missing);
        return e;
    }

    private void validate(ZipEntry e)
    {
        ensureOpen();
        check(e !is null && e.index < ordered.length && ordered[e.index] is e,
            "Entry belongs to another snapshot", ZipStatus.stale);
    }

    /// Validate the selected record including the descriptor, without decoding it.
    ZipLocal local(ZipEntry e)
    {
        validate(e);
        return inspect(file, e);
    }

    CompressedCursor openCompressed(ZipEntry e)
    {
        return new CompressedCursor(file, e, local(e));
    }

    EntryCursor openEntry(ZipEntry e)
    {
        validate(e);
        auto ratio = options.maxExpansionRatio;
        auto size = e.uncompressedSize;
        // ceil(size / ratio) <= compressedSize, without multiplying or rounding up.
        check(size <= options.maxExpandedBytes &&
            (!ratio || !size || (size - 1) / ratio < e.compressedSize),
            "Entry expansion limit exceeded", ZipStatus.limit);
        return new EntryCursor(file, e, inspect(file, e));
    }

    /// Allocate exactly the advertised output and return only after verification.
    ubyte[] readAll(ZipEntry e)
    {
        validate(e);
        check(e.uncompressedSize <= options.maxAllocation && e.uncompressedSize <= ptrdiff_t.max,
            "Allocation limit exceeded", ZipStatus.limit);
        auto cursor = openEntry(e);
        scope(exit) cursor.close();
        auto dst = new ubyte[e.uncompressedSize];
        fill(cursor, dst);
        return dst;
    }

    /// Write and verify the whole entry. A larger buffer's suffix is untouched.
    size_t readAllInto(ZipEntry e, scope ubyte[] dst)
    {
        validate(e);
        check(e.uncompressedSize <= dst.length, "Output buffer too small", ZipStatus.bufferTooSmall);
        auto cursor = openEntry(e);
        scope(exit) cursor.close();
        fill(cursor, dst[0 .. e.uncompressedSize]);
        return e.uncompressedSize;
    }

    private static void fill(EntryCursor cursor, scope ubyte[] dst)
    {
        while (dst.length)
            dst = dst[cursor.readInto(dst) .. $];
        cursor.verifyRemaining();
    }
}
