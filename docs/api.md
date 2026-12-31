# Zipady 0.1 reader API

Use `import zipady;` for all the types and functions below. The reader targets 64-bit processes. Use one thread per open archive and keep its file unchanged until close.

## Select a member

`openZip(string path, ZipOptions options = ZipOptions.init)` returns a `ZipArchive`. It opens one file handle, copies the [resource limits](../README.md#resource-policy) and indexes the central directory. Relative file paths start at the process working directory. A NUL in the path or invalid UTF-8 in a Windows path reports `ZipStatus.invalid`. POSIX paths use the supplied bytes.

The index can be queried through a `const ZipArchive` reference. Such queries return read-only entry references. Use a mutable archive to read or close the file. All member operations accept a `const ZipEntry`.

```d
import zipady;

const(ZipEntry) select(const ZipArchive index, string name) @safe
{
    return index.requireOne(name);
}

ubyte[] load(string path, string name) @safe
{
    auto archive = openZip(path);
    scope(exit) archive.close();
    const entry = select(archive, name);
    return archive.readAll(entry);
}
```

Member lookup accepts `const(char)[]` or `const(ubyte)[]` and compares names byte for byte. For example, use `archive.find("docs/intro.txt")` even on Windows if the stored name uses a forward slash. No text conversion, case folding or path normalization takes place.

| Operation | Result | Missing | Duplicate |
| --- | --- | --- | --- |
| `entryAt(i)` | Entry at zero-based central position | `missing` | Each position is distinct |
| `find(name)` | One entry | `null` | `ambiguous` |
| `findAll(name)` | New array in central order | Empty array | All matches |
| `requireOne(name)` | One entry | `missing` | `ambiguous` |

`archive.length` counts every entry. `archive.entries` copies the array of references. Use `entryAt` when you want to avoid this copy. Compare entries with `is`. An entry belongs to exactly one open archive, even when two archives refer to the same path.

## Inspect metadata

| Source | Available information |
| --- | --- |
| `archive.comment` | Original archive comment bytes, or `null` if empty. Stored separately from the end-record search buffer. |
| `entry.index`, `rawName`, `name`, `comment` | Central position and original bytes. The string view `name` can contain invalid UTF-8. |
| `entry.method`, `crc32`, `compressedSize`, `uncompressedSize`, `localOffset` | Method number, expected CRC and resolved 64-bit sizes and local header offset |
| `entry.versionMadeBy`, `internalAttributes`, `externalAttributes` | Raw creator and attribute fields |
| `entry.central` | Central `ZipHeader` as stored |
| `archive.local(entry)` | Validated `ZipLocal` with local `header`, absolute `payloadOffset` and `descriptorBytes` including any marker |

Both headers expose `versionNeeded`, `flags`, `method`, `modTime`, `modDate`, `crc32`, `compressed32`, `uncompressed32`, `rawName` and `extra`. The 32-bit fields may contain placeholders. Use the resolved entry sizes for planning reads. Local inspection checks the record layout and descriptor without reading through the payload. Listing an entry alone does not establish that it can be read.

## Read and verify

| Operation | Return value | When to use it |
| --- | --- | --- |
| `readAll(entry)` | Verified `ubyte[]` | Allocate the full result up to `maxAllocation` |
| `readAllInto(entry, dst)` | Verified `size_t` count | Fill an existing `ubyte[]`. Extra space is untouched. |
| `openEntry(entry)` | `EntryCursor` | Stream decoded bytes under the expansion limits |
| `openCompressed(entry)` | `CompressedCursor` | Read exactly the stored payload or raw DEFLATE stream, without expansion or integrity verification |

Use `readAll` for a small member, `readAllInto` to reuse a buffer large enough for the whole member, or `openEntry` to bound the output buffer size. All three enforce the per-member expansion limits. Only `readAll` applies `maxAllocation`. Raw reads bypass both kinds of limit.

Each open starts at the beginning of the member. You can interleave cursors. Assigning a cursor reference shares its current position. Both cursor types borrow the destination only during the call.

- `size_t readInto(scope ubyte[] dst)` returns the number of bytes produced. A short positive read can occur before EOF.
- `ZipStatus tryReadInto(scope ubyte[] dst, out size_t n)` is `@safe nothrow @nogc`. Check the status first. On failure `n` is zero. Discard the destination and any provisional output. A failed cursor continues reporting the failure until closed.
- An empty request consumes nothing. With a nonempty destination, a successful zero count indicates EOF. For a decoded cursor this also confirms stream completion, exact lengths and CRC. A raw cursor only confirms the end of the payload.
- Only `EntryCursor` has `verified` and `verifyRemaining()`. The latter discards unread output and finishes verification. A CRC error can still occur after the last positive read.
- `close()` is idempotent and never drains a cursor. Closing an archive invalidates its cursors. Close the cursors separately to release their native resources. A completed cursor retains its verification result.

Closing an archive drops its references to both indexes. Directory operations, including `length` and name lookups, then report `closed`. Existing entry metadata, previously returned data, `archive.closed`, `archive.comment` and `archive.bytesRead` remain available. The byte counter includes repeated reads of the same file region.

Names, comments and extra fields in central records are slices of the directory buffer. Keeping one entry or even a single such slice can keep that buffer alive. To retain just a name, copy it with `entry.rawName.idup` before dropping the entry.

## Handle failures

Catch `ZipException` and inspect `.status`, or check the value returned by `tryReadInto`. Use the symbolic `ZipStatus` names in application logic. Diagnostic text and numeric enum values are implementation details.

If a missing entry is acceptable, use `find` and check for null. A duplicate still raises a `ZipException` with status `ZipStatus.ambiguous`. If duplicates are expected, use `findAll` and select a match by its central directory index before reading.

If a decoded read fails, discard all provisional output, including bytes returned by earlier successful reads. A failed `readAllInto` may have changed the destination before detecting an integrity error.

| Status | Meaning |
| --- | --- |
| `ok` | Successful call, including EOF or an empty request |
| `closed` | Archive or cursor has been closed |
| `io` | File open, size query or positioned read failed |
| `invalid` | Invalid path, inconsistent records or invalid spans |
| `unsupported` | Unsupported disk layout, flags or compression method |
| `limit` | Directory, allocation or expansion policy exceeded |
| `missing`, `ambiguous` | Required match absent or single-entry lookup matched multiple entries |
| `stale` | Null entry or entry from another snapshot |
| `bufferTooSmall` | Destination cannot hold the whole member. No bytes were written. |
| `deflate` | Raw inflate could not initialize or complete the stream |
| `sizeMismatch` | Decoded size or consumed payload length differs from the declared size |
| `crcMismatch` | Decoded CRC-32 differs from the expected value |

See the [external consumer](../examples/source/buffers.d) for a compiler-checked read loop using caller storage. The `@nogc` guarantee applies to D GC allocation during `tryReadInto`. Opening a cursor allocates, and zlib can allocate native memory during a read.
