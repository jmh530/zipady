# Looking up entries in an open ZIP

If you use the same file several times, keep the `ZipEntry` returned
by `requireOne` or `find` for the lifetime of the open archive. If you
already know its directory position, use `entryAt`. With 100,000 entries
and 16-byte names, a successful `find` took about 0.51 µs per call on
both systems. Retrieving the entry by position took about 0.016 µs.
Zipady read no additional bytes from disk for any of the lookups.

These measurements cover an archive that is already open. See the
[directory benchmark](validation.md#directory-scalability) for the time
and memory needed to open and index the file.

## Unique names

The table shows nanoseconds per call, rounded to the nearest nanosecond.
Zipady uses `find`. The Phobos test uses `name in archive.directory` on
the associative array returned by `std.zip`. Both retrieve the directory
position on a hit and report absence on a miss. Neither reader allocated
D GC memory in these loops.

| Host | Entries | Name bytes | Shared zeros | Zipady hit | std.zip hit | Zipady miss | std.zip miss |
| --- | ---: | ---: | --- | ---: | ---: | ---: | ---: |
| Windows | 1,000 | 16 | Prefix | 107 | 26 | 79 | 23 |
| Windows | 100,000 | 16 | Prefix | 517 | 153 | 440 | 68 |
| Windows | 100,000 | 512 | Prefix | 1,005 | 518 | 826 | 290 |
| Windows | 100,000 | 512 | Suffix | 826 | 524 | 623 | 275 |
| WSL | 1,000 | 16 | Prefix | 86 | 28 | 79 | 24 |
| WSL | 100,000 | 16 | Prefix | 511 | 175 | 478 | 79 |
| WSL | 100,000 | 512 | Prefix | 988 | 465 | 834 | 310 |
| WSL | 100,000 | 512 | Suffix | 903 | 493 | 754 | 323 |

`std.zip` was faster in every paired lookup. Zipady searches a sorted
array of entry references by hash and name and checks for duplicates.
With 100,000 entries, moving the distinguishing digits to the front
of the 512-byte names reduced Zipady's hit time on both systems.
Reversing the names also changes the hashes and access pattern, so
these measurements cannot isolate the cost of comparing prefixes.

## Choosing a Zipady lookup

These calls used 100,000 entries with 16-byte names. A miss is an
absent name. For duplicates, each name appears either 10 or 1,000
times. The directory in `std.zip` maps a name to one member, so there
is no equivalent operation that returns every duplicate in order.

| Call | Outcome | Windows ns | WSL ns | D GC bytes per call |
| --- | --- | ---: | ---: | ---: |
| `entryAt` | Known position | 16 | 15 | 0 |
| `find` | One match | 517 | 511 | 0 |
| `requireOne` | One match | 545 | 523 | 0 |
| `findAll` | One match | 562 | 594 | 16 |
| `find` | Miss | 440 | 478 | 0 |
| `findAll` | Miss | 443 | 476 | 0 |
| `requireOne` | Throws on miss | 4,113 | 5,021 | 96 |
| `findAll` | 10 matches | 1,051 | 959 | 96 |
| `findAll` | 1,000 matches | 46,454 | 33,336 | 8,192 |
| `find` | Throws on 10 matches | 4,233 | 4,581 | 96 |
| `requireOne` | Throws on 10 matches | 4,227 | 4,829 | 96 |
| `find` | Throws on 1,000 matches | 3,981 | 4,095 | 96 |
| `requireOne` | Throws on 1,000 matches | 4,097 | 4,424 | 96 |

The allocation figures were identical on both systems. No collections
occurred in these timed passes on the 100,000-entry archives.

Use `find` when a file is optional. A missing name returns `null` and
avoids the cost of an exception. Both `find` and `requireOne` can reject
a duplicate as soon as they see a second match. `findAll` scans the
matching names and copies the references into a new array. If you need
that list several times, keep the returned array. See the
[reader guide](api.md#select-a-member) for entry lifetimes and errors.

## Run the benchmark

We used the benchmark at `bf82cdf` with the reader from Zipady 0.1.0.
The measurements used LDC 1.43.0, five trials per case and an Intel
Core i7-7700K. Windows 10 x64 used Python 3.14.7. Ubuntu 22.04 x86-64
under WSL2 used Python 3.10.6. The two runs took place separately on
the same machine. These are synthetic workloads on one host.

From the repository root, create `build` if necessary. Use a 64-bit D
compiler and Python 3.9 or newer. The [Python driver](../tools/lookup.py)
creates one temporary ZIP at a time. The largest takes about 105 MiB on
disk. A run also needs memory for the query strings and the reader's index.

On Windows, run these commands in PowerShell.

```powershell
ldc2 '-O3' '-release' '-w' '-Isource' '-i=zipady' 'tools/lookup.d' '-of=build/lookup.exe'
python tools/lookup.py build/lookup.exe --runs 5
```

On Linux, run the following commands.

```sh
ldc2 -O3 -release -w -Isource -i=zipady tools/lookup.d -of=build/lookup
python3 tools/lookup.py build/lookup --runs 5
```

For a smoke test with 1,000 entries per archive, replace `--runs 5`
with `--quick --runs 1`. To build with DMD, use `dmd -O` in place of
`ldc2 -O3` and write the output option as `-ofbuild/lookup` (add
`.exe` on Windows).
The full run prints 42 data rows as CSV. The driver alternates reader
order between trials and starts a new process for each reader and archive
in each trial.

## What the numbers measure

The [D program](../tools/lookup.d) builds independent query strings
and shuffles them with a fixed seed. It opens the archive once per process.
Neither reader expands any data. The clock excludes file reads, indexing,
query preparation and a warmup pass for each operation. The timed loop
includes iteration and adding the results to a checksum.

- **Unique names.** Each entry is an empty stored file named after its
  zero-based directory position, padded on the left with zeros. The
  512-byte suffix case reverses each name so the distinguishing digits
  come first. Misses use the next range of numbers with the same width.
- **Duplicates.** The generator repeats the whole sequence of names.
  With 100,000 entries and ten copies, the first name occurs at positions
  0, 10,000, 20,000 and so on. The benchmark verifies every match and its
  order before timing. The timed `findAll` loop reads the first index
  from each returned array without iterating over all the matches.
- **Call counts.** Each timed pass makes 100,000 calls except for
  `findAll` with 1,000 matches (1,000 calls) and throwing lookups
  (1,000 calls each). The latter include throwing, catching and checking
  the expected `ZipStatus`.
- **Checks.** The warmup verifies each answer. Each timed pass must
  reproduce the expected checksum. The program also checks that
  `archive.bytesRead` stays unchanged throughout Zipady's lookups.
  These checks run in release builds.

The CSV reports the median elapsed time and median D GC bytes allocated
per call across trials. Allocation is the change in
`GC.stats.allocatedInCurrentThread`. It includes allocator rounding and
excludes native allocations. Observing zero bytes in these tests doesn't
establish an `@nogc` guarantee. The last column totals the
collections reported by `GC.profileStats.numCollections` across timed
passes. The collector stays enabled, so collection time is included.
