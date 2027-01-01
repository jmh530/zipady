# Writing and editing ZIP files

The development version adds `createZip` and `ZipWriter` to `import zipady;`.
Use a [local dependency](../README.md#developing-zipady) until 0.2.0 ships.
All examples take a **new destination path**. Use one writer per file and
one thread per writer.

## Create a small archive

```d
import zipady;
import std.string : representation;

void createSmall(string path) @safe
{
    auto w = createZip(path);
    scope(exit) w.abort();
    w.add("hello.txt", "Hello!\n".representation);
    w.add("empty", null, ZipMethod.store);
    w.commit();
}
```

New names must be nonempty UTF-8 without NUL. Zipady sets the UTF-8
flag and uses a fixed DOS time of 1980-01-01 at midnight. Duplicate
names are allowed. `add` runs the same begin, write and finish operations
as the streaming API.

## Stream a large member

```d
import zipady;

void writeLarge(Chunks)(string path, Chunks chunks)
{
    auto w = createZip(path);
    scope(exit) w.abort();
    w.beginEntry("xl/worksheets/sheet1.xml", ZipMethod.deflate, 6);
    foreach (chunk; chunks) w.write(chunk);
    w.finishEntry();
    w.commit();
}
```

Pass a range of byte slices, for example `file.byChunk(64 * 1024)` or
the output of a row serializer. The caller supplies all XML and other
workbook parts. Each `write` consumes its slice before returning, so
the producer can refill the same buffer immediately. Empty writes are fine.

DEFLATE defaults to zlib's level `-1`. Levels 0 through 9 are accepted.
Level 0 still emits a raw DEFLATE stream. Use `ZipMethod.store` without
a level to write the original bytes. Zipady tracks the CRC-32, decoded
size and output position independently of zlib's platform-sized totals.

## Replace one member

```d
import zipady;

void edit(Chunks)(string original, string destination, size_t index, Chunks chunks)
{
    auto src = openZip(original);
    scope(exit) src.close();
    const target = src.entryAt(index);
    auto w = createZip(destination, src.comment);
    scope(exit) w.abort();

    foreach (i; 0 .. src.length)
    {
        const e = src.entryAt(i);
        if (e is target)
        {
            w.beginReplacement(src, e);
            foreach (chunk; chunks) w.write(chunk);
            w.finishEntry();
        }
        else w.copyCompressed(src, e);
    }
    w.commit();
}
```

The [tested consumer](../examples/source/rewrite.d) also works with a
file's `byChunk`. To select a unique name, use `src.requireOne(name)`.
Index or compare identities when names repeat. An entry from a second
open of the same file fails with `ZipStatus.stale`. Use `continue` to
omit an entry or call `add` wherever a new entry belongs. Directory order
follows the order of the writes.

To try this on an existing ZIP, build the [test driver](#validation).
These commands copy every entry, then independently replace the second
entry of the original archive with bytes from a file. The driver verifies
each result with Zipady after closing it.

```sh
build/interop.exe copy copy.zip original.zip
build/interop.exe replace edited.zip original.zip 1 replacement.bin
```

### Verification and preservation

`copyCompressed` shares the reader's `openCompressed` implementation.
It reads the local metadata and compressed payload once each. It
validates record structure, including any descriptor, and trusts the
source sizes and CRC. Damaged contents can survive a successful copy.
For a verified copy, keep the source unchanged and verify **before**
copying each member. This reads its payload twice and decodes it once.

```d
auto cursor = src.openEntry(e);
scope(exit) cursor.close();
cursor.verifyRemaining();
w.copyCompressed(src, e);
```

The [reader limits](api.md#resource-limits) still apply. In particular,
increase `ZipOptions.maxExpandedBytes` for verified reads above 1 GiB.
Raw copying skips expansion limits. Replacements validate the old local
record and stream new contents with the old method. They skip the old
payload entirely.

| Field | Output |
| --- | --- |
| Untouched payload | Byte-for-byte identical, including the original DEFLATE bitstream |
| Names and comments | Original bytes and UTF-8 flag. Pass `src.comment` explicitly for the archive comment |
| Times and attributes | Local and central DOS dates and times, creator field and internal and external attributes retained |
| Headers | New offsets, sizes, CRC fields, extraction version and ZIP64 records. No descriptors. Replacement clears DEFLATE tuning bits |
| Extra fields | Local and central fields handled separately. Rebuild ZIP64 and drop alignment fields (0xd935 and 0xa11e). Preserve other well-formed fields on copies, including padding |
| Replacement extras | Keep NTFS, extended timestamp, Unix time and owner, Unicode path and Unicode comment fields (0x000a, 0x5455, 0x5855, 0x7855, 0x7875, 0x7075, 0x6375). Drop other fields that may describe the old contents |

Zipady cannot interpret private extra fields. Check any that depend
on absolute positions. Rewriting omits prefixes, gaps and original
record framing. Whole-file bytes and signatures can change. Use this
workflow for unsigned packages. Encryption, split archives, unsupported
flags and methods other than Store and DEFLATE are rejected when the
reader checks the relevant records. There is no in-place update,
filesystem extraction or spreadsheet validation.

### Completion and failure

- Only one member can be active. Finish it before starting another,
  copying or committing. `commit` writes the central directory, end
  records and comment, then checks the OS close result.
- Writer errors throw `ZipException` and close the writer. File creation,
  write, seek and close failures report `ZipStatus.io`. Invalid call
  order reports `invalid`, reuse after close reports `closed`, and
  oversized variable fields report `limit`.
- `abort` is idempotent and checks close without completing the archive.
  Finalization only releases resources. On an earlier write failure,
  cleanup preserves the original error. Treat the output as unusable
  after any failure, even if a late close error leaves a readable file.
- Creation uses `CREATE_NEW` on Windows and `O_CREAT | O_EXCL` on POSIX.
  An existing name, hard link or symlink cannot truncate the source.
  The new file may be visible before commit. Aborting leaves it in
  place so cleanup never unlinks a path that may have been reused.
  Choose a fresh path and publish it only after a successful commit.
  Commit provides neither atomic replacement nor a power-loss guarantee.

### Classic ZIP and ZIP64

Zipady reserves a 20-byte local extra field for each streamed member,
including `add`. This is a writer implementation choice. At finish it
seeks back to patch the header. If either size reaches 0xffffffff, both
local size slots become sentinels and the reservation becomes field
0x0001 with two 64-bit sizes, as specified in
[APPNOTE 4.5.3](https://pkware.cachefly.net/webdocs/APPNOTE/APPNOTE-6.3.10.TXT).
Otherwise the classic header keeps field 0xffff with 16 zero bytes.
The payload never moves. Raw copies have known sizes and add no reservation.

Central ZIP64 fields include only the overflowing sizes or offset.
Directory size or start at 0xffffffff, or more than 65,535 members,
triggers the ZIP64 end record and locator. Exactly 65,535 entries can
remain classic. A replacement needs room for the reservation within
the 65,535-byte local extra limit. File positions must fit signed 64 bits.

The writer retains one 64 KiB work buffer, zlib state for the current
DEFLATE entry, transient headers and the serialized central directory.
Directory memory grows with entry count and metadata. Editing also keeps
the reader's index. The writer never stages payloads on disk.

## Validation

Run the [ordinary DUB tests](../CONTRIBUTING.md#run-the-offline-tests)
and the following commands from the repository root with a `build`
directory. Use DMD or LDC for interoperability. The optional large run
writes a real file just over 4 GiB and needs that much free space.

```sh
ldc2 -O -release -Isource -i=zipady tests/interop.d examples/source/rewrite.d "-of=build/interop.exe"
python tests/interop.py build/interop.exe
python tests/interop.py build/interop.exe --large
ldc2 -O3 -release -Isource -i=zipady tools/measure.d "-of=build/measure-write.exe"
python tools/measure_write.py build/measure-write.exe
```

The driver reopens every output with Zipady and verifies decoded data.
Python independently checks the ZIPs by directory position and compares
compressed slices at offsets parsed from the local headers. The ordinary
run includes copies of [five application files](applications.md#run-the-checks)
and a rewrite that replaces one worksheet in `rain.xlsx`. The D tests
also cover all four descriptor layouts, legacy name bytes, aborts, bad
CRC propagation and injected write, seek and close errors.

### Development checks on 2026-12-31

- DMD 2.114.0 and LDC 1.43.0 on Windows and Ubuntu 22.04 under WSL2
  ran the reader, writer, consumer and small interoperability tests.
  LDC cross-compiled the interoperability driver for Apple silicon.
  Native macOS and hosted release checks remain pending.
- Windows LDC and Python 3.14.7 passed separate cases for 65,534,
  65,535 and 65,536 members. A DEFLATE entry expanded to 4 GiB plus
  one byte and its compressed copy matched exactly. A third test placed
  a small entry after two 2 GiB Store members. Unit tests also check
  the exact size and offset sentinel. The small run included
  one million four-byte writes, empty and duplicate entries, Unicode,
  hard-link protection, replacement and five independent producers.
- Excel 16.0 build 19127 created an unsigned two-sheet workbook.
  All 11 parts matched after repacking, both decoded and compressed.
  A second run replaced one worksheet with externally edited XML.
  The other ten payloads matched. Excel opened both outputs read-only
  with alerts enabled and no repair prompt. The edited cell changed
  from 42 to 43. This was one synthetic workbook.
- Windows LDC `-O3 -release` ran the same v0.1.0 reader benchmark
  against the tag and writer commit `fb55f41`, alternating fresh processes
  with one warm-up and 11 timed runs. Median open and verified read
  of a 256 KiB member beside 32 MiB of unrelated data took 415 and
  423 µs respectively. Open and one lookup among 100,000 shuffled
  16-byte names took 36.19 and 36.06 ms. Byte counts and median peak
  working sets matched. Small timing differences can be noise.

### Write measurements

Windows x86-64, LDC 1.43.0, default DEFLATE, commit `fb55f41`.
Memory and throughput are medians of three fresh processes per size.
The reused 64 KiB buffer repeats bytes 0 through
255. Timing includes creation through close. This measures compressible
data, without XML generation. Peak working set includes the D runtime
and native zlib. The runner samples the isolated working and temporary
directory about every 10 ms, excluding the destination. It reports
the largest extra file usage observed across all runs. Sampling can
miss short-lived files. Python verifies each ZIP after the writer exits.

| Input MiB | ZIP bytes | Peak working set bytes | Input MiB/s | Extra disk bytes observed |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 4,516 | 5,697,536 | 254.00 | 0 |
| 32 | 130,601 | 5,734,400 | 332.88 | 0 |
| 256 | 1,041,750 | 5,742,592 | 311.04 | 0 |
