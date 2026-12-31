# Zipady 0.1.0 release checklist

Use a fresh copy of this checklist for each candidate. Keep run links, logs and results alongside the candidate SHA so recording a result does not change the commit under test. The [validation report](validation.md) records earlier work.

## Prepare the candidate

- [ ] Check that the [library manifest](../dub.json), [consumer dependency](../examples/dub.json), package import and [README](../README.md) all use `zipady`.
- [ ] Check that the [license](../LICENSE) and both DUB manifests specify BSL-1.0. Check that the library has no third-party DUB dependencies and excludes the test modules.
- [ ] Review the [changelog](../CHANGELOG.md) for 0.1.0 and the [API reference](api.md) against the code. Check defaults, duplicate lookup behavior, cursor lifetime, late failures and the distinction between raw and verified output.
- [ ] Finish any release edits before recording the candidate. Confirm `git status --short` is empty and save the full output of `git rev-parse HEAD`.

## Test the recorded commit

- [ ] Run the [packaged example](../CONTRIBUTING.md#check-the-packaged-example) with both compilers. Confirm the reported commit matches the recorded SHA.
- [ ] Confirm [Reader CI](../.github/workflows/ci.yml) passed on Linux and Windows with DMD and LDC. Check each run's commit SHA. The jobs cover the reader, separate and combined consumer tests, and both streaming examples in release mode. The [offline commands](../CONTRIBUTING.md#run-the-offline-tests) reproduce those checks locally.
- [ ] **Run macOS manually before release.** Open [Reader CI](https://github.com/jmh530/zipady/actions/workflows/ci.yml), choose **Run workflow** on the candidate branch and check **Run macOS only**. Confirm the run used the recorded SHA and passed on Apple silicon with LDC. Allow time for the runner queue. Cross-compilation alone leaves native linking and execution unchecked.

If the candidate changes, record the new SHA and check the runs again, including a fresh manual macOS run.

## Record coverage and exceptions

- [ ] Record whether the [opt-in boundary checks](validation.md#opt-in-boundary-checks) were repeated and on which platforms. In [Reader CI](https://github.com/jmh530/zipady/actions/workflows/ci.yml), select **Include large ZIP64 tests**. Leave **Run macOS only** unchecked for Linux and Windows. Check both options for a separate macOS run. Check counts, the sparse offset and streamed expansion independently.
- [ ] If the 17 pinned cases and expected results are available, run them and record each outcome. Otherwise mark them unavailable. Keep the independent offline fixtures separate in the report.
- [ ] For changes to indexing, I/O or buffering, review the [selective I/O and memory comparison](validation.md#selective-io-and-memory). Identify the tested revision and platform for any new figures. Label earlier measurements as historical.
- [ ] Summarize failures, skipped checks and [remaining limitations](validation.md#remaining-limits-and-risks) for the maintainer. Confirm the intended release SHA still matches the tested commit.

This checklist ends at the release decision. Name reservation, tagging and publication are separate maintainer actions.
