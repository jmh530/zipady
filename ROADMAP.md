# Roadmap to 0.1.0

The first release focuses on reading selected members of local ZIP and ZIP64 files. The [changelog](CHANGELOG.md) describes the implemented reader. The package name remains provisional.

## Before release

- Exercise the reader and the [external DUB consumer](examples) on the release commit. Keep Linux and Windows in routine CI. Run macOS manually before release to cover native linking, file reads and zlib behavior on Apple silicon.
- Compare the reader with the 17 pinned cases if the original fixtures and expectations become available. The [offline tests](tests/reader.d) use an independent corpus. Keep any missing coverage visible in the [validation report](docs/validation.md).
- Review the public API, defaults and documented limitations against the [release checklist](docs/release-checklist.md). Record which optional ZIP64 boundary tests and measurements were repeated for the candidate.

## Further reader work

Two questions can guide follow-up work.

- **Which producer variants need support?** Collect small, reproducible archives from additional ZIP tools, especially for mixed ZIP64 descriptors. Check the exact payload and the next record boundary before relaxing any validation rule.
- **How much memory does a large directory need?** The [current measurements](docs/validation.md#selective-io-and-memory) vary unrelated payload size with two entries. Vary entry counts and name lengths independently to measure the cost of indexing.

Writing, editing and filesystem extraction are outside 0.1.0. No later release is scheduled.
