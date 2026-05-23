#!/usr/bin/env python3
"""Fill / read-back / color-extract helper for the formula-eval test suite.

Three subcommands, all driven by a JSON document on stdin:

  fill   <src.xlsx> <dst.xlsx>     stdin: {"<ref>": <value>, ...}
  values <recalced.xlsx>           stdin: ["<ref>", ...]   -> {"<ref>": value}
  colors <export.html>             stdin: ["<Sheet>!<A1>", ...]
                                        -> {"<ref>": {"bg":..,"font":..,"text":..}}

A <ref> is either a defined name ("Editable_R1") or "<Sheet>!<A1>"
("irep_main!D8"). Defined names are resolved against workbook-global names
first, then every sheet-scoped name.
"""
import json
import re
import sys

import openpyxl
from openpyxl.utils import range_boundaries, get_column_letter
from openpyxl.utils.cell import coordinate_to_tuple
from html.parser import HTMLParser


def _resolve(wb, ref):
    """Return (worksheet, 'A1') for a defined name or 'Sheet!A1' ref."""
    if "!" in ref:
        sheet, cell = ref.split("!", 1)
        return wb[sheet], cell.replace("$", "")

    dn = wb.defined_names.get(ref)
    if dn is None:
        for ws in wb.worksheets:
            if ref in ws.defined_names:
                dn = ws.defined_names[ref]
                break
    if dn is None:
        raise KeyError(f"defined name not found: {ref}")

    dest = list(dn.destinations)
    if not dest:
        raise KeyError(f"defined name has no destination: {ref}")
    title, coord = dest[0]
    # Take the top-left cell of the (possibly multi-cell) range.
    min_col, min_row, _, _ = range_boundaries(coord.replace("$", ""))
    return wb[title], f"{get_column_letter(min_col)}{min_row}"


def cmd_fill(src, dst, writes):
    wb = openpyxl.load_workbook(src)
    for ref, value in writes.items():
        ws, cell = _resolve(wb, ref)
        ws[cell] = value
    wb.save(dst)
    print(json.dumps({"ok": True, "wrote": list(writes)}))


def cmd_locate(path, specs):
    """specs: [{"name":..,"sheet":..,"contains":..,"nth":0}] -> {name:"Sheet!A1"}

    Finds cells whose stored formula/value contains a substring. Run against
    the pre-recalc workbook so the opcode's emitted formula text is intact;
    this locates a formula by its own contract, robust to row/layout shifts.
    """
    wb = openpyxl.load_workbook(path)
    out = {}
    for spec in specs:
        ws = wb[spec["sheet"]]
        needle = spec["contains"]
        nth = spec.get("nth", 0)
        hits = []
        for row in ws.iter_rows():
            for c in row:
                if isinstance(c.value, str) and needle in c.value:
                    hits.append(f"{spec['sheet']}!{c.coordinate}")
        if len(hits) <= nth:
            raise KeyError(
                f"locate {spec['name']}: {needle!r} not found "
                f"(nth={nth}, hits={hits})")
        out[spec["name"]] = hits[nth]
    print(json.dumps({"located": out}))


def cmd_values(path, refs):
    wb = openpyxl.load_workbook(path, data_only=True)
    out = {}
    for ref in refs:
        ws, cell = _resolve(wb, ref)
        out[ref] = ws[cell].value
    print(json.dumps({"values": out}))


class _SheetTableParser(HTMLParser):
    """Parse one LibreOffice-exported sheet <table> into a cell grid that
    honors rowspan/colspan, recording bgcolor, inner <font color>, and text."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.grid = {}            # (row0, col0) -> dict
        self._row = -1
        self._col = 0
        self._occupied = {}       # (row0, col0) -> True for spanned cells
        self._cur = None
        self._in_table = False

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "table" and not self._in_table:
            self._in_table = True
        elif tag == "tr" and self._in_table:
            self._row += 1
            self._col = 0
        elif tag == "td" and self._in_table:
            while self._occupied.get((self._row, self._col)):
                self._col += 1
            rs = int(a.get("rowspan", 1))
            cs = int(a.get("colspan", 1))
            cell = {"bg": (a.get("bgcolor") or "").upper() or None,
                    "font": None, "text": ""}
            for dr in range(rs):
                for dc in range(cs):
                    pos = (self._row + dr, self._col + dc)
                    self.grid[pos] = cell
                    if (dr, dc) != (0, 0):
                        self._occupied[pos] = True
            self._cur = cell
            self._span = cs
        elif tag == "font" and self._cur is not None:
            col = a.get("color")
            if col and self._cur["font"] is None:
                self._cur["font"] = col.upper()

    def handle_endtag(self, tag):
        if tag == "td" and self._cur is not None:
            self._col += self._span
            self._cur = None
        elif tag == "table" and self._in_table:
            self._in_table = False

    def handle_data(self, data):
        if self._cur is not None and data.strip():
            self._cur["text"] += data


_SHEET_RE = re.compile(
    r"<h1>Sheet \d+:\s*<em>(.*?)</em></h1>(.*?)(?=<h1>Sheet \d+:|</body>)",
    re.IGNORECASE | re.DOTALL,
)


def cmd_colors(html_path, refs):
    with open(html_path, encoding="utf-8", errors="replace") as fh:
        doc = fh.read()

    sections = {m.group(1): m.group(2) for m in _SHEET_RE.finditer(doc)}
    parsers = {}
    out = {}
    for ref in refs:
        sheet, cell = ref.split("!", 1)
        if sheet not in parsers:
            if sheet not in sections:
                raise KeyError(f"sheet not found in HTML export: {sheet}")
            p = _SheetTableParser()
            p.feed(sections[sheet])
            parsers[sheet] = p
        row, col = coordinate_to_tuple(cell.replace("$", ""))
        info = parsers[sheet].grid.get((row - 1, col - 1))
        if info is None:
            out[ref] = None
        else:
            out[ref] = {"bg": info["bg"], "font": info["font"],
                        "text": info["text"].strip()}
    print(json.dumps({"colors": out}))


def main():
    sub = sys.argv[1]
    payload = json.loads(sys.stdin.read() or "null")
    if sub == "fill":
        cmd_fill(sys.argv[2], sys.argv[3], payload or {})
    elif sub == "locate":
        cmd_locate(sys.argv[2], payload or [])
    elif sub == "values":
        cmd_values(sys.argv[2], payload or [])
    elif sub == "colors":
        cmd_colors(sys.argv[2], payload or [])
    else:
        raise SystemExit(f"unknown subcommand: {sub}")


if __name__ == "__main__":
    main()
