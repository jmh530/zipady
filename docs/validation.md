# Zipady 0.1 validation

Local checks on 2026-12-30. The initial directory was empty, without Git metadata, a project, a handoff or the context archive. The 17 pinned cases, design report and fixture CSV were unavailable. No pinned result is claimed. The offline corpus here is independent.

## Reader decisions

The reference is [PKWARE APPNOTE 6.3.10](https://pkware.cachefly.net/webdocs/APPNOTE/APPNOTE-6.3.10.TXT), especially §§4.3.7–4.3.9, 4.3.12–4.3.16, 4.4 and 4.5.3. The package import, named options, ordinary D slices, scoped close and small external DUB project follow patterns in the local dstan, cmdstand, nloptd and mir-stat checkouts.

- Search the final 22 + 65,535 bytes. For each marker whose comment ends exactly at EOF, check the central span, disk and count against the end record or ZIP64 end structures. For competing spans, walk the declared number of headers in windows of at most 4 KiB. Their signatures and record lengths must account for the exact span. Reject remaining ambiguity. Probes respect the entry and directory limits and skip construction of a second index. A classic count of 65,535 is legal when the geometry and parsed count agree. In ZIP64, check any unsaturated classic values against their replacements.
- Parse each bounded central extra as length-delimited fields. Resolve sentinel values in specification order. Use physical order to establish record bounds. Sort the separate name index by cached `hashOf(rawName)`, then by the complete bytes and central ordinal. Lookup checks the original bytes even when hashes match. Duplicate names retain their central order. Shared starts and even minimum spans that cross the next record are rejected on open.
- Validate the actual name, variable lengths, flags, method, sizes, CRC and any descriptor on selection. Local timestamps and extra bytes remain independent. Bit 3 permits zero placeholders. Local ZIP64 sizes occur as a pair. Local ZIP64 or a central size sentinel requires 64-bit descriptor sizes. A ZIP64 end record or offset also allows wide descriptors alongside classic ones. Test the optional marker and CRC separately at the exact payload endpoint. A CRC equal to the marker is legal.
- When both widths are possible for empty output, a wide descriptor can start with a complete narrow one. Accept the narrow form only if it ends at the next record. Otherwise require a complete matching wide descriptor. This rejects ambiguous padding after an empty narrow descriptor. Removing the entire final eight bytes of a wide descriptor can produce a byte-identical valid narrow record.
- Windows uses a synchronous `ReadFile` handle and explicit `OVERLAPPED` offsets. POSIX uses `pread` and requests close-on-exec atomically at open. The POSIX unit test checks `FD_CLOEXEC` on the resulting descriptor. The Darwin flag follows [Apple's fcntl.h](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/fcntl.h). Endpoints are checked by subtraction before addition. The ratio test avoids multiplication. Input and output accounting use independent 64-bit counts, including on Windows where zlib totals can wrap.
- Raw inflate uses `etc.c.zlib.inflateInit2(stream, -15)`. The native stream is allocated once with `calloc`, released by `inflateEnd` and `free`, with a finalizer as fallback. Native buffer pointers are cleared after each call. A private one-byte probe checks for additional output when the declared size is exhausted. Both unused buffered input and unread payload bytes fail verification. The running `std.digest.crc.CRC32` result is interpreted little-endian.
- Trusted boundaries are confined to the OS file layer, transferring ownership of a fresh buffer to immutable storage, and zlib calls and storage. The public reading methods are callable from `@safe` code. The unit and external consumer loops compile with `@safe nothrow @nogc` for `tryReadInto`. This checks D GC allocation at compile time and does not measure native heap traffic.

## Environment and results

| Platform | DMD 2.114.0 | LDC 1.43.0 |
| --- | --- | --- |
| Windows 10 build 19045, x86-64 | Unit, external and large checks passed | Unit, external and large checks passed |
| Ubuntu 22.04 under WSL2, Linux 6.18.58.1, x86-64 | Unit, external and large checks passed | Unit, external and large checks passed |
| macOS 15 arm64 and macOS 13 x86-64 targets | Unrun | Cross-compiled reader, consumer, tests and benchmark to object files only |

DUB 1.42.0 on both hosts. LDC used the DMD 2.113.0 frontend and LLVM 22.1.8. Python 3.14.7 on Windows generated the offline and large fixtures. The benchmark used Python 3.14.7 on Windows and 3.10.6 under WSL. Python is used for fixture generation, measurements and the optional [packaged example check](../CONTRIBUTING.md#check-the-packaged-example). The reader and normal DUB tests need no Python or registry access.

From the checkout, run the following once per platform. Put the desired compilers on PATH. If Windows LDC reports an unrecognized file extension while building a DUB test runner, try a writable DUB cache path without spaces. The Windows consumer tests used a cache under the short form of `$env:TEMP`.

```sh
dub build --compiler=dmd --build=release --skip-registry=all
dub build --compiler=ldc2 --build=release --skip-registry=all
dub test --compiler=dmd --skip-registry=all
dub test --compiler=ldc2 --skip-registry=all
cd examples
dub test --compiler=dmd --skip-registry=all
dub test --compiler=ldc2 --skip-registry=all
dub test --compiler=dmd --skip-registry=all --combined
dub test --compiler=ldc2 --skip-registry=all --combined
dub run --compiler=dmd --build=release --skip-registry=all -- ../testdata/zip64-descriptors.zip data
dub run --compiler=ldc2 --build=release --skip-registry=all -- ../testdata/zip64-descriptors.zip data
dub run --compiler=dmd --build=release --skip-registry=all -- ../testdata/refill.zip x --buffers
dub run --compiler=ldc2 --build=release --skip-registry=all -- ../testdata/refill.zip x --buffers
cd ..
```

The streaming example verified three bytes. The buffer example reported 140,045 compressed bytes and 140,000 verified bytes. The explicit DUB import path avoids a Windows LDC response-file quoting problem with a trailing backslash inside a path containing spaces.

The local release check used fresh source copies and DUB caches on Windows and WSL. Both compilers built the library and ran the README quick start. Separate and combined release builds of the consumer also rejected the following cases. To repeat, build from `examples` with `dub build --compiler=ldc2 --build=release --skip-registry=all --force`, then repeat with `--combined` and with DMD. Run `zipady-consumer` from that directory with each argument pair below. Each process should exit unsuccessfully without reporting verified output.

| Consumer arguments | Expected failure |
| --- | --- |
| `../testdata/late.zip x` | CRC mismatch after the last output byte |
| `../testdata/truncated.zip x` | Incomplete DEFLATE stream |
| `../testdata/mixed.zip x` | Duplicate name |
| `../testdata/bad-width.zip x` | Inconsistent descriptor width |

The root DUB `unittest` configuration includes the [offline reader tests](../tests/reader.d) and their [small fixtures](../testdata). The library configuration excludes this module. Both consumer builds test an empty archive and [a DEFLATE member produced by Phobos](../examples/source/api_test.d). They exercise the public import, const lookups, caller buffers, snapshot identity and cursor lifetime without relying on the working directory or the library fixtures.

The reader suite covers strict prefixes of an archive, local and central corruption, ZIP64 overflow and count handling, a maximum comment, embedded end markers and competing directories, offset aliasing, duplicates, stale identities, raw names, tiny and interleaved buffers, GC during a read, multiple refills, exact raw payloads, placeholders, all four descriptor lengths, CRC equal to the marker, real zero CRC and incorrect zero CRC, short and long output, extra input, truncated or invalid DEFLATE, early close and limits. Regenerate the hand-framed cases with `python tools/fixtures.py` using Python 3.9 or newer. Compressed bytes can differ by zlib build.

For a separate compatibility check, Windows bsdtar 3.8.9 created archives from an empty file and a 12-byte text file with `--format=zip`, with and without `--options zip:zip64`. Both DMD and LDC builds verified the two members, reported 24-byte forced ZIP64 and 16-byte classic descriptors, and rejected a changed 64-bit uncompressed size in the empty member through both raw and decoded access.

The macOS compile checks used Windows LDC. Create `build` first. Repeat with `-mtriple=x86_64-apple-macosx13.0` for the Intel target.

```powershell
ldc2 '-mtriple=arm64-apple-macosx15.0' '-Isource' '-i=zipady' '-c' '-singleobj' 'examples/source/app.d' 'examples/source/buffers.d' '-of=build\arm64.o'
ldc2 '-mtriple=arm64-apple-macosx15.0' '-Isource' '-i=zipady' '-c' '-singleobj' '-O3' '-release' 'tools/measure.d' '-of=build\measure-arm64.o'
```

## Producer compatibility

The [reader tests](../tests/reader.d) passed on Windows and Linux under WSL with both compilers for all ten [archives from eight producers](../testdata/producers). Each contains a directory, an empty file, 6,144 bytes of compressible text, a file named `café.txt` and a three-byte binary file. Tests compare exact names, selected header fields, decoded bytes and descriptor lengths. They read raw payloads through a seven-byte buffer and check the endpoint against the next local record or the central directory.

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

Every descriptor in these samples has a signature. The hand-framed cases also cover unmarked descriptors. The CP437 name contains byte `82` in hexadecimal where the UTF-8 name has `c3 a9`. The caller must supply the original bytes for lookup. No reader changes were needed.

Ordinary tests use the checked-in samples. To recreate them separately on Windows, put the listed tools on PATH, including `zip` from Rtools44 and Windows `tar` (bsdtar). The [generator](../tools/producers/generate.py) checks the five source names and contents with Python before copying the archives to the output directory.

```powershell
python tools/producers/generate.py build/producers --seven-zip 'C:\Program Files\7-Zip\7z.exe'
```

Use `--only` to select one or more producers. For example, the following runs [Go](../tools/producers/gozip.go) and [Java](../tools/producers/ZipSample.java) with only Python, Go and a JDK on PATH. Both samples were byte-identical across two consecutive runs on Windows.

```powershell
python tools/producers/generate.py build/producers --only go java
```

Timestamps, ordering and compressed bytes may vary by tool or host. Review generated samples before replacing checked-in files. These archives are independent of the missing pinned corpus.

As a separate Windows check with DMD, a temporary consumer iterated over `archive.entries` and called `openEntry` and `verifyRemaining` for every member of both toolchain downloads. The [Go distribution](https://go.dev/dl/) (`go1.27.5.windows-amd64.zip`) passed for 15,674 entries and 247,623,631 expanded bytes. The [OpenJDK distribution](https://jdk.java.net/27/) (`openjdk-27.0.1.1_windows-x64_bin.zip`) passed for 563 entries and 392,955,165 expanded bytes. The downloads matched the publishers' SHA-256 checksums and are excluded from the repository.

## GitHub Actions

[Reader CI](../.github/workflows/ci.yml) runs on Linux and Windows for pushes, pull requests and manual dispatch. Only the separate [macOS reader tests](../.github/workflows/macos.yml) workflow requests an Apple silicon runner, so its queue time cannot delay routine CI. Each job reports the toolchain, runs the reader tests, tests the external consumer in separate and combined builds, and runs the streaming and caller-buffer examples. The DUB commands disable registry access. Runner setup downloads the toolchains.

| Runner | DMD | LDC | When |
| --- | --- | --- | --- |
| `ubuntu-24.04` | 2.114.0 | 1.43.0 | Routine CI and manual runs |
| `windows-2025` | 2.114.0 | 1.43.0 | Routine CI and manual runs |
| `macos-15` (Apple silicon) | — | 1.43.0 | Manual only |

The matrix describes configured coverage. See [Environment and results](#environment-and-results) for completed local checks. Both manual workflows reuse the [runner labels](https://docs.github.com/en/actions/reference/runners/github-hosted-runners), [D toolchain versions](https://github.com/dlang-community/setup-dlang/tree/v2) and test steps in Reader CI.

**Before each release**, select **Actions → macOS reader tests → Run workflow** on the release candidate branch. Confirm the run passes on the exact commit intended for release. Repeat if the candidate changes. This is a manual check. You can also run it at any time without rerunning Linux and Windows.

For boundary coverage on macOS, check **Include large ZIP64 boundary tests** when starting the run. For Linux and Windows, select **Actions → [Large ZIP64 tests](../.github/workflows/large.yml) → Run workflow**. Each opted-in job sets up Python 3.14, generates the fixtures on its own runner and runs `tests/large.d` with the selected compiler. No fixture archives are uploaded. For local runs, use the commands below.

Local preflight passed with actionlint 1.7.9. The shared Bash commands passed with DMD and LDC on Windows and Ubuntu under WSL. The Linux boundary run used native WSL storage and Python 3.10.6. Windows used Python 3.14.7. The manual macOS workflow also builds the benchmark and runs both readers on [a small fixture](../testdata/benchmark.zip). Each must verify three bytes and report positive peak memory. The full measurements remain separate. GitHub-hosted execution, including toolchain setup and native macOS tests, remains unverified.

## Opt-in boundary checks

```sh
python tools/fixtures.py --large build/large
ldc2 -O3 -Isource -i=zipady tests/large.d -of=build/check-linux
build/check-linux build/large
dmd -O -Isource -i=zipady tests/large.d -ofbuild/check-dmd-linux
build/check-dmd-linux build/large
```

On Windows use these compile and run commands after generation. The Windows generator marks the offset file sparse. On other systems use a filesystem supporting sparse holes. The offset fixture has a logical size above 4 GiB. The expansion test processes over 4 GiB of data and can take time.

```powershell
ldc2 '-O3' '-Isource' '-i=zipady' 'tests/large.d' '-of=build\large-check.exe'
./build/large-check.exe build/large
dmd '-O' '-Isource' '-i=zipady' 'tests/large.d' '-ofbuild\large-dmd.exe'
./build/large-dmd.exe build/large
```

All four runs returned the same results.

| Case | Observed |
| --- | --- |
| 65,534 / 65,535 / 65,536 members | Correct count, last lookup and verified empty output for each |
| Sparse Store member | Local offset 4,294,967,419, payload `ok`, 65,731 bytes read |
| Large DEFLATE member | 4,294,967,297 bytes verified through a 256 KiB buffer, final byte `!`, 4,240,188 bytes read |

The large job raises the per-entry expansion cap to exactly the expected output size. It leaves the allocation ceiling unchanged. The count fixtures use Python's classic end records through 65,535, then ZIP64. The offset and expansion cases are independent.

## Selective I/O and memory

Create `build` first if skipping large tests. The driver now keeps one input at a time in a temporary directory beside the executable. Allow 257 MiB for the largest input and enough memory for a whole-file read.

```sh
ldc2 -O3 -release -Isource -i=zipady tools/measure.d -of=build/measure-linux
python3 tools/measure.py build/measure-linux
```

```powershell
ldc2 '-O3' '-release' '-Isource' '-i=zipady' 'tools/measure.d' '-of=build\measure.exe'
python tools/measure.py build/measure.exe
```

On macOS, run the same comparison with the following commands. The benchmark reads the peak resident size in bytes from `getrusage`. Apple's [resource header](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/resource.h) places `ru_maxrss` in the first slot of the POSIX `ru_opaque` array, which is the layout exposed by LDC 1.43.0. Only cross-compilation has been checked locally.

```sh
ldc2 -O3 -release -Isource -i=zipady tools/measure.d -of=build/measure-macos
python3 tools/measure.py build/measure-macos
```

[The generator](../tools/measure.py) holds two names and the selected 256 KiB pseudo-random DEFLATE member constant. It grows a separate stored member. [The executable](../tools/measure.d) times open, index, name lookup, full selected output and CRC verification. The Phobos branch uses `std.file.read`, `std.zip.ZipArchive`, `expand` and an explicit length and CRC32 check against the saved central values. The Zipady branch uses `readAll`. Each run also checks selected length and CRC against Python. This compares the same successful work on valid unique names. It does not establish equivalent handling of malformed input.

Each sample runs in a new process. One warmup pair is discarded, then five pairs alternate order. Values are column medians. Read counts are logical bytes delivered to the reader, including any rereads. They do not measure device traffic. Peak memory is the process peak working set from Windows or Linux `VmHWM`, including runtime overhead. Timing excludes process startup and fixture generation. The measurements in the table used a Windows-mounted filesystem under WSL. The OS cache was not flushed. Compare readers within a platform. The two Python compression builds produced selected streams differing by three bytes.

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

For this fixed directory and member, Zipady read a constant amount as unrelated payload grew. Index memory still grows with directory size and entry count. These timings are workload-specific.

After the reader fixes through `89fcc2f`, a repeat with the same commands reproduced the logical byte counts in every row. At 256 MiB of unrelated data, Windows reported 5,763,072 peak bytes for Zipady and 274,661,376 for std.zip. The WSL rerun used native Linux storage and reported 3,551,232 and 272,674,816 peak bytes respectively.

## Directory scalability

Use the LDC release executable from [Selective I/O and memory](#selective-io-and-memory). Run the command for your platform.

```powershell
python tools/measure.py build/measure.exe --directory
```

```sh
python3 tools/measure.py build/measure-linux --directory
```

The directory benchmark uses empty Store members with unique ASCII names. It first increases the count with 16-byte names, then fixes the count at 100,000 and increases the name length. The names are shuffled decimal numbers padded on the left with zeros, so the longer names also share longer prefixes. Each directory record takes 46 bytes plus the name. The 100,000-entry files use ZIP64 end records.

Both readers open the file, build their index, return the count and look up the last entry by name. The driver checks the count and central ordinal on every run. No payload is expanded. The table reports median process peak memory and elapsed time from five pairs after one warmup, using the cached name hashes, LDC 1.43.0 and native storage on each host.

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

At 100,000 entries, Zipady used less peak memory and opened faster than std.zip at each measured name length. With 512-byte names, Zipady read 55,865,633 logical bytes and std.zip read the full 110,000,098 bytes. At 1,000 entries the directory fits in the tail search. Reading the directory again brought Zipady to 127,557 logical bytes for a 108,022-byte file.

The 55,800,000-byte directory fits the default 64 MiB directory limit, while the whole Zipady process peaked above 76 MiB on both hosts. Set both `maxDirectoryBytes` and `maxEntries` when budgeting for metadata. These timings include index construction and cannot predict the cost of a second lookup on an open archive.

### Name index profile

On Windows, a temporary build of `b2997a6` timed stages with `StopWatch` across five runs after a warmup. For 100,000 shuffled names of 512 bytes, median times were 19.9 ms to locate and read the directory, 17.4 ms to parse entries, 3.7 ms to sort and check physical offsets and 280.1 ms to copy and sort the name index. Moving the distinguishing digits to the beginning of the same length names reduced the name stage to 71.1 ms.

The reader now computes a hash once per indexed name and once per lookup. The sort only compares bytes on a hash tie. Each entry stores one extra `size_t`. The public API, central order and file reads are unchanged. The tests force ties without relying on a particular D runtime hash function and compare lookup results with a linear scan.

For a direct comparison, two uninstrumented Windows release builds read the same 100,000-entry files. These medians use six alternating pairs after one warmup pair, separately from the std.zip comparison above.

| Name layout | Before (`b2997a6`) ms | Cached hash ms |
| --- | ---: | ---: |
| Shuffled, 16 bytes | 142.2 | 41.1 |
| Shuffled, 128 bytes | 191.0 | 45.5 |
| Shuffled, 512 bytes | 329.2 | 72.8 |
| Shuffled, 512 bytes with differing digits first | 113.4 | 70.0 |
| Shuffled paths across 97 folders | 104.2 | 35.5 |
| Already sorted, 16 bytes | 41.6 | 36.9 |

The largest improvement was for long shared prefixes. Already sorted input benefited less. On the shuffled 512-byte case, both builds peaked near 79 MiB. Exact memory effects depend on allocator size classes. Repeated lookups and directories dominated by duplicates remain separate workloads.

### Retaining a closed archive

On Windows, a separate check created 100,000 empty Store entries with 16-byte names and a four-byte archive comment. A worker opened and closed the archive, then exited to remove stack references. The main thread retained just the closed archive, collected twice and sampled `GC.stats.usedSize`. DMD and LDC release builds both reported about 25.7 MB at `83d95fb` and about 70 KB after clearing the archive's two index references on close. These are observations of live D heap usage after collection, separate from process peak memory. Keeping entry metadata can still retain the [directory buffer](api.md#read-and-verify).

The remaining allocation included the end-record search buffer. At `b641837` even an empty archive comment was a slice of that buffer. The reader now copies only the selected comment and returns null for an empty one. To isolate this change, Windows DMD and LDC builds with `-O -release` measured the backing block with `GC.sizeOf(GC.addrOf(archive.comment.ptr))` after close. Both reported the following byte counts. Allocator rounding is runtime-specific.

| Fixture | Comment bytes | At `b641837` | After copying the comment |
| --- | ---: | ---: | ---: |
| `refill.zip` | 0 | 69,632 | 0 |
| `refill.zip` with the end-record comment length set to four and `note` appended | 4 | 69,632 | 16 |
| `comment.zip` | 65,535 | 69,632 | 69,632 |

## Remaining limits and risks

- Native macOS linking, execution, filesystem behavior and performance remain untested. WSL is the only Linux environment tested. The 17 pinned cases remain unavailable. The [producer samples](#producer-compatibility) cover specific tool versions and options.
- Single disk only. No encryption, central directory signatures, compressed directories, recovery scanning, trailing junk, offset rebasing, writer or editor. A prefix works if stored offsets already include it.
- Strict end-record ambiguity, extra-field framing, descriptor and local consistency checks can reject permissive producer variants. Unknown well-framed extras are retained without interpretation. Unselected local records are not exhaustively checked.
- Operate on a stable file from one thread. A retained handle is not an immutable filesystem snapshot. There is no per-archive cumulative decompression budget or global memory cap. A caller raising limits can still exhaust resources. No claim is made about an entire application being allocation-free.
