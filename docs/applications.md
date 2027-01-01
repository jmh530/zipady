# Reading selected parts of application files

Zipady and `std.zip` returned identical bytes for all 102 entries in
[five sample files](../testdata/applications). To read the summary of
a 33-sheet workbook, Zipady read 47% as many bytes as `std.zip`.
Zipady finished sooner on Windows and took longer on Linux.
For the four files under 6 KiB, `std.zip` read fewer bytes and finished
sooner on both systems.

**Keep the current name index for now.** These tasks needed three to
five lookups each. The median time to find the names was under 2% of
Zipady's median total time in every case. Opening the archive and
reading the parts cost much more.

## What each task reads

The [driver](../tools/applications.py) uses fixed paths from these files.
It looks up each required part once and checks for one absent optional
part. The paths model a caller that already knows which parts it wants.
There is no XML parsing, rendering or Java execution in the tests.

| File | Entries | Selected parts | Missing part | File bytes | Zipady bytes read |
| --- | ---: | --- | --- | ---: | ---: |
| `rain.xlsx` | 42 | Workbook, relationships, shared strings and summary sheet | Calculation chain | 151,097 | 70,718 |
| `notes.docx` | 11 | Package relationships, document and styles | Comments | 4,139 | 6,143 |
| `stations.ods` | 5 | Media type, manifest and content | Document signatures | 1,621 | 2,730 |
| `notes.epub` | 9 | Media type, container, package and first chapter | Encryption metadata | 2,791 | 4,616 |
| `stations.jar` | 35 | Manifest and one station's properties | JAR index | 5,608 | 8,183 |

`std.zip` reads the whole file once. Zipady searches the last 65,557
bytes, or the whole file if smaller, for the end record. It then reads
the directory and selected local records. `bytesRead` includes overlaps,
so the same byte can count twice or more. These counts describe bytes
returned by file reads. The OS can serve them from cache.

## Measurements

The tables show medians for 11 trials per reader at commit `90d737e`.
The same Intel Core i7-7700K ran both systems. Each trial starts a new
process. The driver alternates reader order, discards the first pair and
leaves the OS file cache warm. Each column has its own median, so the
three phases may not add up to the median total.

- **Open** includes reading and indexing the directory. For `std.zip`
  it also includes loading the file with `std.file.read`.
- **Find** covers the whole batch, including the miss. Zipady calls
  `find`. Phobos uses `in` on the directory. All names are unique.
  Timer overhead matters for such short intervals.
- **Read** includes decoding the selected parts and checking length and
  CRC-32. Zipady uses `readAll`. For `std.zip`, the benchmark saves the
  central size and CRC before `expand`, since a local header can contain
  zeros when a data descriptor follows the payload.
