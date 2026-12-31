"""Time one selective read per process and check its output against zipfile."""
import argparse
import hashlib
import statistics
import subprocess
from pathlib import Path
from zipfile import ZipFile

# The last name in each query is an absent optional part.
QUERIES = {
    "rain.xlsx": ("xl/workbook.xml", "xl/_rels/workbook.xml.rels",
                  "xl/sharedStrings.xml", "xl/worksheets/sheet1.xml", "xl/calcChain.xml"),
    "notes.docx": ("_rels/.rels", "word/document.xml", "word/styles.xml", "word/comments.xml"),
    "stations.ods": ("mimetype", "META-INF/manifest.xml", "content.xml",
                     "META-INF/documentsignatures.xml"),
    "notes.epub": ("mimetype", "META-INF/container.xml", "content.opf",
                   "notes_split_000.html", "META-INF/encryption.xml"),
    "stations.jar": ("META-INF/MANIFEST.MF", "stations/1.properties", "META-INF/INDEX.LIST"),
}


def reference(path, names):
    with ZipFile(path) as archive:
        order = archive.namelist()
        if len(set(order)) != len(order) or names[-1] in order:
            raise ValueError(f"{path}: expected unique names and no {names[-1]}")
        expected = []
        for name in names[:-1]:
            data = archive.read(name)
            digest = hashlib.sha256(data).hexdigest().upper()
            expected.append(f"{order.index(name)},{len(data)},{digest}")
        return expected


def compare(binary, runs, path, names):
    expected = reference(path, names)
    results = {"zipady": [], "phobos": []}
    for trial in range(runs + 1):
        for reader in (reversed(results) if trial % 2 else results):
            lines = subprocess.check_output(
                [binary, reader, path, "--parts", *names], text=True).splitlines()
            if lines[1:] != expected:
                raise ValueError(f"{reader}: wrong index, size or contents for {path}")
            if trial:
                results[reader].append(tuple(map(int, lines[0].split(","))))
    for reader, samples in results.items():
        print(path.name, reader, path.stat().st_size, len(names),
              *map(statistics.median, zip(*samples)), sep=",", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--runs", type=int, default=11)
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs must be positive")
    fixtures = Path(__file__).resolve().parents[1] / "testdata" / "applications"
    print("file,reader,file_bytes,lookups,read_bytes,peak_bytes,open_ns,lookup_ns,"
          "read_ns,total_ns,repeat_ns_per_lookup")
    for file, names in QUERIES.items():
        compare(args.binary.resolve(), args.runs, fixtures / file, names)


if __name__ == "__main__":
    main()
