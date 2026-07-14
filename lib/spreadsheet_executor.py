#!/usr/bin/env python3
"""Dumb spreadsheet executor — walks a generated workbook the way a human would.

Shared between the e2e test harness (test/e2e/harness.rb) and the CLI's
`--auto` mode (lib/auto_runner.rb) so both drive the workbook identically.

  python3 lib/spreadsheet_executor.py --xlsx tmp/p1.xlsx --soffice /opt/homebrew/bin/soffice \
      --profile /Users/.../tmp/.lo_formula_profile --workdir tmp/e2e_run

Loop, until STOP or no more substeps:
  1. soffice convert-to html (recalc + resolved CF colors baked into bgcolor)
  2. Parse the active irep sheet's STEPS table from the HTML grid.
  3. Find first row with empty Notes column whose body bg is an action color.
  4. Classify by body bgcolor:
        #D6E4F0 blue   → WRITE   (copy resolved value to link target)
        #B7E3CE green  → SYNC    (copy source range Initial/Returning → mate column)
        #F0B8B0 red    → DELETE  (clear cells the link selects)
        #E2DAF0 purple → SKIP    (no action; tick notes)
        #FFEB9C yellow → JUMP    (forward; tick notes — control flow not implemented)
  5. Apply action (mutate the xlsx via openpyxl), tick Notes "x", save, recalc.

Outputs JSON to stdout: {"stdout": [...], "steps": N, "active_irep": "...", ...}.
"""
import argparse
import itertools
import json
import os
import re
import subprocess
import sys
import time
from html.parser import HTMLParser

import openpyxl
from openpyxl.utils import range_boundaries, get_column_letter
from openpyxl.utils.cell import coordinate_to_tuple


# ---- bg color -> action ----------------------------------------------------

WRITE_BG   = "#D6E4F0"
SYNC_BG    = "#B7E3CE"
DELETE_BG  = "#F0B8B0"
SKIP_BG    = "#E2DAF0"
JUMP_BG    = "#FFEB9C"

ACTION_BGS = {WRITE_BG, SYNC_BG, DELETE_BG, SKIP_BG, JUMP_BG}

# Skipping anything with no recognized action color and non-action colors.
GREY_BG = "#D9D9D9"


# ---- HTML parsing ----------------------------------------------------------

_SHEET_RE = re.compile(
    r"<h1>Sheet \d+:\s*<em>(.*?)</em></h1>(.*?)(?=<h1>Sheet \d+:|</body>)",
    re.IGNORECASE | re.DOTALL,
)


