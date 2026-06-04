#!/usr/bin/env python3
"""Read the human-ruby workbook and report stdout + completion state.

stdin: JSON `{"path": "<xlsx_path>"}`.
stdout: JSON `{"stdout": [<line>, ...], "done": <bool>, "ok": true}`
        or `{"ok": false, "error": "<msg>"}` if the file can't be read
        (e.g. transient lock during a save).

The bridge polls this on every detected file mtime change. `stdout` is
the column-A literals on the `stdout` sheet (user-typed at each puts/print
step). `done` is true when the CallStack `irep` column has no live rows —
every frame has been popped, so the program has returned.
"""

import json
import sys
import zipfile


def read_workbook(path):
    from openpyxl import load_workbook
    return load_workbook(path, data_only=True, read_only=False)


def cells_from_named_range(wb, name):
    """Resolve a defined name like `Stdout_data` to the list of cell values
    it points at. Returns [] if the name doesn't exist or doesn't resolve to
    cell ranges."""
    if name not in wb.defined_names:
        return []
    dn = wb.defined_names[name]
    values = []
    for sheet_title, cell_ref in dn.destinations:
        ws = wb[sheet_title]
        block = ws[cell_ref]
        if isinstance(block, tuple):
            for row in block:
                if isinstance(row, tuple):
                    values.extend(c.value for c in row)
                else:
                    values.append(row.value)
        else:
            values.append(block.value)
    return values


def stdout_column_values(wb):
    """Read column A of the stdout sheet from `Stdout_first_data_row` down
    to `ws.max_row`. The Stdout_data named range spans the entire column to
    EXCEL_MAX_ROW (1,048,576 rows); resolving it directly would materialize
    every cell. ws.max_row is the row of the last cell with data/style — for
    a freshly-generated workbook it's the bottom of the 12 styled yellow
    cells, and grows as the user types past them."""
    from openpyxl.utils import range_boundaries

    if "Stdout_data" not in wb.defined_names:
        return []
    dn = wb.defined_names["Stdout_data"]
    dests = list(dn.destinations)
    if not dests:
        return []
    sheet_title, coord = dests[0]
    ws = wb[sheet_title]
    min_col, min_row, _, _ = range_boundaries(coord.replace("$", ""))
    values = []
    for r in range(min_row, ws.max_row + 1):
        values.append(ws.cell(row=r, column=min_col).value)
    return values


def collect_stdout(wb):
    raw = stdout_column_values(wb)
    lines = []
    saw_value = False
    for val in raw:
        if val is None or val == "":
            if saw_value:
                lines.append("")
            continue
        saw_value = True
        lines.append(str(val))
    while lines and lines[-1] == "":
        lines.pop()
    return lines


def callstack_empty(wb):
    raw = cells_from_named_range(wb, "CallStack_irep")
    if not raw:
        return False
    return all(v in (None, "") for v in raw)


def explicit_exit_code(wb):
    """The `exit N` primitive writes its arg into the `Exit_code` named
    cell. Returns the raw value (or None if unset)."""
    raw = cells_from_named_range(wb, "Exit_code")
    return raw[0] if raw else None


def _int_named_cell(wb, name):
    raw = cells_from_named_range(wb, name)
    if not raw or raw[0] in (None, ""):
        return None
    try:
        return int(raw[0])
    except (TypeError, ValueError):
        return None


def next_frame_id(wb):
    """The work odometer — `CallStack_next_frame_id`. Monotonic across the
    whole run (survives every RETURN). The host compares it to
    `Segment_base_fid` to detect the fixed-size-segment fence. Returns an
    int, or None if the workbook predates the counter."""
    return _int_named_cell(wb, "CallStack_next_frame_id")


def segment_base(wb):
    """`Segment_base_fid` — the work-odometer reading at the start of the
    current fixed-size segment. The fence has tripped when
    next_frame_id - segment_base >= the segment size. Returns 0 when the cell
    is blank (first segment) and None on workbooks without the cell."""
    val = _int_named_cell(wb, "Segment_base_fid")
    if val is None and "Segment_base_fid" in wb.defined_names:
        return 0
    return val


def latest_extension_request(wb):
    """Return the latest (kind, args) pair from the Extension sheet —
    i.e. the request the watcher needs to dispatch right now. Returns
    `{"kind": <str>, "args": <str>}` or None if the workbook has no
    Extension sheet or no requests yet. `args` is the raw pipe-joined
    string; the watcher splits it."""
    from openpyxl.utils import range_boundaries

    if "Extension_kind" not in wb.defined_names:
        return None
    dn_k = wb.defined_names["Extension_kind"]
    dn_a = wb.defined_names["Extension_args"]
    k_dests = list(dn_k.destinations)
    a_dests = list(dn_a.destinations)
    if not k_dests or not a_dests:
        return None
    ks, kc = k_dests[0]
    as_, ac = a_dests[0]
    kws = wb[ks]
    aws = wb[as_]
    k_min_col, k_min_row, _, _ = range_boundaries(kc.replace("$", ""))
    a_min_col, a_min_row, _, _ = range_boundaries(ac.replace("$", ""))
    last_kind = None
    last_args = None
    last_row = None
    for r in range(k_min_row, kws.max_row + 1):
        v = kws.cell(row=r, column=k_min_col).value
        if v not in (None, ""):
            last_kind = v
            last_row = r
    if last_kind is None or last_row is None:
        return None
    a_row = a_min_row + (last_row - k_min_row)
    val = aws.cell(row=a_row, column=a_min_col).value
    last_args = "" if val is None else str(val)
    return {"kind": str(last_kind), "args": last_args}


def main():
    payload = json.load(sys.stdin)
    path = payload["path"]
    try:
        wb = read_workbook(path)
    except (zipfile.BadZipFile, OSError, KeyError) as exc:
        json.dump({"ok": False, "error": str(exc)}, sys.stdout)
        return
    try:
        lines = collect_stdout(wb)
        done = callstack_empty(wb)
        exit_code = explicit_exit_code(wb)
        extension = latest_extension_request(wb)
        nfid = next_frame_id(wb)
        seg_base = segment_base(wb)
    finally:
        wb.close()
    json.dump({"ok": True, "stdout": lines, "done": done,
               "exit_code": exit_code, "extension": extension,
               "next_frame_id": nfid, "segment_base": seg_base}, sys.stdout)


if __name__ == "__main__":
    main()
