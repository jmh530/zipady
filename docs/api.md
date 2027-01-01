# Zipady reader API

For creation, copying and replacement, see the [writer guide](writing.md).

Use `import zipady;` for the types and functions below. To try the examples,
start with the [demo project](../README.md#use-zipady-in-your-own-project)
and the [sample archive](../testdata/mixed.zip).

[Look up an entry](#select-a-member) · [Read and verify](#read-and-verify) ·
[Inspect headers](#inspect-metadata) · [Set limits](#resource-limits) ·
[Handle errors](#handle-failures)

## Open an archive

`openZip(path, options)` opens a local file and returns a `ZipArchive`.
You can omit `options` to use the [default limits](#resource-limits).
Zipady copies the options and indexes the central directory, the list of
entries near the end of the ZIP file. Looking up an entry uses only
that index. Zipady checks the local header when you call
[`archive.local(entry)`](#inspect-metadata) or open the entry for reading.

Use `scope(exit)` to close the archive even if a lookup or read throws.
This function returns a verified array that the caller can keep.

```d
import zipady;

ubyte[] load(string path, string name) @safe
{
    auto archive = openZip(path);
    scope(exit) archive.close();
    const entry = archive.requireOne(name);
    return archive.readAll(entry);
}
```

Relative paths start at the process working directory. A NUL in a path
or invalid UTF-8 in a Windows path raises a `ZipException` with status
`ZipStatus.invalid`. On POSIX systems, Zipady passes the path bytes to `open`.

Keep the file unchanged and use each open archive from one thread.
An open handle gives Zipady access to the file throughout the read.
It does not preserve a copy of the file if another program modifies it.

## Select a member

Choose a lookup based on what you know about the archive. The status
names in this table refer to [`ZipException.status`](#handle-failures).

| Call | When to use it | No match | More than one match |
| --- | --- | --- | --- |
| `archive.requireOne(name)` | You need exactly one entry. | `missing` | `ambiguous` |
| `archive.find(name)` | The entry is optional. | `null` | `ambiguous` |
| `archive.findAll(name)` | You want every entry with that name. | Empty array | All matches in directory order |
| `archive.entryAt(i)` | You know the zero-based directory index. | `missing` | Each index identifies one entry. |

`archive.length` counts every entry, including duplicates.
`archive.entries` copies the array of entry references. You can reorder
that copy without changing the index. To visit entries without copying
the array, loop over `0 .. archive.length` and call `archive.entryAt(i)`.

Names are sequences of bytes. Pass a `const(char)[]` or `const(ubyte)[]`.
For example, if the ZIP stores `docs/intro.txt`, look it up with the
forward slash even on Windows. Zipady preserves case, separators and
encoding. `entry.rawName` gives you the exact bytes. `entry.name` views
those same bytes as a D string, which can contain invalid UTF-8.
Never use an archive name directly as an extraction path.

Two entries with the same name can have different contents. Compare entry
references with `is`. Each `openZip` call creates a new set of entries.
If you reopen a file, look up the entry again. Passing the old entry to the
new archive raises a `ZipException` with status `stale`.

A function that only looks up entries can take a `const ZipArchive`.
It returns read-only references. All read operations accept a `const ZipEntry`
but need a mutable archive.

```d
const(ZipEntry) select(const ZipArchive archive, string name) @safe
{
    return archive.requireOne(name);
}
```

### Choose between duplicate names

The sample archive contains two entries named `x`. Both `requireOne("x")`
and `find("x")` throw a `ZipException` with status `ZipStatus.ambiguous`.
To see both entries, replace the last three lines inside `main` in the
[demo project](../README.md#use-zipady-in-your-own-project) with this loop.

```d
foreach (entry; archive.findAll("x"))
    writeln(entry.index, " ", entry.uncompressedSize, " bytes");
```

The output follows the order in the ZIP directory.

```text
0 6 bytes
1 5 bytes
```

The six-byte entry contains `second` and the five-byte entry contains
`first`. The program that wrote this ZIP listed the entries in the
opposite order from their data on disk. To read the five-byte entry,
use `archive.readAll(archive.entryAt(1))`.

## Read and verify

| Call | Result | Use it when |
| --- | --- | --- |
| `archive.readAll(entry)` | A verified `ubyte[]` | You want Zipady to allocate the result. |
| `archive.readAllInto(entry, dst)` | A verified byte count of type `size_t` | You have space for the entire entry. |
| `archive.openEntry(entry)` | An `EntryCursor` | You want to process the decoded data a block at a time. |
| `archive.openCompressed(entry)` | A `CompressedCursor` | You need the original bytes stored in the ZIP. |

### Reuse a buffer

The `forced` entry in the sample archive contains three bytes. Replace
the calls to `readAll` and `writeln` in the demo with the following code.
The fourth byte keeps its original value.

```d
ubyte[4] buffer = 42;
auto n = archive.readAllInto(entry, buffer[]);
assert(n == 3);
assert(buffer[] == [97, 98, 99, 42]);
```

If the destination is too small, `readAllInto` reports `bufferTooSmall`
before writing anything. An integrity error can occur after it has
written data. Discard the result on failure.

### Read in blocks

Each call to `openEntry` or `openCompressed` starts a new cursor at the
beginning of the entry. You can alternate reads between cursors on the
same thread. Assigning a cursor to another variable gives you a second
reference to the same position.

`cursor.readInto(dst)` borrows the buffer for one call and returns the
number of bytes written. Process only `dst[0 .. n]`. A short read can
occur before the end. An empty buffer always gives you zero bytes on
a successful call and leaves the cursor where it was.

For a decoded cursor, **read with a nonempty buffer until the call
succeeds and returns zero**. At that point `cursor.verified` is true.
Zipady has checked both lengths and the CRC-32, even when the expected
CRC is zero. For DEFLATE, the decoder must also reach the end of the
stream and consume exactly the declared compressed bytes.

If you stop after the first block, `cursor.verifyRemaining()` reads
and discards the rest and performs the same checks. Closing the cursor
instead leaves the unread data unchecked. A CRC error can surface after
the last block, so wait for verification before committing a result.
The [streaming example](../README.md#stream-a-member) prints its total
only after the final read succeeds.

### Read compressed bytes

`openCompressed` checks the local record, then returns only the bytes
between the header and the end of the compressed data. This excludes
the descriptor and any padding. For Store those bytes are the file
contents. For DEFLATE they are the raw compressed stream.

A successful zero-byte read into a nonempty buffer means the raw cursor
has reached the end of that region. It gives no assurance about the
decoded size, DEFLATE stream or CRC. Only the decoded cursor provides
`verified` and `verifyRemaining()`.

### Check the status without throwing

Both cursor types offer `tryReadInto(dst, n)`. Check the returned
`ZipStatus` before using `n`. On failure `n` is zero and subsequent
reads report the same error until close.

This helper counts the remaining decoded bytes. With a fresh cursor it
counts the whole entry. On error the `out` parameter stays zero, even
if an earlier read filled the buffer.

```d
ZipStatus countVerified(EntryCursor cursor, out ulong total) @safe nothrow @nogc
{
    ubyte[8192] buffer;
    ulong count;
    while (true)
    {
        size_t n;
        auto status = cursor.tryReadInto(buffer[], n);
        if (status != ZipStatus.ok) return status;
        if (n == 0) break;
        count += n;
    }
    total = count;
    return ZipStatus.ok;
}
```

The compiler checks that `tryReadInto` can run without allocating on
the D garbage-collected heap. Opening an archive or a cursor allocates.
The throwing interface can allocate an exception and zlib can allocate
native memory during a read. The [buffer example](../examples/source/buffers.d)
uses `@safe nothrow @nogc` loops for both cursors.

## Inspect metadata

A ZIP contains a directory record for each entry and a local header
just before its data. When a program writes a ZIP to a pipe, it may
only learn the sizes and CRC after writing the data. It can leave
placeholders in the local header and put the values in a **data
descriptor** after the data.

`entry.central` returns the directory header as stored. Calling
`archive.local(entry)` reads and checks the local header and any
descriptor. It returns a `ZipLocal` without decoding the file. You can
list an entry even if its compression method prevents you from opening it.

| Value | Meaning |
| --- | --- |
| `archive.comment` | Original archive comment bytes, or `null` when empty |
| `entry.index`, `rawName`, `name`, `comment` | Directory position, name bytes, string view and entry comment |
| `entry.method`, `crc32` | Compression method (0 for Store, 8 for DEFLATE) and expected CRC-32 |
| `entry.compressedSize`, `uncompressedSize`, `localOffset` | Resolved 64-bit sizes and absolute file offset of the local header |
| `entry.versionMadeBy`, `internalAttributes`, `externalAttributes` | Creator and attribute fields as stored |
| `entry.central`, `local.header` | Directory and local copies of `ZipHeader`, where `local = archive.local(entry)` |
| `local.payloadOffset` | Absolute file offset of the first byte of stored or compressed data |
| `local.descriptorBytes` | Descriptor length including any signature, or zero if absent |

Both headers expose `versionNeeded`, `flags`, `method`, `modTime`,
`modDate`, `crc32`, `compressed32`, `uncompressed32`, `rawName` and
`extra`. ZIP64 can store the actual sizes in extra fields. Use the
resolved sizes on the entry when deciding how much memory you need.

## Resource limits

By default you can stream a 300 MiB entry but `readAll` will reject it
because the result would exceed 256 MiB. If you already have a 300 MiB
buffer, `readAllInto` can use it. Both streaming and `readAllInto` still
check the decoded size and expansion ratio.

To set lower limits, replace the `openZip` line in the demo with these
two lines. Now you can stream up to 128 MiB per entry and `readAll` can
allocate up to 8 MiB.

```d
auto options = ZipOptions(maxAllocation: 8UL << 20, maxExpandedBytes: 128UL << 20);
auto archive = openZip(args[1], options);
```

The archive copies the options. A value equal to a limit is allowed.

| Field | Default | What it limits |
| --- | ---: | --- |
| `maxEntries` | 1,000,000 | Number of directory entries, including duplicates |
| `maxDirectoryBytes` | 64 MiB | Size of the central directory on disk |
| `maxAllocation` | 256 MiB | Size of the result allocated by `readAll` |
| `maxExpandedBytes` | 1 GiB | Decoded size of one entry |
| `maxExpansionRatio` | 10,000 | Decoded size divided by compressed size for one entry |

Set `maxAllocation` to zero to require a caller buffer or streaming for
nonempty entries. Only `maxExpansionRatio` treats zero as disabling the
check. Raw cursors skip the output allocation and expansion checks.

The directory, entry objects and name index take memory even if you
never open an entry. Each cursor that decodes DEFLATE data uses a 64 KiB
input buffer and native zlib state. A raw cursor needs neither. These
limits put no ceiling on total memory or on the sum of all entries you
read. See the [directory measurements](validation.md#directory-scalability)
for examples of how entry count and name length affect memory.

## Close an archive

Close cursors before the archive, normally with `scope(exit)` as in the
[streaming example](../README.md#stream-a-member). You can call `close()`
more than once. Closing the archive invalidates open cursors. Close each
cursor separately to free its native resources. A completed cursor keeps
its verification result.

Closing the archive releases the file and drops its indexes. Directory
operations, including `length` and name lookups, then report `closed`.
You can still use saved entries for metadata and inspect `archive.closed`,
`archive.comment` and `archive.bytesRead`. The byte counter includes
repeated reads of the same file region.

`entry.rawName`, `entry.comment` and `entry.central.extra` are slices
of the directory buffer. Even one entry or slice can keep the whole
buffer alive. To save just a name, use `entry.rawName.idup` and let
the entry go out of scope. The archive comment has separate storage.

## Handle failures

Catch `ZipException` and check `.status`, or use the status returned by
`tryReadInto`. Use the symbolic `ZipStatus` names in application code.
Diagnostic text and numeric values can change.

| Status | Meaning |
| --- | --- |
| `ok` | Successful call, including an empty request or end of input |
| `closed` | The archive or cursor has been closed. |
| `io` | Opening, sizing or reading the file failed. |
| `invalid` | The path is invalid or the ZIP records are inconsistent, truncated or overlapping. |
| `unsupported` | The disk layout, flags or compression method are unsupported. |
| `limit` | The operation would exceed a configured limit. |
| `missing` | The required name or index was absent. |
| `ambiguous` | More than one entry matched a single-entry lookup. |
| `stale` | The entry is null or belongs to a different open archive. |
| `bufferTooSmall` | The destination cannot hold the whole entry. No bytes were written. |
| `deflate` | The DEFLATE decoder could not start or finish the stream. |
| `sizeMismatch` | The number of compressed or decoded bytes differs from the declared size. |
| `crcMismatch` | The CRC-32 of the decoded bytes differs from the expected value. |

CRC-32 helps detect accidental corruption. It cannot establish who
created the archive or whether someone deliberately altered it.

## Generate the API reference

Run `dub build --build=docs --skip-registry=all` from the repository
root. Open `docs/package.html` in a browser and follow the links to
the archive, entry, cursor and writer declarations.
