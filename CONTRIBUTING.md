# Contributing to Zipady

The [0.1.0 roadmap](ROADMAP.md) covers the file-backed reader. Keep the library usable through `import zipady` with Phobos and no third-party DUB dependencies. The project uses the [Boost Software License 1.0](LICENSE).

## Run the offline tests

Start in the repository root with DUB and a 64-bit D compiler on your path. The commands below use DMD. Repeat with `--compiler=ldc2` for LDC. See the [tested versions and Windows cache advice](docs/validation.md#environment-and-results).

```sh
dub test --compiler=dmd --skip-registry=all
cd examples
dub test --compiler=dmd --skip-registry=all
dub test --compiler=dmd --skip-registry=all --combined
dub run --compiler=dmd --build=release --skip-registry=all -- ../testdata/zip64-descriptors.zip data
dub run --compiler=dmd --build=release --skip-registry=all -- ../testdata/refill.zip x --buffers
cd ..
```

The first example verifies 3 bytes. The second reads 140,045 compressed bytes and verifies 140,000 decoded bytes. The external project depends on the checkout by path. Testing both build modes checks that a consumer can use the library across a separate compilation boundary and in a combined build.

## Check the packaged example

After committing changes to the package or [quick start](README.md#use-zipady-in-your-own-project), run these optional checks with Git, Python 3.9 or newer, DUB and the corresponding compiler.

```sh
python tools/check_package.py --compiler=dmd
python tools/check_package.py --compiler=ldc2
```

The [check](tools/check_package.py) exports `HEAD` with `git archive`, so uncommitted edits are excluded. It creates a sibling DUB project from the README in a temporary directory with a fresh DUB cache. It checks the resolved library path, configuration, source files, dependencies and license, then runs the program offline and checks the decoded bytes. The script prints the tested commit. It requires no registry account or network access.

## Add a regression test

- Put format and cursor tests in [tests/reader.d](tests/reader.d). For a malformed archive, assert the specific `ZipStatus` and the operation that should detect it. Opening the archive, selecting a member and reading to verified end perform different checks.
- Exercise public API changes from [examples](examples/source) using only the package import. Keep the [caller-buffer loops](examples/source/buffers.d) compiling with `@safe nothrow @nogc`. The compiler checks that the loops avoid D GC allocation. Native zlib can allocate separately.
- Keep ordinary fixtures small and reproducible. If adding a generated case, update [tools/fixtures.py](tools/fixtures.py) and include its archive in [testdata](testdata). Regenerate with `python tools/fixtures.py` using Python 3.9 or newer. Review the diff for unrelated changes in compressed bytes across zlib versions. Running the ordinary tests requires no Python.
- Keep large generated files out of Git. Use the [opt-in checks](docs/validation.md#opt-in-boundary-checks) for entry counts around 65,535, offsets beyond 4 GiB and expansion beyond 4 GiB.
- The [producer samples](docs/validation.md#producer-compatibility) have a separate generator. Keep each archive as emitted by its producer so tests exercise the original record layout.

## Describe the change

Explain the observed behavior and how to reproduce it. Include the compiler, OS and checks run. For format decisions, cite the relevant APPNOTE section and identify the producing tool when known. For performance changes, describe the workload and compare equivalent work using the [measurement procedure](docs/validation.md#selective-io-and-memory).

Update public Ddoc, the [API reference](docs/api.md), [examples](README.md#read-one-member) and [changelog](CHANGELOG.md) as applicable. For AI-assisted commits, issues and pull requests, end the message or description with a blank line and an `AI-Assisted-By` trailer identifying the tool, model and reasoning level.