class SheetParser(HTMLParser):
    """Parse one <table> into a dict keyed by (row0, col0) with bg/text/href.

    Honours rowspan/colspan exactly like the harness's existing parser, so the
    grid coordinates match the spreadsheet's actual column layout (the argc
    column collapses out when empty — same as what a human sees)."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.grid = {}
        self._row = -1
        self._col = 0
        self._occupied = {}
        self._cur = None
        self._span = 1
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
            cell = {
                "bg": (a.get("bgcolor") or "").upper() or None,
                "text": "",
                "href": None,
                # LibreOffice's HTML export stamps numeric (and boolean) cells
                # with an `sdval` attribute; text cells have none. That is the
                # cell's resolved type, so we carry it through to mirror a real
                # values-only paste (which preserves number-vs-text).
                "num": "sdval" in a,
            }
            for dr in range(rs):
                for dc in range(cs):
                    pos = (self._row + dr, self._col + dc)
                    self.grid[pos] = cell
                    if (dr, dc) != (0, 0):
                        self._occupied[pos] = True
            self._cur = cell
            self._span = cs
        elif tag == "a" and self._cur is not None:
            href = a.get("href")
            if href:
                self._cur["href"] = href

    def handle_endtag(self, tag):
        if tag == "td" and self._cur is not None:
            self._col += self._span
            self._cur = None
        elif tag == "table" and self._in_table:
            self._in_table = False

    def handle_data(self, data):
        if self._cur is not None and data.strip():
            self._cur["text"] += data


def parse_html_grids(html_path):
    with open(html_path, encoding="utf-8", errors="replace") as fh:
        doc = fh.read()
    sections = {m.group(1): m.group(2) for m in _SHEET_RE.finditer(doc)}
    out = {}
    for name, body in sections.items():
        p = SheetParser()
        p.feed(body)
        out[name] = p.grid
    return out


# ---- soffice ---------------------------------------------------------------

def soffice_html(soffice, profile, src, outdir):
    os.makedirs(outdir, exist_ok=True)
    cmd = [
        soffice, "--headless", "--norestore", "--nologo",
        f"-env:UserInstallation=file://{profile}",
        "--convert-to", "html", "--outdir", outdir, src,
    ]
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
    if r.returncode != 0:
        raise RuntimeError(f"soffice html failed:\n{r.stdout}\n{r.stderr}")
    produced = os.path.join(outdir, os.path.splitext(os.path.basename(src))[0] + ".html")
    if not os.path.exists(produced):
        raise RuntimeError(f"soffice did not produce {produced}\n{r.stdout}\n{r.stderr}")
    return produced


# ---- workbook helpers ------------------------------------------------------

def hidden_columns(ws):
    """Set of 1-indexed sheet columns hidden via column_dimensions."""
    hidden = set()
    for letter, dim in ws.column_dimensions.items():
        if dim.hidden:
            for c in range(dim.min, dim.max + 1):
                hidden.add(c)
    return hidden


def sheet_to_html_col(ws, sheet_col):
    """Map a 1-indexed sheet column to its 0-indexed position in soffice's HTML
    grid. Soffice omits hidden columns entirely, so the offset shifts."""
    hidden = hidden_columns(ws)
    visible = [c for c in range(1, sheet_col + 1) if c not in hidden]
    if sheet_col in hidden:
        return None
    return len(visible) - 1


def find_steps_header(ws):
    """Return (header_row, body_col, value_col, notes_col, link_col) — all
    1-indexed sheet columns — for an irep sheet.

    Columns are resolved by HEADER NAME (Description/Value/Notes + the "Links"
    column) so layout changes — like the dedicated Type column inserted between
    Description and Value — don't silently retarget the walk. The Links column
    is the first cell past the black spacer; locate it by its "Links" header.
    """
    steps_row = None
    for r in range(1, ws.max_row + 1):
        if ws.cell(row=r, column=1).value == "STEPS":
            steps_row = r
            break
    if steps_row is None:
        return None
    header_row = steps_row + 1
    cols = {}
    for c in range(1, ws.max_column + 1):
        h = ws.cell(row=header_row, column=c).value
        if h:
            cols[str(h).strip()] = c
    body_col = cols.get("Description")
    value_col = cols.get("Value")
    notes_col = cols.get("Notes")
    link_col = cols.get("Links")
    if None in (body_col, value_col, notes_col, link_col):
        return None
    return header_row, body_col, value_col, notes_col, link_col


def find_active_irep(wb):
    """Return the irep name on top of the CallStack (largest frame_id), or None."""
    cs = wb["CallStack"]
    max_fid = -1
    active = None
    for r in range(6, cs.max_row + 1):
        fid = cs.cell(row=r, column=2).value  # B = frame_id
        irep = cs.cell(row=r, column=3).value  # C = irep
        if fid is None or fid == "":
            continue
        try:
            f = int(fid)
        except (TypeError, ValueError):
            continue
        if f > max_fid:
            max_fid = f
            active = irep
    return active


def parse_href(href):
    """`#'sheet'!A1` or `#sheet!A1` or `#defined_name` → (kind, value)."""
    if not href or not href.startswith("#"):
        return ("none", None)
    body = href[1:]
    if "!" in body:
        sheet, cell = body.split("!", 1)
        sheet = sheet.strip("'")
        return ("cell", (sheet, cell.replace("$", "")))
    return ("name", body)


def resolve_defined_name_range(wb, name):
    """Return (sheet, "A1:B2") or None for a static defined name."""
    dn = wb.defined_names.get(name)
    if dn is None:
        for ws in wb.worksheets:
            if name in ws.defined_names:
                dn = ws.defined_names[name]
                break
    if dn is None:
        return None
    dests = list(dn.destinations)
    if not dests:
        return None
    sheet, coord = dests[0]
    return sheet, coord.replace("$", "")


def coerce_value(text):
    """HTML-resolved text might be "1", "obj_3", "", ":foo". Try numeric coerce."""
    if text is None:
        return None
    if text == "":
        return None
    try:
        return int(text)
    except ValueError:
        pass
    try:
        return float(text)
    except ValueError:
        pass
    return text


def paste_value(text, is_number):
    """Faithful values-only paste: a numeric source keeps its number, a text
    source stays text even when it looks numeric.

    A worker in Excel/Sheets does a values-only paste, which preserves the
    source cell's type. The old path ran coerce_value() on *every* value, so
    text "2" became the number 2 — masking the number<text comparison runaway
    (the engine ranks every number below every text, so `4 < "2"` is TRUE and
    an `i < n` loop never exits). LibreOffice's calc engine ranks the same way,
    so once we stop pre-coercing text, the headless executor reproduces the bug
    the real engine has. `is_number` is "did this cell carry sdval" (see
    SheetParser); numeric cells go through coerce_value unchanged."""
    if text is None or text == "":
        return None
    if is_number:
        return coerce_value(text)
    return text


# ---- probe sheet -----------------------------------------------------------
#
# The executor doesn't decide where to go next — the spreadsheet does. We
# plant a hidden probe sheet with a formula that resolves Nav_back_active_frame
# (the same named range the back-button on every sheet links to) into a plain
# `sheet!$col$row` string. After each recalc we read that string and that IS
# the next substep's value cell. CallStack empty => probe returns "DONE".
#
# This makes the executor's pulse mirror what the human does: do the substep,
# then click the back-button — wherever it lands is the next thing to do. Bugs
# in the nav formula will surface as the executor going to the wrong place
# (or DONE-ing too early) rather than silently scanning past them.
PROBE_SHEET = "_executor_probe"
# Each probe cell holds a `=CELL("address", <name>)` that resolves a
# formula-based defined name (which `openpyxl` can't statically resolve)
# into a plain "sheet!$col$row" string for the executor to act on.
PROBE_CELLS = {
    # Three-way state — PAUSED takes priority over DONE because Exit_code
    # might be set while CallStack still has frames (the gets pause sets
    # Exit_code = "stdin", the extension bridge sets "extension", both
    # mid-program). The executor uses the sentinel to know it must wait for
    # the CLI to service the request and clear the cell before walking on —
    # without the "extension" arm the executor races the CLI's watcher and
    # the same-location stuck-guard fires whenever the service is slow.
    "A1": (
        # SEGMENT takes priority over everything: the fixed-size-segment fence
        # fired (work odometer advanced >= Segment_size frames into this chunk).
        # IFERROR guards workbooks compiled without the fence (no Segment_fires
        # name) — there it's FALSE and we fall through to the original states.
        '=IF(IFERROR(Segment_fires,FALSE),"SEGMENT",'
        'IF(OR(Exit_code="stdin",Exit_code="extension"),"PAUSED",'
        'IF(COUNTA(CallStack_irep)=0,"DONE",'
        'CELL("address",Nav_back_active_frame))))'
    ),
    "A2": '=IFERROR(CELL("address",Nav_prep_next_fid),"")',
    "A3": '=IFERROR(CELL("address",Nav_prep_ready),"")',
    "A4": '=IFERROR(CELL("address",Nav_prep_notes),"")',
    # Range-size companions so the executor can clear a multi-cell range
    # like the active irep's notes column (Nav_prep_notes is a range).
    "A5": '=IFERROR(ROWS(Nav_prep_notes),0)',
}
PROBE_BACK = "A1"


def install_probe(xlsx_path):
    wb = openpyxl.load_workbook(xlsx_path)
    if PROBE_SHEET in wb.sheetnames:
        return
    p = wb.create_sheet(PROBE_SHEET)
    for coord, formula in PROBE_CELLS.items():
        p[coord] = formula
    # Leaving the sheet visible (hidden sheets are dropped from soffice's HTML
    # export — we read the probe from that HTML).
    wb.save(xlsx_path)


def read_probe_cells(grids):
    """Return a dict like {"A1": "irep_main!$E$20", "A3": "CallStack!$H$7", ...}.
    Empty string for any probe that's blank (its name not in scope)."""
    g = grids.get(PROBE_SHEET, {})
    out = {}
    for coord in PROBE_CELLS:
        # A1 → row 0, col 0; A5 → row 4, col 0
        m = re.match(r"([A-Z])(\d+)", coord)
        col0 = ord(m.group(1)) - ord("A")
        row0 = int(m.group(2)) - 1
        cell = g.get((row0, col0), {})
        out[coord] = (cell.get("text") or "").strip()
    return out


