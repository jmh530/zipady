/// APPNOTE 6.3.10 sections 4.3, 4.4 and 4.5.3.
module zipady.format;

import zipady.file;
import zipady.types;
import std.algorithm : min, sort;
import std.bitmanip : littleEndianToNative;

@safe:
private alias Bytes = immutable(ubyte)[];

private T get(T)(Bytes b, size_t at)
{
    check(at <= b.length && T.sizeof <= b.length - at, "Truncated ZIP field");
    ubyte[T.sizeof] bytes = b[at .. at + T.sizeof];
    return littleEndianToNative!T(bytes);
}

private alias u16 = get!ushort;
private alias u32 = get!uint;
private alias u64 = get!ulong;

// Check by subtraction before forming any on-disk endpoint.
private ulong advance(ulong pos, ulong n, ulong end)
{
    check(pos <= end && n <= end - pos, "Overlapping or truncated ZIP record");
    return pos + n;
}

private struct Directory
{
    ulong start, size, count;
    Bytes comment;
    bool zip64;
}

private Directory directory(Source file, ZipOptions options)
{
    check(file.length >= 22, "Missing ZIP end record");
    auto n = min(file.length, 22UL + ushort.max);
    auto tail = file.fetch(file.length - n, n);
    Directory selected;
    bool found;
    ZipException rejected;
    foreach_reverse (i; 0 .. tail.length - 21)
    {
        if (tail[i] != 0x50 || u32(tail, i) != 0x06054b50 ||
            u16(tail, i + 20) != tail.length - i - 22)
            continue;

        Directory candidate;
        try
        {
            candidate = resolveEnd(file, file.length - n + i, tail[i .. $]);
            check(candidate.count <= candidate.size / 46 &&
                (candidate.count != 0 || candidate.size == 0), "Impossible directory count");
        }
        catch (ZipException ex)
        {
            // A marker in a stored member or comment can pass the EOF test.
            // Preserve the diagnostic for a lone malformed or split archive.
            if (ex.status != ZipStatus.invalid && ex.status != ZipStatus.unsupported)
                throw ex;
            rejected = ex;
            continue;
        }

        // Only probe competing spans. A normal open reads the directory once.
        if (found)
        {
            if (!hasDirectoryShape(file, candidate, options)) continue;
            check(!hasDirectoryShape(file, selected, options), "Ambiguous ZIP end record");
        }
        selected = candidate;
        found = true;
    }
    if (found) return selected;
    if (rejected !is null) throw rejected;
    throw new ZipException(ZipStatus.invalid, "Missing ZIP end record");
}

// Return zero for an incomplete or invalid fixed header. The three 16-bit
// lengths and fixed size fit in uint even for the largest variable record.
private uint centralRecordSize(Bytes cd)
{
    if (cd.length < 46 || u32(cd, 0) != 0x02014b50) return 0;
    return 46 + u16(cd, 28) + u16(cd, 30) + u16(cd, 32);
}

// A decoy in the comment can point at the real directory and include the
// original end record in its size. Walk exactly count records in bounded
// windows, skipping variable fields and never allocating a candidate index.
private bool hasDirectoryShape(Source file, Directory d, ZipOptions options)
{
    Bytes window;
    ulong used;
    foreach (i; 0 .. d.count)
    {
        if (d.size - used < 46) return false;
        check(i < options.maxEntries && options.maxDirectoryBytes - used >= 46,
            "Directory probe limit exceeded", ZipStatus.limit);
        if (window.length < 46)
            window = file.fetch(d.start + used,
                min(4096UL, d.size - used, options.maxDirectoryBytes - used));
        auto size = centralRecordSize(window);
        if (!size || size > d.size - used) return false;
        check(size <= options.maxDirectoryBytes - used,
            "Directory probe limit exceeded", ZipStatus.limit);
        used += size;
        window = size < window.length ? window[size .. $] : null;
    }
    return used == d.size;
}

