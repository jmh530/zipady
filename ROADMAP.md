# Zipady roadmap

[Zipady 0.1.0](CHANGELOG.md#010) is available on [DUB](https://code.dlang.org/packages/zipady).
The next priority is to learn how the reader performs in applications
that open a ZIP once and read many entries.

## Reader improvements

- **Measure repeated lookups.** The [directory benchmark](docs/validation.md#name-index-profile)
  includes opening the archive and finding one entry. Time lookups on an
  already open archive with unique names, missing names and many duplicates
  before changing the index.
- **Expand compatibility tests.** Add small samples from applications
  that produce ZIP files with layouts the [existing tests](docs/validation.md#producer-compatibility)
  don't cover. If the original 17 comparison cases and expected results
  become available, run them separately.
- **Try the API in other projects.** Look for places where callers repeat
  work to select entries, reuse buffers or handle errors. Use those examples
  to guide changes to the reader and its documentation.

Writing, editing and extracting files to disk remain outside the reader's scope.

## Release checks

Follow the [release checklist](docs/release-checklist.md) on the commit
that will ship. Linux and Windows run on pushes and pull requests. Run
macOS manually before each release so the runner queue doesn't delay
routine checks.
