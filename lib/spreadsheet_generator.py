#!/usr/bin/env python3

import json
import sys
import os
import re

from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.cell.rich_text import CellRichText, TextBlock
from openpyxl.cell.text import InlineFont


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
MONO_GREY_INLINE = InlineFont(rFont="Courier New", sz=9, color="888888")
BODY_INLINE = InlineFont(rFont="Arial", sz=11, color="000000")

THIN_BORDER = Border(
    left=Side(style="thin"),
    right=Side(style="thin"),
    top=Side(style="thin"),
    bottom=Side(style="thin"),
)
WRAP_TOP = Alignment(wrap_text=True, vertical="top")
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
            ws,
            row,
            col_start + i,
            h,
            font=HEADER_ROW_FONT,
            fill=GREY,
            border=THIN_BORDER,
            alignment=CENTER,
        )
    return row + 1


def build_frame_sheet(wb, frame, taken_names):
    ws = wb.create_sheet(title=safe_sheet_name(frame["name"], taken_names))

    ws.column_dimensions["A"].width = 12
    ws.column_dimensions["B"].width = 32
    ws.column_dimensions["C"].width = 90

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=3)
    style_cell(ws, row, 1, f"Frame: {frame['name']}", font=TITLE_FONT)
    row += 1

    meta = f"nregs={frame['nregs']}  nlocals={frame['nlocals']}"
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=3)
    style_cell(ws, row, 1, meta, font=ITALIC_FONT)
    row += 2

    row = write_registers(ws, row, frame)
    row = write_pool(ws, row, frame)
    row = write_symbols(ws, row, frame)
    row = write_children(ws, row, frame)
    row = write_steps(ws, row, frame)
    row = write_return_value(ws, row)

    return ws


def write_registers(ws, row, frame):
    row = write_section_header(ws, row, "REGISTERS", end_col=3)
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
        style_cell(
            ws, row, 3, "",
            font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP,
        )
        row += 1
    return row + 1


def write_pool(ws, row, frame):
    pool = frame.get("pool") or []
    if not pool:
        return row
    row = write_section_header(ws, row, "POOL", end_col=3)
    row = write_table_header(ws, row, ["Index", "Value"])
    for i, val in enumerate(pool):
        style_cell(
            ws, row, 1, f"L[{i}]",
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        ws.merge_cells(start_row=row, start_column=2, end_row=row, end_column=3)
        style_cell(
            ws, row, 2, "" if val is None else str(val),
            font=NORMAL_FONT, border=THIN_BORDER, alignment=WRAP_TOP,
        )
        ws.cell(row=row, column=3).border = THIN_BORDER
        row += 1
    return row + 1


def write_symbols(ws, row, frame):
    syms = frame.get("symbols") or []
    if not syms:
        return row
    row = write_section_header(ws, row, "SYMBOLS", end_col=3)
    row = write_table_header(ws, row, ["Index", "Value"])
    for i, val in enumerate(syms):
        sym = str(val)
        if not sym.startswith(":"):
            sym = f":{sym}"
        style_cell(
            ws, row, 1, f"S[{i}]",
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        ws.merge_cells(start_row=row, start_column=2, end_row=row, end_column=3)
        style_cell(
            ws, row, 2, sym,
            font=NORMAL_FONT, border=THIN_BORDER, alignment=WRAP_TOP,
        )
        ws.cell(row=row, column=3).border = THIN_BORDER
        row += 1
    return row + 1


def write_children(ws, row, frame):
    children = frame.get("children") or []
    if not children:
        return row
    row = write_section_header(ws, row, "CHILD IREPS", end_col=3)
    row = write_table_header(ws, row, ["Index", "Frame name"])
    for c in children:
        style_cell(
            ws, row, 1, f"I[{c['idx']}]",
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        ws.merge_cells(start_row=row, start_column=2, end_row=row, end_column=3)
        style_cell(
            ws, row, 2, c["label"],
            font=NORMAL_FONT, border=THIN_BORDER, alignment=WRAP_TOP,
        )
        ws.cell(row=row, column=3).border = THIN_BORDER
        row += 1
    return row + 1


def write_steps(ws, row, frame):
    row = write_section_header(ws, row, "STEPS", end_col=3)
    write_table_header(ws, row, ["#", "Addr", "Description"])
    row += 1
    body_col_chars = 90
    for s in frame["steps"]:
        style_cell(
            ws, row, 1, str(s["num"]),
            font=SMALL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        style_cell(
            ws, row, 2, f"{s['addr']:03d}",
            font=ADDR_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        cell = style_cell(
            ws, row, 3, "",
            font=NORMAL_FONT, border=THIN_BORDER, alignment=WRAP_TOP,
        )
        cell.value = CellRichText(
            TextBlock(MONO_GREY_INLINE, s["signature"] + "\n"),
            TextBlock(BODY_INLINE, s["body"]),
        )
        body_lines = estimate_wrapped_lines(s["body"], body_col_chars)
        ws.row_dimensions[row].height = max(20, (body_lines + 1) * 16 + 4)
        row += 1
    return row + 1


def write_return_value(ws, row):
    row = write_section_header(ws, row, "RETURN VALUE", end_col=3)
    ws.merge_cells(start_row=row, start_column=1, end_row=row + 1, end_column=3)
    style_cell(
        ws, row, 1, "",
        font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP,
    )
    for r in range(row, row + 2):
        for c in range(1, 4):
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
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)

    wb = Workbook()
    wb.remove(wb.active)
    taken_names = set()

    for frame in data["frames"]:
        build_frame_sheet(wb, frame, taken_names)

    if data.get("object_heap_used"):
        build_object_heap_sheet(wb, taken_names)

    build_stdout_sheet(wb, taken_names, data.get("inputs") or [])

    wb.save(output_path)


if __name__ == "__main__":
    main()