private Directory resolveEnd(Source file, ulong end, Bytes e)
{
    auto disk = u16(e, 4), firstDisk = u16(e, 6);
    auto here = u16(e, 8), total = u16(e, 10);
    Directory d = Directory(u32(e, 16), u32(e, 12), total, e[22 .. $]);

    // Exactly 65,535 entries can be a classic archive. Resolve the locator
    // from geometry, never from the saturated count alone.
    if (d.start + d.size == end && d.start != uint.max && d.size != uint.max)
    {
        check(!disk && !firstDisk && here == total, "Split ZIP", ZipStatus.unsupported);
        return d;
    }
    check(end >= 20, "Bad central directory span");
    auto locator = file.fetch(end - 20, 20);
    check(u32(locator, 0) == 0x07064b50, "Missing ZIP64 locator");
    check(!u32(locator, 4) && u32(locator, 16) == 1, "Split ZIP64", ZipStatus.unsupported);
    auto pos = u64(locator, 8);
    advance(pos, 56, end - 20);
    auto z = file.fetch(pos, 56);
    check(u32(z, 0) == 0x06064b50 && u64(z, 4) == end - 20 - pos - 12,
        "Invalid ZIP64 end record");
    check(!u32(z, 16) && !u32(z, 20) && u64(z, 24) == u64(z, 32),
        "Split ZIP64", ZipStatus.unsupported);
    auto count = u64(z, 32), size = u64(z, 40), start = u64(z, 48);
    check((!disk || disk == ushort.max) && (!firstDisk || firstDisk == ushort.max) &&
        (here == ushort.max || here == count) && (total == ushort.max || total == count) &&
        (d.size == uint.max || d.size == size) && (d.start == uint.max || d.start == start),
        "Conflicting ZIP end records");
    check(advance(start, size, pos) == pos, "Bad ZIP64 directory span");
    return Directory(start, size, count, d.comment, true);
}

private struct Extra64
{
    Bytes data;
    bool present;

    this(Bytes extra)
    {
        while (extra.length)
        {
            auto id = u16(extra, 0);
            auto end = advance(4, u16(extra, 2), extra.length);
            if (id == 1)
            {
                check(!present, "Duplicate ZIP64 field");
                present = true;
                data = extra[4 .. end];
            }
            extra = extra[end .. $];
        }
    }

    ulong resolve(uint value)
    {
        if (value != uint.max) return value;
        auto v = u64(data, 0);
        data = data[8 .. $];
        return v;
    }
}

private ZipHeader parseHeader(Bytes fixed, Bytes variable, bool central)
{
    auto h = fixed[central ? 6 : 4 .. $];
    auto names = u16(h, 22);
    auto extras = u16(h, 24);
    check(names + extras <= variable.length, "Truncated name or extra");
    return ZipHeader(u16(h, 0), u16(h, 2), u16(h, 4), u16(h, 6), u16(h, 8),
        u32(h, 10), u32(h, 14), u32(h, 18), variable[0 .. names],
        variable[names .. names + extras]);
}

package ZipEntry[] indexDirectory(Source file, ZipOptions options, out Bytes comment)
{
    auto d = directory(file, options);
    check(d.count <= options.maxEntries && d.size <= options.maxDirectoryBytes,
        "Directory limit exceeded", ZipStatus.limit);
    // The archive exposes this even after close. Keep only the comment,
    // without pinning the entire end-record search window through a slice.
    comment = d.comment.length ? d.comment.idup : null;
    auto cd = file.fetch(d.start, d.size);
    auto entries = new ZipEntry[d.count];
    foreach (i, ref e; entries)
    {
        auto end = centralRecordSize(cd);
        check(end && end <= cd.length, "Bad central header");
        auto notes = u16(cd, 32);
        e = new ZipEntry;
        e.ordinal = i;
        e.header = parseHeader(cd[0 .. 46], cd[46 .. end], true);
        e.madeBy = u16(cd, 4);
        e.internalAttrs = u16(cd, 36);
        e.externalAttrs = u32(cd, 38);
        e.note = cd[end - notes .. end];
        auto ext = Extra64(e.header.extra);
        e.expanded = ext.resolve(e.header.uncompressed32);
        e.compressed = ext.resolve(e.header.compressed32);
        e.mayUseWideDescriptor = d.zip64 || u32(cd, 42) == uint.max;
        e.offset = ext.resolve(u32(cd, 42));
        auto disk = u16(cd, 34);
        check((disk == ushort.max ? u32(ext.data, 0) : disk) == 0,
            "Split member", ZipStatus.unsupported);
        check(ext.data.length == (disk == ushort.max ? 4 : 0),
            "Unexpected ZIP64 central fields");
        cd = cd[end .. $];
    }
    check(!cd.length, "Unexpected central directory data");

    // Physical order may be unrelated to central order. Even before reading
    // local fields, the fixed header and compressed bytes must fit.
    auto physical = entries.dup;
    sort!((a, b) => a.offset < b.offset)(physical);
    auto next = d.start;
    foreach_reverse (e; physical)
    {
        e.bound = next;
        advance(advance(e.offset, 30, next), e.compressed, next);
        next = e.offset;
    }
    return entries;
}

