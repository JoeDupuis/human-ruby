#!/usr/bin/env python3

import json
import sys
import os
import re

from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side


YELLOW = PatternFill(start_color="FFD700", end_color="FFD700", fill_type="solid")
GREY = PatternFill(start_color="D9D9D9", end_color="D9D9D9", fill_type="solid")
WHITE = PatternFill(start_color="FFFFFF", end_color="FFFFFF", fill_type="solid")

TITLE_FONT = Font(name="Arial", bold=True, size=18)
HEADER_FONT = Font(name="Arial", bold=True, size=14)
SECTION_FONT = Font(name="Arial", bold=True, size=12)
HEADER_ROW_FONT = Font(name="Arial", bold=True, size=11)
NORMAL_FONT = Font(name="Arial", size=11)
SMALL_FONT = Font(name="Arial", size=10)
ITALIC_FONT = Font(name="Arial", italic=True, size=10)
ADDR_FONT = Font(name="Courier New", size=9, color="666666")
OP_FONT = Font(name="Courier New", size=10, color="555555")

THIN_BORDER = Border(
    left=Side(style="thin"),
    right=Side(style="thin"),
    top=Side(style="thin"),
    bottom=Side(style="thin"),
)
WRAP_TOP = Alignment(wrap_text=True, vertical="top")
WRAP_TOP_LEFT = Alignment(wrap_text=True, vertical="top", horizontal="left")
CENTER = Alignment(horizontal="center", vertical="center")


def style_cell(ws, row, col, value, *, font=None, fill=None, alignment=None, border=None):
    cell = ws.cell(row=row, column=col, value=value)
    if font:
        cell.font = font
    if fill:
        cell.fill = fill
    if alignment:
        cell.alignment = alignment
    if border:
        cell.border = border
    return cell


def safe_sheet_name(name, taken):
    cleaned = re.sub(r"[\[\]:*?/\\]", "_", name)
    if len(cleaned) > 31:
        cleaned = cleaned[:28] + "..."
    base = cleaned
    n = 2
    while cleaned in taken:
        suffix = f"~{n}"
        cleaned = base[: 31 - len(suffix)] + suffix
        n += 1
    taken.add(cleaned)
    return cleaned


def estimate_wrapped_lines(text, col_width):
    if not text:
        return 1
    total = 0
    for line in str(text).split("\n"):
        if not line:
            total += 1
        else:
            total += -(-len(line) // col_width)
    return max(total, 1)


def write_section_header(ws, row, text, end_col):
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=end_col)
    style_cell(ws, row, 1, text, font=SECTION_FONT)
    return row + 1


def write_table_header(ws, row, headers, col_start=1):
    for i, h in enumerate(headers):
        style_cell(
            ws, row, col_start + i, h,
            font=HEADER_ROW_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
    return row + 1


def merge_into_value(ws, row, value_start, end_col, value, *, font, fill=None):
    if end_col > value_start:
        ws.merge_cells(start_row=row, start_column=value_start, end_row=row, end_column=end_col)
    style_cell(
        ws, row, value_start, value,
        font=font, fill=fill, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
    )
    for c in range(value_start + 1, end_col + 1):
        if fill:
            ws.cell(row=row, column=c).fill = fill
        ws.cell(row=row, column=c).border = THIN_BORDER


def build_frame_sheet(wb, frame, taken_names, show_raw_ops):
    ws = wb.create_sheet(title=safe_sheet_name(frame["name"], taken_names))

    if show_raw_ops:
        ws.column_dimensions["A"].width = 8
        ws.column_dimensions["B"].width = 18
        ws.column_dimensions["C"].width = 28
        ws.column_dimensions["D"].width = 78
        total_cols = 4
    else:
        ws.column_dimensions["A"].width = 12
        ws.column_dimensions["B"].width = 32
        ws.column_dimensions["C"].width = 90
        total_cols = 3

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=total_cols)
    style_cell(ws, row, 1, f"Frame: {frame['name']}", font=TITLE_FONT)
    row += 1

    meta = f"nregs={frame['nregs']}  nlocals={frame['nlocals']}"
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=total_cols)
    style_cell(ws, row, 1, meta, font=ITALIC_FONT)
    row += 2

    row = write_registers(ws, row, frame, total_cols)
    row = write_pool(ws, row, frame, total_cols)
    row = write_symbols(ws, row, frame, total_cols)
    row = write_children(ws, row, frame, total_cols)
    row = write_steps(ws, row, frame, show_raw_ops)
    row = write_return_value(ws, row, total_cols)

    return ws


