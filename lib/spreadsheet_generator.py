#!/usr/bin/env python3

import json
import sys
import os
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.utils import get_column_letter


YELLOW = PatternFill(start_color="FFD700", end_color="FFD700", fill_type="solid")
GREY = PatternFill(start_color="D9D9D9", end_color="D9D9D9", fill_type="solid")
WHITE = PatternFill(start_color="FFFFFF", end_color="FFFFFF", fill_type="solid")
HEADER_FONT = Font(name="Arial", bold=True, size=14)
SECTION_FONT = Font(name="Arial", bold=True, size=12)
NORMAL_FONT = Font(name="Arial", size=11)
SMALL_FONT = Font(name="Arial", size=10)
TITLE_FONT = Font(name="Arial", bold=True, size=18)
ITALIC_FONT = Font(name="Arial", italic=True, size=10)
THIN_BORDER = Border(
    left=Side(style="thin"),
    right=Side(style="thin"),
    top=Side(style="thin"),
    bottom=Side(style="thin"),
)
WRAP_ALIGNMENT = Alignment(wrap_text=True, vertical="top")
CENTER_ALIGNMENT = Alignment(horizontal="center", vertical="center")


def style_cell(ws, row, col, value, font=None, fill=None, alignment=None, border=None):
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


def apply_border(ws, row, col):
    ws.cell(row=row, column=col).border = THIN_BORDER


def write_table_header(ws, row, headers, col_start=1):
    for i, h in enumerate(headers):
        style_cell(ws, row, col_start + i, h,
                   font=Font(name="Arial", bold=True, size=11),
                   fill=GREY, border=THIN_BORDER,
                   alignment=Alignment(horizontal="center"))


def write_reference_table(ws, row, refs):
    write_table_header(ws, row, ["Ref #", "Value", ""])
    row += 1
    for ref in refs:
        val = ref["value"]
        style_cell(ws, row, 1, f"Ref {ref['number']}", font=NORMAL_FONT, fill=GREY, border=THIN_BORDER)
        style_cell(ws, row, 2, val if val else "", font=NORMAL_FONT, border=THIN_BORDER)
        apply_border(ws, row, 3)
        row += 1
    return row


def box_label_text(box, key):
    label = f"Box {box[key]}"
    if box.get("label"):
        label += f" ({box['label']})"
    return label


def build_main_sheet(wb, data):
    ws = wb.active
    ws.title = "Main"

    boxes = data["main"]["boxes"]
    max_box_chars = max((len(box_label_text(b, "number")) for b in boxes), default=8)
    a_width = 8
    b_width = max(18, min(45, max_box_chars + 2 - a_width))
    c_width = 25
    ws.column_dimensions["A"].width = a_width
    ws.column_dimensions["B"].width = b_width
    ws.column_dimensions["C"].width = c_width
    instr_chars = max(20, b_width + c_width - 7)

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=3)
    style_cell(ws, row, 1, "Task Sheet", font=TITLE_FONT, alignment=CENTER_ALIGNMENT)
    row += 2

    instructions = [
        "You have numbered Boxes. Write values in the yellow cells only.",
    ]
    if data["main"]["references"]:
        instructions.append("Look up values on the Reference Sheet below. Values are shown exactly \u2014 spaces matter.")
    if data.get("recipe_cards"):
        instructions.append("Recipe Cards are on separate tabs \u2014 go there when a step tells you.")
    instructions.append("Empty cells mean no value.")
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=3)
    style_cell(ws, row, 1, "HOW THIS WORKS", font=SECTION_FONT)
    row += 1
    for instr in instructions:
        style_cell(ws, row, 1, instr, font=NORMAL_FONT)
        row += 1

    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=3)
    style_cell(ws, row, 1, "YOUR BOXES", font=SECTION_FONT)
    row += 1

    header_font = Font(name="Arial", bold=True, size=11)
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(ws, row, 1, "Box", font=header_font, fill=GREY, border=THIN_BORDER,
               alignment=Alignment(horizontal="center"))
    ws.cell(row=row, column=2).fill = GREY
    ws.cell(row=row, column=2).border = THIN_BORDER
    style_cell(ws, row, 3, "Value", font=header_font, fill=GREY, border=THIN_BORDER,
               alignment=Alignment(horizontal="center"))
    row += 1
    for box in boxes:
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
        style_cell(ws, row, 1, box_label_text(box, "number"), font=NORMAL_FONT, fill=GREY,
                   border=THIN_BORDER, alignment=WRAP_ALIGNMENT)
        ws.cell(row=row, column=2).fill = GREY
        ws.cell(row=row, column=2).border = THIN_BORDER
        style_cell(ws, row, 3, "", font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER,
                   alignment=WRAP_ALIGNMENT)
        row += 1

    refs = data["main"]["references"]
    if refs:
        row += 1
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=3)
        style_cell(ws, row, 1, "REFERENCE SHEET", font=SECTION_FONT)
        row += 1
        row = write_reference_table(ws, row, refs)

    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=3)
    style_cell(ws, row, 1, "OUTPUT SHEET", font=SECTION_FONT)
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row + 4, end_column=3)
    style_cell(ws, row, 1, "", font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER,
               alignment=WRAP_ALIGNMENT)
    for r in range(row, row + 5):
        for c in range(1, 4):
            ws.cell(row=r, column=c).fill = YELLOW
            ws.cell(row=r, column=c).border = THIN_BORDER
    row += 6

    inputs = data["main"].get("inputs", [])
    if inputs:
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=3)
        style_cell(ws, row, 1, "INPUT VALUES", font=SECTION_FONT)
        row += 1
        for i, val in enumerate(inputs):
            ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=3)
            style_cell(ws, row, 1, f"{i + 1}. {repr(val)}", font=NORMAL_FONT)
            row += 1
        row += 1

    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=3)
    style_cell(ws, row, 1, "STEPS", font=SECTION_FONT)
    row += 1

    error_notes = data["main"].get("error_notes", [])
    for note in error_notes:
        style_cell(ws, row, 1, note, font=ITALIC_FONT)
        row += 1

    row = write_steps(ws, row, data["main"]["steps"], instr_col_width=instr_chars, instr_end_col=3)
    return ws


