# Zipady 0.1.0 validation

[Zipady 0.1.0](https://github.com/jmh530/zipady/releases/tag/v0.1.0)
passed the reader, application and large ZIP64 tests on Linux, Windows
and Apple silicon. The release tag points to
[`b00fbd4`](https://github.com/jmh530/zipady/commit/b00fbd4c680f534fc38316654bc00696fa264193).
The tests include files from eight ZIP producers and archives built
specifically to exercise errors and size limits. The original set of
17 comparison cases and its expected results were unavailable.

[Run the tests](#environment-and-results) · [ZIP compatibility](#producer-compatibility) ·
[GitHub Actions](#github-actions) · [ZIP64 boundaries](#opt-in-boundary-checks) ·
[Compare with `std.zip`](#selective-io-and-memory) · [Directory size](#directory-scalability) ·
[Repeated lookups](lookups.md) · [Application files](applications.md) ·
[Reader decisions](#reader-decisions) · [Limitations](#remaining-limits-and-risks)

## Environment and results

### GitHub-hosted tests

On 2026-12-31 all four Linux and Windows jobs passed on both the
[release commit](https://github.com/jmh530/zipady/actions/runs/53005770978)
and the [tag push](https://github.com/jmh530/zipady/actions/runs/53007759000).
On Apple silicon, both the [routine suite](https://github.com/jmh530/zipady/actions/runs/53006173754)
and the [suite with large ZIP64 tests](https://github.com/jmh530/zipady/actions/runs/53006180467)
passed in manual runs.

| Hosted platform | DMD 2.114.0 | LDC 1.43.0 | Where the large ZIP64 tests ran |
| --- | --- | --- | --- |
| Ubuntu 24.04 x86-64 | Passed | Passed | Locally on Ubuntu 22.04 under WSL2 |
| Windows Server 2025 x86-64 | Passed | Passed | Locally on Windows 10 x64 |
| macOS 15 on Apple silicon | Unrun | Passed | [GitHub Actions with LDC](https://github.com/jmh530/zipady/actions/runs/53006180467/job/164124333171) |

### Installing from DUB

On Windows and Linux under WSL2, we ran the [README project](../README.md#use-zipady-in-your-own-project)
with an empty DUB cache and no selections file. DUB 1.42.0 resolved
`"zipady": "~>0.1.0"` to [0.1.0](https://code.dlang.org/packages/zipady).
The program printed `[97, 98, 99]` with DMD and LDC on both systems.

The six library modules, license and sample ZIP matched the release tag
byte for byte. DUB selected no third-party dependencies or test modules.
The downloaded manifest included the release version and explicit
defaults for the source path and configuration target types.

### Local tests

We ran the reader tests, external DUB application tests and large ZIP64
checks during development on Windows 10 build 19045 and Ubuntu 22.04
under WSL2 (Linux 6.18.58.1). We repeated the package and large ZIP64
checks on the release commit with both compilers. Both systems were
x86-64 and used DUB 1.42.0. LDC used the DMD 2.113.0 frontend and LLVM 22.1.8.

The ordinary tests run offline with DUB and a 64-bit D compiler.
Python is used for fixture generation, measurements and the optional
[package check](../CONTRIBUTING.md#check-the-packaged-examples).
Windows used Python 3.14.7 and WSL used 3.10.6.

### Reproduce the checks

Run these commands from the repository root for DMD. Replace
`--compiler=dmd` with `--compiler=ldc2` to repeat them with LDC.

```sh
dub build --compiler=dmd --build=release --skip-registry=all
dub test --compiler=dmd --skip-registry=all
cd examples
dub test --compiler=dmd --skip-registry=all
dub test --compiler=dmd --skip-registry=all --combined
dub run --compiler=dmd --build=release --skip-registry=all -- ../testdata/zip64-descriptors.zip data
dub run --compiler=dmd --build=release --skip-registry=all -- ../testdata/refill.zip x --buffers
cd ..
```

The first program prints `Verified 3 bytes`. The second prints
`140045 compressed bytes, 140000 verified decoded bytes`.

On Windows, if LDC reports an unrecognized file extension while building
the DUB test runner, try a writable `DUB_HOME` path without spaces.
The local tests used the short form of `$env:TEMP`. The explicit
`importPaths` setting in `dub.json` also avoids a quoting problem
with a trailing backslash in a path containing spaces.

### What the tests check

The [reader tests](../tests/reader.d) use the [checked-in ZIP files](../testdata).
DUB includes the tests in the `unittest` configuration only. The
[example application](../examples/source/api_test.d) creates its own
archives. It tests the public import, lookups through a `const` reference,
caller buffers and what happens when you close or reopen an archive.

| Area | Examples |
| --- | --- |
| Opening an archive | Truncation at every byte of a small ZIP, a maximum-length comment, competing end records, ZIP64 overflow, shared offsets |
| Selecting an entry | Duplicate names, names with arbitrary bytes, entries from a different archive, conflicting headers and all four descriptor lengths |
| Reading in blocks | One-byte buffers, interleaved cursors, multiple input refills, garbage collection during a read, exact compressed bytes and early close |
| Checking integrity | A valid zero CRC, an incorrect zero CRC, a CRC equal to the descriptor signature, truncated DEFLATE, extra input and incorrect output lengths |
| Enforcing limits | Exact and zero byte limits, directory limits and expansion ratios at and below the required threshold |

To regenerate the small test archives, run `python tools/fixtures.py`
with Python 3.9 or newer. Different zlib builds can produce different
compressed bytes. The [producer samples](#producer-compatibility) use
a separate generator.

### Check failures in a release build

Build in `examples` with
`dub build --compiler=ldc2 --build=release --skip-registry=all --force`.
Run `zipady-consumer` from that directory with each argument pair below.
Each invocation should fail before it prints a verified byte count.
Repeat with `--combined` and with DMD. All four builds rejected these
inputs on Windows and WSL using fresh source copies and DUB caches.

| Consumer arguments | Expected failure |
| --- | --- |
| `../testdata/late.zip x` | CRC mismatch after the last output byte |
| `../testdata/truncated.zip x` | Incomplete DEFLATE stream |
| `../testdata/mixed.zip x` | Duplicate name |
| `../testdata/bad-width.zip x` | Inconsistent descriptor width |

### Cross-compile for macOS

The local Windows checks used LDC to compile the reader, application,
tests and benchmark to object files. Create `build` first. For Intel
Macs, use `-mtriple=x86_64-apple-macosx13.0` in place of the ARM target.
Only the Apple silicon build has run on macOS.

```powershell
ldc2 '-mtriple=arm64-apple-macosx15.0' '-Isource' '-i=zipady' '-c' '-singleobj' 'examples/source/app.d' 'examples/source/buffers.d' '-of=build\arm64.o'
ldc2 '-mtriple=arm64-apple-macosx15.0' '-Isource' '-i=zipady' '-c' '-singleobj' '-O3' '-release' 'tools/measure.d' '-of=build\measure-arm64.o'
```

## Producer compatibility

The [ten sample archives](../testdata/producers) come from eight ZIP
producers. Each contains a directory, an empty file, 6,144 bytes of
compressible text, a file named `café.txt` and a three-byte binary file.

The [reader tests](../tests/reader.d) compare names, header fields,
decoded bytes and descriptor lengths. They read the compressed data
seven bytes at a time and check that the payload and descriptor end
at the next local header or the central directory.

| Producer on Windows | Sample | Observed format |
| --- | --- | --- |
| 7-Zip 19.00 | `7zip` | Store and DEFLATE, UTF-8 name, no descriptors |
| Info-ZIP 3.0 from Rtools44 | `infozip`, `infozip64` | Classic and forced ZIP64. The forced variant uses two local size sentinels and only the expanded size sentinel in the directory. |
| bsdtar / libarchive 3.8.9 | `bsdtar`, `bsdtar64` | CP437 with 16-byte descriptors and UTF-8 with 24-byte descriptors respectively. The directory entry has no descriptor. |
| Python 3.14.7 zipfile | `python-stream` | Non-seekable stream, mixed 16-byte and 24-byte descriptors, local ZIP64 extras for two members and classic end record |
| .NET 10.0.14 System.IO.Compression via PowerShell 7.6.9 | `dotnet-stream` | Output pipe, Store for empty entries and 16-byte descriptors on the three DEFLATE entries |
| Phobos std.zip from DMD 2.114.0 | `phobos64` | ZIP64 end records and classic member sizes without descriptors |
| Go 1.27.5 archive/zip | `go-stream` | 16-byte descriptors on all four files, including the stored binary file. Only the accented name sets the UTF-8 flag. |
| OpenJDK 27.0.1.1 java.util.zip | `java-stream` | DEFLATE, UTF-8 flag and 16-byte descriptors on all five entries, including the directory and empty file |

All the descriptors in this table have a signature. The generated test
archives also cover descriptors without one. To look up `café.txt` in
the CP437 example, pass the byte `0x82` for `é`. The UTF-8 example uses
`0xc3 0xa9` instead.

An additional Windows check used bsdtar 3.8.9 to archive an empty file
and a 12-byte text file, with and without `--options zip:zip64`. DMD
and LDC builds verified both archives. After changing the empty file's
64-bit size in the descriptor, both builds rejected the entry for raw
and decoded reads.

### Recreate the samples

The ordinary tests use the checked-in files. To regenerate all of them
on Windows, put the listed tools on PATH, including Rtools44's `zip` and
Windows `tar` (bsdtar). The [generator](../tools/producers/generate.py)
checks the five names and file contents with Python before copying the
archives to the output directory.

```powershell
python tools/producers/generate.py build/producers --seven-zip 'C:\Program Files\7-Zip\7z.exe'
```

To regenerate just the [Go](../tools/producers/gozip.go) and
[Java](../tools/producers/ZipSample.java) samples, put Python, Go and
a JDK on PATH and run the following command.

```powershell
python tools/producers/generate.py build/producers --only go java
```

Each of the two tools reproduced its own archive byte for byte on Windows.
Other tools or versions may change timestamps, ordering or compressed
bytes. Review the differences before replacing a sample.

### Go and OpenJDK distributions

On Windows, a separate DMD program opened each entry in the two
toolchain downloads and called `verifyRemaining()`. Both downloads
matched their publishers' SHA-256 checksums. They are excluded from
the repository.

| Distribution | Entries verified | Decoded bytes |
| --- | ---: | ---: |
| [Go](https://go.dev/dl/) `go1.27.5.windows-amd64.zip` | 15,674 | 247,623,631 |
| [OpenJDK](https://jdk.java.net/27/) `openjdk-27.0.1.1_windows-x64_bin.zip` | 563 | 392,955,165 |

## GitHub Actions

The [workflow](../.github/workflows/ci.yml) runs Linux and Windows jobs
on pushes and pull requests. Each job installs the compiler, runs the
reader tests, builds the example application in separate and combined
modes and runs both release examples. The DUB commands disable registry
access. The macOS job also runs both readers on a [small ZIP](../testdata/benchmark.zip)
to check that the memory measurement returns a positive value.

Open [Reader CI](https://github.com/jmh530/zipady/actions/workflows/ci.yml),
select **Run workflow** and choose the branch. Both options default to off.

| Run macOS only | Include large ZIP64 tests | Jobs |
| --- | --- | --- |
| Off | Off | Four Linux and Windows jobs, as on a push |
| Off | On | Four Linux and Windows jobs with boundary checks |
| On | Off | One Apple silicon job with LDC |
| On | On | One Apple silicon job with LDC and boundary checks |

**Run macOS manually before each release.** Check that the run passes
on the commit you intend to release. For boundary coverage on all
platforms, start two runs with **Include large ZIP64 tests** enabled,
one for each platform selection. Each job uses Python 3.14 to create
the archives on its own runner. The archives stay on that runner.

## Opt-in boundary checks

The large tests generate three archives with different entry counts
and two independent files for the 4 GiB checks. Use a filesystem that
supports sparse files. The offset test creates a file with a logical
size above 4 GiB. The expansion test decodes over 4 GiB through a
256 KiB buffer.

From the repository root, generate the files once. The following
commands use `python`. Substitute `python3` if needed.

```sh
python tools/fixtures.py --large build/large
```

On Linux, compile and run the test program with each compiler.

```sh
ldc2 -O3 -Isource -i=zipady tests/large.d -of=build/check-linux
build/check-linux build/large
dmd -O -Isource -i=zipady tests/large.d -ofbuild/check-dmd-linux
build/check-dmd-linux build/large
```

On Windows the generator marks the offset file as sparse. Use PowerShell
to build and run the same checks.

```powershell
ldc2 '-O3' '-Isource' '-i=zipady' 'tests/large.d' '-of=build\large-check.exe'
./build/large-check.exe build/large
dmd '-O' '-Isource' '-i=zipady' 'tests/large.d' '-ofbuild\large-dmd.exe'
./build/large-dmd.exe build/large
```

For 0.1.0, the four local runs on Windows and Linux and the hosted
Apple silicon run returned the same results. Earlier hosted checks at
[`a2e71b0`](https://github.com/jmh530/zipady/commit/a2e71b0f7ce394131cdf72412942fe82579b73f6)
also passed on [Linux and Windows](https://github.com/jmh530/zipady/actions/runs/52978163990)
and [macOS](https://github.com/jmh530/zipady/actions/runs/52978193116).

| Case | Observed |
| --- | --- |
| 65,534 / 65,535 / 65,536 members | Correct count, last lookup and verified empty output for each |
| Sparse Store member | Local offset 4,294,967,419, payload `ok`, 65,731 bytes read |
| Large DEFLATE member | 4,294,967,297 bytes verified through a 256 KiB buffer, final byte `!`, 4,240,188 bytes read |

The expansion test raises the decoded size limit to exactly 4 GiB plus
one byte and keeps the default `readAll` allocation limit. Python writes
classic end records up to 65,535 entries and uses ZIP64 for 65,536.

## Selective I/O and memory

How much does it cost to read a 256 KiB file when the ZIP also contains
a much larger file? In the Windows measurements below, Zipady read
327,927 bytes whether the other entry was 1 MiB or 256 MiB. At 256 MiB,
the Zipady process peaked at about 5.5 MiB and the `std.zip` process
at about 262 MiB. [Adding entries](#directory-scalability) has a
different cost because the reader keeps the directory in memory.

### Reproduce the comparison

Create `build` if necessary. The driver keeps one input at a time in
a temporary directory beside the executable. Allow 257 MiB for the
largest ZIP and enough memory to read the whole file with `std.zip`.

On Linux, run the following commands.

```sh
ldc2 -O3 -release -Isource -i=zipady tools/measure.d -of=build/measure-linux
python3 tools/measure.py build/measure-linux
```

On Windows, use PowerShell.

```powershell
ldc2 '-O3' '-release' '-Isource' '-i=zipady' 'tools/measure.d' '-of=build\measure.exe'
python tools/measure.py build/measure.exe
```

On macOS, the benchmark reads peak resident memory from `getrusage`.
In LDC 1.43.0 the first element of `ru_opaque` corresponds to
[Apple's `ru_maxrss`](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/resource.h)
in bytes. The hosted job checked a small archive. The full comparison
below has only run on Windows and WSL.

```sh
ldc2 -O3 -release -Isource -i=zipady tools/measure.d -of=build/measure-macos
python3 tools/measure.py build/measure-macos
```

### What the numbers mean

The [generator](../tools/measure.py) keeps the two entry names and
the selected 256 KiB of pseudorandom data constant. It compresses that
entry with DEFLATE and varies the size of a second, stored entry.
The [benchmark](../tools/measure.d) times opening, indexing, looking
up the name, decoding the entry and verifying its size and CRC-32.

Zipady uses `readAll`. The Phobos program reads the ZIP with `std.file.read`,
opens it with `std.zip.ZipArchive` and calls `expand`. It checks the
decoded length and CRC-32 against the directory values. Python also
checks the length and CRC returned by both programs. This comparison
uses valid archives with unique names.

Each sample runs in a new process. After one warmup pair, the driver
alternates the order for five pairs and reports the median of each
column. The timer excludes process startup and file generation. The OS
cache was left in place.

- **Bytes read** counts bytes returned to the reader, including repeated
  reads. The OS may serve some or all of them from cache.
- **Peak bytes** includes the runtime. Windows reports peak working set
  and Linux reports `VmHWM`.
- **Time** is in microseconds. Compare the two readers on the same
  platform. These historical WSL runs used a Windows-mounted filesystem.
  The two Python builds also produced compressed streams that differed
  by three bytes.

| Platform | Other MiB | Reader | Bytes read | Peak bytes | Time µs |
| --- | ---: | --- | ---: | ---: | ---: |
| Windows | 1 | Zipady | 327,927 | 5,754,880 | 424 |
| Windows | 1 | std.zip | 1,311,003 | 6,852,608 | 799 |
| Windows | 32 | Zipady | 327,927 | 5,754,880 | 425 |
| Windows | 32 | std.zip | 33,816,859 | 39,407,616 | 12,098 |
| Windows | 256 | Zipady | 327,927 | 5,750,784 | 446 |
| Windows | 256 | std.zip | 268,697,883 | 274,640,896 | 88,227 |
| WSL | 1 | Zipady | 327,924 | 3,493,888 | 4,048 |
| WSL | 1 | std.zip | 1,311,000 | 4,743,168 | 6,259 |
| WSL | 32 | Zipady | 327,924 | 3,457,024 | 3,597 |
| WSL | 32 | std.zip | 33,816,856 | 37,298,176 | 112,696 |
| WSL | 256 | Zipady | 327,924 | 3,465,216 | 4,011 |
| WSL | 256 | std.zip | 268,697,880 | 272,531,456 | 890,276 |

After the fixes through `89fcc2f`, a repeat produced the same logical
byte counts. With 256 MiB of unrelated data, Windows reported 5,763,072
peak bytes for Zipady and 274,661,376 for `std.zip`. A WSL run on native
Linux storage reported 3,551,232 and 272,674,816 bytes respectively.

## Directory scalability

A ZIP with thousands of small files can use more index memory than
a much larger ZIP with a handful of entries. To measure that cost,
use the [LDC release build](#selective-io-and-memory) with `--directory`.
On Windows, run the following command.

```powershell
python tools/measure.py build/measure.exe --directory
```

On Linux, use the Linux executable.

```sh
python3 tools/measure.py build/measure-linux --directory
```

The benchmark starts with empty, stored entries and unique 16-byte
ASCII names. It increases the count to 100,000, then increases the name
length. The names are shuffled decimal numbers padded on the left with
zeros. Longer names share longer prefixes. Each directory record takes
46 bytes plus the name. The 100,000-entry archives use ZIP64 end records.

Both readers open the ZIP, build an index, count the entries and look up
the last one by name. The driver checks the count and directory position
on every run. Neither reader expands any data.

The table gives median peak memory and elapsed time over five pairs
after one warmup. These runs used native storage on each host, LDC
1.43.0 and the Zipady index with cached name hashes.

| Platform | Entries | Name bytes | Zipady MiB | std.zip MiB | Zipady ms | std.zip ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Windows | 1,000 | 16 | 5.39 | 5.41 | 0.359 | 0.623 |
| Windows | 10,000 | 16 | 8.18 | 9.60 | 3.070 | 4.963 |
| Windows | 100,000 | 16 | 31.87 | 41.90 | 36.131 | 64.487 |
| Windows | 100,000 | 128 | 42.54 | 63.25 | 42.032 | 72.162 |
| Windows | 100,000 | 512 | 79.23 | 136.52 | 70.526 | 110.630 |
| WSL | 1,000 | 16 | 3.29 | 3.41 | 0.329 | 0.605 |
| WSL | 10,000 | 16 | 5.92 | 7.24 | 4.008 | 6.395 |
| WSL | 100,000 | 16 | 29.48 | 40.60 | 40.831 | 59.273 |
| WSL | 100,000 | 128 | 40.23 | 61.97 | 50.702 | 73.378 |
| WSL | 100,000 | 512 | 76.97 | 135.38 | 83.785 | 106.710 |

With 100,000 entries, Zipady opened the archive faster and used less
memory than `std.zip` at all three name lengths. With 512-byte names,
Zipady read 55,865,633 bytes and `std.zip` read the full 110,000,098 bytes.
The directory alone took 55,800,000 bytes. That fits the default 64 MiB
directory limit, but the process still peaked above 76 MiB on both hosts.
Set both `maxDirectoryBytes` and `maxEntries` when budgeting for metadata.

On the smallest input Zipady actually read more bytes than the file
contains. The directory fit in the initial search window and Zipady read
it again when building the index. That accounts for 127,557 bytes read
from a 108,022-byte file.

### Name index profile

Why do long names matter? At `b2997a6` the reader repeatedly compared
the same leading zeros while sorting names. A Windows build timed each
stage with `StopWatch` for 100,000 shuffled 512-byte names. These are
medians of five runs after a warmup.

| Stage | Time |
| --- | ---: |
| Locate and read the directory | 19.9 ms |
| Parse the entries | 17.4 ms |
| Sort and check file offsets | 3.7 ms |
| Copy and sort the name index | 280.1 ms |

Moving the digits that distinguished the names to the beginning brought
the last stage down to 71.1 ms. The reader now hashes each name once and
stores the result in one extra `size_t` per entry. It compares name bytes
only when the hashes match. Tests force hash collisions and compare
lookup results with a linear scan.

For the comparison below, two Windows release builds ran without the
stage timers. Both read the same 100,000-entry archives. The table shows
medians for six alternating pairs after one warmup pair.

| Name layout | Before (`b2997a6`) ms | Cached hash ms |
| --- | ---: | ---: |
| Shuffled, 16 bytes | 142.2 | 41.1 |
| Shuffled, 128 bytes | 191.0 | 45.5 |
| Shuffled, 512 bytes | 329.2 | 72.8 |
| Shuffled, 512 bytes with differing digits first | 113.4 | 70.0 |
| Shuffled paths across 97 folders | 104.2 | 35.5 |
| Already sorted, 16 bytes | 41.6 | 36.9 |

The largest improvement came with long shared prefixes. Both builds
peaked near 79 MiB for the shuffled 512-byte names. The timings include
index construction and one lookup. The [repeated lookup benchmark](lookups.md)
measures an already open archive, including cases with duplicate names.

### Retaining a closed archive

On Windows, keeping a closed archive alive at `83d95fb` retained about
25.7 MB of D heap memory. After `close` began dropping the two indexes,
the same test retained about 70 KB. DMD and LDC release builds agreed.

The test used 100,000 empty Store entries, 16-byte names and a four-byte
archive comment. A worker opened and closed the archive, then exited to
remove stack references. The main thread kept only the closed archive,
ran two collections and read `GC.stats.usedSize`. This measures live
D heap memory after collection. Keeping even one entry can still retain
the [directory buffer](api.md#close-an-archive).

The remaining 70 KB included the end-record search buffer. At `b641837`
even an empty comment referred to that buffer. Zipady now copies the
comment and returns null for an empty one.

To isolate that change, Windows builds with `-O -release` measured
`GC.sizeOf(GC.addrOf(archive.comment.ptr))` after close. DMD and LDC
reported the same allocation sizes. Other allocators may round
differently.

| Fixture | Comment bytes | At `b641837` | After copying the comment |
| --- | ---: | ---: | ---: |
| `refill.zip` | 0 | 69,632 | 0 |
| `refill.zip` with the end-record comment length set to four and `note` appended | 4 | 69,632 | 16 |
| `comment.zip` | 65,535 | 69,632 | 69,632 |

## Reader decisions

The format reference is [PKWARE APPNOTE 6.3.10](https://pkware.cachefly.net/webdocs/APPNOTE/APPNOTE-6.3.10.TXT),
especially sections 4.3.7–4.3.9, 4.3.12–4.3.16, 4.4 and 4.5.3.

### Finding the directory

A classic end record occupies 22 bytes followed by up to 65,535 bytes
of comment. Zipady searches the last 65,557 bytes for records whose
comment ends exactly at the end of the file. A small ZIP can fit entirely
in that search window.

The signature can also appear inside a comment or a stored file. Zipady
checks the disk numbers, record count and directory location of each
candidate. If two candidates remain, it reads up to 4 KiB at a time
to check that the declared records fill the proposed directory exactly.
These checks respect the entry and directory limits and avoid building a
second index. If both interpretations still fit, opening the ZIP fails.

A count of 65,535 can be a real classic ZIP count. Zipady checks where
the directory ends before looking for a ZIP64 locator. When ZIP64 records
are present, any ordinary fields that still contain actual values must
agree with their ZIP64 counterparts.

### Entry order and lookup

In the [mixed archive](../testdata/mixed.zip), the first entry in the
directory comes second on disk. Zipady keeps directory order for `entryAt`
and `findAll`. It uses file offsets to check that each header and payload
can fit before the next record. Two entries cannot share a local header.

A separate name index sorts by the cached hash, the original name bytes
and the directory index. A matching hash alone never establishes a match.
See the [name lookup measurements](#name-index-profile) for the effect
on long names.

### Local headers and descriptors

Looking up an entry by name or index leaves its local header unchecked.
When you call `local`, `openEntry` or `openCompressed`, Zipady checks that
the local name, flags and compression method agree with the directory.
`readAll` and `readAllInto` call `openEntry` internally. Zipady also checks
lengths, CRC and any data descriptor against the available space and the
directory values.
Local timestamps and extra fields can differ. With bit 3 set, the local
header can contain zero placeholders for the CRC and sizes.

Zipady reads each extra field using its declared length. In the ZIP64
field, values appear in specification order for the corresponding
placeholders. A local ZIP64 size field must contain both sizes.

The reader looks for a descriptor immediately after the compressed data.
The signature is optional and a CRC can equal the signature. Zipady
checks both interpretations against the expected CRC and sizes.

| Size information | Allowed descriptor sizes |
| --- | --- |
| Local ZIP64 size pair or either directory size uses a ZIP64 placeholder | 64-bit sizes |
| Classic sizes with a ZIP64 end record or ZIP64 local header offset | 32-bit or 64-bit sizes |
| Classic sizes and offsets with a classic end record | 32-bit sizes |

For an empty entry, the first part of a 64-bit descriptor can also be
a complete 32-bit descriptor. When both widths are possible, Zipady
accepts the shorter form only if it ends at the next record. If bytes
follow it, the full 64-bit descriptor must match. This can reject a
padded 32-bit descriptor. Removing exactly the final eight bytes of a
64-bit descriptor can leave a valid 32-bit one, indistinguishable on disk.

### File reads and DEFLATE

Windows uses synchronous `ReadFile` calls with explicit `OVERLAPPED`
offsets. POSIX uses `pread` and sets close-on-exec when opening the file.
The POSIX test checks `FD_CLOEXEC`. The Darwin flag comes from
[Apple's fcntl.h](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/fcntl.h).
Zipady checks the available space before adding lengths to offsets.
The expansion ratio check uses division to avoid overflow.

Raw cursors from `openCompressed` skip zlib entirely. To decode a DEFLATE
entry, `openEntry` initializes zlib with `etc.c.zlib.inflateInit2(stream, -15)`.
The stream stays at one native address allocated with `calloc`.
Closing the cursor calls `inflateEnd` and `free`. A finalizer releases
the stream if the caller forgets to close it. Zipady clears borrowed
buffer pointers after each call to zlib.

The reader counts input and output separately with 64-bit counters
because zlib's totals can wrap on Windows. Once the declared output
size is reached, a private one-byte buffer detects any additional output.
Unconsumed input also fails verification, whether still in the file or
already buffered. Zipady reads the result of `std.digest.crc.CRC32`
in little-endian order.

The public read methods work in `@safe` code. The `@trusted` code covers
OS calls, conversion of a newly allocated buffer to immutable storage,
and native zlib state and calls. The tests and external application
compile `tryReadInto` loops with `@safe nothrow @nogc`. This checks
D garbage-collected allocation. It cannot measure zlib's native allocations.

## Remaining limits and risks

- **Archive format.** Zipady supports one disk, Store and DEFLATE. It
  rejects encryption, signed or compressed central directories and
  trailing junk. A prefix works only if the stored offsets already
  account for it. Zipady does not repair archives or adjust offsets.
- **Validation.** Opening a ZIP checks its directory. Inspecting or opening
  an entry checks its local header. Only a complete decoded read verifies
  the contents. Strict checks can reject files that more permissive
  readers accept. Zipady preserves unknown, well-formed extra fields.
- **Memory and concurrency.** Keep the file unchanged and use one thread
  per open archive. The [limits](api.md#resource-limits) apply to the
  directory and individual entries. They cannot bound total memory or
  the combined work of reading many entries.
- **Coverage.** The 17 original comparison cases are unavailable.
  The [producer tests](#producer-compatibility) cover the listed versions
  and settings. Intel macOS has only been cross-compiled. The full
  performance comparison has run on Windows and WSL.