def write_registers(ws, row, frame, total_cols):
    row = write_section_header(ws, row, "REGISTERS", end_col=total_cols)
    row = write_table_header(ws, row, ["Register", "Label", "Value"])

    local_vars = frame.get("local_vars") or {}
    for i in range(frame["nregs"]):
        label = "self" if i == 0 else local_vars.get(str(i), "")
        style_cell(
            ws, row, 1, f"R{i}",
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        style_cell(
            ws, row, 2, label,
            font=ITALIC_FONT if label else NORMAL_FONT,
            fill=GREY, border=THIN_BORDER, alignment=WRAP_TOP,
        )
        merge_into_value(ws, row, value_start=3, end_col=total_cols, value="",
                         font=NORMAL_FONT, fill=YELLOW)
        row += 1
    return row + 1


def write_indexed_table(ws, row, total_cols, title, header, rows):
    if not rows:
        return row
    row = write_section_header(ws, row, title, end_col=total_cols)
    row = write_table_header(ws, row, header)
    for index_label, value in rows:
        style_cell(
            ws, row, 1, index_label,
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        merge_into_value(ws, row, value_start=2, end_col=total_cols, value=value, font=NORMAL_FONT)
        row += 1
    return row + 1


def write_pool(ws, row, frame, total_cols):
    pool = frame.get("pool") or []
    rows = [(f"L[{i}]", "" if v is None else str(v)) for i, v in enumerate(pool)]
    return write_indexed_table(ws, row, total_cols, "POOL", ["Index", "Value"], rows)


def write_symbols(ws, row, frame, total_cols):
    syms = frame.get("symbols") or []
    rows = []
    for i, val in enumerate(syms):
        sym = str(val)
        if not sym.startswith(":"):
            sym = f":{sym}"
        rows.append((f"S[{i}]", sym))
    return write_indexed_table(ws, row, total_cols, "SYMBOLS", ["Index", "Value"], rows)


def write_children(ws, row, frame, total_cols):
    children = frame.get("children") or []
    rows = [(f"I[{c['idx']}]", c["label"]) for c in children]
    return write_indexed_table(ws, row, total_cols, "CHILD IREPS", ["Index", "Frame name"], rows)


def write_steps(ws, row, frame, show_raw_ops):
    end_col = 4 if show_raw_ops else 3
    row = write_section_header(ws, row, "STEPS", end_col=end_col)
    if show_raw_ops:
        write_table_header(ws, row, ["#", "Addr", "Op", "Description"])
        body_col = 4
        body_col_chars = 78
    else:
        write_table_header(ws, row, ["#", "Addr", "Description"])
        body_col = 3
        body_col_chars = 90
    row += 1

    for s in frame["steps"]:
        style_cell(
            ws, row, 1, str(s["num"]),
            font=SMALL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        style_cell(
            ws, row, 2, f"{s['addr']:03d}",
            font=ADDR_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        if show_raw_ops:
            style_cell(
                ws, row, 3, s["signature"],
                font=OP_FONT, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
            )
        style_cell(
            ws, row, body_col, s["body"],
            font=NORMAL_FONT, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
        )
        body_lines = estimate_wrapped_lines(s["body"], body_col_chars)
        ws.row_dimensions[row].height = max(20, body_lines * 16 + 4)
        row += 1
    return row + 1


def write_return_value(ws, row, total_cols):
    row = write_section_header(ws, row, "RETURN VALUE", end_col=total_cols)
    ws.merge_cells(start_row=row, start_column=1, end_row=row + 1, end_column=total_cols)
    style_cell(
        ws, row, 1, "",
        font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP,
    )
    for r in range(row, row + 2):
        for c in range(1, total_cols + 1):
            ws.cell(row=r, column=c).fill = YELLOW
            ws.cell(row=r, column=c).border = THIN_BORDER
    return row + 3


def build_object_heap_sheet(wb, taken_names):
    ws = wb.create_sheet(title=safe_sheet_name("Object Heap", taken_names))
    ws.column_dimensions["A"].width = 28
    ws.column_dimensions["B"].width = 40

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(ws, row, 1, "Object Heap", font=TITLE_FONT)
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(
        ws, row, 1,
        "When a step tells you to use the Object Heap, find the row for `self` (or create a new section if a fresh object is being initialized) and read or write the named property.",
        font=ITALIC_FONT, alignment=WRAP_TOP,
    )
    ws.row_dimensions[row].height = 36
    row += 2

    for i in range(1, 5):
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
        style_cell(ws, row, 1, f"Object #{i}", font=SECTION_FONT)
        row += 1
        write_table_header(ws, row, ["Property", "Value"])
        row += 1
        for _ in range(6):
            style_cell(ws, row, 1, "", font=NORMAL_FONT, border=THIN_BORDER, alignment=WRAP_TOP)
            style_cell(
                ws, row, 2, "",
                font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP,
            )
            row += 1
        row += 1
    return ws


def build_stdout_sheet(wb, taken_names, inputs):
    ws = wb.create_sheet(title=safe_sheet_name("stdout", taken_names))
    ws.column_dimensions["A"].width = 100

    row = 1
    style_cell(ws, row, 1, "stdout", font=TITLE_FONT)
    row += 1
    style_cell(
        ws, row, 1,
        "Whenever a step tells you to print, write the line into the yellow box below.",
        font=ITALIC_FONT, alignment=WRAP_TOP,
    )
    row += 2
    for r in range(row, row + 12):
        style_cell(
            ws, r, 1, "",
            font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP,
        )
    row += 13

    if inputs:
        style_cell(ws, row, 1, "stdin (provided as --inputs)", font=SECTION_FONT)
        row += 1
        for i, val in enumerate(inputs):
            style_cell(ws, row, 1, f"{i + 1}. {val!r}", font=NORMAL_FONT)
            row += 1
    return ws


def main():
    data = json.load(sys.stdin)
    output_path = data["output_path"]
    show_raw_ops = bool(data.get("show_raw_ops", True))
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)

    wb = Workbook()
    wb.remove(wb.active)
    taken_names = set()

    for frame in data["frames"]:
        build_frame_sheet(wb, frame, taken_names, show_raw_ops)

    if data.get("object_heap_used"):
        build_object_heap_sheet(wb, taken_names)

    build_stdout_sheet(wb, taken_names, data.get("inputs") or [])

    wb.save(output_path)


if __name__ == "__main__":
    main()