def estimate_wrapped_lines(text, col_width):
    if not text:
        return 1
    total = 0
    for line in text.split("\n"):
        if not line:
            total += 1
        else:
            total += -(-len(line) // col_width)
    return max(total, 1)


def write_steps(ws, row, steps, instr_col_width=80, col_start=1, instr_end_col=None):
    instr_col = col_start + 1
    end_col = instr_end_col if instr_end_col is not None else instr_col
    write_table_header(ws, row, ["Step", "Instruction"], col_start)
    if end_col > instr_col:
        ws.merge_cells(start_row=row, start_column=instr_col, end_row=row, end_column=end_col)
    row += 1
    for s in steps:
        body = s.get("body", "")
        opcodes = s.get("opcodes") or []
        op_prefix = ""
        if opcodes:
            op_prefix = "\n".join(opcodes) + "\n"
        cell_value = op_prefix + body
        style_cell(ws, row, col_start, str(s["num"]), font=SMALL_FONT, fill=GREY, border=THIN_BORDER,
                   alignment=Alignment(horizontal="center", vertical="top"))
        cell = style_cell(ws, row, instr_col, cell_value, font=NORMAL_FONT, fill=WHITE, border=THIN_BORDER,
                   alignment=WRAP_ALIGNMENT)
        if op_prefix:
            cell.font = Font(name="Courier New", size=9, color="888888")
            from openpyxl.cell.rich_text import CellRichText, TextBlock
            from openpyxl.cell.text import InlineFont
            op_font = InlineFont(rFont="Courier New", sz=9, color="888888")
            body_font = InlineFont(rFont="Arial", sz=11, color="000000")
            cell.value = CellRichText(
                TextBlock(op_font, "\n".join(opcodes) + "\n"),
                TextBlock(body_font, body),
            )
        if end_col > instr_col:
            ws.merge_cells(start_row=row, start_column=instr_col, end_row=row, end_column=end_col)
            for c in range(instr_col + 1, end_col + 1):
                ws.cell(row=row, column=c).fill = WHITE
                ws.cell(row=row, column=c).border = THIN_BORDER
        lines = estimate_wrapped_lines(body, instr_col_width)
        op_lines = len(opcodes) if opcodes else 0
        total_lines = lines + op_lines
        ws.row_dimensions[row].height = max(18, total_lines * 16 + 4)
        row += 1
    return row


def build_recipe_card_sheet(wb, card, has_things):
    title = card["title"]
    sheet_name = f"Recipe Card {card['number']} - {title}"
    if len(sheet_name) > 31:
        sheet_name = sheet_name[:28] + "..."
    ws = wb.create_sheet(title=sheet_name)

    boxes = card.get("boxes", [])
    max_box_chars = max((len(box_label_text(b, "letter")) for b in boxes), default=8)
    ws.column_dimensions["A"].width = max(12, min(40, max_box_chars + 2))
    ws.column_dimensions["B"].width = 80

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    display = f"Recipe Card {card['number']}: {title}"
    style_cell(ws, row, 1, display, font=HEADER_FONT)
    row += 1

    return_step = card.get("return_to_step")
    if return_step:
        return_text = f"Return to: Main tab, Step {return_step}"
    else:
        return_text = "Return to: Main tab"
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(ws, row, 1, return_text, font=ITALIC_FONT)
    row += 2

    parent_class = card.get("parent_class")
    if parent_class:
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
        style_cell(ws, row, 1, "THIS THING", font=SECTION_FONT)
        row += 1
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
        style_cell(ws, row, 1, "", font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER)
        row += 2

    boxes = card.get("boxes", [])
    if boxes:
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
        style_cell(ws, row, 1, "BOXES", font=SECTION_FONT)
        row += 1

        style_cell(ws, row, 1, "Box", font=Font(name="Arial", bold=True, size=11),
                   fill=GREY, border=THIN_BORDER, alignment=Alignment(horizontal="center"))
        style_cell(ws, row, 2, "Value", font=Font(name="Arial", bold=True, size=11),
                   fill=GREY, border=THIN_BORDER, alignment=Alignment(horizontal="center"))
        row += 1

        for box in boxes:
            label = box["label"]
            box_label = f"Box {box['letter']}"
            if label:
                box_label += f" ({label})"
            style_cell(ws, row, 1, box_label, font=NORMAL_FONT, fill=GREY, border=THIN_BORDER,
                       alignment=WRAP_ALIGNMENT)
            style_cell(ws, row, 2, "", font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER,
                       alignment=WRAP_ALIGNMENT)
            row += 1

    refs = card.get("references", [])
    if refs:
        row += 1
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
        style_cell(ws, row, 1, "REFERENCE SHEET", font=SECTION_FONT)
        row += 1
        style_cell(ws, row, 1, "Ref #", font=Font(name="Arial", bold=True, size=11),
                   fill=GREY, border=THIN_BORDER, alignment=Alignment(horizontal="center"))
        style_cell(ws, row, 2, "Value", font=Font(name="Arial", bold=True, size=11),
                   fill=GREY, border=THIN_BORDER, alignment=Alignment(horizontal="center"))
        row += 1
        for ref in refs:
            val = ref["value"]
            style_cell(ws, row, 1, f"Ref {ref['number']}", font=NORMAL_FONT, fill=GREY, border=THIN_BORDER)
            style_cell(ws, row, 2, val if val else "", font=NORMAL_FONT, border=THIN_BORDER)
            row += 1

    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(ws, row, 1, "STEPS", font=SECTION_FONT)
    row += 1

    error_notes = card.get("error_notes", [])
    for note in error_notes:
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
        style_cell(ws, row, 1, note, font=ITALIC_FONT, alignment=WRAP_ALIGNMENT)
        row += 1

    row = write_steps(ws, row, card["steps"], instr_col_width=70)

    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(ws, row, 1, "RESULT", font=SECTION_FONT)
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row + 1, end_column=2)
    style_cell(ws, row, 1, "", font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER)
    for r in range(row, row + 2):
        for c in range(1, 3):
            ws.cell(row=r, column=c).fill = YELLOW
            ws.cell(row=r, column=c).border = THIN_BORDER
    row += 3

    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(ws, row, 1,
               "When done, write your result in the RESULT cell, then go back to the Main tab.",
               font=Font(name="Arial", italic=True, size=11), alignment=WRAP_ALIGNMENT)

    return ws


