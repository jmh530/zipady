"""Rebuild small interoperability samples with local ZIP tools, outside the test run."""
import argparse
import io
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile


HERE = Path(__file__).resolve().parent
PRODUCERS = ("7zip", "infozip", "bsdtar", "python", "dotnet", "phobos", "go", "java")
# Keep the original six-byte pattern so the producer inputs stay identical.
FILES = {"folder/": b"", "empty": b"", "data.txt": b"zipio\n" * 1024,
         "caf\u00e9.txt": b"utf-8", "binary": bytes([0, 128, 255])}


class Pipe(io.BytesIO):
    def seek(self, *args):
        raise io.UnsupportedOperation("non-seekable")


def python_stream(path):
    pipe = Pipe()
    with zipfile.ZipFile(pipe, "w") as archive:
        for name, data in FILES.items():
            entry = zipfile.ZipInfo(name, (2000, 1, 1, 12, 0, 0))
            if name in ("data.txt", "empty"):
                entry.compress_type = zipfile.ZIP_DEFLATED
            with archive.open(entry, "w", force_zip64=name in ("empty", "data.txt")) as out:
                out.write(data)
    path.write_bytes(pipe.getvalue())


def generate(work, seven_zip, producers):
    def run(*args):
        return subprocess.run(args, cwd=work, check=True, stdout=subprocess.PIPE,
                              env=dict(os.environ, LC_ALL="C.UTF-8")).stdout

    for name, data in FILES.items():
        path = work / name
        if name.endswith("/"):
            path.mkdir()
        else:
            path.write_bytes(data)
        os.utime(path, (946728000, 946728000))

    names = [name.rstrip("/") for name in FILES]
    if "7zip" in producers:
        run(seven_zip, "a", "-tzip", "-mcu=on", "-mtc=off", "7zip.zip", *names)
    if "infozip" in producers:
        run("zip", "-X", "infozip.zip", *names)
        run("zip", "-X", "-fz", "infozip64.zip", *names)
    if "bsdtar" in producers:
        run("tar", "--format=zip", "--options", "zip:hdrcharset=CP437",
            "-cf", "bsdtar.zip", *names)
        run("tar", "--format=zip", "--options", "zip:zip64,zip:hdrcharset=UTF-8",
            "-cf", "bsdtar64.zip", *names)
    if "python" in producers:
        python_stream(work / "python-stream.zip")
    if "dotnet" in producers:
        output = run("pwsh", "-NoProfile", "-File", HERE / "dotnet.ps1", *FILES)
        (work / "dotnet-stream.zip").write_bytes(output)
    if "phobos" in producers:
        # Launch directly so the compiler cannot re-encode the Unicode argument.
        binary = work / ("phobos.exe" if os.name == "nt" else "phobos")
        run("dmd", HERE / "phobos.d", "-of" + binary.name)
        run(binary, *FILES)
    if "go" in producers:
        output = run("go", "run", HERE / "gozip.go", *FILES)
        (work / "go-stream.zip").write_bytes(output)
    if "java" in producers:
        output = run("java", HERE / "ZipSample.java", *FILES)
        (work / "java-stream.zip").write_bytes(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--seven-zip", default="7z")
    parser.add_argument("--only", nargs="+", choices=PRODUCERS, default=PRODUCERS,
                        help="run only the named producers (default: all)")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        generate(work, args.seven_zip, args.only)
        samples = sorted(work.glob("*.zip"))
        for path in samples:
            with zipfile.ZipFile(path) as archive:
                members = archive.infolist()
                if len(members) != len(FILES) or {e.filename: archive.read(e) for e in members} != FILES:
                    raise ValueError(f"Unexpected members in {path.name}")
        args.output.mkdir(parents=True, exist_ok=True)
        for path in samples:
            shutil.copyfile(path, args.output / path.name)
            print(path.name, path.stat().st_size)


if __name__ == "__main__":
    main()