private bool matches(Bytes b, const ZipEntry e, bool wide)
{
    if (b.length < (wide ? 20 : 12) || u32(b, 0) != e.crc32) return false;
    return wide ? u64(b, 4) == e.compressed && u64(b, 12) == e.expanded
                : u32(b, 4) == e.compressed && u32(b, 8) == e.expanded;
}

private uint matchingLength(Bytes b, const ZipEntry e, bool wide)
{
    // The CRC itself can equal the marker.
    bool plain = matches(b, e, wide);
    bool marked = b.length >= 4 && u32(b, 0) == 0x08074b50 && matches(b[4 .. $], e, wide);
    check(!plain || !marked, "Ambiguous descriptor marker");
    uint len = wide ? 20 : 12;
    return marked ? len + 4 : plain ? len : 0;
}

private uint descriptor(Source file, ulong pos, const ZipEntry e, bool requireWide)
{
    // A ZIP64 end record or offset permits either width for classic sizes.
    // In particular, libarchive can use 64-bit descriptors without size extras.
    auto span = e.bound - pos;
    bool allowWide = requireWide || e.mayUseWideDescriptor;
    auto b = file.fetch(pos, min(span, allowWide ? 24 : 16));
    auto longLen = allowWide ? matchingLength(b, e, true) : 0;
    auto shortLen = requireWide ? 0 : matchingLength(b, e, false);
    // For empty output the high half of the compressed size can masquerade
    // as the narrow output size. If bytes follow that prefix, require the
    // complete wide size, even when padding follows the descriptor.
    if (allowWide && !e.expanded && shortLen && span > shortLen)
    {
        check(longLen != 0, "Incomplete or inconsistent ZIP64 descriptor");
        return longLen;
    }
    check((shortLen == 0) != (longLen == 0), "Missing, ambiguous or inconsistent descriptor");
    return shortLen ? shortLen : longLen;
}

package ZipLocal inspect(Source file, const ZipEntry e)
{
    check((e.header.flags & ~0x080e) == 0 && (e.method == 0 || e.method == 8),
        "Unsupported flags or method", ZipStatus.unsupported);
    check(e.method != 0 || e.compressed == e.expanded, "Invalid stored size");
    auto b = file.fetch(e.offset, 30);
    check(u32(b, 0) == 0x04034b50, "Bad local signature");
    auto n = u16(b, 26) + u16(b, 28);
    auto start = advance(e.offset + 30, n, e.bound);
    auto end = advance(start, e.compressed, e.bound);
    auto h = parseHeader(b, file.fetch(e.offset + 30, n), false);
    check(h.rawName == e.rawName && h.method == e.method && h.flags == e.header.flags,
        "Conflicting local header");
    auto ext = Extra64(h.extra);
    if (ext.present)
        check(h.uncompressed32 == uint.max && h.compressed32 == uint.max &&
            ext.data.length == 16, "Invalid local ZIP64 size pair");
    auto expanded = ext.resolve(h.uncompressed32);
    auto compressed = ext.resolve(h.compressed32);
    bool streamed = (h.flags & 8) != 0;
    check((h.crc32 == e.crc32 || (streamed && !h.crc32)) &&
        (expanded == e.expanded || (streamed && !expanded)) &&
        (compressed == e.compressed || (streamed && !compressed)), "Conflicting local CRC or sizes");
    // Local ZIP64 may be used for streaming even when the central sizes fit
    // in 32 bits. ZIP64 solely for the central offset doesn't force a width.
    bool wide = ext.present || e.header.compressed32 == uint.max ||
        e.header.uncompressed32 == uint.max;
    return ZipLocal(h, start, streamed ? descriptor(file, end, e, wide) : 0);
}
