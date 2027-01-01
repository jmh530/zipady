"""Regenerate the five original application samples in a staging directory."""
import argparse
import subprocess
import tempfile
from datetime import datetime
from pathlib import Path
from zipfile import ZipFile

import xlsxwriter
from odf.opendocument import OpenDocumentSpreadsheet
from odf.table import Table, TableCell, TableRow
from odf.text import P


def spreadsheets(out):
    # The first sheet is a small summary. A caller can skip the daily data.
    with xlsxwriter.Workbook(out / "rain.xlsx") as book:
        book.set_properties({"created": datetime(2020, 1, 1)})
        summary = book.add_worksheet("Summary")
        summary.write_row(0, 0, ["Station", "Rain (mm)"])
        for station in range(1, 33):
            label = f"Station {station}"
            sheet = book.add_worksheet(label)
            sheet.write_row(0, 0, ["Day", "Rain (mm)"])
            total = 0
            for day in range(1, 366):
                rain = day * station % 17
                total += rain
                sheet.write_row(day, 0, [day, rain])
            summary.write_row(station, 0, [label, total])

    book = OpenDocumentSpreadsheet()
    table = Table(name="Stations")
    book.spreadsheet.addElement(table)
    for station in range(1, 33):
        row = TableRow()
        cell = TableCell(valuetype="string")
        cell.addElement(P(text=f"Station {station}"))
        row.addElement(cell)
        table.addElement(row)
    book.save(str(out / "stations.ods"))


def documents(out, work):
    source = work / "notes.html"
    source.write_text(
        "<html><head><title>Field notes</title></head><body>"
        "<h1>Morning</h1><p>We emptied the rain gauge at sunrise.</p>"
        "<h1>Evening</h1><p>The first drops fell at dusk.</p></body></html>",
        encoding="ascii",
    )
    for suffix, options in (("docx", ["--docx-no-cover", "--docx-no-toc"]),
                            ("epub", ["--no-default-epub-cover", "--epub-version=3"])):
        subprocess.run(["ebook-convert", source, out / f"notes.{suffix}",
                        "--authors", "Zipady", "--language", "en", *options], check=True)


def resources(out, work):
    # Resource-only JAR. Use the JDK's manifest and directory records.
    root = work / "resources"
    data = root / "stations"
    data.mkdir(parents=True)
    for station in range(1, 33):
        (data / f"{station}.properties").write_bytes(
            f"name=Station {station}\nunits=mm\n".encode("ascii"))
    subprocess.run(["jar", "--create", "--file", out / "stations.jar",
                    "--date=2020-01-01T00:00:00Z", "-C", root, "stations"], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    out = parser.parse_args().output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        spreadsheets(out)
        documents(out, work)
        resources(out, work)
    for name in ("rain.xlsx", "stations.ods", "notes.docx", "notes.epub", "stations.jar"):
        with ZipFile(out / name) as archive:
            bad = archive.testzip()
            if bad is not None:
                raise ValueError(f"{name} failed CRC check on {bad}")
            print(name, len(archive.infolist()), "entries")


if __name__ == "__main__":
    main()
