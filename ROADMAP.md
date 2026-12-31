# Zipady roadmap

[Zipady 0.1.0](CHANGELOG.md#010) is available on [DUB](https://code.dlang.org/packages/zipady).
The [lookup benchmark](docs/lookups.md) measures what happens after
opening a ZIP. The next step is to check how applications use the reader.

## Reader improvements

- **Profile applications.** Count how often a program looks up names in
  each open archive. If those calls account for much of the running time,
  compare alternative indexes on [opening time and memory](docs/validation.md#directory-scalability)
  as well as lookup speed.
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
