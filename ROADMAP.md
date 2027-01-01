# Zipady roadmap

[Zipady 0.2.0](CHANGELOG.md#020) adds [streaming writes and archive
rewrites](docs/writing.md) while keeping the 0.1 reader API and limits.

## Next application check

Use a D workbook library to stream one million worksheet rows and
replace one sheet in an unsigned XLSX file. Keep XML and workbook logic
in that library. Measure rows per second, peak memory, temporary disk
use, repeated reads and name lookups. Compare the untouched compressed
payloads byte for byte and open the result in Excel with alerts enabled.

The [writer checks](docs/writing.md#validation) used one million short
writes and a separate small workbook. They leave the cost of reading
and writing a million actual rows open.

Nonseekable output, in-place updates, encryption, other codecs and
extraction to disk remain deferred.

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
