# Roadmap to 0.1.0

The first release focuses on reading selected members of local ZIP and ZIP64 files. The [changelog](CHANGELOG.md) describes the implemented reader. The package name remains provisional.

## Before release

- Exercise the reader and the [external DUB consumer](examples) on the release commit. Keep Linux and Windows in routine CI. Run macOS manually before release to cover native linking, file reads and zlib behavior on Apple silicon.
- Compare the reader with the 17 pinned cases if the original fixtures and expectations become available. The [offline tests](tests/reader.d) use an independent corpus. Keep any missing coverage visible in the [validation report](docs/validation.md).
- Review the public API, defaults and documented limitations against the [release checklist](docs/release-checklist.md). Record which optional ZIP64 boundary tests and measurements were repeated for the candidate.

## Further reader work

- Extend the [six-producer compatibility checks](docs/validation.md#producer-compatibility) with Java and Go archives when those toolchains are available. Check raw payloads and record boundaries before relaxing validation rules.
- Profile index construction for shuffled names with long common prefixes. The [directory measurements](docs/validation.md#directory-scalability) show lower peak memory and longer open times than std.zip at 100,000 entries. Preserve duplicate ordering and byte-exact lookup when evaluating changes.

Writing, editing and filesystem extraction are outside 0.1.0. No later release is scheduled.
