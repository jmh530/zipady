# Roadmap to 0.1.0

Zipady's first release covers reading selected entries from local ZIP
and ZIP64 files. The [changelog](CHANGELOG.md) lists the features you
can try now. Writing, editing and extracting files to disk are outside
the scope of this release.

## Before release

Follow the [release checklist](docs/release-checklist.md) on the commit
that will ship. Test the reader and the [example application](examples)
on Linux and Windows. Run macOS manually so a wait for an Apple silicon
runner cannot hold up routine checks.

The [validation report](docs/validation.md) covers the checked-in ZIP
files and the large ZIP64 tests. If the original 17 comparison cases and
their expected results become available, run them and record their
results separately.

## Possible follow-up

The [directory benchmark](docs/validation.md#name-index-profile) measures
opening a ZIP and looking up one entry. If applications spend much of
their time searching an open archive, measure repeated lookups and
archives with many duplicate names before changing the index.
