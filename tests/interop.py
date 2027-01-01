"""Check a Zipady writer executable with Python's independent zipfile reader."""
import argparse
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import zipfile


def raw(path, entry):
    with path.open("rb") as f:
        f.seek(entry.header_offset + 26)
        name, extra = struct.unpack("<HH", f.read(4))
        f.seek(name + extra, 1)
        payload = f.read(entry.compress_size)
        assert len(payload) == entry.compress_size, entry.filename
        return payload


def compare(original, result, target=None, contents=None):
    with zipfile.ZipFile(original) as a, zipfile.ZipFile(result) as b:
        assert a.namelist() == b.namelist() and a.comment == b.comment
        if target is not None:
            assert 0 <= target < len(a.infolist())
        for i, (left, right) in enumerate(zip(a.infolist(), b.infolist())):
            label = f"{original.name} entry {i} ({left.filename})"
            for attr in ("comment", "internal_attr", "external_attr", "date_time", "compress_type"):
                assert getattr(left, attr) == getattr(right, attr), f"{label}: {attr}"
            if i == target:
                assert b.read(right) == contents, f"{label}: replacement"
            else:
                assert raw(original, left) == raw(result, right), f"{label}: compressed bytes"
                assert a.read(left) == b.read(right), f"{label}: decoded bytes"


def check_applications(run, work):
    samples = Path("testdata/applications")
    for name in ("rain.xlsx", "notes.docx", "stations.ods", "notes.epub", "stations.jar"):
        source = samples / name
        copied = work / name
        run("copy", copied, source)
        compare(source, copied)

    # Edit a known cell in this fixture. The ZIP API only sees a byte stream.
    workbook = samples / "rain.xlsx"
    sheet = "xl/worksheets/sheet1.xml"
    with zipfile.ZipFile(workbook) as archive:
        names = archive.namelist()
        assert names.count(sheet) == 1
        index = names.index(sheet)
        original = archive.read(sheet)
    cell = b'<c r="B2"><v>2892</v></c>'
    assert original.count(cell) == 1, "Expected the original B2 value in the summary sheet"
    updated = original.replace(cell, b'<c r="B2"><v>2893</v></c>')
    replacement = work / "summary.xml"
    replacement.write_bytes(updated)
    edited = work / "edited.xlsx"
    run("replace", edited, workbook, str(index), replacement)
    compare(workbook, edited, index, updated)
    print(f"application copies and worksheet replacement OK ({len(names) - 1} untouched parts)",
          flush=True)


def check(binary, work, large):
    def run(case, path, *args):
        subprocess.run([binary, case, path, *args], check=True)

    small = work / "small.zip"
    run("small", small)
    with zipfile.ZipFile(small) as z:
        assert z.namelist() == ["empty", "é", "é", "rows"]
        assert z.comment == b"archive"
        assert [z.read(e) for e in z.infolist()] == [b"", b"one", b"two", b"row\n" * 1_000_000]
        assert all(e.extract_version == 20 and not e.extra for e in z.infolist())

    alias = work / "alias.zip"
    os.link(small, alias)
    saved = small.read_bytes()
    destinations = [small, alias]
    if os.name == "posix":
        link = work / "symlink.zip"
        link.symlink_to(small)
        destinations.append(link)
    for dest in destinations:
        attempt = subprocess.run([binary, "copy", dest, small], capture_output=True)
        assert attempt.returncode and b"Cannot create new ZIP file" in attempt.stderr + attempt.stdout
        assert small.read_bytes() == saved

    replacement = work / "replacement"
    replacement.write_bytes(bytes(range(256)) * 1000)
    edited = work / "edited.zip"
    run("replace", edited, small, "2", replacement)
    compare(small, edited, 2, replacement.read_bytes())
    for producer in ("go-stream", "python-stream", "java-stream", "bsdtar64", "infozip64"):
        source = Path("testdata/producers") / (producer + ".zip")
        copied = work / source.name
        run("copy", copied, source)
        compare(source, copied)
    print("creation, aliases, replacement and compressed copies OK", flush=True)
    check_applications(run, work)

    if not large:
        return
    path = work / "large.zip"
    for count in (65534, 65535, 65536):
        run("count", path, str(count))
        with zipfile.ZipFile(path) as z:
            assert len(z.infolist()) == count and z.read(str(count - 1)) == b""
        assert (b"PK\x06\x06" in path.read_bytes()[-110:]) == (count > 65535)
        print("count", count, "OK", flush=True)
        path.unlink()

    run("expanded", path)
    with zipfile.ZipFile(path) as z:
        info = z.getinfo("big")
        assert info.file_size == 2**32 + 1 and info.compress_size < 2**32
        with z.open(info) as f:
            block = bytes(1 << 20)
            for _ in range(4096):
                assert f.read(len(block)) == block
            assert f.read() == b"!"
    copied = work / "expanded-copy.zip"
    run("copy", copied, path)
    with zipfile.ZipFile(copied) as z:
        other = z.getinfo("big")
        assert other.file_size == info.file_size
        assert raw(path, info) == raw(copied, other)
        assert z.testzip() is None
    print("expanded size and raw ZIP64 copy OK", flush=True)
    copied.unlink()
    path.unlink()

    run("offset", path)
    with zipfile.ZipFile(path) as z:
        assert z.getinfo("tiny").header_offset > 2**32
        assert z.read("tiny") == b"ok" and z.testzip() is None
    print("offset OK", flush=True)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run without -O so interoperability assertions are enabled")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--large", action="store_true", help="needs over 4 GiB of free space")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(dir=args.binary.resolve().parent) as temp:
        check(args.binary.resolve(), Path(temp), args.large)
