#!/usr/bin/env python3
"""Write a extension response (or error) into the human-ruby workbook and
clear the pause sentinel.

stdin: JSON `{"path": "<xlsx>", "response": "<str>", "error": "<str>"}`.
       Exactly one of `response` / `error` is the empty string per call;
       the other carries the watcher's result. The next empty row of
       Extension_response gets the response, the matching row of
       Extension_error gets the error.
stdout: JSON `{"ok": true, "row": <row_written>}` on success,
        `{"ok": false, "error": "<msg>"}` otherwise.

Called by `SpreadsheetWatcher#handle_extension_request` after the watcher
sees `Exit_code == "extension"` (the extension-dispatch pause sentinel).
Mirrors `spreadsheet_writer.py` shape — different named ranges.
"""

import json
import sys
import zipfile


def load(path):
    from openpyxl import load_workbook
    return load_workbook(path)


def named_range_dest(wb, name):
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


def write_next(wb, name, value):
    """Write `value` into the next empty cell of the named single-column
    range starting at Extension_first_data_row. Returns the row written."""
    from openpyxl.utils import range_boundaries
    dest = named_range_dest(wb, name)
    if dest is None:
        raise KeyError(f"{name} named range not found — was the program "
                       f"compiled without any extensions?")
    ws_title, coord = dest
    ws = wb[ws_title]
    min_col, min_row, _, _ = range_boundaries(coord.replace("$", ""))
    for r in range(min_row, ws.max_row + 1):
        cur = ws.cell(row=r, column=min_col).value
        if cur is None or cur == "":
            ws.cell(row=r, column=min_col, value=value)
            return r
    r = max(ws.max_row + 1, min_row)
    ws.cell(row=r, column=min_col, value=value)
    return r


def clear_exit_code(wb):
    dest = named_range_dest(wb, "Exit_code")
    if dest is None:
        return
    ws_title, coord = dest
    wb[ws_title][coord.replace("$", "")] = None


def main():
    try:
        payload = json.load(sys.stdin)
        path = payload["path"]
        response = payload.get("response", "")
        error = payload.get("error", "")
    except (json.JSONDecodeError, KeyError, TypeError) as exc:
        json.dump({"ok": False, "error": f"bad payload: {exc}"}, sys.stdout)
        return

    try:
        wb = load(path)
    except (zipfile.BadZipFile, OSError, KeyError) as exc:
        json.dump({"ok": False, "error": str(exc)}, sys.stdout)
        return

    try:
        # Always write both columns for the same row index — keeps the
        # rows in lockstep so step 5's INDEX(_, COUNTA(Extension_kind))
        # lookup hits the right cell whether it's reading response or
        # error. The empty string preserves alignment without leaving a
        # ghost None that COUNTA might count differently across versions.
        row = write_next(wb, "Extension_response", response)
        write_next(wb, "Extension_error", error)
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
