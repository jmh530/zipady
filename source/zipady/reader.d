/// Open a ZIP file, find entries and read their contents.
module zipady.reader;

import zipady.types;
import zipady.file;
import zipady.format;
import zipady.cursor;
import std.algorithm : cmp, sort;

@safe:

/// Open a file and index its central directory.
///
/// The archive copies `options` and keeps the file open until you call
/// `close`. Lookups use the directory index. Zipady checks the local
/// header when you call `local` or open the entry for reading.
/// Opening the same file twice gives you two independent sets of entries.
///
/// Throws: ZipException for file, directory or resource limit failures.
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
        foreach (e; byName) e.nameHash = hashOf(e.rawName);
        sort!nameLess(byName);
    }

    // Compare long shared prefixes only on a hash tie. Both sorting and
    // searching use the full name to distinguish entries with the same hash.
    private static int compareName(const ZipEntry e, size_t hash, scope const(ubyte)[] key)
    {
        if (e.nameHash != hash) return e.nameHash < hash ? -1 : 1;
        return cmp(e.rawName, key);
    }

    private static bool nameLess(const ZipEntry a, const ZipEntry b)
    {
        auto order = compareName(a, b.nameHash, b.rawName);
        return order ? order < 0 : a.index < b.index;
    }

    unittest
    {
        // Force a tie independently of the runtime's hash implementation.
        ZipEntry[] entries;
        foreach (i, name; ["a\xff", "a", "a\0", "a", "a\x80"])
        {
            auto e = new ZipEntry;
            e.header.rawName = cast(immutable(ubyte)[]) name;
            e.ordinal = i;
            e.nameHash = 42;
            entries ~= e;
        }
        sort!nameLess(entries);
        foreach (i, ordinal; [1, 3, 2, 4, 0])
            assert(entries[i].index == ordinal);
        assert(compareName(entries[0], 42, entries[1].rawName) == 0);
        assert(compareName(entries[0], 42, entries[2].rawName) < 0);
    }

    /// Release the file and drop both indexes. Saved entries retain their metadata.
    /// All active cursors become unusable. Close those separately to free native state.
    void close() nothrow @nogc
    {
        file.release();
        ordered = byName = null;
    }

    /// True after close(). The comment and byte counter remain available.
    @property bool closed() const nothrow @nogc { return file.closed; }
    /// Cumulative bytes returned by positioned reads, including overlap.
    @property ulong bytesRead() const nothrow @nogc { return file.bytesRead; }
    /// Original archive comment bytes, or null if empty. Available after close().
    @property immutable(ubyte)[] comment() const nothrow @nogc { return note; }

    private void ensureOpen() const
    {
        check(!closed, "Closed ZIP archive", ZipStatus.closed);
    }

    /// Central directory entry count, including duplicate names.
    @property size_t length() const { ensureOpen(); return ordered.length; }

    private static inout(ZipEntry)[] copyEntries(inout(ZipEntry[]) source)
    {
        // Concatenation copies the reference array while preserving the
        // entries' qualifiers. .dup would try to strip inout from each entry.
        return source ~ (inout(ZipEntry)[]).init;
    }

    /// A copy of the entry references in directory order. Reordering this
    /// array leaves the archive index intact. Use `entryAt` to avoid the copy.
    @property inout(ZipEntry)[] entries() inout
    {
        ensureOpen();
        return copyEntries(ordered);
    }

    /// Select by zero-based central directory position. Out-of-range indices report ZipStatus.missing.
    inout(ZipEntry) entryAt(size_t index) inout
    {
        ensureOpen();
        check(index < ordered.length, "Entry index out of range", ZipStatus.missing);
        return ordered[index];
    }

    private size_t lowerBound(scope const(ubyte)[] key) const
    {
        ensureOpen();
        if (key.length > ushort.max) return byName.length;
        auto hash = hashOf(key);
        size_t lo, hi = byName.length;
        while (lo < hi)
        {
            auto mid = lo + (hi - lo) / 2;
            if (compareName(byName[mid], hash, key) < 0) lo = mid + 1;
            else hi = mid;
        }
        return lo;
    }

    /// Return the entry with this exact name, or null if it is missing.
    /// More than one match raises a `ZipException` with status `ambiguous`.
    inout(ZipEntry) find(scope const(char)[] name) inout
    {
        return find(cast(const(ubyte)[]) name);
    }

    /// ditto
    inout(ZipEntry) find(scope const(ubyte)[] key) inout
    {
        auto i = lowerBound(key);
        if (i == byName.length || byName[i].rawName != key) return null;
        check(i + 1 == byName.length || byName[i + 1].rawName != key,
            "Duplicate ZIP name", ZipStatus.ambiguous);
        return byName[i];
    }

    /// Return every byte-for-byte match in directory order, or an empty array.
    inout(ZipEntry)[] findAll(scope const(char)[] name) inout
    {
        return findAll(cast(const(ubyte)[]) name);
    }

    /// ditto
    inout(ZipEntry)[] findAll(scope const(ubyte)[] key) inout
    {
        auto first = lowerBound(key);
        auto end = first;
        while (end < byName.length && byName[end].rawName == key) ++end;
        return copyEntries(byName[first .. end]);
    }

    /// Require exactly one byte-exact match. Throws on missing or ambiguous names.
    inout(ZipEntry) requireOne(scope const(char)[] name) inout
    {
        return requireOne(cast(const(ubyte)[]) name);
    }

    /// ditto
    inout(ZipEntry) requireOne(scope const(ubyte)[] name) inout
    {
        auto e = find(name);
        check(e !is null, "Missing ZIP entry", ZipStatus.missing);
        return e;
    }

    private void validate(const ZipEntry e) const
    {
        ensureOpen();
        check(e !is null && e.index < ordered.length && ordered[e.index] is e,
            "Entry belongs to another snapshot", ZipStatus.stale);
    }

    /// Validate the selected record including the descriptor, without decoding it.
    ZipLocal local(const ZipEntry e)
    {
        validate(e);
        return inspect(file, e);
    }

    /// Validate the local record and expose the payload without decoding or CRC verification.
    CompressedCursor openCompressed(const ZipEntry e)
    {
        ZipLocal info;
        return openCompressedWithLocal(e, info);
    }

    // Rewriters also need the local metadata. Inspect the header and
    // descriptor once and bind the cursor to the same validated record.
    package CompressedCursor openCompressedWithLocal(const ZipEntry e, out ZipLocal info)
    {
        info = local(e);
        return new CompressedCursor(file, e, info);
    }

    /// Start an independent decoded stream at the beginning of the entry.
    /// Read into a nonempty buffer until `readInto` returns zero, or call
    /// `verifyRemaining` to discard the rest and finish verification.
    EntryCursor openEntry(const ZipEntry e)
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
    ubyte[] readAll(const ZipEntry e)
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

    /// Write the whole entry into `dst` and return the verified byte count.
    /// Any extra space is untouched. A short buffer raises `bufferTooSmall`
    /// before writing. A later integrity error may leave data in `dst`.
    size_t readAllInto(const ZipEntry e, scope ubyte[] dst)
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
