# Zipady

Read selected files from a ZIP or ZIP64 archive in D. Zipady uses the
archive's directory to find each file without decompressing the others.
Read an entire entry into a D array or stream it through a buffer of
your own.

[Read one member](#read-one-member) · [Use DUB](#use-zipady-in-your-own-project) ·
[Duplicate names](#choose-between-duplicate-names) · [Streaming](#stream-a-member) ·
[Reader API](docs/api.md) · [Changelog](CHANGELOG.md)

## Read one member

The [sample archive](testdata/mixed.zip) contains an entry named `forced`
with the three bytes `abc`. To check it with the [example program](examples/source/app.d),
run these commands from the repository root with DUB and a 64-bit D compiler.

```sh
cd examples
dub run --skip-registry=all -- ../testdata/mixed.zip forced
```

The program prints `Verified 3 bytes`. It reports an error if it can't
find exactly one match or if the data fails verification.

### Use Zipady in your own project

To read the bytes themselves, save this program as `demo/source/app.d`.
It takes the path to the ZIP file as its only argument.

```d
import zipady;
import std.exception : enforce;
import std.stdio : writeln;

void main(string[] args) @safe
{
    enforce(args.length == 2, "Pass the path to the sample ZIP file");
    auto archive = openZip(args[1]);
    scope(exit) archive.close();

    const entry = archive.requireOne("forced");
    auto bytes = archive.readAll(entry);
    writeln(bytes);
}
```

Put `demo` and your `zipady` checkout side by side. Save the following
as `demo/dub.json`. If you already have a DUB project, add just the
`zipady` dependency to its manifest.

```json
{
    "name": "demo",
    "dependencies": { "zipady": { "path": "../zipady" } }
}
```

Run the program from `demo`. If your checkout has a different directory
name, change `../zipady` in both the manifest and the command.

```sh
dub run --skip-registry=all -- ../zipady/testdata/mixed.zip
```

The program prints `[97, 98, 99]`, the byte values for `abc`. `readAll`
checks the size and CRC-32 before it returns. You can keep the array
after the archive closes.

## Choose between duplicate names

The same archive contains two entries named `x`. Calling `requireOne("x")`
would throw a `ZipException` with status `ZipStatus.ambiguous`. To see
both entries, replace the last three lines inside `main` with this loop.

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
`first`. The program that wrote this ZIP listed them in the opposite
order from their data on disk. Pass the entry you want to `readAll`,
or use `archive.entryAt(1)` to select the five-byte entry directly.

If a file is optional, `archive.find(name)` returns `null` when it is
missing. Like `requireOne`, it rejects duplicates. All lookups compare
the [original name bytes](docs/api.md#select-a-member).

## Stream a member

For a large entry, you can reuse the same buffer for every read.
Keep the `requireOne` line in the first program and replace the calls
to `readAll` and `writeln` with the following code.

```d
auto cursor = archive.openEntry(entry);
scope(exit) cursor.close();

ubyte[8192] buffer;
ulong total;
while (true)
{
    auto n = cursor.readInto(buffer[]);
    if (n == 0) break;
    total += n;
}
writeln("Verified ", total, " bytes");
```

The first read returns all three bytes of `abc`. The next read checks
the CRC and returns zero. Only then does the program print
`Verified 3 bytes`.

For each positive count, use just `buffer[0 .. n]`. A short read can
occur before the end. **Keep reading with a nonempty buffer until the
call succeeds and returns zero.** An empty buffer always leaves the
cursor where it was.

If you only need the beginning of an entry, call `cursor.verifyRemaining()`
to discard the rest and check the whole entry. Calling `close()` early
stops immediately and skips any checks still pending. If verification
fails, discard any results based on the bytes you already read.

See the [reader API](docs/api.md#read-and-verify) for whole-entry buffers,
raw compressed bytes and reads that return an error status.

## Resource policy

By default, `readAll` can allocate up to 256 MiB for one result.
For a 300 MiB entry, use `openEntry` to stream it or `readAllInto` if
you already have a large enough buffer. Both still enforce the 1 GiB
limit on the size of a decoded entry and the expansion ratio limit.

To change the limits, replace the `openZip` line in the first program.
These settings allow you to stream up to 128 MiB per entry and limit
`readAll` to 8 MiB.

```d
auto options = ZipOptions(maxAllocation: 8UL << 20, maxExpandedBytes: 128UL << 20);
auto archive = openZip(args[1], options);
```

The [full list of limits](docs/api.md#resource-limits) also covers
directory size and entry count. Memory used by the index grows with
the number of entries and the lengths of their names.

## Supported archives and platforms

Zipady reads unencrypted, single-disk archives using Store or DEFLATE.
It supports classic ZIP and ZIP64, including data descriptors with or
without a signature. It has no writer, editor or filesystem extraction API.

Keep the file unchanged while it is open and use each archive from one
thread. Zipady uses Phobos and the operating system's file APIs. It has
no third-party DUB dependencies.

We tested DMD 2.114.0 and LDC 1.43.0 on 64-bit Linux and Windows, and
LDC 1.43.0 on Apple silicon. See the [validation report](docs/validation.md)
for the test results, [known limitations](docs/validation.md#remaining-limits-and-risks)
and [comparison with `std.zip`](docs/validation.md#selective-io-and-memory).

Run `dub test --skip-registry=all` from the repository root for the
offline tests. The [contributing guide](CONTRIBUTING.md) covers the
example builds and package checks. [Reader CI](https://github.com/jmh530/zipady/actions/workflows/ci.yml)
runs on Linux and Windows for every push. The [macOS and large ZIP64
checks](docs/validation.md#github-actions) run on request. See the
[roadmap](ROADMAP.md) for the planned 0.1.0 release.

[Boost Software License 1.0](LICENSE)
