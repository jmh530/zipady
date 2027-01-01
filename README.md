# Zipady

[![DUB version](https://img.shields.io/dub/v/zipady.svg)](https://code.dlang.org/packages/zipady)

Zipady reads and writes ZIP and ZIP64 files in D. You can read one entry
without decompressing the others, stream data into a new archive or
replace an entry while copying the other compressed payloads unchanged.
Zipady uses Phobos and has no third-party DUB dependencies.

Zipady supports single-disk archives with unencrypted
entries stored without compression (Store) or compressed with DEFLATE.
It doesn't extract files to disk.

Writing requires Zipady 0.2.0 or later. If your DUB registry still lists
0.1.0, use a [local path dependency](#developing-zipady) to try the
writer. The [reader examples](#read-one-member) also work with 0.1.0.

## Read one member

To use [Zipady from DUB](https://code.dlang.org/packages/zipady), add
`"zipady": "~>0.2.0"` to `dependencies` in your project's `dub.json`
and use `import zipady;` in your D code. You'll need a 64-bit D compiler.

### Use Zipady in your own project

To try it in a new project, create a `demo/source` directory. Save the
[sample archive](https://raw.githubusercontent.com/jmh530/zipady/v0.1.0/testdata/mixed.zip)
as `demo/mixed.zip` and the following file as `demo/dub.json`.

```json
{
    "name": "demo",
    "dependencies": { "zipady": "~>0.2.0" }
}
```

Save this program as `demo/source/app.d`. It reads the entry named
`forced` into a D array and prints the byte values.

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

Run the program from `demo`. DUB downloads Zipady on the first build.

```sh
dub run -- mixed.zip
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

## Create a ZIP file

In the [demo project](#use-zipady-in-your-own-project), replace
`source/app.d` with this program. Choose a new output path. Zipady
refuses to overwrite an existing file.

```d
import zipady;
import std.exception : enforce;
import std.string : representation;

void main(string[] args) @safe
{
    enforce(args.length == 2, "Pass a new ZIP file path");
    auto writer = createZip(args[1]);
    scope(exit) writer.abort();

    writer.add("hello.txt", "Hello!\n".representation);
    writer.commit();
}
```

```sh
dub run -- hello.zip
```

`commit` finishes the ZIP directory and closes the file. After a successful
commit, `abort` does nothing. If the function exits early, `abort` closes
the incomplete file. Discard that file before trying again.

The [writer guide](docs/writing.md) shows how to [stream a large entry](docs/writing.md#stream-a-large-member)
or [replace one member](docs/writing.md#replace-one-member) in a new archive.
Copying a compressed payload skips CRC verification.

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

To try the development version, clone the repository and run the
[streaming example](examples/source/app.d) on the bundled archive.

```sh
git clone https://github.com/jmh530/zipady.git
cd zipady/examples
dub run --skip-registry=all -- ../testdata/mixed.zip forced
```

The example prints `Verified 3 bytes`. To use this checkout in the demo,
put `demo` and `zipady` side by side and replace `"zipady": "~>0.2.0"`
with `"zipady": { "path": "../zipady" }` in `demo/dub.json`.

Run `dub test --skip-registry=all` from the repository root for the
offline tests. See the [writer checks](docs/writing.md#validation) for
interoperability tests and benchmarks. The [0.1.0 reader report](docs/validation.md)
covers [manual macOS and ZIP64 checks](docs/validation.md#github-actions),
[known limitations](docs/validation.md#remaining-limits-and-risks) and
[performance compared with `std.zip`](docs/validation.md#selective-io-and-memory).

[Generate the API reference](docs/api.md#generate-the-api-reference) ·
[Contributing](CONTRIBUTING.md) · [Roadmap](ROADMAP.md) ·
[Changelog](CHANGELOG.md) · [Boost Software License 1.0](LICENSE)
