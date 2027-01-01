# Contributing to Zipady

The [roadmap](ROADMAP.md) covers reading and writing ZIP and ZIP64 files.
Keep the public API available through `import zipady;` and the library
free of third-party DUB dependencies. Zipady uses the
[Boost Software License 1.0](LICENSE).

## Run the offline tests

From the repository root, run the reader and writer tests and the example
application with DMD. To repeat with LDC, replace `--compiler=dmd` with
`--compiler=ldc2`. You need DUB and a 64-bit D compiler. The ordinary
tests use the ZIP files in the checkout.

```sh
dub test --compiler=dmd --skip-registry=all
cd examples
dub test --compiler=dmd --skip-registry=all
dub test --compiler=dmd --skip-registry=all --combined
dub run --compiler=dmd --build=release --skip-registry=all -- ../testdata/zip64-descriptors.zip data
dub run --compiler=dmd --build=release --skip-registry=all -- ../testdata/refill.zip x --buffers
cd ..
```

The [example application](examples) depends on Zipady by path, just
as a separate DUB project would. The first `dub test` in `examples`
builds the library separately. The second compiles the application
and library together. Both should pass.

The first `dub run` prints `Verified 3 bytes`. The second reads 140,045
compressed bytes and verifies 140,000 decoded bytes. See the
[tested versions and Windows cache advice](docs/validation.md#reproduce-the-checks)
if the build fails.

## Check the packaged examples

After committing a change to the package or the
[standalone examples](README.md#use-zipady-in-your-own-project), you can
check the exact code a reader would copy from the README. These commands
also require Git and Python 3.9 or newer.

```sh
python tools/check_package.py --compiler=dmd
python tools/check_package.py --compiler=ldc2
```

The [script](tools/check_package.py) prints the commit it tests.
It exports `HEAD` with `git archive`, so uncommitted changes are excluded.
It uses the README manifest with the [local path dependency](README.md#developing-zipady)
in place of the published version. It checks the sources, dependencies
and license, then runs both examples offline with a fresh DUB cache.
The reader checks the bundled sample. Python's `zipfile` checks the
archive created by the writer.

## Add a regression test

Put ZIP format and cursor tests in [tests/reader.d](tests/reader.d).
Use [tests/writer.d](tests/writer.d) for creation and editing, and
[check the output independently](docs/writing.md#validation) with Python.
For a malformed file, check **when** the error occurs as well as the
[status](docs/api.md#handle-failures). For example, a ZIP with a bad
CRC can open successfully and return every byte before verification
fails on the next read.

Exercise public API changes from [examples/source](examples/source) with
only `import zipady;` for library access. The [buffer example](examples/source/buffers.d)
checks at compile time that both read loops work in `@safe nothrow @nogc`
code. Native zlib allocations are separate.

### Choose a test archive

- **Small, constructed cases.** Edit [tools/fixtures.py](tools/fixtures.py),
  run `python tools/fixtures.py` with Python 3.9 or newer and include the
  new ZIP in [testdata](testdata). Check the diff for unrelated changes
  in compressed bytes from a different zlib version.
- **Files from other ZIP tools.** Use the [producer instructions](docs/validation.md#recreate-the-samples).
  Keep the output exactly as the tool wrote it so tests exercise the
  original record layout.
- **Application files.** Follow the [sample generator instructions](docs/applications.md#recreate-the-samples)
  for XLSX, DOCX, ODS, EPUB and JAR files. Use original content and
  check the metadata for private information before committing.
- **Large ZIP64 cases.** Keep generated archives out of Git. Run the
  [opt-in checks](docs/validation.md#opt-in-boundary-checks) for counts
  around 65,535, offsets beyond 4 GiB and expansion beyond 4 GiB.

## Describe the change

Explain how to reproduce the behavior. Include the OS, compiler and
checks you ran. For a format change, identify the tool that wrote the
ZIP if known and cite the relevant section of the
[APPNOTE](docs/validation.md#reader-decisions). For performance changes,
compare the same work using the [I/O and memory benchmarks](docs/validation.md#selective-io-and-memory)
or the [repeated lookup benchmark](docs/lookups.md#run-the-benchmark).

Update the public Ddoc, [API reference](docs/api.md),
[examples](README.md#read-one-member) and [changelog](CHANGELOG.md)
where appropriate. For AI-assisted commits, issues and pull requests,
end the message or description with a blank line and an `AI-Assisted-By`
trailer identifying the tool, model and reasoning level.
