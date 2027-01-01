/// ZIP serialization, APPNOTE 4.3, 4.4 and 4.5.3.
module zipady.records;

import zipady.types;
import std.algorithm.comparison : min;
import std.array : Appender, appender;
import std.bitmanip : nativeToLittleEndian;

@safe:
private alias Bytes = immutable(ubyte)[];
private alias Buffer = Appender!(ubyte[]);

private void shortField(ref Buffer b, ulong value)
{
    check(value <= ushort.max, "ZIP field exceeds 65535 bytes", ZipStatus.limit);
    b.put(nativeToLittleEndian(cast(ushort) value)[]);
}

private void word(ref Buffer b, ulong value)
{
    b.put(nativeToLittleEndian(cast(uint) min(value, uint.max))[]);
}

private void wide(ref Buffer b, ulong value)
{
    b.put(nativeToLittleEndian(value)[]);
}

// The reader already checked every field length. Opaque fields may refer
// to the payload, so carry those only when the payload itself is unchanged.
private Bytes retained(Bytes extra, bool replacing)
{
    ubyte[] result;
    while (extra.length)
    {
        ushort id = extra[0] | (extra[1] << 8);
        size_t end = 4 + extra[2] + (extra[3] << 8);
        auto field = extra[0 .. end];
        extra = extra[end .. $];
        switch (id)
        {
            case 1:      // ZIP64
            case 0xd935: // alignment
            case 0xa11e: // alignment
                continue;
            case 0x000a: // NTFS
            case 0x5455: // extended timestamp
            case 0x5855: // Unix
            case 0x7855:
            case 0x7875:
            case 0x7075: // Unicode path
            case 0x6375: // Unicode comment
                break;
            default:
                if (replacing) continue;
        }
        result ~= field;
    }
    return result.idup;
}

package struct Member
{
    ZipHeader header;
    ushort localDate, localTime;
    Bytes localExtra, comment;
    ushort madeBy = 20, internalAttrs;
    uint externalAttrs;
    ulong offset, compressed, expanded;

    void inheritMetadata(const ZipEntry e, ZipLocal local, bool replacing)
    {
        header = e.central;
        header.flags &= ~8; // no data descriptor
        header.extra = retained(header.extra, replacing);
        localExtra = retained(local.header.extra, replacing);
        localDate = local.header.modDate;
        localTime = local.header.modTime;
        comment = e.comment;
        madeBy = e.versionMadeBy;
        internalAttrs = e.internalAttributes;
        externalAttrs = e.externalAttributes;
        if (!replacing)
        {
            compressed = e.compressedSize;
            expanded = e.uncompressedSize;
        }
    }

    @property bool large() const { return expanded >= uint.max || compressed >= uint.max; }

    // Local ZIP64 always carries BOTH sizes. The directory includes only
    // fields whose narrow counterparts contain the sentinel, in spec order.
    void encode(ref Buffer b, bool central, bool reserve = false) const
    {
        auto extra = central ? header.extra : localExtra;
        bool putExpanded = central ? expanded >= uint.max : large;
        bool putCompressed = central ? compressed >= uint.max : large;
        bool putOffset = central && offset >= uint.max;
        auto width = 8 * (putExpanded + putCompressed + putOffset);
        auto extension = width ? 4 + width : reserve ? 20 : 0;
        uint needed = large || offset >= uint.max ? 45 : 20;
        b.word(central ? 0x02014b50 : 0x04034b50);
        if (central) b.shortField(madeBy);
        b.shortField(needed);
        b.shortField(header.flags);
        b.shortField(header.method);
        b.shortField(central ? header.modTime : localTime);
        b.shortField(central ? header.modDate : localDate);
        b.word(header.crc32);
        b.word(putCompressed ? uint.max : compressed);
        b.word(putExpanded ? uint.max : expanded);
        b.shortField(header.rawName.length);
        b.shortField(extra.length + extension);
        if (central)
        {
            b.shortField(comment.length);
            b.shortField(0);
            b.shortField(internalAttrs);
            b.word(externalAttrs);
            b.word(offset);
        }
        b.put(header.rawName);
        if (width)
        {
            b.shortField(1);
            b.shortField(width);
            if (putExpanded) b.wide(expanded);
            if (putCompressed) b.wide(compressed);
            if (putOffset) b.wide(offset);
        }
        else if (reserve)
        {
            b.shortField(0xffff);
            b.shortField(16);
            b.wide(0);
            b.wide(0);
        }
        b.put(extra);
        if (central) b.put(comment);
    }

    ubyte[] localHeader(bool reserve) const
    {
        auto b = appender!(ubyte[]);
        encode(b, false, reserve);
        return b.data;
    }
}

package ubyte[] endRecords(ulong offset, ulong size, ulong count, Bytes comment)
{
    auto b = appender!(ubyte[]);
    if (offset >= uint.max || size >= uint.max || count > ushort.max)
    {
        b.word(0x06064b50);
        b.wide(44);
        b.shortField(45);
        b.shortField(45);
        b.word(0);
        b.word(0);
        b.wide(count);
        b.wide(count);
        b.wide(size);
        b.wide(offset);
        b.word(0x07064b50);
        b.word(0);
        b.wide(offset + size);
        b.word(1);
    }
    b.word(0x06054b50);
    b.shortField(0);
    b.shortField(0);
    b.shortField(min(count, ushort.max));
    b.shortField(min(count, ushort.max));
    b.word(size);
    b.word(offset);
    b.shortField(comment.length);
    b.put(comment);
    return b.data;
}

unittest
{
    // Exercise the exact reserved value independently in all three slots.
    foreach (value; [uint.max - 1UL, uint.max, uint.max + 1UL])
    {
        foreach (mask; 0 .. 8)
        {
            Member m;
            if (mask & 1) m.expanded = value;
            if (mask & 2) m.compressed = value;
            if (mask & 4) m.offset = value;
            auto local = m.localHeader(true);
            assert(local.length == 50);
            assert(local[30] == (value >= uint.max && (mask & 3) ? 1 : 0xff));
            auto b = appender!(ubyte[]);
            m.encode(b, true);
            int fields = (mask & 1) + ((mask >> 1) & 1) + ((mask >> 2) & 1);
            assert(b.data.length == (value >= uint.max && fields ? 50 + 8 * fields : 46));
        }
        assert(endRecords(0, value, 0, null).length == (value >= uint.max ? 98 : 22));
        assert(endRecords(value, 0, 0, null).length == (value >= uint.max ? 98 : 22));
    }
    assert(endRecords(0, 0, 65535, null).length == 22);
    assert(endRecords(0, 0, 65536, null).length == 98);

    // Distinct values catch swapped fields or truncation to 32 bits.
    Member m;
    m.expanded = 0x100000002UL;
    m.compressed = uint.max;
    m.offset = 0x300000004UL;
    auto local = m.localHeader(true);
    assert(local[18 .. 26] == x"ffffffff ffffffff");
    assert(local[30 .. $] == x"0100 1000 0200000001000000 ffffffff00000000");
    auto b = appender!(ubyte[]);
    m.encode(b, true);
    assert(b.data[46 .. $] == x"0100 1800 0200000001000000 ffffffff00000000 0400000003000000");
}
