/// Public metadata and resource policy.
module zipio.types;

@safe:

/// Per archive index limits and per decoded entry limits, in bytes except counts and ratio.
struct ZipOptions
{
    ulong maxEntries = 1_000_000;
    ulong maxDirectoryBytes = 64UL << 20;
    ulong maxAllocation = 256UL << 20; /// readAll only
    ulong maxExpandedBytes = 1UL << 30;
    ulong maxExpansionRatio = 10_000; /// zero disables the ratio check
}

/// A read failure is sticky. A successful zero-length request says nothing about EOF.
enum ZipStatus
{
    ok, closed, io, invalid, unsupported, limit, missing, ambiguous,
    stale, bufferTooSmall, deflate, sizeMismatch, crcMismatch
}

class ZipException : Exception
{
    immutable ZipStatus status;
    package this(ZipStatus code, string detail)
    {
        super(detail);
        status = code;
    }
}

package void check(bool condition, string detail, ZipStatus status = ZipStatus.invalid)
{
    if (!condition) throw new ZipException(status, detail);
}

/// Header fields as stored on disk, including placeholders. No name transcoding.
struct ZipHeader
{
    ushort versionNeeded, flags, method, modTime, modDate;
    uint crc32, compressed32, uncompressed32;
    immutable(ubyte)[] rawName, extra;
}

/// Identity is the object itself. Each open creates distinct entries in directory order.
final class ZipEntry
{
    package this() {}
    package
    {
        ZipHeader header;
        ulong compressed, expanded, offset, bound;
        size_t ordinal;
        ushort madeBy, internalAttrs;
        uint externalAttrs;
        bool mayUseWideDescriptor;
        immutable(ubyte)[] note;
    }

    @property const nothrow @nogc
    {
        size_t index() { return ordinal; }
        ZipHeader central() { return header; }
        immutable(ubyte)[] rawName() { return header.rawName; }
        /// Byte view for convenient exact lookup. May contain invalid UTF-8.
        string name() { return cast(string) header.rawName; }
        immutable(ubyte)[] comment() { return note; }
        ushort versionMadeBy() { return madeBy; }
        ushort internalAttributes() { return internalAttrs; }
        uint externalAttributes() { return externalAttrs; }
        ushort method() { return header.method; }
        uint crc32() { return header.crc32; }
        ulong compressedSize() { return compressed; }
        ulong uncompressedSize() { return expanded; }
        ulong localOffset() { return offset; }
    }
}

/// Available after selecting and validating a local record.
struct ZipLocal
{
    ZipHeader header;
    ulong payloadOffset;
    uint descriptorBytes; /// 0, 12, 16, 20 or 24, including any signature
}
