"""Generate temporary archives and report median per-lookup costs as CSV."""
import argparse
import csv
from pathlib import Path
import subprocess
import sys
import tempfile
import warnings
import zipfile
from statistics import median


def fixture(path, count, width, copies, layout):
    # Repeating the entire sequence separates duplicates in directory order.
    with warnings.catch_warnings(), zipfile.ZipFile(path, "w") as archive:
        if copies > 1:
            warnings.filterwarnings("ignore", message="Duplicate name:", category=UserWarning)
        for _ in range(copies):
            for i in range(count // copies):
                name = str(i).zfill(width)
                archive.writestr(name if layout == "prefix" else name[::-1], b"")


def compare(binary, path, case, runs, writer):
    count, width, copies, layout = case
    fixture(path, *case)
    readers = ["zipady", "phobos"] if copies == 1 else ["zipady"]
    samples = {}
    for trial in range(runs):
        for reader in (reversed(readers) if trial % 2 else readers):
            output = subprocess.check_output([binary, reader, path, *map(str, case)], text=True)
            rows = list(csv.reader(output.splitlines()))
            expected = 2 if reader == "phobos" else (7 if copies == 1 else 3)
            if len({row[0] for row in rows}) != expected:
                raise ValueError(f"Incomplete results for {reader} {case}")
            for label, calls, nanos, allocated, cycles in rows:
                key = reader, label, int(calls)
                samples.setdefault(key, []).append((int(nanos), int(allocated), int(cycles)))
    for (reader, label, calls), values in samples.items():
        if len(values) != runs:
            raise ValueError(f"Inconsistent sample count for {reader} {label}")
        elapsed, allocated, cycles = zip(*values)
        writer.writerow([*case, reader, label, calls, round(median(elapsed) / calls, 2),
                         round(median(allocated) / calls, 2), sum(cycles)])
    sys.stdout.flush()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--runs", type=int, default=5, help="samples per reader (default 5)")
    parser.add_argument("--quick", action="store_true", help="use only 1,000-entry fixtures")
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs must be positive")
    size = 1_000 if args.quick else 100_000
    cases = [(size, 16, 1, "prefix"), (size, 512, 1, "prefix"), (size, 512, 1, "suffix"),
             (size, 16, 10, "prefix"), (size, 16, 1_000, "prefix")]
    if not args.quick:
        cases.insert(0, (1_000, 16, 1, "prefix"))
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["entries", "name_bytes", "copies", "shared", "reader", "operation",
                     "calls", "ns_per_call", "gc_bytes_per_call", "total_gc_cycles"])
    with tempfile.TemporaryDirectory() as work:
        for case in cases:
            compare(args.binary.resolve(), Path(work) / "sample.zip", case, args.runs, writer)


if __name__ == "__main__":
    main()
