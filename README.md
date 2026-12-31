# Zipady 0.1

Zipady reads selected ZIP and ZIP64 members from a local file in D. It targets 64-bit Windows, Linux and macOS and uses Phobos and the OS file APIs. The library is licensed under [BSL-1.0](LICENSE) and has no third-party DUB dependencies.

See the [0.1 API reference](docs/api.md) for entry selection, buffer ownership, verification and error statuses.

## Read one member

Add a local path dependency to your project's `dub.json`. Keep the package name `zipady` and adjust `path` to the checkout directory, which can have any name.

```json
"dependencies": { "zipady": { "path": "../zipady" } }
```

```d
import zipady;
import std.stdio : writeln;

void main() @safe
{
    auto archive = openZip("testdata/mixed.zip");
    scope(exit) archive.close();

    const entry = archive.requireOne("forced");
    auto bytes = archive.readAll(entry);
    writeln(bytes);  // [97, 98, 99]
}
```

For a caller-owned buffer, `archive.readAllInto(entry, buffer)` returns the verified length. The buffer must hold the entire advertised output. Any extra space is untouched. Discard the destination on failure.

## Stream a member

```d
auto cursor = archive.openEntry(entry);
scope(exit) cursor.close();
ubyte[8192] block;
while (true)
{
    auto n = cursor.readInto(block[]);
    if (!n) break;
    // Use block[0 .. n] provisionally here.
}
assert(cursor.verified);
```

A successful **nonempty** decoded read returning zero means verification is complete. The last positive read can still be followed by a CRC or stream error. An empty request does nothing. Call `cursor.verifyRemaining()` to consume and check the rest explicitly. Early `close()` releases resources without reading further. Make any irreversible use of the bytes conditional on successful verification.

`archive.openCompressed(entry)` returns a separate raw cursor with the same read and close operations. It exposes exactly the stored or raw DEFLATE bytes, excluding header, descriptor and padding. It validates the record layout on open. A raw EOF says nothing about the decoded length, stream integrity or CRC.

Both cursors have an `@safe nothrow @nogc` alternative to the throwing `readInto` method.

```d
size_t n;
auto status = cursor.tryReadInto(block[], n);
if (status != ZipStatus.ok)
{
    // Discard this buffer and any provisional output.
}
```

Read errors are sticky until close. Check the status before using the count. The compiler checks these attributes in the [external buffer example](examples/source/buffers.d) and unit tests. Opening archives and cursors allocates. Native zlib can allocate C memory during a read. The throwing API can allocate an exception.

## Entries, duplicates and lifetime

- `archive.length`, `entryAt(index)` and `entries` use zero-based central directory order. `entries` copies the reference array. Each entry has its own snapshot identity. Reopening the same path creates new identities.
- `find(name)` returns null on a miss. `requireOne(name)` throws on a miss. Both reject multiple matches. `findAll(name)` returns all matches in central order. Pass a string or byte slice. Lookup compares bytes exactly, including case and separators.
- `entry.rawName` preserves the bytes. `entry.name` views them as a D string and may contain invalid UTF-8. No decoding, normalization or path sanitization is performed. Never use a name directly as an extraction path.
- `entry.central` and `archive.local(entry).header` expose distinct field values, including extras and 32-bit placeholders. Use `entry.compressedSize`, `entry.uncompressedSize` and `entry.localOffset` for resolved 64-bit values. `archive.local(entry)` also reports `payloadOffset` and `descriptorBytes`.
- Interleave independent cursors on one thread. Assigning a cursor reference shares its position. Close cursors before closing the archive. Close is idempotent. Closing the archive invalidates all open cursors. Keep the file unchanged throughout its lifetime. The snapshot binds handles to one index and does not protect against in-place file changes.
- Failures throw `ZipException` with a `ZipStatus` in `.status`. Unsupported members can be listed. Selecting one for either kind of read fails.

## Resource policy

Pass a `ZipOptions` value as the second argument of `openZip`. The archive copies the options. Limits are inclusive.

| Field | Default | Applies to |
| --- | ---: | --- |
| `maxEntries` | 1,000,000 | Index count |
| `maxDirectoryBytes` | 64 MiB | Central directory bytes |
| `maxAllocation` | 256 MiB | Output allocated by `readAll` |
| `maxExpandedBytes` | 1 GiB | Decoded bytes per member |
| `maxExpansionRatio` | 10,000 | Decoded / compressed size per member. Zero disables this check |

For example, allow streaming up to 128 MiB per member and limit `readAll` to 8 MiB. Other fields keep their defaults.

```d
auto options = ZipOptions(maxAllocation: 8UL << 20, maxExpandedBytes: 128UL << 20);
auto archive = openZip(path, options);
scope(exit) archive.close();
```

Only `maxExpansionRatio` treats zero as disabled. Set `maxAllocation` to zero to require caller storage or streaming for nonempty members. Both still enforce the expansion limits.

The index retains the directory bytes and entry metadata, plus a name index. Opening reads at most 65,557 tail bytes, checks candidate end records and reads the bounded directory. Checking ZIP64 locators or competing directory spans can require additional positioned reads. Small files may fit entirely in the tail. The reader bounds selected records by the next physical member or the directory. Each DEFLATE cursor has a 64 KiB input buffer and a stable native stream. Exact input consumption, DEFLATE end, output length and CRC-32 are checked even for empty output and zero CRC. No decoded byte beyond the declared size is delivered.

The limits do not cap total process memory, cumulative reads or work across many cursors. Set them to suit the workload. Raw reads bypass expansion limits. CRC detects accidental corruption and provides no authentication.

See the [directory measurements](docs/validation.md#directory-scalability) for the effect of entry counts and name lengths on indexing time and peak memory.

## Scope and validation

Supports single-disk, unencrypted Store and DEFLATE archives with classic or ZIP64 size and offset fields, and marked or unmarked descriptors. See the [validation report](docs/validation.md) for format decisions, commands, measurements, unsupported features and unrun checks. This version has no writer, editor or extraction API.

[Reader CI](.github/workflows/ci.yml) runs on Linux and Windows for pushes and pull requests. Run the [macOS reader tests](.github/workflows/macos.yml) manually as needed and before each release. The [large ZIP64 tests](.github/workflows/large.yml) are opt-in on Linux and Windows and available as a checkbox in the macOS workflow. The ordinary tests use checked-in fixtures and need no Python installation.

```sh
dub test --compiler=dmd --skip-registry=all
dub test --compiler=ldc2 --skip-registry=all
cd examples
dub test --combined --skip-registry=all
dub run --skip-registry=all -- ../testdata/mixed.zip
dub run --skip-registry=all -- ../testdata/mixed.zip forced
dub run --skip-registry=all -- ../testdata/refill.zip x --buffers
```

## Project status

The first planned release is 0.1.0. See the [changelog](CHANGELOG.md) for implemented features and the [roadmap](ROADMAP.md) for remaining work. The [contributing guide](CONTRIBUTING.md) covers offline development and the [release checklist](docs/release-checklist.md) covers candidate verification.
