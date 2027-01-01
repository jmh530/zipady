# Zipady release checklist

Keep a copy of this checklist with the run links and logs for each
candidate. Save it outside the tracked files so recording a result
leaves the commit you tested unchanged. The [validation report](validation.md)
lists earlier results.

## Prepare the candidate

- [ ] Check that the [library](../dub.json), [example](../examples/dub.json)
  and [README](../README.md) use `zipady` as the package name and D import.
- [ ] Check the [license](../LICENSE) and both DUB manifests for BSL-1.0.
  Confirm that the library has no third-party DUB dependencies and that
  its build excludes the test modules. Check that the README dependency
  accepts the intended version.
- [ ] Compare the [changelog](../CHANGELOG.md), [reader API](api.md)
  and [writer guide](writing.md) with the code. Check the default limits,
  duplicate names, cursor lifetimes, late CRC failures and the distinction
  between raw reads and verified output. Check the writer's destination
  rules, completion and abort behavior, and what a rewrite preserves.
- [ ] Finish the release edits. Confirm `git status --short` is empty
  and record the full commit ID from `git rev-parse HEAD`.

## Test the recorded commit

Check the commit ID on every run. If you change the candidate, repeat
these checks on the new commit.

- [ ] Run the [packaged examples](../CONTRIBUTING.md#check-the-packaged-examples)
  with DMD and LDC. Check the commit ID printed by the script and
  confirm both the reader output and the archive created by the writer.
- [ ] Confirm all four Linux and Windows jobs passed in
  [Reader CI](https://github.com/jmh530/zipady/actions/workflows/ci.yml).
  Each job tests the reader, writer and both application build modes,
  runs the release examples and checks writer output with Python.
  You can [repeat the checks locally](../CONTRIBUTING.md#run-the-offline-tests).
- [ ] **Run macOS manually before release.** In Reader CI, select
  **Run workflow**, choose the candidate branch and check **Run macOS only**.
  Confirm the LDC job passed on Apple silicon. Allow time for the runner
  queue. A job cancelled before the tests start gives no result.

## Record coverage and exceptions

- [ ] Record which platforms ran the [large ZIP64 tests](validation.md#opt-in-boundary-checks).
  To cover all three, enable **Include large ZIP64 tests** in two manual
  runs. Leave **Run macOS only** off for Linux and Windows and turn it
  on for the macOS run. Check entry counts, sparse offsets and streamed
  expansion separately. The writer's offset case writes over 4 GiB.
- [ ] Run the [writer memory and throughput benchmark](writing.md#validation)
  separately and record the compiler, OS and commit.
- [ ] If the 17 original ZIP files and expected results are available,
  record each outcome separately from the checked-in samples. Otherwise
  mark those cases unavailable.
- [ ] For changes to indexing, I/O or buffering, review the
  [comparison with `std.zip`](validation.md#selective-io-and-memory).
  Identify the commit and platform for any new figures and label
  earlier measurements as historical.
- [ ] Record failures, skipped checks and [remaining limitations](validation.md#remaining-limits-and-risks).
  Confirm the intended release commit still matches the tested commit.

The maintainer decides whether to tag and publish the release.

## After publication

- [ ] Confirm the GitHub release and its tag point to the tested commit.
- [ ] Check the version listed on [DUB](https://code.dlang.org/packages/zipady).
  Run the [README project](../README.md#use-zipady-in-your-own-project)
  with a fresh DUB cache and no existing `dub.selections.json`. Check the
  selected version, the reader output and the [writer example](../README.md#create-a-zip-file).
  The offline package check uses a local path and cannot verify the
  public download.
