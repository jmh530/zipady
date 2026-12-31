# Zipady roadmap

[Zipady 0.1.0](CHANGELOG.md#010) is available on [DUB](https://code.dlang.org/packages/zipady).

## 0.2.0 · Streaming creation and editing

1. Create new seekable files with Store or raw DEFLATE, bounded working
   memory, ZIP64 promotion and explicit finish, commit and abort.
2. Rewrite archives in directory order. Copy compressed members, stream
   replacements and omit entries by index. Keep XML and workbook logic
   in the caller. See the [writer API and examples](docs/writing.md).
3. Before tagging, repeat the [writer checks](docs/writing.md#validation)
   and the reader tests on the release commit. Check independent readers,
   large ZIP64 cases, working memory and reader performance.

Keep the 0.1 reader API, limits and indexing behavior. Defer nonseekable
output, in-place updates, encryption, other codecs and extraction to disk.

## Reader improvements

For [five sample application files](docs/applications.md), name lookups
took less than 2% of Zipady's total time. The next step is to see how
often a real consumer revisits the same entries in a larger file.

- **Profile a consumer.** Count lookups and repeated reads per open
  archive. If lookups take a substantial share of the running time,
  compare alternative indexes on [opening time and memory](docs/validation.md#directory-scalability)
  as well as [lookup speed](docs/lookups.md).
- **Expand compatibility tests.** Add small samples from applications
  that produce ZIP files with layouts the [existing tests](docs/validation.md#producer-compatibility)
  don't cover. If the original 17 comparison cases and expected results
  become available, run them separately.
- **Try the API in other projects.** Look for places where callers repeat
  work to select entries, reuse buffers or handle errors. Use those examples
  to guide changes to the reader and its documentation.

## Release checks

Follow the [release checklist](docs/release-checklist.md) on the commit
that will ship. Linux and Windows run on pushes and pull requests. Run
macOS manually before each release so the runner queue doesn't delay
routine checks.