PROBE_ADDR_RE = re.compile(r"(.+?)!\$?([A-Z]+)\$?(\d+)")


def parse_probe(text):
    """`irep_main!$E$20` → (sheet, row, col_letter). None for DONE/empty.

    Sheet names with spaces (or other special chars) come back quoted from
    `CELL("address", ...)` — e.g. `'irep_class Bob'!$E$24`. Strip the
    apostrophes so the result matches the unquoted name in `wb.sheetnames`.
    """
    if not text or text == "DONE":
        return None
    m = PROBE_ADDR_RE.match(text)
    if not m:
        return None
    return m.group(1).strip("'"), int(m.group(3)), m.group(2)


# ---- executor --------------------------------------------------------------


class StopExecution(Exception):
    """Raised by act_on_row when the probe lands somewhere we can't proceed."""


def act_on_row(wb, sheet_name, row, body_col, value_col, notes_col, link_col,
               grids, probes, trace_log, tick, probe, trace):
    """Read one substep row, dispatch its action by body bg, tick notes."""
    ws = wb[sheet_name]
    body_h  = sheet_to_html_col(ws, body_col)
    value_h = sheet_to_html_col(ws, value_col)
    notes_h = sheet_to_html_col(ws, notes_col) if notes_col else None
    link_h  = sheet_to_html_col(ws, link_col)

    grid = grids.get(sheet_name, {})
    r0 = row - 1
    body_cell  = grid.get((r0, body_h), {})
    value_cell = grid.get((r0, value_h), {})
    link_cell  = grid.get((r0, link_h), {})
    body_text  = (body_cell.get("text") or "").strip()
    # Don't strip value_text — it's what gets pasted into the target cell,
    # so string literals with significant leading/trailing whitespace
    # (e.g. interpolation prefixes like "o1k ") must survive. The HTML
    # parser already drops pure-whitespace data chunks, so anything left
    # is real cell content.
    value_text = (value_cell.get("text") or "")
    value_num  = bool(value_cell.get("num"))
    body_bg    = (body_cell.get("bg") or "").upper()
    href       = link_cell.get("href")

    if body_bg not in ACTION_BGS:
        raise StopExecution(f"non-action row body_bg={body_bg!r}")

    action = {
        WRITE_BG: "WRITE", SYNC_BG: "SYNC", DELETE_BG: "DELETE",
        SKIP_BG: "SKIP", JUMP_BG: "JUMP",
    }[body_bg]
    log_entry = {"tick": tick, "probe": probe, "sheet": sheet_name, "row": row,
                 "action": action, "body": body_text[:80],
                 "value": value_text[:40], "href": href}

    # Stamp Notes FIRST, then apply the action — mirrors how a human walks
    # the sheet (copy Value → paste into Notes, then perform whatever the
    # row tells you to do, e.g. click the link and press Delete on the
    # target). The stamp is the Value column copied verbatim — no fallback
    # to `"x"` for empty values, so a row that ships without a marker
    # leaves Notes blank and the probe stalls there, surfacing the bug
    # instead of papering over it.
    #
    # When the action itself clears the row's own Notes cell as a side
    # effect (loop-back JMP's `NOTES_CLEAR`, RETURN's "Clear notes column"
    # cleanup via Nav_prep_notes), the stamp we just wrote gets wiped
    # naturally — no need for a separate `did the delete cover my own
    # notes?` check. JUMP-backward is the one case where the action
    # doesn't touch this row but we still want the stamp undone — handled
    # by un-stamping below when apply_jump signals it.
    if notes_col is not None:
        ws.cell(row=row, column=notes_col).value = value_text

    if action == "SKIP":
        pass
    elif action == "JUMP":
        if apply_jump(wb, sheet_name, row, href, notes_col, log_entry):
            # Backward jump: the preceding DELETE may not have covered
            # this row. Un-stamp so the probe lands at the loop head.
            if notes_col is not None:
                ws.cell(row=row, column=notes_col).value = None
                log_entry["suppress_stamp"] = "backward jump"
    elif action == "WRITE":
        apply_write(wb, value_text, value_num, href, grids, probes, log_entry)
    elif action == "DELETE":
        apply_delete(wb, href, grids, probes, log_entry)
    elif action == "SYNC":
        apply_sync(wb, href, sheet_name, grids, log_entry)
    trace_log.append(log_entry)
    if trace:
        print(json.dumps(log_entry), file=sys.stderr)