def build_things_sheet(wb):
    ws = wb.create_sheet(title="Things & Properties")

    ws.column_dimensions["A"].width = 25
    ws.column_dimensions["B"].width = 30

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(ws, row, 1, "Things & Properties", font=HEADER_FONT)
    row += 2

    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(ws, row, 1,
               "Each Thing gets its own section below. Add rows as needed when steps tell you to set properties.",
               font=Font(name="Arial", italic=True, size=11), alignment=WRAP_ALIGNMENT)
    row += 2

    for i in range(1, 4):
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
        style_cell(ws, row, 1, f"Thing #{i}", font=SECTION_FONT)
        row += 1
        style_cell(ws, row, 1, "Property", font=Font(name="Arial", bold=True, size=11),
                   fill=GREY, border=THIN_BORDER, alignment=Alignment(horizontal="center"))
        style_cell(ws, row, 2, "Value", font=Font(name="Arial", bold=True, size=11),
                   fill=GREY, border=THIN_BORDER, alignment=Alignment(horizontal="center"))
        row += 1
        for _ in range(5):
            style_cell(ws, row, 1, "", font=NORMAL_FONT, border=THIN_BORDER)
            style_cell(ws, row, 2, "", font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER)
            row += 1
        row += 1

    return ws


def main():
    data = json.load(sys.stdin)
    output_path = data["output_path"]

    os.makedirs(os.path.dirname(output_path), exist_ok=True)

    wb = Workbook()
    build_main_sheet(wb, data)

    for card in data.get("recipe_cards", []):
        build_recipe_card_sheet(wb, card, data.get("has_things", False))

    if data.get("has_things", False):
        build_things_sheet(wb)

    wb.save(output_path)


if __name__ == "__main__":
    main()
