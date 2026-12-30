"""Run the two compiled readers in alternating order and report medians."""
import argparse
import random
import statistics
import subprocess
from pathlib import Path
import zipfile
import zlib

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("binary", type=Path)
parser.add_argument("--runs", type=int, default=5)
args = parser.parse_args()
binary = args.binary.resolve()
data = random.Random(123).randbytes(256 * 1024)
block = bytes(1 << 20)
print("unrelated_MiB,reader,file_bytes,read_bytes,peak_bytes,microseconds")
for size in (1, 32, 256):
    path = binary.parent / f"measure-{size}.zip"
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("selected", data, compress_type=zipfile.ZIP_DEFLATED)
        with archive.open("other", "w") as member:
            for _ in range(size):
                member.write(block)
    results = {"zipio": [], "phobos": []}
    for trial in range(args.runs + 1):
        for kind in (reversed(results) if trial % 2 else results):
            line = subprocess.check_output([binary, kind, path], text=True)
            read, peak, micros, length, crc = map(int, line.split(","))
            if (length, crc) != (len(data), zlib.crc32(data)):
                raise ValueError(line)
            if trial:
                results[kind].append((read, peak, micros))
    for kind, samples in results.items():
        print(size, kind, path.stat().st_size,
              *map(statistics.median, zip(*samples)), sep=",", flush=True)
