#!/usr/bin/env python3
"""Bundeslebensmittelschlüssel (BLS) → the compact table in InstanTrackKit.

    python3 scripts/build_food_table.py <BLS_4_0_Daten_2025_DE.xlsx>

Download (free, no account): https://blsdb.de/download
Licence: CC BY 4.0 – Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0 – Deutsche
Nährstoffdatenbank. Karlsruhe. DOI: 10.25826/Data20251217-134202-0. The app names the source (Legal.swift).
Changes: a selection of columns, rounded; vitamin B6 in mg; amounts below the detection limit are 0.
Only Python's standard library. One line per food: code, name, then the values in the order of COLUMNS (empty = unknown).
"""
import sys
import zipfile
from pathlib import Path
from xml.etree.ElementTree import iterparse

NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
TARGET = Path(__file__).resolve().parent.parent / "Packages/InstanTrackKit/Sources/InstanTrackKit/Resources/bls.tsv"
# BLS component → factor into the unit of `Micronutrient`. The order is the one `FoodTable.columns` reads.
COLUMNS = [
    ("ENERCC", 1), ("PROT625", 1), ("CHO", 1), ("FAT", 1), ("SUGAR", 1), ("FASAT", 1), ("NACL", 1), ("ALC", 1),
    ("FIBT", 1), ("VITA", 1), ("VITC", 1), ("VITD", 1), ("VITE", 1), ("VITK", 1), ("THIA", 1), ("RIBF", 1),
    ("NIAEQ", 1), ("VITB6", 0.001), ("FOL", 1), ("VITB12", 1), ("K", 1), ("CA", 1), ("MG", 1), ("FE", 1),
    ("ZN", 1), ("P", 1), ("ID", 1),
]
TRACES = {"TR", "<LOD", "<LOQ", "<LOD or <LOQ"}


def column(reference):
    number = 0
    for char in reference:
        if not char.isalpha():
            break
        number = number * 26 + ord(char) - 64
    return number - 1


def rows(path):
    archive = zipfile.ZipFile(path)
    shared = []
    if "xl/sharedStrings.xml" in archive.namelist():
        for _, element in iterparse(archive.open("xl/sharedStrings.xml")):
            if element.tag == NS + "si":
                shared.append("".join(t.text or "" for t in element.iter(NS + "t")))
                element.clear()
    sheet = next(name for name in archive.namelist() if name.startswith("xl/worksheets/sheet"))
    for _, element in iterparse(archive.open(sheet)):
        if element.tag != NS + "row":
            continue
        row = {}
        for cell in element.findall(NS + "c"):
            value = cell.find(NS + "v")
            if cell.get("t") == "inlineStr":
                row[column(cell.get("r"))] = "".join(t.text or "" for t in cell.iter(NS + "t"))
            elif value is not None:
                row[column(cell.get("r"))] = shared[int(value.text)] if cell.get("t") == "s" else value.text
        yield row
        element.clear()


def number(text, factor):
    if text in TRACES:
        return "0"
    try:
        value = float(text) * factor
    except (TypeError, ValueError):
        return ""
    return f"{value:.3g}" if value < 100 else str(round(value))


def main():
    table = rows(sys.argv[1])
    header = next(table)
    index = {}
    for position, title in header.items():
        if "[" in title and "/100g]" in title:
            index[title.split(" ")[0]] = position
    lines = []
    for row in table:
        name = " ".join(row.get(1, "").split())
        if not row.get(0) or not name:
            continue
        values = [number(row.get(index[component]), factor) for component, factor in COLUMNS]
        assert values[0] != "", f"no energy: {name}"
        lines.append("\t".join([row[0], name] + values))
    assert len(lines) > 7000, "that is not the whole table"
    lines.sort()
    TARGET.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{len(lines)} foods, {TARGET.stat().st_size // 1024} KB")


main()