def find_prep_layout(ws):
    """Locate the _prep step table by header text rather than fixed rows, so
    the banner/intro rows above it (and the inert Note column) can move
    without silently retargeting the walk. Returns
    (value_col, note_col, link_col, first_row, last_row) — 1-indexed — or
    None if there's no `Step` header."""
    header_row = None
    for r in range(1, ws.max_row + 1):
        if ws.cell(row=r, column=1).value == "Step":
            header_row = r
            break
    if header_row is None:
        return None
    cols = {}
    for c in range(1, ws.max_column + 1):
        h = ws.cell(row=header_row, column=c).value
        if h:
            cols[str(h).strip()] = c
    first = header_row + 1
    last = first - 1
    r = first
    while ws.cell(row=r, column=1).value not in (None, ""):
        last = r
        r += 1
    return cols.get("Value", 2), cols.get("Note"), cols.get("Link"), first, last


def walk_prep(wb, grids, probes, trace_log, tick, trace):
    """One tick on _prep. The sheet greys out every step except the single
    live one, so we walk the table and act only on that lone action-coloured
    row — non-action rows (the grey header and the greyed-out steps) are
    skipped, not treated as a stop. notes_col is None: the Note column is an
    inert "don't paste here" marker, so the executor never stamps it."""
    ws = wb["_prep"]
    layout = find_prep_layout(ws)
    if layout is None:
        trace_log.append({"tick": tick, "sheet": "_prep",
                          "note": "no Step header on _prep"})
        return
    value_col, _note_col, link_col, first, last = layout
    body_col = 1
    body_h = sheet_to_html_col(ws, body_col)
    grid = grids.get("_prep", {})
    for row in range(first, last + 1):
        body_bg = (grid.get((row - 1, body_h), {}).get("bg") or "").upper()
        if body_bg not in ACTION_BGS:
            continue  # greyed-out: not this step's turn — skip, don't stop
        try:
            act_on_row(wb, "_prep", row, body_col, value_col, None, link_col,
                       grids, probes, trace_log, tick, f"_prep!$A${row}", trace)
        except StopExecution as e:
            trace_log.append({"tick": tick, "row": row, "sheet": "_prep",
                              "note": f"_prep walk skipped row {row}: {e}"})
            continue


