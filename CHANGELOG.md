# Changelog

## Unreleased

The first planned release is Zipady 0.1.0. The [quick start](README.md#use-zipady-in-your-own-project) shows how to use `import zipady;` with a local DUB dependency.

### Added

- Open a local ZIP or ZIP64 file with `openZip(path)` and index the central directory without expanding unrelated members. Read single-disk, unencrypted Store and DEFLATE entries.
- Browse entries in directory order. Use `findAll` to keep duplicate names distinct or `requireOne` to reject ambiguous names. Inspect the original name bytes and separate local and central headers.
- Read a whole entry with `readAll` or `readAllInto`, or interleave independent `openEntry` cursors on one thread. Use `tryReadInto` for a status-returning, `@safe nothrow @nogc` read into a caller buffer.
- Validate selected records, including 32-bit and 64-bit data descriptors with or without a signature. Decoded reads check stream completion, compressed and expanded lengths, and CRC-32.
- Access the exact compressed payload with `openCompressed`. Raw reads omit headers and descriptors and do not verify the decoded content.
- Configure directory, allocation and expansion limits with `ZipOptions`.

### Using the reader

Keep the file unchanged while it is open. Treat streamed output as provisional until a nonempty decoded read returns zero successfully or `verifyRemaining()` succeeds. Closing early skips the remaining checks.

See the [API reference](docs/api.md) and [known limitations](docs/validation.md#remaining-limits-and-risks).