- **Total** starts just before opening and ends when all selected bytes
  have been verified. It excludes closing the archive and printing results.
  **Peak** is the process high water mark at that point, including the
  runtime and all selected buffers. Windows reports peak working set and
  Linux reports `VmHWM`. The small differences here give little guidance
  about [larger archives](validation.md#selective-io-and-memory).
- **Repeat** times another 10,000 passes over the names on the same open
  archive, including the miss and a checksum of the results. This runs
  after the total and peak measurements. Zipady read no more file bytes.

### Windows 10 x64

| File | Reader | Open µs | Find µs | Read µs | Total µs | Peak MiB | Repeat ns/call |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| XLSX | Zipady | 189.0 | 3.7 | 140.2 | 334.1 | 5.45 | 24 |
| XLSX | std.zip | 321.2 | 3.5 | 70.2 | 389.2 | 5.25 | 15 |
| DOCX | Zipady | 114.9 | 3.6 | 129.5 | 254.5 | 5.32 | 18 |
| DOCX | std.zip | 131.6 | 3.4 | 48.0 | 181.8 | 5.07 | 14 |
| ODS | Zipady | 109.2 | 3.9 | 136.4 | 257.9 | 5.27 | 20 |
| ODS | std.zip | 129.9 | 4.6 | 78.0 | 217.6 | 5.07 | 24 |
| EPUB | Zipady | 136.3 | 4.4 | 182.1 | 329.3 | 5.32 | 36 |
| EPUB | std.zip | 152.5 | 4.3 | 64.1 | 222.7 | 5.07 | 27 |
| JAR | Zipady | 146.7 | 4.3 | 119.4 | 270.3 | 5.25 | 39 |
| JAR | std.zip | 204.5 | 4.6 | 31.7 | 240.0 | 5.09 | 27 |

### Linux x86-64 under WSL

The Linux runs used a copy in the WSL filesystem.

| File | Reader | Open µs | Find µs | Read µs | Total µs | Peak MiB | Repeat ns/call |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| XLSX | Zipady | 139.9 | 0.9 | 180.0 | 321.3 | 3.41 | 21 |
| XLSX | std.zip | 189.2 | 0.8 | 57.4 | 264.8 | 3.21 | 14 |
| DOCX | Zipady | 40.6 | 0.9 | 129.8 | 179.9 | 3.23 | 19 |
| DOCX | std.zip | 45.1 | 0.8 | 34.7 | 82.2 | 3.07 | 12 |
| ODS | Zipady | 25.7 | 0.7 | 115.5 | 141.7 | 3.20 | 16 |
| ODS | std.zip | 26.0 | 0.6 | 39.9 | 66.8 | 3.04 | 13 |
| EPUB | Zipady | 36.4 | 0.8 | 128.5 | 164.9 | 3.25 | 18 |
| EPUB | std.zip | 35.8 | 0.7 | 34.1 | 71.2 | 3.04 | 12 |
| JAR | Zipady | 58.4 | 0.8 | 94.0 | 153.1 | 3.17 | 25 |
| JAR | std.zip | 97.3 | 0.6 | 13.1 | 110.7 | 3.07 | 17 |

### Comparing the reader before and after the writer merge

We also compared these workloads on the reader before the writer merge
(`930bc93`) and after it (`e9c2e18`). The workbook and JAR showed the
largest differences in an initial run. Over 100 more trials per build,
alternating which build ran first, the workbook medians differed by
less than 1% on both systems. The Linux JAR medians also differed by
less than 1%.

On Windows, the JAR took 257 µs before the merge and 275 µs after it,
a 7.3% increase using the unrounded medians. A second check rotated
three builds through all six execution orders, with 96 trials per build.
The original reader took 206 µs. The updated reader took 213 µs with
the original benchmark and 212 µs with the updated benchmark. The median
cost per repeated lookup was 26 ns for all three builds. The size of the
slowdown varied, and these measurements don't isolate its cause.

## Run the checks

The normal offline tests compare every entry's position, name, central
CRC, expanded size and decoded bytes with `std.zip`. Both commands passed
on Windows and Linux with DUB 1.42.0, DMD 2.114.0 and LDC 1.43.0.

```sh
dub test --compiler=dmd --skip-registry=all
dub test --compiler=ldc2 --skip-registry=all
```

The [writer interoperability tests](writing.md#validation) also copy
each sample with `copyCompressed`. [Python](../tests/interop.py) checks
all 102 entries for the same order, names, metadata, compressed payloads
and decoded contents. In a separate rewrite of `rain.xlsx`, the test
changes B2 in the summary sheet from 2892 to 2893. It checks the new
sheet against the replacement bytes and compares the other 41 payloads
byte for byte, both compressed and decoded. These tests run in CI
without launching the applications.

To reproduce the measurements, create `build` in the repository root.
Use LDC 1.43.0 and Python 3.9 or newer. These runs used Python 3.14.7
on Windows and 3.10.6 on Linux.

```sh
ldc2 -O3 -release -w -Isource -i=zipady tools/measure.d -of=build/measure
python3 tools/applications.py build/measure
```

On Windows, use `-of=build/measure.exe` and
`python tools/applications.py build/measure.exe`. The CSV reports times
in nanoseconds and sizes in bytes. After timing, the [D program](../tools/measure.d)
reports the position, length and SHA-256 digest of each selected part.
The driver checks each result against Python's `zipfile` on every trial.

## Recreate the samples

The [generator](../tools/producers/applications.py) creates original
rainfall tables, field notes and a resource-only JAR. Only regeneration
requires XlsxWriter 3.3.8, odfpy 1.4.1, Calibre 9.13.0 (`ebook-convert`)
and OpenJDK 27.0.1.1 (`jar`). With the Python packages installed and
the two commands on PATH, run this from the repository root.

```sh
python tools/producers/applications.py build/samples
```

The generator checks the CRCs with Python. Inspect names, metadata and
sizes before copying files into `testdata/applications`. Timestamps,
publication identifiers and tool versions can change the output. Keep
the original ZIP records from each producer. For example, the EPUB
starts with a stored `mimetype` and includes a deflated empty directory.
The JAR has a manifest and uses data descriptors.

## What remains open

A caller can keep the entry returned by `find` and pass it directly to
`readAll`. That avoids searching twice. For a required part, `requireOne`
also handles absence. If several entries share a name, the caller must
decide which match to use. The [duplicate tests](lookups.md) cover
that case separately.

These are scripted reads of small generated files. They do not measure
how often a document parser revisits a part or how it discovers paths
from relationships. A useful next check is to count lookups, repeated
names and time spent reading in a real consumer of a larger file.
If repeated reads dominate, compare retaining entries and reusing
buffers before changing the index.