def execute(xlsx_path, soffice, profile, workdir, max_steps=None, trace=False,
            pause_poll=0.5, pause_max_ticks=120):
    install_probe(xlsx_path)
    trace_log = []
    stop_reached = False
    segment_reached = False
    wedged = None
    last_location = None
    last_repeats = 0
    pause_ticks = 0
    tick = -1

    # max_steps=None → unlimited (real Ruby semantics: the program runs
    # until STOP / Ctrl-C). Pass a positive integer to cap ticks for
    # headless tests that need to bail on infinite loops.
    ticks_iter = itertools.count() if max_steps is None else range(max_steps)
    for tick in ticks_iter:
        html = soffice_html(soffice, profile, xlsx_path, workdir)
        grids = parse_html_grids(html)

        probes = read_probe_cells(grids)
        probe = probes[PROBE_BACK]

        # PAUSED: the program parked with Exit_code = "stdin" (gets) or
        # "extension" (registered-extension bridge). The CLI's watcher is
        # servicing the request and will write the response + clear
        # Exit_code. Sleep, then re-probe. We don't consume a step from
        # the main max_steps budget on PAUSED iterations, but cap the
        # pause via pause_max_ticks so a stalled CLI doesn't loop forever.
        if probe == "PAUSED":
            pause_ticks += 1
            trace_log.append({"tick": tick, "note": f"paused for stdin (iter {pause_ticks})"})
            if pause_ticks > pause_max_ticks:
                trace_log.append({"tick": tick, "note": "pause exceeded budget, giving up"})
                break
            time.sleep(pause_poll)
            continue
        pause_ticks = 0

        # SEGMENT: the fixed-size-segment fence fired. The walkthrough is
        # paused at a chunk boundary — the human would paste the `segment`
        # sentinel and submit; the host re-dispatches the next segment. For
        # the executor (used off the live path for calibration/estimation)
        # this is just a clean stop we record and count.
        if probe == "SEGMENT":
            trace_log.append({"tick": tick, "note": "segment fence reached"})
            segment_reached = True
            break

        if probe == "DONE":
            trace_log.append({"tick": tick, "note": "probe=DONE, stopping"})
            stop_reached = True
            break
        if not probe:
            wedged = "probe blank (Nav_back_active_frame did not resolve)"
            trace_log.append({"tick": tick, "note": wedged})
            break

        loc = parse_probe(probe)
        if loc is None:
            wedged = f"unparseable probe={probe!r}"
            trace_log.append({"tick": tick, "note": wedged})
            break
        sheet_name, row, _col_letter = loc

        # Same-location loop guard: if the back-link points at the same row
        # twice with no progress, something is wrong (CF rule not flipping,
        # action did nothing) and we'd spin forever.
        if loc == last_location:
            last_repeats += 1
            if last_repeats > 2:
                wedged = f"probe stuck at {probe!r}"
                trace_log.append({"tick": tick, "note": wedged})
                break
        else:
            last_repeats = 0
            last_location = loc

        wb = openpyxl.load_workbook(xlsx_path)
        if sheet_name not in wb.sheetnames:
            wedged = f"probe points at unknown sheet {sheet_name!r}"
            trace_log.append({"tick": tick, "note": wedged})
            break

        if sheet_name == "_prep":
            # Nav_prep_landing tracks the single live step (its value cell), so
            # the probe lands on _prep until step 3 (set ready) flips the
            # back-link to the new frame's entry. walk_prep acts on whichever
            # one row is action-coloured this recalc; the next recalc advances
            # the live step (and the probe) to the following one.
            walk_prep(wb, grids, probes, trace_log, tick, trace)
        else:
            ws = wb[sheet_name]
            hdr = find_steps_header(ws)
            if hdr is None:
                wedged = f"no STEPS section on {sheet_name!r}"
                trace_log.append({"tick": tick, "note": wedged})
                break
            _header_row, body_col, value_col, notes_col, link_col = hdr
            try:
                act_on_row(wb, sheet_name, row, body_col, value_col, notes_col,
                           link_col, grids, probes, trace_log, tick, probe, trace)
            except StopExecution as e:
                wedged = f"{sheet_name!r} row {row}: {e}"
                trace_log.append({"tick": tick, "row": row, "sheet": sheet_name,
                                  "note": str(e)})
                break
        wb.save(xlsx_path)

    # Read final stdout via the Stdout_data named range — same source the
    # CLI's spreadsheet_reader.py uses, so we don't pick up unrelated cells
    # on the stdout sheet (like the Exit_code header row). Stdout_data spans
    # the whole column to EXCEL_MAX_ROW; bound the scan to ws.max_row so we
    # don't materialize a million empty cells.
    from openpyxl.utils import range_boundaries
    wb = openpyxl.load_workbook(xlsx_path)
    stdout_lines = []
    dn = wb.defined_names.get("Stdout_data")
    if dn is not None:
        dests = list(dn.destinations)
        if dests:
            sheet_title, cell_ref = dests[0]
            ws = wb[sheet_title]
            min_col, min_row, _, _ = range_boundaries(cell_ref.replace("$", ""))
            for r in range(min_row, ws.max_row + 1):
                v = ws.cell(row=r, column=min_col).value
                if v is None or v == "":
                    continue
                if isinstance(v, str) and v.startswith("="):
                    continue
                stdout_lines.append(str(v))

    return {
        "stop_reached": stop_reached,
        "segment_reached": segment_reached,
        "wedged": wedged,
        "ticks": tick + 1,
        "stdout": stdout_lines,
        "trace": trace_log if trace else None,
    }


