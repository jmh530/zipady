# Zipady

Zipady reads ZIP and ZIP64 files in D. You can load one entry into a D
array or stream it through a buffer without decompressing the other
entries. Zipady uses Phobos and has no third-party DUB dependencies.

Zipady is a reader for single-disk archives. It supports unencrypted
entries stored without compression (Store) or compressed with DEFLATE.
It doesn't write or edit archives or extract files to disk.

## Read one member

With DUB and a 64-bit D compiler installed, clone Zipady and run the
[example program](examples/source/app.d) on the [sample archive](testdata/mixed.zip).

```sh
git clone https://github.com/jmh530/zipady.git
cd zipady/examples
dub run --skip-registry=all -- ../testdata/mixed.zip forced
```

The program finds the entry named `forced`, reads the three bytes `abc`
and prints `Verified 3 bytes` after checking the size and CRC-32.

### Use Zipady in your own project

For a local checkout next to your DUB project, add
`"zipady": { "path": "../zipady" }` to `dependencies` in your `dub.json`.
Once [0.1.0](CHANGELOG.md#010) is available in the DUB registry, you
can use `"zipady": "~>0.1.0"` instead. Both use `import zipady;`.

To start from scratch, create `demo/source` alongside the `zipady` checkout.
Save this file as `demo/dub.json`.

```json
{
    "name": "demo",
    "dependencies": { "zipady": { "path": "../zipady" } }
}
```

Save the following program as `demo/source/app.d`. It reads the same
entry into a D array and prints the byte values.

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

Run the program from `demo`. If your checkout has a different directory
name, change `../zipady` in both the manifest and the command.

```sh
dub run --skip-registry=all -- ../zipady/testdata/mixed.zip
```

The program prints `[97, 98, 99]`, the byte values for `abc`.
`requireOne` throws if the name is missing or appears more than once.
`readAll` verifies the contents before returning the array. You can
keep the array after the archive closes.

## Stream a member

By default, `readAll` can allocate up to 256 MiB for one entry. For
larger files, use `openEntry` and reuse a buffer. To see how this works
with just three bytes, replace the last two lines inside `main` with
this loop and a two-byte buffer.

```d
auto cursor = archive.openEntry(entry);
scope(exit) cursor.close();

ubyte[2] buffer;
ulong total;
while (true)
{
    auto n = cursor.readInto(buffer[]);
    if (n == 0) break;
    total += n;
}
writeln("Verified ", total, " bytes");
```

The first read gives you `ab` and the second gives you `c`. Only
`buffer[0 .. n]` belongs to the current read. The third read checks the
CRC and returns zero, so the program prints `Verified 3 bytes`.

**Keep reading with a nonempty buffer until the call succeeds and returns
zero.** A short read can happen before the end. Closing the cursor early
skips any remaining checks. The default [size and expansion limits](docs/api.md#resource-limits)
still apply when you stream an entry.

## Using Zipady

Keep the ZIP file unchanged while it's open and use each archive from
one thread. The [reader guide](docs/api.md) covers the following tasks.

| Task | Start here |
| --- | --- |
| Look up an optional file | [Entry lookup](docs/api.md#select-a-member) |
| Read files that share a name | [Duplicate names](docs/api.md#choose-between-duplicate-names) |
| Read into an array you already have | [Reuse a buffer](docs/api.md#reuse-a-buffer) |
| Read the original DEFLATE stream | [Compressed bytes](docs/api.md#read-compressed-bytes) |
| Handle errors in `@nogc` code | [Status codes](docs/api.md#check-the-status-without-throwing) |
| Compare local and directory headers | [Entry metadata](docs/api.md#inspect-metadata) |
| Set memory and expansion limits | [ZipOptions](docs/api.md#resource-limits) |

## Developing Zipady

Run `dub test --skip-registry=all` from the repository root for the
offline tests. We tested DMD 2.114.0 and LDC 1.43.0 on 64-bit Linux
and Windows, and LDC 1.43.0 on Apple silicon. The [validation report](docs/validation.md)
covers [manual macOS and ZIP64 checks](docs/validation.md#github-actions),
[known limitations](docs/validation.md#remaining-limits-and-risks) and
[performance compared with `std.zip`](docs/validation.md#selective-io-and-memory).

[Generate the API reference](docs/api.md#generate-the-api-reference) ·
[Contributing](CONTRIBUTING.md) · [Roadmap](ROADMAP.md) ·
[Changelog](CHANGELOG.md) · [Boost Software License 1.0](LICENSE)
