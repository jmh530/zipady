"""Median streaming write cost in fresh processes with isolated temp directories."""
import argparse
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
import zipfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("binary", type=Path)
parser.add_argument("--runs", type=int, default=3)
args = parser.parse_args()
if args.runs < 1:
    parser.error("--runs must be positive")
binary = args.binary.resolve()


def sample(mib):
    with tempfile.TemporaryDirectory(dir=binary.parent) as folder:
        root = Path(folder)
        path = root / "result.zip"
        env = dict(os.environ, TMPDIR=folder, TEMP=folder, TMP=folder)
        extra = 0
        with subprocess.Popen([binary, "write", path, str(mib)], cwd=root, env=env,
                              stdout=subprocess.PIPE, text=True) as process:
            while True:
                try:
                    used = sum(p.stat().st_size for p in root.iterdir() if p != path)
                    extra = max(extra, used)
                except FileNotFoundError:
                    pass
                try:
                    process.wait(timeout=0.01)
                    break
                except subprocess.TimeoutExpired:
                    continue
            if process.returncode:
                raise RuntimeError("writer failed")
            size, peak, micros = map(int, process.stdout.read().split(","))
        # Verify after the writer exits, outside its time and memory measurements.
        with zipfile.ZipFile(path) as archive:
            if archive.getinfo("data").file_size != mib << 20 or archive.testzip() is not None:
                raise ValueError("Invalid benchmark output")
        return size, peak, micros, round(mib * 1e6 / micros, 2), extra


print("input_MiB,output_bytes,peak_bytes,microseconds,MiB_per_second,extra_bytes")
for mib in (1, 32, 256):
    runs = [sample(mib) for _ in range(args.runs)]
    *columns, extra = zip(*runs)
    print(mib, *map(statistics.median, columns), max(extra), sep=",", flush=True)