# Formula-based defined names get their resolved address from a probe cell
# we planted on install. Map href -> probe key in PROBE_CELLS.
NAMED_PROBES = {
    "Nav_prep_next_fid": "A2",
    "Nav_prep_ready":    "A3",
    "Nav_prep_notes":    "A4",  # range (also has size in A5)
}


def apply_jump(wb, sheet_name, current_row, href, notes_col, log_entry):
    """Apply a YELLOW JUMP row. Returns True iff `act_on_row` should
    SKIP its per-step notes stamp afterwards.

    Three flavours:

    * **Forward skip** (target > current + 1): stamp the in-between notes
      so the back-button probe (which lands at `last_note_row + 1`) jumps
      straight to the target. The active-frame note range covers
      sub-rows too, so a contiguous fill is safe. Return False — the row
      itself stamps normally as "step done".
    * **Fall-through** (target == current + 1): a `JMPIF`/`JMPNOT` that
      resolved to "continue to the next step". Nothing to fill; stamp
      normally.
    * **Backward jump** (target <= current): the preceding RED DELETE
      already cleared this row's notes; re-stamping would leave a marker
      ahead of the loop head and the back-button would skip past the
      loop. Return True so the caller suppresses the stamp.
    """
    kind, val = parse_href(href)
    if kind != "cell" or notes_col is None:
        log_entry["jump"] = "no cell href"
        return False
    sheet, cell = val
    if sheet != sheet_name:
        log_entry["jump"] = f"cross-sheet jump to {sheet}!{cell} (no-op)"
        return False
    try:
        target_row, _ = coordinate_to_tuple(cell)
    except Exception:
        log_entry["jump"] = f"unparseable target {cell!r}"
        return False
    if target_row <= current_row:
        log_entry["jump"] = f"backward to row {target_row} (suppressing stamp)"
        return True
    if target_row == current_row + 1:
        log_entry["jump"] = f"fall-through (target row {target_row})"
        return False
    ws = wb[sheet]
    for r in range(current_row + 1, target_row):
        ws.cell(row=r, column=notes_col).value = "(skipped by jump)"
    log_entry["jump"] = f"stamped notes rows {current_row + 1}..{target_row - 1}"
    return False


