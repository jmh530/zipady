/// Public metadata and resource policy.
module zipady.types;

@safe:

/// Inclusive limits copied by openZip. Set individual fields before opening the file.
struct ZipOptions
{
    ulong maxEntries = 1_000_000;         /// Index at most one million entries by default.
    ulong maxDirectoryBytes = 64UL << 20; /// Central directory byte limit, initially 64 MiB.
    ulong maxAllocation = 256UL << 20;    /// Output allocated by readAll, initially 256 MiB.
    ulong maxExpandedBytes = 1UL << 30;   /// Decoded bytes per member, initially 1 GiB.
    ulong maxExpansionRatio = 10_000;     /// Maximum decoded/compressed ratio. Zero disables this check.
}

/// Machine-readable outcomes for ZipException and both cursors' tryReadInto methods.
enum ZipStatus
{
    ok,             /// Successful read, including EOF and empty requests.
    closed,         /// Archive or cursor closed.
    io,             /// File open, size or positioned read failed.
    invalid,        /// Invalid path or inconsistent archive structure.
    unsupported,    /// Unsupported disk layout, method or flags.
    limit,          /// A resource limit would be exceeded.
    missing,        /// Required name or ordinal absent.
    ambiguous,      /// Multiple entries match a single-entry lookup.
    stale,          /// Null entry or entry from another snapshot.
    bufferTooSmall, /// readAllInto needs a larger destination.
    deflate,        /// Raw inflate failed to initialize or complete.
    sizeMismatch,   /// Compressed or expanded length disagrees with the stream.
    crcMismatch     /// Decoded bytes have the wrong CRC-32.
}

/// Branch on status. Diagnostic text may change.
class ZipException : Exception
{
    immutable ZipStatus status; /// Reason the operation failed.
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
    ushort versionNeeded; /// ZIP version needed for extraction.
    ushort flags;         /// General purpose flags, including bit 3 for a descriptor.
    ushort method;        /// Compression method number.
    ushort modTime;       /// Packed DOS modification time.
    ushort modDate;       /// Packed DOS modification date.
    uint crc32;           /// CRC field, possibly a local placeholder.
    uint compressed32;    /// Compressed size field before ZIP64 resolution.
    uint uncompressed32;  /// Expanded size field before ZIP64 resolution.
    immutable(ubyte)[] rawName; /// Original name bytes.
    immutable(ubyte)[] extra;   /// Complete extra fields, including field IDs and lengths.
}

/// Identity is the object itself. Each open creates distinct entries in directory order.
final class ZipEntry
{
    package this() {}
    package
    {
        ZipHeader header;
        ulong compressed, expanded, offset, bound;
        size_t ordinal, nameHash;
        ushort madeBy, internalAttrs;
        uint externalAttrs;
        bool mayUseWideDescriptor;
        immutable(ubyte)[] note;
    }

    @property const nothrow @nogc
    {
        /// Zero-based position in the central directory.
        size_t index() { return ordinal; }
        /// Central fields as recorded, including size sentinels.
        ZipHeader central() { return header; }
        /// Original central name bytes used for lookup.
        immutable(ubyte)[] rawName() { return header.rawName; }
        /// Byte view for convenient exact lookup. May contain invalid UTF-8.
        string name() { return cast(string) header.rawName; }
        /// Original member comment bytes.
        immutable(ubyte)[] comment() { return note; }
        /// Creator platform and ZIP version as a packed field.
        ushort versionMadeBy() { return madeBy; }
        /// Internal file attributes from the central directory.
        ushort internalAttributes() { return internalAttrs; }
        /// Platform-dependent external file attributes.
        uint externalAttributes() { return externalAttrs; }
        /// Compression method number. The reader supports Store (0) and DEFLATE (8).
        ushort method() { return header.method; }
        /// Expected CRC-32 of the decoded bytes, including a possible zero.
        uint crc32() { return header.crc32; }
        /// Resolved payload byte count, excluding any descriptor.
        ulong compressedSize() { return compressed; }
        /// Resolved decoded byte count, verified only after a complete read.
        ulong uncompressedSize() { return expanded; }
        /// Absolute file offset of the local header.
        ulong localOffset() { return offset; }
    }
}

/// Available after selecting and validating a local record.
struct ZipLocal
{
    ZipHeader header;     /// Local fields as recorded, including placeholders.
    ulong payloadOffset;  /// Absolute offset of the first payload byte.
    uint descriptorBytes; /// 0, 12, 16, 20 or 24, including any signature
}
