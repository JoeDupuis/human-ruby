#!/usr/bin/env python3
"""Write a stdin line into the human-ruby workbook and clear the pause.

stdin: JSON `{"path": "<xlsx>", "line": "<line>"}`.
stdout: JSON `{"ok": true, "row": <row_written>}` on success,
        `{"ok": false, "error": "<msg>"}` otherwise.

Called by `SpreadsheetWatcher#handle_stdin_request` after the watcher
sees `Exit_code == "stdin"` (the gets primitive's pause sentinel). The
workbook stays paused — same shape as a closed Excel doc — until we
write the next Stdin_data cell and clear Exit_code; the human then
reopens the file and walks past the gets step.
"""

import json
import sys
import zipfile


def load(path):
    from openpyxl import load_workbook
    return load_workbook(path)


def named_range_dest(wb, name):
    """First (sheet, coord) destination for a defined name, or None.
    Workbook-global names live in `wb.defined_names`; sheet-scoped names
    live on individual worksheets. We only need the first hit since the
    ranges we read here aren't multi-destination."""
    if name in wb.defined_names:
        dn = wb.defined_names[name]
    else:
        dn = None
        for ws in wb.worksheets:
            if name in ws.defined_names:
                dn = ws.defined_names[name]
                break
    if dn is None:
        return None
    dests = list(dn.destinations)
    return dests[0] if dests else None


def write_next_stdin(wb, line):
    """Write `line` into the first empty cell of column A on the stdin sheet,
    starting at Stdin_data's first row. The Stdin_data named range covers
    the entire column to the bottom of the sheet (EXCEL_MAX_ROW), so we
    bound the scan by `ws.max_row` instead of iterating a million empty
    cells. If every existing row down to max_row is filled, we append at
    `ws.max_row + 1` — still inside the named range."""
    from openpyxl.utils import range_boundaries
    dest = named_range_dest(wb, "Stdin_data")
    if dest is None:
        raise KeyError("Stdin_data named range not found — was the program "
                       "compiled without `gets`?")
    ws_title, coord = dest
    ws = wb[ws_title]
    min_col, min_row, _, _ = range_boundaries(coord.replace("$", ""))
    for r in range(min_row, ws.max_row + 1):
        cur = ws.cell(row=r, column=min_col).value
        if cur is None or cur == "":
            ws.cell(row=r, column=min_col, value=line)
            return r
    r = max(ws.max_row + 1, min_row)
    ws.cell(row=r, column=min_col, value=line)
    return r


def clear_exit_code(wb):
    dest = named_range_dest(wb, "Exit_code")
    if dest is None:
        return  # No Exit_code on this workbook — nothing to clear.
    ws_title, coord = dest
    wb[ws_title][coord.replace("$", "")] = None


def write_segment_base(wb, value):
    """Set `Segment_base_fid` to `value` — the work-odometer reading at the
    start of the next fixed-size segment. Raises if the workbook wasn't
    compiled with --segment-frames (no such name)."""
    dest = named_range_dest(wb, "Segment_base_fid")
    if dest is None:
        raise KeyError("Segment_base_fid named range not found — was the "
                       "program compiled without --segment-frames?")
    ws_title, coord = dest
    wb[ws_title][coord.replace("$", "")] = int(value)


def main():
    """Two modes, dispatched by payload keys:

    * stdin (`{"path", "line"}`): write the line into the next Stdin_data
      cell and clear Exit_code (the gets pause/resume).
    * segment seed (`{"path", "segment_base_fid": N}`): set Segment_base_fid
      to N and clear Exit_code, so the next fixed-size segment starts a fresh
      frame budget and doesn't reopen onto the "submit" sentinel.
    """
    try:
        payload = json.load(sys.stdin)
        path = payload["path"]
        segment_mode = "segment_base_fid" in payload
        if segment_mode:
            base = payload["segment_base_fid"]
            line = None
        else:
            # `gets` returns the line *without* the trailing newline (our
            # cell-based model can't preserve it cleanly). The watcher chomps
            # before sending, but be defensive — strip a stray "\n" too.
            line = payload["line"]
            if isinstance(line, str) and line.endswith("\n"):
                line = line[:-1]
    except (json.JSONDecodeError, KeyError, TypeError) as exc:
        json.dump({"ok": False, "error": f"bad payload: {exc}"}, sys.stdout)
        return

    try:
        wb = load(path)
    except (zipfile.BadZipFile, OSError, KeyError) as exc:
        json.dump({"ok": False, "error": str(exc)}, sys.stdout)
        return

    try:
        if segment_mode:
            write_segment_base(wb, base)
            clear_exit_code(wb)
            row = None
        else:
            row = write_next_stdin(wb, line)
            clear_exit_code(wb)
        wb.save(path)
    except Exception as exc:  # noqa: BLE001 — surface to Ruby caller
        json.dump({"ok": False, "error": str(exc)}, sys.stdout)
        return
    finally:
        wb.close()

    json.dump({"ok": True, "row": row}, sys.stdout)


if __name__ == "__main__":
    main()