def apply_write(wb, value_text, value_num, href, grids, probes, log_entry):
    kind, val = parse_href(href)
    if kind == "cell":
        sheet, cell = val
        wb[sheet][cell] = paste_value(value_text, value_num)
        log_entry["target"] = f"{sheet}!{cell}"
        return
    if kind == "name":
        if val in NAMED_PROBES:
            addr = probes.get(NAMED_PROBES[val], "")
            loc = parse_probe(addr)
            if loc is None:
                log_entry["error"] = f"probe for {val} was {addr!r}"
                return
            sheet, row, col_letter = loc
            wb[sheet][f"{col_letter}{row}"] = paste_value(value_text, value_num)
            log_entry["target"] = f"{sheet}!{col_letter}{row} (via probe {val})"
            return
        rng = resolve_defined_name_range(wb, val)
        if rng is None:
            log_entry["error"] = f"unknown defined name in link: {val!r}"
            return
        sheet, coord = rng
        if ":" in coord:
            coord = coord.split(":")[0]
        wb[sheet][coord] = paste_value(value_text, value_num)
        log_entry["target"] = f"{sheet}!{coord} (via name {val})"
        return
    log_entry["target"] = "(no link — treated as skip)"


def apply_delete(wb, href, grids, probes, log_entry):
    kind, val = parse_href(href)
    if kind == "cell":
        sheet, cell = val
        ws = wb[sheet]
        if ":" in cell:
            # Backward-jump note-clear emits `#'sheet'!F<lo>:F<hi>` — a range,
            # not a single coordinate. Walk it cell-by-cell so we don't trip
            # openpyxl's "can't assign to a tuple of cells" assignment.
            min_col, min_row, max_col, max_row = range_boundaries(cell)
            for rr in range(min_row, max_row + 1):
                for cc in range(min_col, max_col + 1):
                    ws.cell(row=rr, column=cc).value = None
        else:
            ws[cell] = None
        log_entry["target"] = f"{sheet}!{cell} (clear)"
        return
    if kind == "name":
        if val == "Nav_prep_notes":
            addr = probes.get("A4", "")
            loc = parse_probe(addr)
            try:
                size = int(probes.get("A5", "1") or "1")
            except ValueError:
                size = 1
            if loc is None:
                log_entry["error"] = f"probe for Nav_prep_notes was {addr!r}"
                return
            sheet, first_row, col_letter = loc
            for rr in range(first_row, first_row + size):
                wb[sheet][f"{col_letter}{rr}"] = None
            log_entry["target"] = f"{sheet}!{col_letter}{first_row}:{col_letter}{first_row + size - 1} (clear via probe)"
            return
        # Special-case dynamic ranges we know how to expand.
        if val == "CallStack_active_data_cells":
            cs = wb["CallStack"]
            # Find active row (max frame_id) and clear B:H.
            max_fid = -1
            active_row = None
            for r in range(6, cs.max_row + 1):
                fid = cs.cell(row=r, column=2).value
                try:
                    f = int(fid) if fid not in (None, "") else None
                except (TypeError, ValueError):
                    f = None
                if f is not None and f > max_fid:
                    max_fid = f
                    active_row = r
            if active_row is None:
                log_entry["error"] = "no active CallStack row to delete"
                return
            for c in range(2, 9):  # B..H
                cs.cell(row=active_row, column=c).value = None
            log_entry["target"] = f"CallStack!B{active_row}:H{active_row} (clear)"
            return
        rng = resolve_defined_name_range(wb, val)
        if rng is None:
            log_entry["error"] = f"unknown defined name in DELETE link: {val!r}"
            return
        sheet, coord = rng
        if ":" in coord:
            min_col, min_row, max_col, max_row = range_boundaries(coord)
            for rr in range(min_row, max_row + 1):
                for cc in range(min_col, max_col + 1):
                    wb[sheet].cell(row=rr, column=cc).value = None
            log_entry["target"] = f"{sheet}!{coord} (clear)"
        else:
            wb[sheet][coord] = None
            log_entry["target"] = f"{sheet}!{coord} (clear, via name)"
        return
    # No link target — same de-facto-skip case as apply_write.
    log_entry["target"] = "(no link — treated as skip)"


