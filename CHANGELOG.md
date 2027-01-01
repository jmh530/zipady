# Changelog

## 0.2.0

Zipady can now write archives and replace selected entries in a new file.
The 0.1 reader API and its default limits are unchanged.

### Added

- [Create a new ZIP or ZIP64 file](docs/writing.md) with Store or raw
  DEFLATE. Stream borrowed chunks, finish each entry and explicitly
  commit or abort the archive.
- [Rewrite an archive](docs/writing.md#replace-one-member) using
  `copyCompressed` and `beginReplacement`. Select duplicates by identity
  or index. Raw copies trust the source CRC.

The writer requires a new, seekable file. It refuses to overwrite an
existing path. Rewriting can invalidate signatures, so use unsigned
archives. Review [what a rewrite preserves](docs/writing.md#verification-and-preservation)
before copying application files.

## 0.1.0

Released on 2026-12-31. [GitHub release](https://github.com/jmh530/zipady/releases/tag/v0.1.0) · [DUB package](https://code.dlang.org/packages/zipady)

Zipady's first release lets you read individual files from a ZIP or
ZIP64 archive without decompressing the other entries. The
[example program](README.md#read-one-member) reads and verifies a file
from the bundled sample archive.

### Added

- Open a local ZIP or ZIP64 file with `openZip(path)`. Read unencrypted
  Store and DEFLATE entries from single-disk archives.
- Look up an entry by name or position. Use `requireOne` for a unique
  name or `findAll` to keep [duplicate entries](docs/api.md#choose-between-duplicate-names)
  in directory order. Inspect the original name bytes and both headers.
- Read a whole entry with `readAll`, reuse a buffer with `readAllInto`
  or [stream the contents](README.md#stream-a-member) with `openEntry`.
  You can alternate between independent cursors on the same thread.
- Check the compressed and decoded lengths, end of the DEFLATE stream
  and CRC-32. The reader accepts 32-bit and 64-bit data descriptors
  with or without a signature.
- Read the [compressed bytes](docs/api.md#read-compressed-bytes) with
  `openCompressed`. This skips the header, descriptor and padding.
  Raw reads do not verify the decoded contents.
- Use `tryReadInto` on either cursor to check a status in
  `@safe nothrow @nogc` code. Configure [resource limits](docs/api.md#resource-limits)
  with `ZipOptions`.
