"""Run the README reader and writer against a clean archive of the current commit."""
import argparse
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[1]


def example(readme, heading):
    section = readme.split(heading + "\n", 1)[1].split("\n## ", 1)[0]
    blocks = dict(re.findall(r"^```(\w+)\n(.*?)^```$", section, re.MULTILINE | re.DOTALL))
    command = shlex.split(blocks["sh"])
    if command[:3] != ["dub", "run", "--"] or len(command) != 4:
        raise ValueError(f"Expected one DUB command with a ZIP path in {heading}")
    return blocks, command[3]


def check_package(work, compiler):
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    print(f"Checking {commit} with {compiler}", flush=True)
    archive = work / "source.zip"
    subprocess.run(["git", "archive", "--format=zip", "-o", archive, commit], cwd=ROOT, check=True)
    library = work / "zipady"
    with zipfile.ZipFile(archive) as source:
        source.extractall(library)
    if not (library / "LICENSE").read_text(encoding="utf-8").startswith("Boost Software License - Version 1.0"):
        raise ValueError("Expected the BSL-1.0 license in the archive")

    # Run the README project against this checkout, even before a release exists.
    readme = (library / "README.md").read_text(encoding="utf-8")
    reader, sample = example(readme, "### Use Zipady in your own project")
    writer, destination = example(readme, "## Create a ZIP file")
    demo = work / "demo"
    (demo / "source").mkdir(parents=True)
    manifest = json.loads(reader["json"])
    if not isinstance(manifest["dependencies"]["zipady"], str):
        raise ValueError("Expected the README to use a versioned Zipady dependency")
    manifest["dependencies"]["zipady"] = {"path": "../zipady"}
    (demo / "dub.json").write_text(json.dumps(manifest), encoding="utf-8")
    app = demo / "source/app.d"
    app.write_text(reader["d"], encoding="utf-8")
    shutil.copyfile(library / "testdata/mixed.zip", demo / "mixed.zip")

    env = dict(os.environ, DUB_HOME=str(work / "cache"))

    def dub(action, *args):
        return subprocess.check_output(
            ["dub", action, "--compiler=" + compiler, "--skip-registry=all", *args],
            cwd=demo, env=env, text=True)

    packages = json.loads(dub("describe"))["packages"]
    package = next(p for p in packages if p["name"] == "zipady")
    if (not Path(package["path"]).samefile(library) or package["configuration"] != "library"
            or package["dependencies"] or package["license"] != "BSL-1.0"):
        raise ValueError("Unexpected Zipady dependency, configuration or license")
    sources = {Path(f["path"]) for f in package["files"] if f["role"] == "source"}
    expected = {p.relative_to(library) for p in (library / "source/zipady").glob("*.d")}
    if not expected or sources != expected:
        raise ValueError(f"Unexpected library inputs: {sources ^ expected}")
    print(f"Library uses {len(sources)} source files and no DUB dependencies", flush=True)
    output = dub("run", "--", sample)
    if "[97, 98, 99]" not in output.splitlines():
        raise ValueError(f"Unexpected README output: {output}")
    print("README consumer verified the sample entry")

    app.write_text(writer["d"], encoding="utf-8")
    dub("run", "--force", "--", destination)
    with zipfile.ZipFile(demo / destination) as result:
        if result.namelist() != ["hello.txt"] or result.read("hello.txt") != b"Hello!\n":
            raise ValueError("Unexpected README writer output")
    print("Python verified the archive created by the README writer")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", default="dmd")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="zipady-") as temp:
        check_package(Path(temp), args.compiler)