# Sync sources (named range, sheet) -> (target sheet, target column override)
def apply_sync(wb, href, active_sheet, grids, log_entry):
    """Green sync: copy a source column into its mate column row-by-row.

    Two flavours of mate:
      * irep frame entry: source = Initial (col C), target = Editable (col D).
        Link name is nav_<sheet>_initial; source range is sheet!C<a>:C<b>.
      * VMStack at RETURN: source = Returning (D), target = Editable (C).
        Link name is VMStack_returning; source is VMStack!D4:D35.

    The destination is always "source range shifted one column" toward the mate.
    """
    kind, val = parse_href(href)
    if kind != "name":
        log_entry["error"] = f"sync href is not a named range: {href!r}"
        return
    rng = resolve_defined_name_range(wb, val)
    if rng is None:
        log_entry["error"] = f"unknown defined name in SYNC link: {val!r}"
        return
    sheet, coord = rng
    if ":" not in coord:
        log_entry["error"] = f"sync range must be a multi-cell range, got {coord!r}"
        return
    min_col, min_row, max_col, max_row = range_boundaries(coord)
    if min_col != max_col:
        log_entry["error"] = f"sync source must be a single column, got {coord!r}"
        return
    src_col = min_col
    # Determine target column: irep Initial(C=3) -> Editable(D=4);
    #                          VMStack Returning(D=4) -> Editable(C=3).
    if val.startswith("nav_") and val.endswith("_initial"):
        tgt_col = src_col + 1
    elif val == "VMStack_returning":
        tgt_col = src_col - 1
    else:
        log_entry["error"] = f"unknown sync named range: {val!r}"
        return
    # Read resolved source-cell text from the HTML grid, write into target.
    src_grid = grids.get(sheet, {})
    src_letter = get_column_letter(src_col)
    tgt_letter = get_column_letter(tgt_col)
    for rr in range(min_row, max_row + 1):
        cell = src_grid.get((rr - 1, src_col - 1), {})
        text = (cell.get("text") or "").strip()
        wb[sheet].cell(row=rr, column=tgt_col).value = paste_value(text, bool(cell.get("num")))
    log_entry["target"] = f"{sheet}!{tgt_letter}{min_row}:{tgt_letter}{max_row} (from {src_letter})"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--xlsx", required=True)
    ap.add_argument("--soffice", required=True)
    ap.add_argument("--profile", required=True)
    ap.add_argument("--workdir", required=True)
    ap.add_argument("--max-steps", type=int, default=None,
                    help="Cap the executor at N ticks (default: unlimited)")
    ap.add_argument("--trace", action="store_true")
    args = ap.parse_args()
    result = execute(args.xlsx, args.soffice, args.profile, args.workdir,
                     max_steps=args.max_steps, trace=args.trace)
    print(json.dumps(result, indent=2))
    # A wedged walk (probe blank/stuck, unknown sheet, non-action row) means
    # the workbook stopped making sense mid-run — fail loudly so callers
    # don't mistake it for a clean finish. Deliberate caps (max-steps
    # exhausted, stdin pause budget) still exit 0; the JSON carries the state.
    if result["wedged"]:
        print(f"spreadsheet_executor: walk wedged: {result['wedged']}",
              file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
