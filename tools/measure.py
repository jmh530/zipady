"""Run the two compiled readers in alternating order and report medians."""
import argparse
import random
import statistics
import subprocess
import tempfile
from pathlib import Path
import zipfile
import zlib

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("binary", type=Path)
parser.add_argument("--runs", type=int, default=5)
parser.add_argument("--directory", action="store_true", help="measure open, count and one lookup")
args = parser.parse_args()
if args.runs < 1:
    parser.error("--runs must be positive")
binary = args.binary.resolve()


def compare(path, columns, expected, *lookup):
    results = {"zipady": [], "phobos": []}
    for trial in range(args.runs + 1):
        for kind in (reversed(results) if trial % 2 else results):
            line = subprocess.check_output([binary, kind, path, *lookup], text=True)
            read, peak, micros, first, second = map(int, line.split(","))
            if (first, second) != expected:
                raise ValueError(f"{kind} returned {line.strip()}, expected {expected}")
            if trial:
                results[kind].append((read, peak, micros))
    for kind, samples in results.items():
        print(*columns, kind, path.stat().st_size,
              *map(statistics.median, zip(*samples)), sep=",", flush=True)


def directories(path):
    print("entries,name_bytes,directory_bytes,reader,file_bytes,read_bytes,peak_bytes,microseconds")
    for count, width in ((1000, 16), (10000, 16), (100000, 16), (100000, 128), (100000, 512)):
        order = list(range(count))
        random.Random(123).shuffle(order)
        with zipfile.ZipFile(path, "w") as archive:
            for index in order:
                archive.writestr(str(index).zfill(width), b"")
        key = str(order[-1]).zfill(width)
        compare(path, (count, width, count * (46 + width)), (count, count - 1), key)


def payloads(path):
    data = random.Random(123).randbytes(256 * 1024)
    block = bytes(1 << 20)
    print("unrelated_MiB,reader,file_bytes,read_bytes,peak_bytes,microseconds")
    for size in (1, 32, 256):
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("selected", data, compress_type=zipfile.ZIP_DEFLATED)
            with archive.open("other", "w") as member:
                for _ in range(size):
                    member.write(block)
        compare(path, (size,), (len(data), zlib.crc32(data)))


with tempfile.TemporaryDirectory(dir=binary.parent) as work:
    measure = directories if args.directory else payloads
    measure(Path(work) / "sample.zip")
