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


def collect_stdout(wb):
    raw = cells_from_named_range(wb, "Stdout_data")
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
    finally:
        wb.close()
    json.dump({"ok": True, "stdout": lines, "done": done,
               "exit_code": exit_code}, sys.stdout)


if __name__ == "__main__":
    main()
