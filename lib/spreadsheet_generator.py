#!/usr/bin/env python3

import json
import sys
import os
import re

from openpyxl import Workbook
from openpyxl.drawing.image import Image as XLImage
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.workbook.defined_name import DefinedName
from openpyxl.utils import get_column_letter
from openpyxl.formatting.rule import CellIsRule, FormulaRule


YELLOW = PatternFill(start_color="FFD700", end_color="FFD700", fill_type="solid")
GREY = PatternFill(start_color="D9D9D9", end_color="D9D9D9", fill_type="solid")
WHITE = PatternFill(start_color="FFFFFF", end_color="FFFFFF", fill_type="solid")

# Excel's hard maximum row count. We extend the Stdin_data and Stdout_data
# named ranges all the way to this so a long-running program (lots of `puts`
# or lots of `gets`) isn't capped by the 12 visible yellow cells. The yellow
# block is a UI hint for "type here"; the actual capacity is the whole column.
EXCEL_MAX_ROW = 1048576

# Operation-type row tints. A sub-step is colored by the physical action it
# asks the user to perform, regardless of which opcode emitted it. Applied to
# the Description cell and the left #/↳ marker cell only — Value/paste cells
# keep their yellow(editable)/grey(read-only) fills.
OP_DELETE_FILL = PatternFill(start_color="F0B8B0", end_color="F0B8B0", fill_type="solid")
OP_WRITE_FILL = PatternFill(start_color="D6E4F0", end_color="D6E4F0", fill_type="solid")
OP_NAV_FILL = PatternFill(start_color="E2DAF0", end_color="E2DAF0", fill_type="solid")
OP_JUMP_FILL = PatternFill(start_color="FFEB9C", end_color="FFEB9C", fill_type="solid")
# One color for every "copy a gray formula-driven column into the yellow
# editable column" step: VMStack Returning sync, frame-entry register paging,
# and the post-call register refresh are all the same physical action.
OP_SYNC_FILL = PatternFill(start_color="B7E3CE", end_color="B7E3CE", fill_type="solid")
# Solid-black divider column between Notes and the Links/helper columns, so
# it's visually obvious the right-hand side is not meant to be edited.
BLACK_FILL = PatternFill(start_color="000000", end_color="000000", fill_type="solid")

# Structural step types (must mirror Opcodes::STEP_TYPES in lib/opcodes/base.rb).
# A converted renderer DECLARES the type; col A holds the glyph+label string and
# every step-type color keys off it. Maps the glyph -> the existing fill, so the
# colors are byte-identical to the legacy regex-classifier path this replaces.
TYPE_LABEL = {                         # type token -> col-A glyph+label
    "set":  "✎ SET",
    "del":  "✕ DEL",
    "skip": "• SKIP",
    "sync": "⇅ SYNC",
    "jump": "➜ JUMP",
}
TYPE_FILLS = {                         # col-A glyph -> fill (colors unchanged)
    "✎ SET":  OP_WRITE_FILL,
    "✕ DEL":  OP_DELETE_FILL,
    "• SKIP": OP_NAV_FILL,
    "⇅ SYNC": OP_SYNC_FILL,
    "➜ JUMP": OP_JUMP_FILL,
}

TITLE_FONT = Font(name="Arial", bold=True, size=18)
HEADER_FONT = Font(name="Arial", bold=True, size=14)
SECTION_FONT = Font(name="Arial", bold=True, size=12)
HEADER_ROW_FONT = Font(name="Arial", bold=True, size=11)
NORMAL_FONT = Font(name="Arial", size=11)
SMALL_FONT = Font(name="Arial", size=10)
ITALIC_FONT = Font(name="Arial", italic=True, size=10)
BACK_BUTTON_FONT = Font(name="Arial", bold=True, size=14, color="1F4E79", underline="single")
BACK_BUTTON_FILL = PatternFill(start_color="FFF2CC", end_color="FFF2CC", fill_type="solid")
# Prominent "watch the video" call-to-action — deliberately louder than the
# Start button so a first-timer can't skip past it (used on the Prep sheet).
VIDEO_CTA_FONT = Font(name="Arial", bold=True, size=16, color="B71C1C", underline="single")
VIDEO_CTA_FILL = PatternFill(start_color="FFE0B2", end_color="FFE0B2", fill_type="solid")
# Quiet link for the Overview's "need something more visual?" cluster: a plain
# blue underline, no fill — the videos there restate the written loop, so they
# read as optional extras rather than a wall the operator must clear first.
VIDEO_LINK_FONT = Font(name="Arial", size=11, color="1F4E79", underline="single")

# YouTube tutorials surfaced on the Overview sheet (and the HIT). The Overview
# reads every link from here so the operator-facing page has a single edit
# point: one walkthrough/intro video (it also covers recovery, and the HIT
# links the same one), one full-run demo (a complete run start to finish, also
# linked from the HIT), one short refresher clip per step color, and one for
# the Prep sheet.
TUTORIAL_LINKS = {
    "intro": "https://youtu.be/vMDA1DtM6GY",
    "demo": "https://youtu.be/hSaJCwFRyjw",
    "blue": "https://youtu.be/noF8eKXNUVA",
    "red": "https://youtu.be/F-WZ36H9a-U",
    "green": "https://youtu.be/0hD6uJjWZS8",
    "yellow": "https://youtu.be/lfGii5bLt4k",
    "purple": "https://youtu.be/mg37doCMHVw",
    "prep": "https://youtu.be/YtYS22rjlfg",
}
STEP_JUMP_LINK_FONT = Font(name="Arial", bold=True, size=11, color="7F3F00", underline="single")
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
WRAP_CENTER = Alignment(horizontal="center", vertical="center", wrap_text=True)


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
    s = str(text)
    # Formulas (`=...`) display their evaluated value, not the formula source.
    # The longest possible displayed value is the longest quoted string literal
    # in the formula; otherwise assume a short scalar (numbers, references).
    # Without this, deeply-nested IFs over inlined named-range lookups (e.g.
    # the Range-slice head descriptions) blow row heights to multi-inch
    # monsters because the literal formula text is thousands of chars.
    if s.startswith("="):
        literals = re.findall(r'"((?:[^"]|"")*)"', s)
        s = max(literals, key=len) if literals else ""
        if not s:
            return 1
    total = 0
    for line in s.split("\n"):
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


def quote_sheet(name):
    return f"'{name}'" if re.search(r"[^A-Za-z0-9_]", name) else name


def safe_defined_name(s):
    cleaned = re.sub(r"[^A-Za-z0-9_]", "_", str(s))
    if not cleaned:
        cleaned = "_"
    if cleaned[0].isdigit():
        cleaned = "_" + cleaned
    return cleaned


def define_workbook_name(wb, name, attr_text):
    wb.defined_names[name] = DefinedName(name, attr_text=attr_text)


def define_sheet_name(wb, sheet_name, name, attr_text):
    ws = wb[sheet_name]
    defn = DefinedName(name, attr_text=attr_text)
    ws.defined_names[name] = defn


def build_irep_sheet(wb, frame, taken_names, show_raw_ops, child_sheet_names=None,
                     hide_debug=False):
    sheet_name = safe_sheet_name(f"irep_{frame['name']}", taken_names)
    ws = wb.create_sheet(title=sheet_name)
    child_sheet_names = child_sheet_names or {}
    notes_column_width = 32

    if show_raw_ops:
        ws.column_dimensions["A"].width = 16   # Step
        ws.column_dimensions["B"].width = 18   # Addr
        ws.column_dimensions["C"].width = 28   # Op
        ws.column_dimensions["D"].width = 70   # Description
        ws.column_dimensions["E"].width = 8    # Type
        ws.column_dimensions["F"].width = 18   # Value
        ws.column_dimensions["G"].width = notes_column_width  # Notes
        ws.column_dimensions["H"].width = 6    # argc (hidden)
        ws.column_dimensions["H"].hidden = True
        ws.column_dimensions["I"].width = 3    # spacer
        ws.column_dimensions["I"].hidden = False
        ws.column_dimensions["J"].width = 18   # Links
        ws.column_dimensions["K"].width = 24
        ws.column_dimensions["L"].width = 18
        ws.column_dimensions["M"].width = 14
        ws.column_dimensions["N"].width = 20
        ws.column_dimensions["O"].width = 14
        ws.column_dimensions["P"].width = 10
        total_cols = 6
    else:
        ws.column_dimensions["A"].width = 18   # Step
        ws.column_dimensions["B"].width = 32   # Addr
        ws.column_dimensions["C"].width = 80   # Description
        ws.column_dimensions["D"].width = 8    # Type
        ws.column_dimensions["E"].width = 18   # Value
        ws.column_dimensions["F"].width = notes_column_width  # Notes
        ws.column_dimensions["G"].width = 6    # argc (hidden)
        ws.column_dimensions["G"].hidden = True
        ws.column_dimensions["H"].width = 3    # spacer
        ws.column_dimensions["H"].hidden = False
        ws.column_dimensions["I"].width = 18   # Links
        ws.column_dimensions["J"].width = 24
        ws.column_dimensions["K"].width = 18
        ws.column_dimensions["L"].width = 14
        ws.column_dimensions["M"].width = 20
        ws.column_dimensions["N"].width = 14
        ws.column_dimensions["O"].width = 10
        total_cols = 5

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=total_cols)
    style_cell(ws, row, 1, sheet_name, font=TITLE_FONT)
    row += 1

    meta = f"nregs={frame['nregs']}  nlocals={frame['nlocals']}"
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=total_cols)
    style_cell(ws, row, 1, meta, font=ITALIC_FONT)
    row += 1

    style_cell(ws, row, 1, '=HYPERLINK("#CallStack!A1", "↑ jump to CallStack")', font=ITALIC_FONT)
    if total_cols >= 2:
        style_cell(ws, row, 2, '=HYPERLINK("#Overview!A1", "↑ Overview")', font=ITALIC_FONT)
    row += 2

    row, register_rows = write_registers(ws, row, frame, total_cols, hide_debug=hide_debug)
    latest_note_button_row = row
    row += 2
    row, pool_rows = write_pool(ws, row, frame, total_cols)
    row, _ = write_symbols(ws, row, frame, total_cols)
    row = write_children(ws, row, frame, total_cols, child_sheet_names)
    steps_first_row, step_header_rows, row, steps_last_row, notes_col, value_col = write_steps(
        ws, row, frame, show_raw_ops, register_rows, hide_debug=hide_debug)

    # Every sheet's "back" affordance must behave identically: route through
    # the ready-gated Nav_back_active_frame (not-ready frame → _prep, else
    # the active frame's next step). A per-sheet notes-only jump here would
    # ignore `ready` and loop a freshly-pushed recursive frame on its
    # ancestor's stale notes.
    place_back_button(ws, latest_note_button_row, end_col=total_cols)

    return {
        "sheet_name": sheet_name,
        "irep_name": frame["name"],
        "nregs": frame["nregs"],
        "register_rows": register_rows,
        "steps_first_row": steps_first_row,
        "steps_last_row": steps_last_row,
        "notes_col": notes_col,
        "value_col": value_col,
        "step_header_rows": step_header_rows,
        "pool_rows": pool_rows,
        "hide_debug": hide_debug,
    }


def write_registers(ws, row, frame, total_cols, hide_debug=False):
    row = write_section_header(ws, row, "REGISTERS", end_col=total_cols)
    address_header = "" if hide_debug else "Address"
    row = write_table_header(ws, row, [address_header, "Reg", "Initial", "Editable"])

    local_vars = frame.get("local_vars") or {}
    register_rows = []
    # Per-row dirty marker lives in the already-hidden steps helper column
    # (F when total_cols==4, G when total_cols==5). The register rows sit far
    # above the steps table, so reusing that column here never collides.
    dirty_col = total_cols + 2
    init_letter = get_column_letter(REGISTER_INITIAL_COL)
    edit_letter = get_column_letter(REGISTER_EDITABLE_COL)
    for i in range(frame["nregs"]):
        label = "self" if i == 0 else local_vars.get(str(i), "")
        reg_label = f"R{i}" if not label else f"R{i} ({label})"
        style_cell(
            ws, row, REGISTER_ADDRESS_COL, "",
            font=ADDR_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        style_cell(
            ws, row, REGISTER_LABEL_COL, reg_label,
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=WRAP_CENTER,
        )
        style_cell(
            ws, row, REGISTER_INITIAL_COL, "",
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
        )
        style_cell(
            ws, row, REGISTER_EDITABLE_COL, "",
            font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
        )
        # 1 when Editable diverges from Initial, 0 when they match (both empty
        # counts as in-sync). Single-cell comparison avoids the
        # (range_a = range_b) implicit-intersection trap.
        ws.cell(row=row, column=dirty_col,
                value=f"=IF({init_letter}{row}={edit_letter}{row}, 0, 1)")
        register_rows.append(row)
        row += 1

    add_register_sync_panel(ws, register_rows, dirty_col)
    return row + 1, register_rows


def add_register_sync_panel(ws, register_rows, dirty_col):
    """Tall green/red IN SYNC panel beside the REGISTERS table, mirroring the
    VMStack one: it validates the irep's Editable registers against the
    VMStack-backed Initial column via the per-row dirty markers in dirty_col."""
    if not register_rows:
        return
    first = register_rows[0]
    last = register_rows[-1]
    panel_col = REGISTER_EDITABLE_COL + 1  # column just right of Editable
    dirty_letter = get_column_letter(dirty_col)
    sync_formula = (
        f'=IF(SUM(${dirty_letter}${first}:${dirty_letter}${last})=0, '
        f'"✓ IN SYNC", "⚠ NOT IN SYNC")'
    )
    ws.merge_cells(start_row=first, start_column=panel_col,
                   end_row=last, end_column=panel_col)
    centered_top = Alignment(horizontal="center", vertical="top", wrap_text=True)
    style_cell(
        ws, first, panel_col, sync_formula,
        font=Font(name="Arial", bold=True, size=14),
        alignment=centered_top, border=THIN_BORDER,
    )
    panel_cell = f"{get_column_letter(panel_col)}{first}"
    green_fill = PatternFill(start_color="C6EFCE", end_color="C6EFCE", fill_type="solid")
    red_fill = PatternFill(start_color="FFC7CE", end_color="FFC7CE", fill_type="solid")
    green_font = Font(name="Arial", bold=True, size=14, color="006100")
    red_font = Font(name="Arial", bold=True, size=14, color="9C0006")
    ws.conditional_formatting.add(
        panel_cell,
        CellIsRule(operator="equal", formula=['"✓ IN SYNC"'], fill=green_fill, font=green_font),
    )
    ws.conditional_formatting.add(
        panel_cell,
        CellIsRule(operator="equal", formula=['"⚠ NOT IN SYNC"'], fill=red_fill, font=red_font),
    )


def write_indexed_table(ws, row, total_cols, title, header, rows):
    if not rows:
        return row, []
    row = write_section_header(ws, row, title, end_col=total_cols)
    row = write_table_header(ws, row, header)
    value_rows = []
    for index_label, value in rows:
        style_cell(
            ws, row, 1, index_label,
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        merge_into_value(ws, row, value_start=2, end_col=total_cols, value=value, font=NORMAL_FONT)
        value_rows.append(row)
        row += 1
    return row + 1, value_rows


def write_pool(ws, row, frame, total_cols):
    pool = frame.get("pool") or []
    rows = []
    for i, v in enumerate(pool):
        if v is None or v == "":
            value = '=""'
        else:
            value = str(v)
        rows.append((f"L[{i}]", value))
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


def write_children(ws, row, frame, total_cols, child_sheet_names):
    children = frame.get("children") or []
    if not children:
        return row
    row = write_section_header(ws, row, "CHILD IREPS", end_col=total_cols)
    row = write_table_header(ws, row, ["Index", "Frame name"])
    for c in children:
        idx_label = f"I[{c['idx']}]"
        label = c["label"]
        sheet_target = child_sheet_names.get(label)
        style_cell(
            ws, row, 1, idx_label,
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        if sheet_target:
            escaped_label = str(label).replace('"', '""')
            value = (
                f'=IFERROR(HYPERLINK("#\'{sheet_target}\'!" &'
                f' ADDRESS(VLOOKUP("{escaped_label}" & "|0", Registry_StepRows, 2, FALSE),'
                f' VLOOKUP("{escaped_label}", Registry_IREPs, 6, FALSE), 4, TRUE),'
                f' "→ {label}"), "→ {label}")'
            )
        else:
            value = label
        merge_into_value(ws, row, value_start=2, end_col=total_cols, value=value, font=NORMAL_FONT)
        row += 1
    return row + 1


def split_substep(line):
    if "\t" in line:
        parts = line.split("\t")
        desc = parts[0].rstrip()
        value = (parts[1] if len(parts) > 1 else "").lstrip()
        paste = parts[2:] if len(parts) > 2 else []
        return desc, value, paste
    return line, "", []


_IDEMPOTENT_STEP_RE = re.compile(
    r"^(?P<prefix>\d+[a-z]?\.\s*)?(?P<verb>Set|Clear)\s+R(?P<n>\d+)\b"
)
# A "clear this cell — it must stay empty" / "leave blank — …" step
# whose destination is one fixed nav-token cell rather than a register.
# The SEND ritual's parked_at_step uses "clear this cell"; proc_id for
# non-block / non-:call sends + EXEC's class-body proc_id use the
# "leave blank — <reason>" form (em-dash = unconditional). The :call
# branch says "leave blank if …" (conditional) and is excluded — it
# wants to set the cell, not clear it.
_CLEAR_CELL_RE = re.compile(r"clear this cell|leave blank —", re.IGNORECASE)
_STEP_LABEL_RE = re.compile(r"^(?:\d+[a-z]?\.\s*)?(?P<label>[^:]+?)\s*:")


def _nav_token_cell_expr(raw_paste):
    """If the step carries a nav token that points at one fixed cell, return
    an Excel expression (no leading `=`) addressing it via INDIRECT, plus the
    token. The dynamic CallStack/Heap row expressions are the same ones the
    nav HYPERLINKs already use, so this stays a scalar — @-injection safe."""
    for val in raw_paste or []:
        cfg = NAV_TOKEN_CONFIG.get(val) if isinstance(val, str) else None
        if cfg:
            sheet, col, _label, row_expr = cfg
            return f'INDIRECT("{sheet}!{col}" & {row_expr})', val
    return None, None


def _val_eq(a, b):
    """Tolerant value equality for idempotence detection. Coerce both sides
    to text and lower-case before comparing, so a register holding the
    boolean FALSE/TRUE matches a value cell rendering the text
    "false"/"true", and a number matches its text form. The codebase already
    treats this boolean/text duality as real (see _falsy_test, jmpif/jmpnot
    enumerating both `=FALSE` and `="false"`). Scalar only — `&""` and LOWER
    keep it clear of the @-injection trap; Excel's `=` is already
    case-insensitive for same-type text, so LOWER adds no new collisions."""
    return f'LOWER({a}&"")=LOWER({b}&"")'


_HEAP_LAST_ROW = "(COUNTA(ObjectHeap_obj_id) + ObjectHeap_first_data_row - 1)"
_IN_COLUMN_RE = re.compile(
    r"^(?:\d+[a-z]?\.\s*)?In column ([ABCD]) \(", re.IGNORECASE
)


def heap_group_ctx(sub_lines, sub_first_row, value_col):
    """Pre-scan a step's sub-lines and return `{sub_idx: (obj_expr,
    key_cell)}` for every ObjectHeap "In column A/B/C[/D], type:" sub-step.

    A group is a maximal run of consecutive "In column …" sub-lines (HASH
    pairs are separated by a header sub-line, which breaks the run). The
    group's stable obj_id and its key both come from the col-B line: the
    `{{NAV_HEAP_LAST_B:<obj_expr>}}` token carries the obj_id (e.g.
    `"obj_" & MAX(...)` — the *created* id, not the volatile `1+MAX` next
    id the col-A value cell shows), and the col-B value cell holds the key.
    Anchoring the whole group on that one row removes the old fixed-offset
    coupling entirely."""
    vcl = get_column_letter(value_col)
    cols = []  # (idx, col_letter, paste_list)
    for idx, sub in enumerate(sub_lines):
        sdesc, _sv, spaste = split_substep(sub)
        m = _IN_COLUMN_RE.match(sdesc.strip())
        cols.append((idx, m.group(1).upper(), spaste) if m else (idx, None, None))

    ctx = {}
    run = []
    for idx, colL, spaste in cols:
        if colL is None:
            run = []
            continue
        run.append((idx, colL, spaste))
        # Close the run when the next line isn't a column line; resolve lazily
        # whenever the run currently holds a col-B line.
        b = next(((i, p) for i, c, p in run if c == "B"), None)
        if not b:
            continue
        b_idx, b_paste = b
        obj = next(
            (lm.group(2) for v in (b_paste or []) if isinstance(v, str)
             for lm in [HEAP_LAST_RE.match(v)] if lm and lm.group(1) == "B"),
            None,
        )
        if obj is None:
            continue
        key_cell = f"${vcl}${sub_first_row + b_idx}"
        for i, _c, _p in run:
            ctx[i] = (obj, key_cell)
    return ctx


_CS_NEWROW_RE = re.compile(
    r"^(?:\d+[a-z]?\.\s*)?(frame_id|irep|base_offset|return_into_reg):"
)


def callstack_newrow_ctx(sub_lines, sub_first_row, value_col):
    """Pre-scan a step's sub-lines and return `{sub_idx: fid_cell}` for the
    SEND ritual's new-CallStack-row set sub-steps (`frame_id:`, `irep:`,
    `base_offset:`, `return_into_reg:`). The new frame's row is identified
    by its `frame_id` (caller_frame_id + 1 — stable, and frame_ids are
    unique, so no dupe edge). The `frame_id:` line owns the group; the
    sibling fields after it (until the next `frame_id:`) share its value
    cell as the anchor."""
    vcl = get_column_letter(value_col)
    fid_cell = None
    ctx = {}
    for idx, sub in enumerate(sub_lines):
        sdesc, _sv, _sp = split_substep(sub)
        m = _CS_NEWROW_RE.match(sdesc.strip())
        if not m:
            continue
        if m.group(1) == "frame_id":
            fid_cell = f"${vcl}${sub_first_row + idx}"
        if fid_cell is not None:
            ctx[idx] = fid_cell
    return ctx


def idem_skip_for_row(desc, raw_paste, register_rows, value_col, row,
                      heap_ctx=None, cs_ctx=None):
    """If this step is already a no-op when the user reaches it, return
    `(cf_formula, flipped_desc)`; otherwise None.

    `cf_formula` is an Excel boolean (no leading `=`) that is TRUE when the
    destination already holds the wanted value (Set) / is already empty
    (Clear). Conditional formatting paints the row purple (the nav/"continue"
    tint) when it's TRUE.

    `flipped_desc` is an `=IF(...)` that, on that same branch, renders a
    "continue to next step ↓" sentence instead of the action — so the user
    never has to evaluate the condition in their head (CLAUDE.md Rule 1).

    Handles four destination shapes: simple register Set/Clear (the
    `{{NAV_REG:Rn}}` link must agree with the description's register); a
    "clear this cell" step whose lone destination is a nav-token cell (the
    ritual's `parked_at_step` clear); a set onto the active ▶ CallStack
    row (`parked_at_step` / `return_into_reg`, via the `_CS_ACTIVE_ROW`
    tokens); and the ObjectHeap "In column A/B/C/D" row-write sub-steps
    (`heap_ctx` supplies the group's stable obj_id and key cell). The
    new-CallStack-row writes still have a moving destination and are
    deliberately left alone."""
    if not isinstance(desc, str):
        return None
    raw_paste = raw_paste or []
    prefix_of = lambda s: ((s + " ") if s else "")

    m = _IDEMPOTENT_STEP_RE.match(desc.strip())
    if m and ("{{NAV_REG:R%s}}" % m.group("n")) in raw_paste:
        n = int(m.group("n"))
        if n >= len(register_rows):
            return None
        reg = f"${get_column_letter(REGISTER_EDITABLE_COL)}${register_rows[n]}"
        val = f"${get_column_letter(value_col)}${row}"
        pfx = prefix_of((m.group("prefix") or "").strip())
        orig = desc.replace('"', '""')
        if m.group("verb") == "Set":
            cond = f"AND(NOT(ISBLANK({reg})),{_val_eq(reg, val)})"
            done = f'"{pfx}`R{n}` already holds " & {val} & " — continue to next step ↓"'
        else:
            cond = f"ISBLANK({reg})"
            done = f'"{pfx}`R{n}` is already empty — continue to next step ↓"'
        return cond, f'=IF({cond},{done},"{orig}")'

    low = desc.lower()
    if "copy the initial column" in low or "copy the returning column" in low:
        pm = re.match(r"^(\d+[a-z]?\.\s*)", desc.strip())
        pfx = prefix_of(pm.group(1).strip() if pm else "")
        orig = desc.replace('"', '""')
        if "copy the initial column" in low:
            if not register_rows:
                return None
            dl = get_column_letter(value_col + 2)  # register dirty-marker col
            first, last = register_rows[0], register_rows[-1]
            cond = f"SUM(${dl}${first}:${dl}${last})=0"
            done = (f'"{pfx}Registers already match the Initial column '
                    f'— continue to next step ↓"')
        else:
            cond = "SUM(VMStack_dirty)=0"
            done = (f'"{pfx}VMStack is already in sync '
                    f'— continue to next step ↓"')
        return cond, f'=IF({cond},{done},"{orig}")'

    if _CLEAR_CELL_RE.search(desc):
        dest, _token = _nav_token_cell_expr(raw_paste)
        if dest:
            lm = _STEP_LABEL_RE.match(desc.strip())
            label = lm.group("label").strip() if lm else "This cell"
            pm = re.match(r"^(\d+[a-z]?\.\s*)", desc.strip())
            pfx = prefix_of(pm.group(1).strip() if pm else "")
            orig = desc.replace('"', '""')
            cond = f"ISBLANK({dest})"
            done = f'"{pfx}`{label}` is already empty — continue to next step ↓"'
            return cond, f'=IF({cond},{done},"{orig}")'

    # Set onto a heap Array's `length` row (via NAV_HEAP_LENGTH:<recv>
    # token in the link cell). Standard "destination already equals
    # value cell" idem check, with the destination resolved through the
    # heap's lookup_key index. The value cell is COUNTIF(obj_id)-1 so
    # equality means the bump already happened.
    for val in raw_paste:
        if not isinstance(val, str):
            continue
        m = NAV_HEAP_LENGTH_RE.match(val)
        if not m:
            continue
        recv = m.group(1)
        dest = _heap_length_cell_value(recv)
        vc = f"${get_column_letter(value_col)}${row}"
        pm = re.match(r"^(\d+[a-z]?\.\s*)", desc.strip())
        pfx = prefix_of(pm.group(1).strip() if pm else "")
        orig = desc.replace('"', '""')
        cond = f"IFERROR({_val_eq(dest, vc)},FALSE)"
        done = f'"{pfx}length cell already holds " & {vc} & " — continue to next step ↓"'
        return cond, f'=IF({cond},{done},"{orig}")'

    # Set onto the active ▶ CallStack row (parked_at_step / return_into_reg).
    # That row is a stable single cell (MAX frame_id), unlike the moving
    # new-row / heap-next destinations, so its idempotence is well-defined.
    if "{{SELECT_VALUES}}" not in raw_paste:
        for val in raw_paste:
            cfg = NAV_TOKEN_CONFIG.get(val) if isinstance(val, str) else None
            if not cfg or cfg[3] != _CS_ACTIVE_ROW:
                continue
            sheet, col, _label, row_expr = cfg
            dest = f'INDIRECT("{sheet}!{col}" & {row_expr})'
            vc = f"${get_column_letter(value_col)}${row}"
            lm = _STEP_LABEL_RE.match(desc.strip())
            label = lm.group("label").strip() if lm else "This cell"
            label = re.sub(r"\s*\([^)]*\)\s*$", "", label)
            pm = re.match(r"^(\d+[a-z]?\.\s*)", desc.strip())
            pfx = prefix_of(pm.group(1).strip() if pm else "")
            orig = desc.replace('"', '""')
            cond = f"AND(NOT(ISBLANK({dest})),{_val_eq(dest, vc)})"
            done = f'"{pfx}`{label}` already holds " & {vc} & " — continue to next step ↓"'
            return cond, f'=IF({cond},{done},"{orig}")'

    # ObjectHeap row-write sub-steps: "Xa. In column A (obj_id), type:" …
    # "Xd. In column D (class), type:". The COUNTA next/last pointer is
    # volatile and HASH writes several rows under one obj_id, so we anchor
    # on content, not position. `heap_ctx` (built by heap_group_ctx from the
    # whole group's sub-lines) gives the group's stable obj_id and its key
    # cell, both read off the col-B line. Xb/Xc/Xd use the content-addressed
    # ObjectHeap_lookup_key (obj_id|key) — the single-criteria match SETIV's
    # step 1 already uses, @-injection safe. Xa flips the moment its own
    # column-A cell is the obj_id (last heap row, key column still blank or
    # already this key) so it doesn't wait for Xb, and also stays purple
    # once the whole row exists (revisit). The one irreducible gap is a
    # dupe-key hash literal ({a:1,a:2}) — identical obj_id|key, so pair 2
    # can't be told from pair 1; Ruby warns on those.
    hm = re.match(
        r"^(?P<pfx>\d+[a-z]?\.\s*)?In column (?P<col>[ABCD]) \((?P<label>[^)]+)\)",
        desc.strip(),
    )
    if hm and heap_ctx:
        col = hm.group("col")
        obj_expr, key_cell = heap_ctx
        vcl = get_column_letter(value_col)
        this_val = f"${vcl}${row}"
        match = f'MATCH({obj_expr} & "|" & {key_cell}, ObjectHeap_lookup_key, 0)'
        pfx = prefix_of((hm.group("pfx") or "").strip())
        label = hm.group("label").strip()
        orig = desc.replace('"', '""')
        if col == "A":
            last_a = f'INDIRECT("ObjectHeap!A" & {_HEAP_LAST_ROW})'
            last_b = f'INDIRECT("ObjectHeap!B" & {_HEAP_LAST_ROW})'
            fresh = (f"AND({_val_eq(last_a, obj_expr)},"
                     f"OR(ISBLANK({last_b}),{_val_eq(last_b, key_cell)}))")
            cond = f"OR({fresh},ISNUMBER({match}))"
            done = (f'"{pfx}column A (obj_id) already set on this ObjectHeap '
                    f'row — continue to next step ↓"')
        elif col == "B":
            cond = f"ISNUMBER({match})"
            done = (f'"{pfx}column B (key) already set on this ObjectHeap '
                    f'row — continue to next step ↓"')
        else:
            heap_col = "ObjectHeap_value" if col == "C" else "ObjectHeap_class"
            existing = f"INDEX({heap_col}, {match})"
            cond = f"IFERROR({_val_eq(existing, this_val)},FALSE)"
            done = (f'"{pfx}column {col} ({label}) already holds " '
                    f'& {this_val} & " — continue to next step ↓"')
        return cond, f'=IF({cond},{done},"{orig}")'

    # SEND ritual's new-CallStack-row set sub-steps. The new frame's row is
    # found by its frame_id (stable `caller_frame_id + 1`; frame_ids are
    # unique, so no dupe edge). `cs_ctx` is the shared frame_id value cell
    # (from the group's `frame_id:` line). `frame_id:` flips once a row with
    # that id exists; the others flip when that row's column already matches.
    # The SEND/EXEC ritual's new-CallStack-row writes (frame_id, irep,
    # base_offset, return_into_reg) are intentionally NOT idempotent. Their
    # value cells now use a relative "row above" anchor that is only
    # correct when evaluated in the destination CallStack row, so a skip
    # condition derived from them on the irep sheet would misfire. The
    # destination is also a moving (next-empty) row. Leave them plain.

    return None


def paste_safe(value):
    """Make a copyable cell value safe to paste in Excel.

    Excel treats a cell entry whose first character is `@` (legacy Lotus
    function marker / the implicit-intersection operator) as a FORMULA, so when
    a human copies an instance/class-variable key like `@count` and pastes it
    into the ObjectHeap, Excel mis-parses it and the row breaks. Wrap such a
    literal in a string-formula (`="@count"`) that DISPLAYS `@count` but pastes
    as an explicit text value Excel won't reinterpret. Real formulas (already
    starting with `=`) and `+`/`-` numbers (which evaluate to the right number)
    are left alone."""
    if isinstance(value, str) and value.startswith("@"):
        return '="' + value.replace('"', '""') + '"'
    return value


def step_value_cell(value):
    return paste_safe(value) if value != "" else "x"


# `(leave blank` at the start of a parenthetical is the inert marker —
# the step asks the user to do nothing. Matching just `leave blank`
# anywhere would false-positive the SEND `:call` proc_id step, whose
# description says "...; leave blank if it's a regular object..." but
# still carries a real value to type.
_INERT_STEP_RE = re.compile(r"\(leave\s+blank", re.IGNORECASE)


def inert_target_cell(raw_paste):
    """For an inert step (`leave blank` semantics), find the cell its
    navigation hint points at. Returns an Excel expression (using INDIRECT
    so the reference survives row shifts) or None if the step has no
    NAV-table hint we recognize. The expression is wrapped so callers can
    compose conditions like `<expr><>""`."""
    for token in raw_paste or []:
        if not isinstance(token, str):
            continue
        config = NAV_TOKEN_CONFIG.get(token)
        if not config:
            continue
        sheet, col, _label, row_expr = config
        # row_expr can be either a bare expression or wrapped in (...).
        # INDIRECT needs the row evaluated as a number — wrap defensively.
        return f'INDIRECT("{sheet}!{col}" & ({row_expr}))'
    return None


def inert_paste_with_conditional_link(paste, target_expr):
    """Wrap the nav hyperlink in an IF() so the link cell is blank when the
    inert target is empty (steady state — nothing to do), and shows the
    navigation link only when the target turned out non-empty (so the user
    can jump there and delete it)."""
    result = []
    for token in paste:
        if (isinstance(token, str)
                and token.startswith("{{NAV_")
                and token in NAV_TOKEN_CONFIG):
            sheet, col, label, row_expr = NAV_TOKEN_CONFIG[token]
            # Build the same HYPERLINK the normal resolver would emit, then
            # gate it on the target being non-empty. Escape the label's quotes
            # for the inner string literal.
            label_esc = label.replace('"', '""')
            link = (
                f'HYPERLINK("#"&CELL("address", '
                f'INDIRECT("{sheet}!{col}" & ({row_expr}))), "{label_esc}")'
            )
            result.append(f'=IF({target_expr}<>"", {link}, "")')
        else:
            result.append(token)
    return result


def is_inert_step(desc, value=""):
    """A step that asks the user to do nothing (e.g. the SEND ritual's
    `proc_id (leave blank — no Proc obj_id for method calls):`). Without
    this signal the renderer would slap an "x" placeholder in the value
    cell and a HYPERLINK in the links column — both of which mislead the
    user into pasting "x" into the target cell.

    Inert iff the description carries the `(leave blank` marker AND the
    step has no value to type — a non-empty value means the step is
    actually doing something, regardless of the prose."""
    if not desc:
        return False
    if value:
        return False
    return bool(_INERT_STEP_RE.search(str(desc)))


def value_is_navigation_link(value):
    if not isinstance(value, str):
        return False
    stripped = value.strip()
    if (_STEP_LINK_RE.match(stripped) or _STEP_LINK_IF_RE.match(stripped)
            or _NOTES_CLEAR_RE.match(stripped)):
        return True
    if stripped.startswith("{{NAV_") and stripped.endswith("}}"):
        return True
    return stripped.startswith("=") and "HYPERLINK(" in stripped


def move_value_link_to_links_column(value, paste):
    if value_is_navigation_link(value):
        return "", [value] + paste
    return value, paste


_ARGC_NEQ = re.compile(r'\bn=(\d+)')
_ARGC_ZERO_OP = re.compile(r'^(S?SEND[B]?0)\b')


def extract_argc_from_signature(signature):
    if not signature:
        return None
    m = _ARGC_NEQ.search(signature)
    if m:
        return int(m.group(1))
    if _ARGC_ZERO_OP.match(signature):
        return 0
    return None


REGISTER_ADDRESS_COL = 1
REGISTER_LABEL_COL = 2
REGISTER_INITIAL_COL = 3
REGISTER_EDITABLE_COL = 4


def resolve_reg_cell_placeholders(text, register_rows):
    def repl(match):
        idx = int(match.group(1))
        if idx >= len(register_rows):
            return match.group(0)
        return f"{get_column_letter(REGISTER_EDITABLE_COL)}{register_rows[idx]}"
    return re.sub(r"\{\{REG_CELL:(\d+)\}\}", repl, text)


_STEP_LINK_RE = re.compile(r"^\s*\{\{STEP_LINK:(\d+)\}\}\s*$")
_STEP_LINK_IF_RE = re.compile(r"^\s*\{\{STEP_LINK_IF:(\w+):R(\d+):(\d+):(\d+)\}\}\s*$")
_NOTES_CLEAR_RE = re.compile(r"^\s*\{\{NOTES_CLEAR:(\d+):(\d+)\}\}\s*$")
# Inline (substring) token: the row count of the note-clear range for steps
# from..to — the constant the loop-back bank adds to Step_accumulator. Resolved
# here, not in the renderer, because only the laid-out sheet knows how many
# (sub-)rows steps from..to occupy. Uses the SAME lo:hi math as NOTES_CLEAR so
# the banked count matches the cleared range exactly.
_NOTES_ROWCOUNT_RE = re.compile(r"\{\{NOTES_ROWCOUNT:(\d+):(\d+)\}\}")


def _notes_clear_span(from_num, to_num, rows_by_num, all_header_rows, last_row):
    """(lo, hi) absolute rows the clear of steps from_num..to_num covers, hi
    extending through to_num's sub-rows. Returns None if unresolvable."""
    lo = rows_by_num.get(from_num)
    to_hdr = rows_by_num.get(to_num)
    if lo is None or to_hdr is None:
        return None
    after = [hr for hr in all_header_rows if hr > to_hdr]
    hi = (after[0] - 1) if after else (last_row - 1)
    return (lo, hi)


def _falsy_test(reg_n):
    return (
        f'OR(ISBLANK(Editable_R{reg_n}), '
        f'Editable_R{reg_n}=FALSE, '
        f'Editable_R{reg_n}="false", '
        f'Editable_R{reg_n}="nil")'
    )


def _nil_test(reg_n):
    return f'OR(ISBLANK(Editable_R{reg_n}), Editable_R{reg_n}="nil")'


def resolve_step_link_placeholders(ws, value_col, link_col, first_row, last_row,
                                   step_header_rows, notes_col=None):
    rows_by_num = {entry["num"]: entry["row"] for entry in step_header_rows}
    all_header_rows = sorted(entry["row"] for entry in step_header_rows)
    sheet_name = ws.title.replace("'", "''")
    value_col_letter = get_column_letter(value_col)

    # Value-column pass: inline NOTES_ROWCOUNT tokens (the loop-back bank's
    # constant) resolve to the row count of the matching clear range.
    def _rowcount_sub(m):
        span = _notes_clear_span(int(m.group(1)), int(m.group(2)),
                                 rows_by_num, all_header_rows, last_row)
        return str(span[1] - span[0] + 1) if span else "0"
    for r in range(first_row, last_row):
        vcell = ws.cell(row=r, column=value_col)
        if isinstance(vcell.value, str) and "{{NOTES_ROWCOUNT:" in vcell.value:
            vcell.value = _NOTES_ROWCOUNT_RE.sub(_rowcount_sub, vcell.value)

    for r in range(first_row, last_row):
        cell = ws.cell(row=r, column=link_col)
        v = cell.value
        if not isinstance(v, str):
            continue

        mnc = _NOTES_CLEAR_RE.match(v)
        if mnc and notes_col is not None:
            from_num = int(mnc.group(1))
            to_num = int(mnc.group(2))
            span = _notes_clear_span(from_num, to_num, rows_by_num,
                                     all_header_rows, last_row)
            if span is None:
                cell.value = "(notes range unresolved)"
                continue
            lo, hi = span
            nl = get_column_letter(notes_col)
            cell.value = (
                f'=HYPERLINK("#\'{sheet_name}\'!{nl}{lo}:{nl}{hi}", '
                f'"→ clear Notes (steps {from_num}–{to_num})")'
            )
            cell.fill = OP_DELETE_FILL
            cell.font = STEP_JUMP_LINK_FONT
            continue

        m = _STEP_LINK_RE.match(v)
        if m:
            target_num = int(m.group(1))
            target_row = rows_by_num.get(target_num)
            if target_row is None:
                cell.value = f"(no step {target_num})"
            else:
                cell.value = f'=HYPERLINK("#\'{sheet_name}\'!{value_col_letter}{target_row}", "→ step {target_num}")'
                cell.fill = OP_JUMP_FILL
                cell.font = STEP_JUMP_LINK_FONT
            continue

        m2 = _STEP_LINK_IF_RE.match(v)
        if m2:
            kind = m2.group(1)
            reg_n = m2.group(2)
            target_num = int(m2.group(3))
            next_num = int(m2.group(4))
            target_row = rows_by_num.get(target_num)
            next_row = rows_by_num.get(next_num)
            if target_row is None or next_row is None:
                cell.value = f"(no step {target_num})" if target_row is None else f"(no step {next_num})"
                continue
            jump = f'HYPERLINK("#\'{sheet_name}\'!{value_col_letter}{target_row}", "→ step {target_num}")'
            # The "Continue to step N" fall-through is a SINGLE-step skip: the
            # next step is the row directly below, so there's nothing to jump
            # to and no skipped-over notes to settle — purple, NO link. Only
            # the multi-step "Skip to step M" branch links (yellow). skip_cond
            # is the register test under which the jump actually fires; it
            # matches the desc's "Skip to step M" branch exactly.
            if kind == "truthy":      # JMPIF: jumps when truthy (= NOT falsy)
                skip_cond = f"NOT({_falsy_test(reg_n)})"
                cell.value = f'=IF({_falsy_test(reg_n)}, "", {jump})'
            elif kind == "falsy":     # JMPNOT: jumps when falsy
                skip_cond = _falsy_test(reg_n)
                cell.value = f'=IF({_falsy_test(reg_n)}, {jump}, "")'
            elif kind == "nil":       # JMPNIL: jumps when nil
                skip_cond = _nil_test(reg_n)
                cell.value = f'=IF({_nil_test(reg_n)}, {jump}, "")'
            else:
                skip_cond = None
            # Purple by default (single-step continue); CF flips the row and
            # this link cell to yellow exactly when the multi-step skip fires.
            cell.fill = OP_NAV_FILL
            cell.font = STEP_JUMP_LINK_FONT
            if skip_cond and notes_col is not None:
                ws.conditional_formatting.add(
                    f"A{r}:{get_column_letter(notes_col)}{r}",
                    FormulaRule(formula=[skip_cond], fill=OP_JUMP_FILL, stopIfTrue=True),
                )
                ws.conditional_formatting.add(
                    f"{get_column_letter(link_col)}{r}",
                    FormulaRule(formula=[skip_cond], fill=OP_JUMP_FILL, stopIfTrue=True),
                )
            continue


_HEAP_NEXT_ROW = "(COUNTA(ObjectHeap_obj_id) + ObjectHeap_first_data_row)"
_CS_NEXT_ROW = "(COUNTA(CallStack_irep) + CallStack_first_data_row)"
# The SEND ritual fills the new row's columns in order frame_id, irep,
# base, parked, proc_id, return_into. The latter sub-steps (parked, proc_id,
# return_into) need a row-expr that targets the new row REGARDLESS of
# whether irep has been typed yet — otherwise a user who hasn't yet
# pasted irep gets navigated to the caller's row and types the new-frame
# data on top of it, silently destroying the push.
#
# Anchor on the new frame's expected frame_id (= CallStack_next_frame_id,
# the monotonic counter). After sub-step 4 (frame_id) is filled, MATCH
# finds it on the new row. Before that, fall back to the next-empty row
# via COUNTA(frame_id).
_CS_NEW_FRAME_ROW_AFTER_IREP = (
    "IFERROR("
    "MATCH(CallStack_next_frame_id, CallStack_frame_id, 0) "
    "+ CallStack_first_data_row - 1, "
    "COUNTA(CallStack_frame_id) + CallStack_first_data_row)"
)
_CS_ACTIVE_ROW = "(MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0) + CallStack_first_data_row - 1)"
_STDOUT_NEXT_ROW = "(COUNTA(Stdout_data) + Stdout_first_data_row)"
_STDIN_NEXT_ROW = "(COUNTA(Stdin_data) + Stdin_first_data_row)"
_EXTENSION_KIND_NEXT_ROW = "(COUNTA(Extension_kind) + Extension_first_data_row)"
_EXTENSION_ARGS_NEXT_ROW = "(COUNTA(Extension_args) + Extension_first_data_row)"

NAV_TOKEN_CONFIG = {
    "{{NAV_HEAP_NEXT}}":   ("ObjectHeap", "A", "→ next ObjectHeap row", _HEAP_NEXT_ROW),
    "{{NAV_HEAP_NEXT_A}}": ("ObjectHeap", "A", "→ next row, col A",     _HEAP_NEXT_ROW),
    "{{NAV_HEAP_NEXT_B}}": ("ObjectHeap", "B", "→ next row, col B",     _HEAP_NEXT_ROW),
    "{{NAV_HEAP_NEXT_C}}": ("ObjectHeap", "C", "→ next row, col C",     _HEAP_NEXT_ROW),
    "{{NAV_HEAP_NEXT_D}}": ("ObjectHeap", "D", "→ next row, col D",     _HEAP_NEXT_ROW),
    "{{NAV_CS_NEXT}}":     ("CallStack",  "B", "→ next CallStack row",  _CS_NEXT_ROW),
    "{{NAV_CS_NEXT_B}}":   ("CallStack",  "B", "→ next row, frame_id",  _CS_NEXT_ROW),
    "{{NAV_CS_NEXT_C}}":   ("CallStack",  "C", "→ next row, irep",      _CS_NEXT_ROW),
    "{{NAV_CS_NEXT_D}}":   ("CallStack",  "D", "→ new row, base",       _CS_NEW_FRAME_ROW_AFTER_IREP),
    "{{NAV_CS_NEXT_E}}":   ("CallStack",  "E", "→ new row, parked",     _CS_NEW_FRAME_ROW_AFTER_IREP),
    "{{NAV_CS_NEXT_F}}":   ("CallStack",  "F", "→ new row, proc_id",    _CS_NEW_FRAME_ROW_AFTER_IREP),
    "{{NAV_CS_NEXT_G}}":   ("CallStack",  "G", "→ new row, return_to",  _CS_NEW_FRAME_ROW_AFTER_IREP),
    "{{NAV_CS_PARKED}}":   ("CallStack",  "E", "→ parked_at_step (▶)",  _CS_ACTIVE_ROW),
    "{{NAV_CS_RETURN}}":   ("CallStack",  "G", "→ return_into_reg (▶)", _CS_ACTIVE_ROW),
    "{{NAV_NEXT_FID}}":    ("CallStack",  "C", "→ NextFrameId counter", "4"),
    "{{NAV_STDOUT_NEXT}}": ("stdout",     "A", "→ next stdout row",     _STDOUT_NEXT_ROW),
    "{{NAV_STDIN_NEXT}}":  ("stdout",     "A", "→ next stdin row",      _STDIN_NEXT_ROW),
    "{{NAV_EXTENSION_KIND_NEXT}}": ("extension", "A", "→ next extension kind cell", _EXTENSION_KIND_NEXT_ROW),
    "{{NAV_EXTENSION_ARGS_NEXT}}": ("extension", "B", "→ next extension args cell", _EXTENSION_ARGS_NEXT_ROW),
}


HEAP_LAST_RE = re.compile(r'^\{\{NAV_HEAP_LAST_([BCD]):(.+)\}\}$', re.DOTALL)
NAV_REG_RE = re.compile(r'^\{\{NAV_REG:R(\d+)\}\}$')
# Set-step destination: the `length` row of a heap Array. Parameterized
# by the receiver obj_id expression so render_push (and any future
# heap-cell mutator) can target a specific obj's length row without a
# static NAV_TOKEN_CONFIG entry. Resolves to a HYPERLINK; recognized by
# `idem_skip_for_row` to apply the standard "dest already holds value"
# purple-skip downgrade.
NAV_HEAP_LENGTH_RE = re.compile(r'^\{\{NAV_HEAP_LENGTH:(.+)\}\}$', re.DOTALL)


def _heap_length_cell_addr(recv_expr):
    match_expr = f'MATCH({recv_expr} & "|length", ObjectHeap_lookup_key, 0)'
    return f'ADDRESS(ROW(INDEX(ObjectHeap_obj_id, {match_expr})), 3, 4, TRUE, "ObjectHeap")'


def _heap_length_cell_value(recv_expr):
    match_expr = f'MATCH({recv_expr} & "|length", ObjectHeap_lookup_key, 0)'
    return f'INDEX(ObjectHeap_value, {match_expr})'


def resolve_nav_token(val):
    if not isinstance(val, str):
        return None
    config = NAV_TOKEN_CONFIG.get(val)
    if config:
        sheet, col, label, row_expr = config
        return f'=HYPERLINK("#\'{sheet}\'!{col}" & {row_expr}, "{label}")'
    if val == "{{NAV_CS_ACTIVE_CELLS}}":
        return '=HYPERLINK("#CallStack_active_data_cells", "→ select ▶ row cells")'
    if val == "{{NAV_EXIT}}":
        return '=HYPERLINK("#Exit_code", "→ exit-code cell")'
    if val == "{{NAV_CRASH}}":
        return '=HYPERLINK("#\'Crash\'!A1", "→ Crash sheet")'
    m = HEAP_LAST_RE.match(val)
    if m:
        col = m.group(1)
        # We keep the parsed expr in the token for self-documentation, but the
        # actual row resolution uses COUNTA-1+first — the row where col A was
        # last typed. AGGREGATE/comparison-array formulas fall to Excel's
        # @-injection on load and resolve to #NAME?, so we avoid them.
        row_expr = "(COUNTA(ObjectHeap_obj_id) + ObjectHeap_first_data_row - 1)"
        return f'=HYPERLINK("#\'ObjectHeap\'!{col}" & {row_expr}, "→ this obj_id row, col {col}")'
    m = NAV_HEAP_LENGTH_RE.match(val)
    if m:
        recv = m.group(1)
        addr = _heap_length_cell_addr(recv)
        return f'=IFERROR(HYPERLINK("#" & {addr}, "→ length cell"), "")'
    return None


def resolve_select_values_token(wb, ws, row, paste_cells, links_col):
    first_idx = None
    last_idx = None
    for i, val in enumerate(paste_cells):
        if val == "{{SELECT_VALUES}}":
            continue
        if isinstance(val, str) and val.startswith("{{NAV_") and val.endswith("}}"):
            continue
        if val == "" and first_idx is None:
            continue
        if first_idx is None:
            first_idx = i
        if val != "":
            last_idx = i
    if first_idx is None:
        return ""
    if last_idx is None:
        last_idx = first_idx
    first_col = links_col + first_idx
    last_col = links_col + last_idx
    first_letter = get_column_letter(first_col)
    last_letter = get_column_letter(last_col)
    name = f"sel_{safe_defined_name(ws.title)}_r{row}"
    sheet_q = quote_sheet(ws.title)
    define_workbook_name(wb, name, f"{sheet_q}!${first_letter}${row}:${last_letter}${row}")
    return f'=HYPERLINK("#{name}", "→ select values")'


def resolve_paste_placeholders(wb, ws, row, paste_cells, links_col, register_rows=None):
    register_rows = register_rows or []
    if "{{SELECT_VALUES}}" in paste_cells:
        paste_cells = [""] + paste_cells

    out = []
    for val in paste_cells:
        if val == "{{SELECT_VALUES}}":
            out.append(resolve_select_values_token(wb, ws, row, paste_cells, links_col))
        elif val == "{{NAV_INITIAL}}":
            sheet_safe = safe_defined_name(ws.title)
            out.append(f'=HYPERLINK("#nav_{sheet_safe}_initial", "→ select Initial cells")')
        else:
            m = NAV_REG_RE.match(val) if isinstance(val, str) else None
            if m:
                idx = int(m.group(1))
                if idx < len(register_rows):
                    sheet_q = ws.title.replace("'", "''")
                    editable_col = get_column_letter(REGISTER_EDITABLE_COL)
                    out.append(f'=HYPERLINK("#\'{sheet_q}\'!{editable_col}{register_rows[idx]}", "→ R{idx}")')
                else:
                    out.append(f"(R{idx} not in this frame)")
                continue
            nav = resolve_nav_token(val)
            out.append(nav if nav is not None else val)
    return out


def hide_links_when_skipped(ws, row, first_col, ncols, cond):
    """When the row's idempotent-skip `cond` is TRUE the body goes purple but
    the Links column keeps its blue-looking hyperlink — a user on a roll could
    misread the purple as actionable and click it. Wrap each populated link
    cell in `=IF(cond,"",<orig>)` so there is nothing to click on a skip."""
    for c in range(first_col, first_col + ncols):
        cell = ws.cell(row=row, column=c)
        v = cell.value
        if v is None or v == "":
            continue
        inner = v[1:] if isinstance(v, str) and v.startswith("=") \
            else '"' + str(v).replace('"', '""') + '"'
        cell.value = f'=IF({cond},"",{inner})'


def write_steps(ws, row, frame, show_raw_ops, register_rows, hide_debug=False):
    if show_raw_ops:
        body_col = 4
        type_col = 5
        value_col = 6
        notes_col = 7
        argc_col = 8
        body_col_chars = 70
        header = ["Step", "Addr", "Op", "Description", "Type", "Value", "Notes"]
    else:
        body_col = 3
        type_col = 4
        value_col = 5
        notes_col = 6
        argc_col = 7
        body_col_chars = 80
        header = ["Step", "Addr", "Description", "Type", "Value", "Notes"]
    if hide_debug:
        header = ["" if h in ("Addr", "Op") else h for h in header]
    spacer_col = argc_col + 1
    links_col = argc_col + 2
    row = write_section_header(ws, row, "STEPS", end_col=notes_col)
    write_table_header(ws, row, header)
    style_cell(ws, row, spacer_col, "", fill=BLACK_FILL, border=THIN_BORDER)
    style_cell(
        ws, row, links_col, "Links",
        font=HEADER_ROW_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
    )
    row += 1
    steps_first_row = row
    step_header_rows = []
    idem_link_rows = []

    sheet_safe = safe_defined_name(ws.title)
    initial_link = f'=HYPERLINK("#nav_{sheet_safe}_initial", "→ select Initial cells")'

    # Frame-entry "resume?" sub-step. Purple by default ("Continue to
    # step 1"), CF-flipped to yellow when this sheet IS the active
    # frame's irep AND that frame has a `parked_at_step` set — in which
    # case the body reads "Skip to step N" and the link points there.
    # Same wording as the standard JMP rows ("Skip to step N" / "→ step
    # N") so the human reads it like any other yellow jump; the
    # purple-by-default keeps the visual difference between "frame just
    # started, walk normally" and "frame is mid-call, jump past the
    # setup".
    irep_name = frame["name"]
    irep_lit = irep_name.replace('"', '""')
    active_idx_expr = _active_frame_idx_expr()
    active_irep_expr = _active_frame_irep_expr()
    parked_expr = f"INDEX(CallStack_parked_at, {active_idx_expr})"
    is_active_sheet = f'{active_irep_expr}="{irep_lit}"'
    sheet_lookup = f'VLOOKUP({active_irep_expr}, Registry_IREPs, 2, FALSE)'
    value_col_lookup = f'VLOOKUP({active_irep_expr}, Registry_IREPs, 6, FALSE)'
    parked_row_lookup = (
        f'VLOOKUP({active_irep_expr} & "|" & {parked_expr}, '
        f"Registry_StepRows, 2, FALSE)"
    )
    parked_target_addr = (
        f'"#\'" & {sheet_lookup} & "\'!" & '
        f'ADDRESS({parked_row_lookup}, {value_col_lookup}, 4, TRUE)'
    )
    # CF formula for the resume sub-row: purple by default → yellow when
    # the active frame is this sheet AND it has a parked step. Drives the
    # col-A flip (=IF(..., "➜ JUMP", "• SKIP")); desc/link key off col A.
    resume_cf_formula = f'AND({is_active_sheet},{parked_expr}<>"")'
    # Desc/link key off col A (= the one place `resume_cf_formula` is
    # evaluated) via {{COLA}}, which the structured render path rewrites to
    # $A<row>. Purple ("Continue to step 1") branch carries NO link — per
    # the substep taxonomy a purple skip never links anywhere; step 1 is
    # simply the next row, so the user walks down. The HYPERLINK only
    # appears on the yellow ("➜ JUMP") branch, where it's a real jump.
    resume_desc = (
        '=IF({{COLA}}="➜ JUMP", '
        f'"Skip to step " & {parked_expr}, '
        '"Continue to step 1")'
    )
    resume_link = (
        '=IF({{COLA}}="➜ JUMP", '
        f'HYPERLINK({parked_target_addr}, "→ step " & {parked_expr}), '
        '"")'
    )

    # First line: copy the Initial column into Editable — a green sync, same
    # shape as the post-return RESUME row. Second line: the "resume?"
    # conditional jump — base SKIP (purple "Continue to step 1"), flipping to
    # JUMP (yellow "Skip to step N") when this frame parked here.
    entry_substeps = [
        {
            "type": "sync",
            "col_a": "⇅ SYNC",
            "glyph": "⇅ SYNC",
            "flip_glyph": None,
            "desc": (
                "Frame entry — page in this frame's registers. Copy the Initial "
                "column (gray, formula-driven) into the Editable column (yellow) "
                "for every register row."
            ),
            "value": "",
            "note": "",
            "link": initial_link,
            "paste": [],
        },
        {
            "type": "jump",
            "col_a": f'=IF({resume_cf_formula}, "➜ JUMP", "• SKIP")',
            "glyph": "• SKIP",
            "flip_glyph": "➜ JUMP",
            "desc": resume_desc,
            "value": "x",
            "note": "",
            "link": resume_link,
            "paste": [],
        },
    ]
    entry_step = {
        "num": 0,
        "addr": 0,
        "signature": "(frame entry)",
        "substeps": entry_substeps,
    }
    argc_col_letter = get_column_letter(argc_col)

    # ---- Structured (renderer-declared type) render path -------------------
    # A converted opcode ships `substeps` (list of typed records) instead of a
    # tab-string `body`. col A holds the type glyph (literal, or =IF for a
    # flip); the row's color CF keys on $A; idem/inert flips are detected with
    # the SAME helpers the legacy path uses, so resolved colors are identical.
    body_letter = get_column_letter(body_col)
    type_letter = get_column_letter(type_col)
    notes_letter = get_column_letter(notes_col)

    def _resolve_struct_text(text):
        if not isinstance(text, str):
            return text
        t = resolve_reg_cell_placeholders(text, register_rows)
        t = t.replace("{{ARGC_COL}}", argc_col_letter)
        t = t.replace("{{COLA}}", f"${type_letter}{row}")
        return t

    def _emit_structured_row(rec, is_header, signature, addr_label, heap_ctx, cs_ctx,
                             step_cell):
        nonlocal row
        rtype = rec["type"]
        base_glyph = rec.get("glyph") or TYPE_LABEL[rtype]
        desc = _resolve_struct_text(rec.get("desc", ""))
        value = _resolve_struct_text(rec.get("value", ""))
        link = _resolve_struct_text(rec.get("link", ""))
        paste = [_resolve_struct_text(p) for p in (rec.get("paste") or [])]
        if rtype == "skip" and paste:
            # A skip carries NO primary link (taxonomy), but MAY carry helper
            # cells (e.g. a group header's {{SELECT_VALUES}} shortcut). The Link
            # column (links_col+0) must stay EMPTY and the helpers start one
            # column to the right, so the worker sees no link and hide_debug
            # blanks the helpers. resolve_paste_placeholders already auto-prepends
            # an empty Link cell when {{SELECT_VALUES}} is present (the shortcut
            # has to sit one column left of the range it selects), so only add
            # the empty cell here when no such token does it for us — otherwise
            # we'd double-prepend and leave a stray empty column.
            raw_paste = paste if "{{SELECT_VALUES}}" in paste else ["", *paste]
        else:
            raw_paste = ([link] if link else []) + paste

        cola = base_glyph          # literal glyph (static)
        flip_glyph = None
        idem_for_links = None

        declared_cola = rec.get("col_a")
        if isinstance(declared_cola, str) and declared_cola.startswith("="):
            # Renderer declared the flip (e.g. conditional jump); desc/link key
            # off {{COLA}} which _resolve_struct_text already rewrote to $A.
            cola = _resolve_struct_text(declared_cola)
            flip_glyph = rec.get("flip_glyph")
        else:
            # Inert ("leave blank") wins over idem. A `proc_id (leave blank — …)`
            # step also matches idem_skip_for_row's clear-cell shape (its
            # `_CLEAR_CELL_RE` includes "leave blank —"), but its steady state is
            # a purple SKIP that flips RED when the cell is wrongly filled — the
            # inverse of idem's blue-SET→purple-SKIP. The legacy path resolved
            # this by letting `is_inert_step` override the fill unconditionally,
            # so check it first here too.
            inert = is_inert_step(desc, value)
            inert_target = inert_target_cell(raw_paste) if inert else None
            idem = None if (inert and inert_target) else idem_skip_for_row(
                desc, raw_paste, register_rows, value_col, row,
                heap_ctx=heap_ctx, cs_ctx=cs_ctx,
            )
            if idem:
                cond, flipped_desc = idem
                flip_glyph = "• SKIP"
                cola = f'=IF({cond}, "• SKIP", "{base_glyph}")'
                # key the flipped description off the Type column (condition
                # evaluated once)
                desc = flipped_desc.replace(
                    f"=IF({cond},", f'=IF(${type_letter}{row}="• SKIP",', 1)
                idem_for_links = (cond, len(raw_paste))
            elif inert and inert_target:
                base_glyph = "• SKIP"
                flip_glyph = "✕ DEL"
                cola = f'=IF({inert_target}<>"", "✕ DEL", "• SKIP")'
                raw_paste = inert_paste_with_conditional_link(raw_paste, inert_target)

        base_fill = TYPE_FILLS.get(base_glyph, GREY)
        value2, paste2 = move_value_link_to_links_column(value, raw_paste)

        # Column 1 = the step NUMBER on a header row, "↳" on a sub-row. The
        # type glyph (cola) lives in its own Type column (type_col) between
        # Description and Value. The whole action band (col 1 + body + type +
        # value + notes) shares the base fill so it reads as one color.
        style_cell(ws, row, 1, step_cell, font=SMALL_FONT, fill=base_fill,
                   border=THIN_BORDER, alignment=CENTER)
        style_cell(ws, row, 2, addr_label, font=ADDR_FONT, fill=GREY,
                   border=THIN_BORDER, alignment=CENTER)
        if show_raw_ops:
            style_cell(ws, row, 3, "" if (hide_debug or not is_header) else signature,
                       font=OP_FONT, fill=GREY, border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, body_col, desc, font=NORMAL_FONT, fill=base_fill,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, type_col, cola, font=SMALL_FONT, fill=base_fill,
                   border=THIN_BORDER, alignment=CENTER)
        style_cell(ws, row, value_col, step_value_cell(value2),
                   font=NORMAL_FONT, fill=base_fill, border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, notes_col, "", font=NORMAL_FONT, fill=base_fill,
                   border=THIN_BORDER, alignment=CENTER)
        style_cell(ws, row, spacer_col, "", fill=BLACK_FILL, border=THIN_BORDER)
        if is_header:
            argc = extract_argc_from_signature(signature)
            if argc is not None:
                ws.cell(row=row, column=argc_col, value=argc)
        paste2 = resolve_paste_placeholders(ws.parent, ws, row, paste2, links_col, register_rows)
        # A row whose STEADY state is a purple skip but that flips to a JUMP
        # (the frame-entry / post-return "resume?" row) carries a real navigation
        # link in its flipped state. In the steady (purple) state that link cell
        # must read as part of the purple row, NOT a generic gray paste cell —
        # otherwise it looks clickable before the row is even active. Paint the
        # primary link (i==0) purple to match the body; the flip CF below repaints
        # it yellow exactly when the row flips to JUMP. (Inert SKIP→DEL rows are
        # excluded: their link is gated blank-until-filled, gray like baseline.)
        steady_skip_link = base_glyph == "• SKIP" and flip_glyph == "➜ JUMP"
        for i, paste_val in enumerate(paste2):
            cell_val = "" if (hide_debug and i >= 1) else paste_safe(paste_val)
            if cell_val and steady_skip_link and i == 0:
                link_fill = OP_NAV_FILL
            elif cell_val:
                link_fill = GREY
            else:
                link_fill = None
            style_cell(ws, row, links_col + i, cell_val, font=NORMAL_FONT,
                       fill=link_fill, border=THIN_BORDER, alignment=WRAP_TOP_LEFT)

        if flip_glyph:
            flip_fill = TYPE_FILLS[flip_glyph]
            flip_cond = f'${type_letter}{row}="{flip_glyph}"'
            ws.conditional_formatting.add(
                f"A{row} {body_letter}{row}:{notes_letter}{row}",
                FormulaRule(formula=[flip_cond], fill=flip_fill, stopIfTrue=True),
            )
            # When the flip makes the row MORE actionable (e.g. a SKIP→JUMP
            # like the frame-entry "resume?" row), the link affordance must
            # surface yellow too — the link cell sits past the notes column,
            # outside the block CF above. (A SKIP flip is the inverse: the
            # row goes inert and its link is blanked by hide_links_when_skipped,
            # so it needs no extra fill.)
            if flip_glyph != "• SKIP" and paste2:
                flip_links_letter = get_column_letter(links_col)
                flip_links_end = get_column_letter(links_col + len(paste2) - 1)
                ws.conditional_formatting.add(
                    f"{flip_links_letter}{row}:{flip_links_end}{row}",
                    FormulaRule(formula=[flip_cond], fill=flip_fill, stopIfTrue=True),
                )
        if idem_for_links is not None:
            idem_link_rows.append((row, idem_for_links[0], idem_for_links[1]))
        ws.row_dimensions[row].height = max(20, estimate_wrapped_lines(desc, body_col_chars) * 16 + 4)
        row += 1

    def emit_structured(s):
        records = s["substeps"]
        step_header_rows.append({"num": s["num"], "row": row})
        is_entry = s["num"] == 0
        is_synthetic = bool(s.get("synthetic"))
        if hide_debug or is_entry or is_synthetic or s.get("addr") is None:
            addr_label = ""
        else:
            addr_label = f"{s['addr']:03d}"
        # heap_group_ctx / callstack_newrow_ctx re-`split_substep` each sub-line
        # to recover the `{{NAV_HEAP_LAST_B:…}}` / column-field paste tokens that
        # anchor the heap/new-frame idem groups. Those tokens live in link/paste,
        # NOT desc, so reconstruct the legacy `desc \t value \t link \t paste…`
        # shape per record (link + paste kept RAW — HEAP_LAST_RE / _CS_NEWROW_RE
        # match the unresolved tokens). Passing desc-only strings here silently
        # emptied every group → heap/active-row sets never flipped to skip.
        def _ctx_line(r):
            link = r.get("link", "")
            paste = r.get("paste") or []
            parts = [_resolve_struct_text(r.get("desc", "")),
                     _resolve_struct_text(r.get("value", "")),
                     *([link] if link else []),
                     *paste]
            return "\t".join(p if isinstance(p, str) else "" for p in parts)
        sub_lines = [_ctx_line(r) for r in records[1:]]
        heap_ctx_by_idx = heap_group_ctx(sub_lines, row + 1, value_col)
        cs_ctx_by_idx = callstack_newrow_ctx(sub_lines, row + 1, value_col)
        step_label = str(s["num"])
        for ri, rec in enumerate(records):
            _emit_structured_row(
                rec, ri == 0, s.get("signature"),
                addr_label if ri == 0 else "",
                heap_ctx_by_idx.get(ri - 1) if ri > 0 else None,
                cs_ctx_by_idx.get(ri - 1) if ri > 0 else None,
                step_label if ri == 0 else "↳",
            )

    # Every step (the frame-entry step, each opcode, and the synthetic
    # post-return RESUME) now ships renderer-declared `substeps`; there is
    # no legacy tab-string `body` path left. col A carries the type glyph
    # (literal or =IF flip); the row's color CF keys on it.
    all_steps = [entry_step] + list(frame["steps"])
    for s in all_steps:
        emit_structured(s)

    resolve_step_link_placeholders(ws, value_col, links_col, steps_first_row, row,
                                   step_header_rows, notes_col=notes_col)

    for idem_row, idem_cond, idem_ncols in idem_link_rows:
        hide_links_when_skipped(ws, idem_row, links_col, idem_ncols, idem_cond)

    steps_last_row = row - 1
    return steps_first_row, step_header_rows, row + 1, steps_last_row, notes_col, value_col


def build_vmstack_sheet(wb, taken_names, max_stack_depth, max_nregs):
    ws = wb.create_sheet(title=safe_sheet_name("VMStack", taken_names))
    ws.column_dimensions["A"].width = 12
    ws.column_dimensions["B"].width = 28
    ws.column_dimensions["C"].width = 24
    ws.column_dimensions["D"].width = 24
    ws.column_dimensions["E"].width = 3   # spacer
    ws.column_dimensions["F"].width = 24  # IN SYNC indicator (right side, tall)
    ws.column_dimensions["G"].width = 36  # Back-button (right side, tall)
    ws.column_dimensions["H"].width = 4   # hidden dirty marker
    ws.column_dimensions["H"].hidden = True

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=4)
    style_cell(ws, row, 1, "VMStack", font=TITLE_FONT)
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=4)
    style_cell(
        ws, row, 1,
        f"Register memory shared by every live frame (max_stack_depth={max_stack_depth}, "
        f"max_nregs={max_nregs}). Editable is the source of truth; sync from Returning at SEND/RETURN.",
        font=ITALIC_FONT, alignment=WRAP_TOP_LEFT,
    )
    ws.row_dimensions[row].height = 32
    row += 1
    write_table_header(ws, row, ["addr", "label", "Editable", "Returning"])
    row += 1
    first_data_row = row

    total_slots = max(max_stack_depth, 1) * max(max_nregs, 1)
    for i in range(total_slots):
        addr_formula = f'="0x" & DEC2HEX({i * 8}, 4)'
        style_cell(ws, row, 1, addr_formula, font=ADDR_FONT, fill=GREY,
                   border=THIN_BORDER, alignment=CENTER)
        style_cell(ws, row, 2, "", font=ITALIC_FONT, fill=GREY,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        editable_seed = "obj_0" if i == 0 else ""
        style_cell(ws, row, 3, editable_seed, font=NORMAL_FONT, fill=YELLOW,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 4, "", font=NORMAL_FONT, fill=GREY,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        # Hidden dirty marker: 1 when Editable differs from Returning, 0 when
        # they match. Both empty counts as in-sync. Single-cell comparison
        # avoids the (range_a = range_b) implicit-intersection trap.
        ws.cell(row=row, column=8, value=f"=IF(C{row}=D{row}, 0, 1)")
        row += 1
    last_data_row = row - 1

    # Big tall IN SYNC + back-button panels alongside the data rows. Each one
    # is merged across every data row so it stays visible no matter how the
    # user scrolls — the fill color (set by conditional formatting for IN
    # SYNC, static yellow for the back-button) provides the always-on signal,
    # and the label appears at the top of each merge.
    centered_top = Alignment(horizontal="center", vertical="top", wrap_text=True)
    sync_formula = '=IF(SUM(VMStack_dirty)=0, "✓ IN SYNC", "⚠ NOT IN SYNC")'
    ws.merge_cells(start_row=first_data_row, start_column=6,
                   end_row=last_data_row, end_column=6)
    style_cell(
        ws, first_data_row, 6, sync_formula,
        font=Font(name="Arial", bold=True, size=20),
        alignment=centered_top, border=THIN_BORDER,
    )
    ws.merge_cells(start_row=first_data_row, start_column=7,
                   end_row=last_data_row, end_column=7)
    style_cell(
        ws, first_data_row, 7, back_to_active_frame_link(),
        font=BACK_BUTTON_FONT, fill=BACK_BUTTON_FILL,
        alignment=centered_top, border=THIN_BORDER,
    )

    # Conditional formatting on the IN SYNC cell (top-left of the merged range)
    # — Excel applies the fill to the whole merged region.
    sync_range = f"F{first_data_row}"
    green_fill = PatternFill(start_color="C6EFCE", end_color="C6EFCE", fill_type="solid")
    red_fill = PatternFill(start_color="FFC7CE", end_color="FFC7CE", fill_type="solid")
    green_font = Font(name="Arial", bold=True, size=20, color="006100")
    red_font = Font(name="Arial", bold=True, size=20, color="9C0006")
    ws.conditional_formatting.add(
        sync_range,
        CellIsRule(operator="equal", formula=['"✓ IN SYNC"'], fill=green_fill, font=green_font),
    )
    ws.conditional_formatting.add(
        sync_range,
        CellIsRule(operator="equal", formula=['"⚠ NOT IN SYNC"'], fill=red_fill, font=red_font),
    )

    return {
        "sheet_name": ws.title,
        "first_data_row": first_data_row,
        "last_data_row": last_data_row,
    }


def build_callstack_sheet(wb, taken_names, max_stack_depth):
    ws = wb.create_sheet(title=safe_sheet_name("CallStack", taken_names))
    widths = {"A": 10, "B": 12, "C": 28, "D": 16, "E": 18, "F": 18, "G": 10,
              "H": 18, "I": 28, "J": 10}
    for col, w in widths.items():
        ws.column_dimensions[col].width = w
    # J = ready_fid: a hidden, formula-driven helper (frame_id of ready
    # frames only) so `MAX(CallStack_ready_fid)` yields the caller at push
    # time. Classic single-range MAX — no MAXIFS (#NAME? via openpyxl), no
    # array/@-injection.
    ws.column_dimensions["J"].hidden = True

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=9)
    style_cell(ws, row, 1, "CallStack", font=TITLE_FONT)
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=9)
    style_cell(
        ws, row, 1,
        "Active frames. The row marked ▶ in column A is the active frame (the one with the largest frame_id). "
        f"Push at SEND, pop at RETURN. Pre-allocated for max_stack_depth={max_stack_depth}.",
        font=ITALIC_FONT, alignment=WRAP_TOP_LEFT,
    )
    ws.row_dimensions[row].height = 28
    row += 1
    place_back_button(ws, row, end_col=9)
    row += 2  # blank spacer row above NextFrameId
    # NextFrameId — a monotonic counter that sits above the stack so it
    # survives every RETURN (the stack rows below get popped). SEND/EXEC
    # reads it as the new frame_id; _prep advances it before the new frame
    # runs. Naming things `<thing>_<frame_id>_<step>` (proc, env, ary,
    # hash, kwargs) needs unique frame_ids — anchoring on MAX(live
    # frames)+1 reuses ids after a pop, which makes nested closures share
    # env rows. Seeded to 1 (main is 0, next available is 1).
    next_fid_row = row
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(ws, row, 1, "NextFrameId",
               font=Font(name="Arial", bold=True, size=11),
               fill=GREY, border=THIN_BORDER, alignment=CENTER)
    # openpyxl only styles the top-left of a merged range; the outer border
    # is missing on the second cell unless we re-apply fill+border to it.
    ws.cell(row=row, column=2).fill = GREY
    ws.cell(row=row, column=2).border = THIN_BORDER
    style_cell(ws, row, 3, 1,
               font=Font(name="Arial", bold=True, size=11),
               fill=YELLOW, border=THIN_BORDER, alignment=CENTER)
    next_fid_value_addr = f"$C${next_fid_row}"

    # Segment_base_fid: the work-odometer (NextFrameId) reading at the start of
    # the current fixed-size segment. The fence fires when
    # NextFrameId - Segment_base_fid >= Segment_size. The host updates this cell
    # (and clears Exit_code) when re-dispatching the next segment; 0 = first
    # segment. It lives on the row directly below NextFrameId — the row that
    # was previously a blank spacer — and is HIDDEN. Reusing the spacer (rather
    # than inserting a new row) is load-bearing: it keeps the CallStack header
    # and data rows at their original positions, so the seeded `main` frame and
    # every formula/test that anchors on those rows are unaffected. Host-only;
    # the worker never touches it (hence hidden, so it isn't confused with the
    # user-editable NextFrameId above).
    seg_base_row = next_fid_row + 1
    ws.merge_cells(start_row=seg_base_row, start_column=1, end_row=seg_base_row, end_column=2)
    style_cell(ws, seg_base_row, 1, "Segment base fid",
               font=Font(name="Arial", bold=True, size=11),
               fill=GREY, border=THIN_BORDER, alignment=CENTER)
    ws.cell(row=seg_base_row, column=2).fill = GREY
    ws.cell(row=seg_base_row, column=2).border = THIN_BORDER
    style_cell(ws, seg_base_row, 3, 0,
               font=Font(name="Arial", bold=True, size=11),
               fill=YELLOW, border=THIN_BORDER, alignment=CENTER)
    seg_base_value_addr = f"$C${seg_base_row}"
    ws.row_dimensions[seg_base_row].hidden = True

    # Step counter (the step-granular fence). `Step_accumulator` banks the steps
    # carried over note-clears; total executed steps = Step_accumulator + the live
    # (un-cleared) notes on the active sheet. The worker pastes into it at each
    # clear site, so it's editable (yellow) and sits in free column D of the
    # visible NextFrameId row. `Step_base` is the accumulator+live reading at the
    # start of the current segment; host-only, so it lives on the hidden seg-base
    # row. Both reuse free columns on existing rows — no new rows, no shift.
    style_cell(ws, next_fid_row, 4, 0,
               font=Font(name="Arial", bold=True, size=11),
               fill=YELLOW, border=THIN_BORDER, alignment=CENTER)
    step_acc_value_addr = f"$D${next_fid_row}"
    style_cell(ws, seg_base_row, 4, 0,
               font=Font(name="Arial", bold=True, size=11),
               fill=GREY, border=THIN_BORDER, alignment=CENTER)
    step_base_value_addr = f"$D${seg_base_row}"
    # Step_acc_snapshot: Step_accumulator captured at the SEND/EXEC that pushes a
    # frame. The entered frame's _prep compares it to Step_accumulator to tell
    # whether it has already banked the stale notes it's about to clear (so the
    # bank fires once, before the clear). Worker-written at SEND → editable.
    style_cell(ws, next_fid_row, 5, 0,
               font=Font(name="Arial", bold=True, size=11),
               fill=YELLOW, border=THIN_BORDER, alignment=CENTER)
    step_acc_snapshot_addr = f"$E${next_fid_row}"
    row += 2  # header lands where it always did (next_fid_row + 2); no shift

    # Column order matches the SEND-ritual write order so the human types
    # straight across the row without jumping back over `ready`:
    #   B frame_id | C irep | D base | E parked | F proc_id |
    #   G return_into_reg | H ready | I resume_link | J ready_fid (hidden)
    write_table_header(
        ws, row,
        ["active", "frame_id", "irep", "base_offset", "parked_at_step",
         "proc_id", "return_into_reg", "ready", "resume_link", "ready_fid"],
    )
    row += 1
    first_data_row = row

    def active_formula(r):
        return (
            f'=IF(AND(B{r}<>"", B{r}=MAX(CallStack_frame_id)), "▶", "")'
        )

    # Columns 2–6 (frame_id, irep, base_offset, parked_at_step,
    # return_into_reg) and 7 (`ready`) are user-editable, so every data row
    # keeps them yellow — a regular paste preserves the yellow, a
    # paste-by-value wipes it, so an accidental wrong paste is visible at a
    # glance. Columns 1 (active) and 8 (resume_link) are formula-driven and
    # stay grey.
    #
    # `ready` (col 7) sits *inside* the B:G block the RETURN ritual's
    # "delete the ▶ row" selection clears, so popping a frame also clears
    # its ready bit — a reused stack slot can't falsely look prepped.
    # resume_link (col 8) is deliberately outside that selection so its
    # formula survives a delete. Blank `ready` on a freshly pushed frame
    # routes its first navigation to _prep; the seeded main frame starts
    # ready (no stale notes exist at program start).
    # Seed values map to columns 2..7 (B frame_id, C irep, D base,
    # E parked, F proc_id, G return_into_reg). The seeded main frame
    # has no proc and nothing to return to, so F and G are blank.
    seed = [(0, "main", 0, "", "", "")]
    for tup in seed:
        style_cell(ws, row, 1, active_formula(row), font=NORMAL_FONT, fill=GREY,
                   border=THIN_BORDER, alignment=CENTER)
        for i, val in enumerate(tup):
            style_cell(
                ws, row, i + 2, val,
                font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
            )
        # H ready (✓ for main — starts ready)
        style_cell(ws, row, 8, "✓", font=NORMAL_FONT, fill=YELLOW,
                   border=THIN_BORDER, alignment=CENTER)
        # I resume_link (formula-driven, set later)
        style_cell(ws, row, 9, "", font=NORMAL_FONT, fill=GREY,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        # J ready_fid (hidden helper)
        style_cell(ws, row, 10, f'=IF(H{row}<>"", B{row}, "")', font=NORMAL_FONT,
                   fill=GREY, border=THIN_BORDER, alignment=CENTER)
        row += 1

    for _ in range(max(max_stack_depth - 1, 0)):
        style_cell(ws, row, 1, active_formula(row), font=NORMAL_FONT, fill=GREY,
                   border=THIN_BORDER, alignment=CENTER)
        # B..G: user-editable yellow (frame_id, irep, base, parked, proc_id, return_into)
        for col in range(2, 8):
            style_cell(ws, row, col, "", font=NORMAL_FONT, fill=YELLOW,
                       border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        # H ready (blank yellow — set during _prep before frame runs)
        style_cell(ws, row, 8, "", font=NORMAL_FONT, fill=YELLOW,
                   border=THIN_BORDER, alignment=CENTER)
        # I resume_link (formula-driven, grey)
        style_cell(ws, row, 9, "", font=NORMAL_FONT, fill=GREY,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        # J ready_fid (hidden helper; references H = ready)
        style_cell(ws, row, 10, f'=IF(H{row}<>"", B{row}, "")', font=NORMAL_FONT,
                   fill=GREY, border=THIN_BORDER, alignment=CENTER)
        row += 1
    last_data_row = row - 1

    return {
        "sheet_name": ws.title,
        "first_data_row": first_data_row,
        "last_data_row": last_data_row,
        "next_fid_value_addr": next_fid_value_addr,
        "seg_base_value_addr": seg_base_value_addr,
        "step_acc_value_addr": step_acc_value_addr,
        "step_base_value_addr": step_base_value_addr,
        "step_acc_snapshot_addr": step_acc_snapshot_addr,
    }


def build_registry_sheet(wb, taken_names, max_stack_depth, irep_meta_list):
    ws = wb.create_sheet(title=safe_sheet_name("_Registry", taken_names))
    ws.sheet_state = "hidden"
    ws.column_dimensions["A"].width = 26
    ws.column_dimensions["B"].width = 28
    ws.column_dimensions["C"].width = 8
    ws.column_dimensions["D"].width = 16

    row = 1
    style_cell(ws, row, 1, "_Registry", font=TITLE_FONT)
    row += 2

    style_cell(ws, row, 1, "Frames", font=SECTION_FONT)
    row += 1
    write_table_header(ws, row, ["frame_id", "irep_name"])
    row += 1
    for fid in range(max_stack_depth):
        style_cell(ws, row, 1, fid, font=NORMAL_FONT,
                   border=THIN_BORDER, alignment=CENTER)
        style_cell(ws, row, 2, "", font=NORMAL_FONT,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        row += 1
    row += 1

    style_cell(ws, row, 1, "IREPs", font=SECTION_FONT)
    row += 1
    write_table_header(ws, row, ["irep_name", "sheet_name", "nregs", "steps_first_row", "notes_range", "value_col", "header_rows_range", "live_notes"])
    row += 1
    irep_table_first = row
    irep_table_row = {}
    for meta in irep_meta_list:
        irep_table_row[meta["irep_name"]] = row
        # col 8 (H): live note count for this irep = COUNTA over its notes
        # range. Live_notes SUMs this column across ALL ireps, so dormant
        # frames' notes stay counted (a call doesn't drop the total). A formula
        # so it recalcs live for the in-sheet fence; the host reader counts the
        # same notes from cell values (cached formula values can be stale).
        style_cell(ws, row, 8,
                   f'=IF($E${row}="",0,COUNTA(INDIRECT($E${row})))',
                   font=NORMAL_FONT, border=THIN_BORDER, alignment=CENTER)
        style_cell(ws, row, 1, meta["irep_name"], font=NORMAL_FONT,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 2, meta["sheet_name"], font=NORMAL_FONT,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 3, meta["nregs"], font=NORMAL_FONT,
                   border=THIN_BORDER, alignment=CENTER)
        style_cell(ws, row, 4, meta["steps_first_row"], font=NORMAL_FONT,
                   border=THIN_BORDER, alignment=CENTER)
        notes_range_str = ""
        if meta.get("notes_col") and meta.get("steps_first_row") and meta.get("steps_last_row"):
            notes_letter = get_column_letter(meta["notes_col"])
            sheet_quoted = meta["sheet_name"].replace("'", "''")
            notes_range_str = f"'{sheet_quoted}'!${notes_letter}${meta['steps_first_row']}:${notes_letter}${meta['steps_last_row']}"
        style_cell(ws, row, 5, notes_range_str, font=ADDR_FONT,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 6, meta["value_col"], font=NORMAL_FONT,
                   border=THIN_BORDER, alignment=CENTER)
        row += 1
    irep_table_last = row - 1
    row += 1

    style_cell(ws, row, 1, "Step rows", font=SECTION_FONT)
    row += 1
    write_table_header(ws, row, ["key (irep|step)", "row"])
    row += 1
    step_rows_first = row
    header_block = {}
    for meta in irep_meta_list:
        block_first = row
        for entry in meta.get("step_header_rows", []):
            key = f'{meta["irep_name"]}|{entry["num"]}'
            style_cell(ws, row, 1, key, font=NORMAL_FONT,
                       border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
            style_cell(ws, row, 2, entry["row"], font=NORMAL_FONT,
                       border=THIN_BORDER, alignment=CENTER)
            row += 1
        if row > block_first:
            header_block[meta["irep_name"]] = (block_first, row - 1)
    step_rows_last = row - 1

    # header_rows_range (Registry_IREPs col 7): per-irep range over THIS irep's
    # step-header row numbers (col B of the Step-rows block above). The fence's
    # opcode-boundary gate MATCHes the back-button's landing row against this so
    # it only fires cleanly between opcodes — never mid-clear (when the landing
    # is a sub-step row absent from this block). Filtered per irep so a row
    # number that's a header on one sheet but a sub-row on another can't alias.
    sheet_quoted = ws.title.replace("'", "''")
    for irep_name, (bf, bl) in header_block.items():
        rng = f"'{sheet_quoted}'!$B${bf}:$B${bl}"
        style_cell(ws, irep_table_row[irep_name], 7, rng, font=ADDR_FONT,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)

    return {
        "sheet_name": ws.title,
        "irep_table_first": irep_table_first,
        "irep_table_last": irep_table_last,
        "step_rows_first": step_rows_first,
        "step_rows_last": step_rows_last,
        "live_count_col": 8,
    }


def build_object_heap_sheet(wb, taken_names, extra_seed=None, blank_rows=500):
    ws = wb.create_sheet(title=safe_sheet_name("ObjectHeap", taken_names))
    widths = {"A": 14, "B": 18, "C": 32, "D": 18, "E": 18, "F": 16, "G": 22, "H": 22, "I": 14}
    for col, w in widths.items():
        ws.column_dimensions[col].width = w
    ws.column_dimensions["G"].hidden = True
    ws.column_dimensions["H"].hidden = True
    ws.column_dimensions["I"].hidden = True

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=6)
    style_cell(ws, row, 1, "ObjectHeap", font=TITLE_FONT)
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=6)
    style_cell(
        ws, row, 1,
        "One row per (object_id, key) pair. Look up rows by matching obj_id and key. "
        "Method rows use a symbol key (`:name`) and store the callee's irep name in `value` — "
        "the `link` column auto-renders a hyperlink to that irep sheet.",
        font=ITALIC_FONT, alignment=WRAP_TOP_LEFT,
    )
    row += 1
    place_back_button(ws, row, end_col=6)
    row += 2

    write_table_header(ws, row, ["obj_id", "key", "value", "class", "cell_ref", "link"])
    style_cell(ws, row, 7, "lookup_key", font=NORMAL_FONT,
               border=THIN_BORDER, alignment=CENTER)
    style_cell(ws, row, 8, "class_key_value", font=NORMAL_FONT,
               border=THIN_BORDER, alignment=CENTER)
    style_cell(ws, row, 9, "obj_id_num", font=NORMAL_FONT,
               border=THIN_BORDER, alignment=CENTER)
    row += 1

    def link_formula(r):
        return (
            f'=IF(AND(A{r}<>"", LEFT(B{r},1)=":"),'
            f' IFERROR(HYPERLINK("#\'" & VLOOKUP(C{r}, Registry_IREPs, 2, FALSE) & "\'!" &'
            f' ADDRESS(VLOOKUP(C{r} & "|0", Registry_StepRows, 2, FALSE),'
            f' VLOOKUP(C{r}, Registry_IREPs, 6, FALSE), 4, TRUE), "→ " & C{r}), ""),'
            f' "")'
        )

    def lookup_key_formula(r):
        return f'=IF(A{r}="", "", A{r} & "|" & B{r})'

    def class_key_value_formula(r):
        return f'=IF(A{r}="", "", D{r} & "|" & B{r} & "|" & C{r})'

    def obj_id_num_formula(r):
        return f'=IFERROR(--MID(A{r}, 5, 99), 0)'

    seed = [("obj_0", "(role)", "main", "Object")]
    for row_vals in (extra_seed or []):
        seed.append(tuple(row_vals))
    seed_start = row
    for tup in seed:
        for i, val in enumerate(tup):
            style_cell(
                ws, row, i + 1, val,
                font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
            )
        style_cell(
            ws, row, 5, '=ADDRESS(ROW(), 3, 4, TRUE, "ObjectHeap")',
            font=ADDR_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        style_cell(
            ws, row, 6, link_formula(row),
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        style_cell(
            ws, row, 7, lookup_key_formula(row),
            font=NORMAL_FONT, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
        )
        style_cell(
            ws, row, 8, class_key_value_formula(row),
            font=NORMAL_FONT, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
        )
        style_cell(
            ws, row, 9, obj_id_num_formula(row),
            font=NORMAL_FONT, border=THIN_BORDER, alignment=CENTER,
        )
        row += 1

    first_data_row = seed_start
    for _ in range(max(blank_rows, 0)):
        style_cell(ws, row, 1, "", font=NORMAL_FONT, fill=YELLOW,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 2, "", font=NORMAL_FONT, fill=YELLOW,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 3, "", font=NORMAL_FONT, fill=YELLOW,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 4, "", font=NORMAL_FONT, fill=YELLOW,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(
            ws, row, 5,
            '=IF(A{row}="", "", ADDRESS(ROW(), 3, 4, TRUE, "ObjectHeap"))'.replace("{row}", str(row)),
            font=ADDR_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        style_cell(
            ws, row, 6, link_formula(row),
            font=NORMAL_FONT, fill=GREY, border=THIN_BORDER, alignment=CENTER,
        )
        style_cell(
            ws, row, 7, lookup_key_formula(row),
            font=NORMAL_FONT, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
        )
        style_cell(
            ws, row, 8, class_key_value_formula(row),
            font=NORMAL_FONT, border=THIN_BORDER, alignment=WRAP_TOP_LEFT,
        )
        style_cell(
            ws, row, 9, obj_id_num_formula(row),
            font=NORMAL_FONT, border=THIN_BORDER, alignment=CENTER,
        )
        row += 1
    last_data_row = row - 1

    return {
        "sheet_name": ws.title,
        "first_data_row": first_data_row,
        "last_data_row": last_data_row,
    }


def build_symbol_pool_sheet(wb, taken_names, frames):
    ws = wb.create_sheet(title=safe_sheet_name("SymbolPool", taken_names))
    ws.column_dimensions["A"].width = 10
    ws.column_dimensions["B"].width = 32

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(ws, row, 1, "SymbolPool", font=TITLE_FONT)
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=2)
    style_cell(
        ws, row, 1,
        "Read-only union of every irep's :symbols list.",
        font=ITALIC_FONT, alignment=WRAP_TOP_LEFT,
    )
    row += 2

    write_table_header(ws, row, ["index", "symbol"])
    row += 1

    seen = []
    seen_set = set()
    for frame in frames:
        for sym in frame.get("symbols") or []:
            s = str(sym)
            if not s.startswith(":"):
                s = f":{s}"
            if s not in seen_set:
                seen_set.add(s)
                seen.append(s)

    for idx, sym in enumerate(seen):
        style_cell(ws, row, 1, idx, font=NORMAL_FONT,
                   border=THIN_BORDER, alignment=CENTER)
        style_cell(ws, row, 2, sym, font=NORMAL_FONT,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        row += 1
    return ws


def _active_frame_irep_expr():
    # Irep of the topmost frame whose construction is COMPLETE.
    #
    # A frame is pushed in this fixed order (send_ritual.rb / exec.rb):
    #   frame_id -> irep -> base_offset -> (parked_at_step left blank)
    #   -> proc_id -> return_into_reg
    # so column G (return_into_reg) is the last field written and is the
    # only reliable "frame fully built" marker. We can't just count G: the
    # SEND ritual also writes the *caller's* own G before the new row
    # exists, so a raw COUNTA(G) over-counts. Instead, look at the top irep
    # row (COUNTA(CallStack_irep) — irep is set early in the push, and the
    # column is dense because RETURN deletes the row). If that top row's
    # return_into is still blank the frame is mid-construction, so fall
    # back one row to the caller. MAX(.., 1) floors at the main frame.
    return f"INDEX(CallStack_irep, {_active_frame_idx_expr()})"


def _active_frame_idx_expr():
    # Positional index (within the CallStack named ranges) of the topmost
    # frame whose construction is COMPLETE — column G (return_into_reg)
    # is the last field written by the push, so a blank return_into means
    # mid-push and we fall back one row to the caller. MAX(.., 1) floors
    # at main.
    top_idx = "COUNTA(CallStack_irep)"
    top_f = f"INDEX(CallStack_return_into, {top_idx})"
    return f'IF({top_f}<>"", {top_idx}, MAX({top_idx} - 1, 1))'


def _active_frame_ready_expr():
    return f"INDEX(CallStack_ready, {_active_frame_idx_expr()})"


def _active_frame_target_row_expr():
    active_irep = _active_frame_irep_expr()
    notes_range = f"VLOOKUP({active_irep}, Registry_IREPs, 5, FALSE)"
    last_note_row = (
        f'LOOKUP(2, 1/(INDIRECT({notes_range})<>""), '
        f'ROW(INDIRECT({notes_range})))'
    )
    entry_row = f'VLOOKUP({active_irep} & "|0", Registry_StepRows, 2, FALSE)'
    # Notes win once this activation has any (normal stepping). With no
    # notes the back-link lands at the *frame entry* row — never directly
    # at the parked_at step. The entry block carries a sub-step (purple
    # by default, yellow when `parked_at_step` is set) that points the
    # human at the resume target. Routing straight to the middle of the
    # frame was both jarring (no visual cue you were skipping the frame
    # entry) and unsafe — the parked_row VLOOKUP could resolve to a stale
    # cell when a shared sheet had leftover state from a popped frame.
    return f"IFERROR({last_note_row} + 1, {entry_row})"


def _active_frame_sheet_expr():
    active_irep = _active_frame_irep_expr()
    return f"VLOOKUP({active_irep}, Registry_IREPs, 2, FALSE)"


def _active_frame_value_col_expr():
    active_irep = _active_frame_irep_expr()
    return f"VLOOKUP({active_irep}, Registry_IREPs, 6, FALSE)"


def define_nav_back_active_frame(wb):
    # OFFSET into the active frame's sheet at the target row, returning a
    # single cell in that sheet's Value column. The Value column shifts when
    # raw opcode columns are hidden, so `_Registry` carries it per irep sheet.
    offset = (
        f'OFFSET('
        f'INDIRECT("\'" & {_active_frame_sheet_expr()} & "\'!A1"), '
        f'{_active_frame_target_row_expr()} - 1, '
        f'{_active_frame_value_col_expr()} - 1, 1, 1)'
    )
    # Not-ready frame → the _prep sheet (clear stale notes, set ready);
    # ready frame → its real target row.
    formula = f'IF({_active_frame_ready_expr()}="", Nav_prep_landing, {offset})'
    define_workbook_name(wb, "Nav_back_active_frame", formula)


def define_nav_done(wb, done_sheet_name):
    define_workbook_name(wb, "Nav_done", f"'{done_sheet_name}'!$A$1")


def define_nav_paused(wb, paused_sheet_name):
    """Workbook-wide pointer at the Paused landing page. For programs
    that never call `gets` we still register the name — pointed at the
    Done sheet — so the unconditional `Exit_code="stdin"` branch in
    `back_to_active_frame_link` never breaks on an undefined target."""
    define_workbook_name(wb, "Nav_paused", f"'{paused_sheet_name}'!$A$1")


def define_segment_fence(wb, callstack_meta, registry_meta, done_sheet_name, segment_steps):
    """Wire the fixed-size-segment fence.

    `Segment_base_fid` and `Segment_fires` are ALWAYS defined so the
    back-button's segment branch resolves on every workbook. When segmentation
    is off, `Segment_fires` is FALSE (the branch is inert; the computed
    back-button value is unchanged). `Nav_segment` always aliases the Done
    sheet — the single dynamic STOP hub, which renders the segment "set the
    sentinel" action state and the "submitted — stop" state itself (see
    build_done_sheet). There is no separate segment sheet, so a worker (or the
    link-following executor) can't bounce between a landing and the Exit-code
    cell: the action and the stop are different states of one page, never both
    at once."""
    cs_sheet = quote_sheet(callstack_meta["sheet_name"])
    define_workbook_name(wb, "Segment_base_fid",
                         f"{cs_sheet}!{callstack_meta['seg_base_value_addr']}")

    # Live (un-cleared) notes across ALL irep sheets. Total executed steps =
    # Step_accumulator + Live_notes. Summing every sheet (not just the active
    # one) keeps the total monotonic across calls: a dormant caller's notes stay
    # counted while a callee runs, so entering a call never drops the total.
    # SUM over the per-irep COUNTA column → scalar, @-injection-safe.
    active_irep = _active_frame_irep_expr()
    reg_sheet = quote_sheet(registry_meta["sheet_name"])
    lc_col = get_column_letter(registry_meta["live_count_col"])
    lc_first = registry_meta["irep_table_first"]
    lc_last = registry_meta["irep_table_last"]
    define_workbook_name(
        wb, "Live_notes",
        f"SUM({reg_sheet}!${lc_col}${lc_first}:${lc_col}${lc_last})")

    if segment_steps and segment_steps > 0:
        # Step-granular fence: fire when BOTH
        #   (a) the step odometer (Step_accumulator + Live_notes) advanced
        #       >= segment size past Step_base, AND
        #   (b) the back-button's landing row is an opcode boundary (a header row
        #       of the active irep). The gate (b) is load-bearing: at a clear
        #       site the worker bumps Step_accumulator BEFORE the paired Delete
        #       removes those notes, so total transiently over-counts. During
        #       that window the landing is a sub-step row (absent from the
        #       header-rows block) so the fence stays inert — it can only fire
        #       cleanly between opcodes, never mid-clear.
        landing = _active_frame_target_row_expr()
        header_range = f"VLOOKUP({active_irep}, Registry_IREPs, 7, FALSE)"
        at_boundary = f"ISNUMBER(MATCH({landing}, INDIRECT({header_range}), 0))"
        define_workbook_name(
            wb, "Segment_fires",
            f"AND((Step_accumulator + Live_notes - Step_base) >= {int(segment_steps)}, "
            f"{at_boundary})")
    else:
        define_workbook_name(wb, "Segment_fires", "FALSE")
    define_workbook_name(wb, "Nav_segment", f"'{done_sheet_name}'!$A$1")


def back_to_active_frame_link():
    # Four-way routing:
    #   0. Segment_fires → fixed-size-segment fence. The work-odometer
    #      (CallStack_next_frame_id) has advanced >= Segment_size frames since
    #      this chunk began; tell the human to paste the `segment` sentinel and
    #      submit. Gated by the `Segment_fires` named range, which is FALSE on
    #      workbooks compiled without --segment-steps, so this branch is inert
    #      there (same value as before) — no flag threading needed.
    #   1. Exit_code = "stdin" → gets pause sentinel. The CLI is waiting on
    #      terminal stdin; tell the human to save+close.
    #   2. CallStack empty → program finished (RETURN from main, or `exit N`
    #      followed by the CallStack-clear step). Go to Done.
    #   3. Otherwise → resume the active frame's next step.
    #
    # Pre-checking CallStack emptiness (instead of letting HYPERLINK swallow
    # a #N/A target) was the original reason for using IF rather than IFERROR
    # — the same constraint applies to the new pause branch.
    return (
        "=IF(Segment_fires, "
        "HYPERLINK(\"#Nav_segment\", \"→ Next step\"), "
        "IF(Exit_code=\"stdin\", "
        "HYPERLINK(\"#Nav_paused\", \"→ Next step\"), "
        "IF(COUNTA(CallStack_irep)=0, "
        "HYPERLINK(\"#Nav_done\", \"→ Next step\"), "
        "HYPERLINK(\"#Nav_back_active_frame\", \"→ Next step\"))))"
    )


def place_link_button(ws, row, end_col, formula):
    if end_col > 1:
        ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=end_col)
    style_cell(
        ws, row, 1, formula,
        font=BACK_BUTTON_FONT, fill=BACK_BUTTON_FILL,
        alignment=CENTER, border=THIN_BORDER,
    )
    for c in range(2, end_col + 1):
        cell = ws.cell(row=row, column=c)
        cell.fill = BACK_BUTTON_FILL
        cell.border = THIN_BORDER
    ws.row_dimensions[row].height = 28


def place_back_button(ws, row, end_col):
    place_link_button(ws, row, end_col, back_to_active_frame_link())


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
    row += 1
    place_back_button(ws, row, end_col=1)
    row += 1

    # Exit-code cell — the `exit N` primitive's ritual writes N here, and
    # the bridge picks it up to set the process exit code. Pinned ABOVE
    # the stdout area so it stays visible no matter how far puts output
    # scrolls down. Defaults blank → reader treats as 0.
    style_cell(ws, row, 1, "Exit code (set by `exit N`)", font=SECTION_FONT)
    row += 1
    exit_code_row = row
    style_cell(
        ws, row, 1, "",
        font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=CENTER,
    )
    row += 2

    style_cell(ws, row, 1, "Stdout", font=SECTION_FONT)
    row += 1
    first_data_row = row
    # Style only the first 12 rows as a visual hint for "type here". The
    # actual Stdout_data named range extends all the way to EXCEL_MAX_ROW
    # so a long-running program can keep appending past the yellow block.
    for r in range(row, row + 12):
        style_cell(
            ws, r, 1, "",
            font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP,
        )
    row += 13

    if inputs:
        style_cell(ws, row, 1, "ARGV (provided as --inputs)", font=SECTION_FONT)
        row += 1
        for i, val in enumerate(inputs):
            style_cell(ws, row, 1, f"ARGV[{i}] = {val!r}", font=NORMAL_FONT)
            row += 1
    return {
        "sheet_name": ws.title,
        "first_data_row": first_data_row,
        "exit_code_row": exit_code_row,
    }


def build_stdin_sheet(wb, taken_names):
    """Dedicated stdin sheet — only created when the program calls `gets`.

    Lives apart from stdout so it can grow down to the bottom of the sheet
    without colliding with puts output. Each `gets` step tells the user to
    type the next input line into the next empty Stdin cell; step 2 of
    `gets` reads INDEX(Stdin_data, COUNTA(Stdin_data)) — i.e. the latest
    typed row. The named Stdin_data range covers the whole column from
    first_data_row to EXCEL_MAX_ROW, so the cap is the sheet itself.
    """
    ws = wb.create_sheet(title=safe_sheet_name("stdin", taken_names))
    ws.column_dimensions["A"].width = 100

    row = 1
    style_cell(ws, row, 1, "stdin", font=TITLE_FONT)
    row += 1
    style_cell(
        ws, row, 1,
        "Type one input line per yellow cell, in order. Each `gets` step "
        "reads the next empty cell. Keep appending below if you run out of "
        "yellow rows — the CLI reads the entire column.",
        font=ITALIC_FONT, alignment=WRAP_TOP,
    )
    row += 1
    place_back_button(ws, row, end_col=1)
    row += 1

    style_cell(ws, row, 1, "Stdin (each line consumed by `gets`)", font=SECTION_FONT)
    row += 1
    first_data_row = row
    for r in range(row, row + 12):
        style_cell(
            ws, r, 1, "",
            font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP,
        )

    return {
        "sheet_name": ws.title,
        "first_data_row": first_data_row,
    }


def build_extension_sheet(wb, taken_names):
    """Hidden bridge sheet for the extension ABI — only created when the
    program calls a registered extension (File.read, ENV.fetch, …).

    Four columns, each spanning the whole column to EXCEL_MAX_ROW via the
    named range so a long program can keep appending past the visible
    yellow block:

      A  kind       — `Class.method` of the extension being requested.
      B  args       — pipe-joined arg values (v1 limitation: no `|` in args).
      C  response   — the CLI watcher writes the result string here.
      D  error      — the watcher writes an error message here on failure.

    Each extension appends a new row in A/B; the watcher writes the parallel
    row in C or D. `render_extension`'s response read uses
    `INDEX(Extension_response, COUNTA(Extension_response))` — same shape as
    the gets primitive's stdin read.
    """
    ws = wb.create_sheet(title=safe_sheet_name("extension", taken_names))
    ws.sheet_state = "hidden"
    for col_letter, width in (("A", 24), ("B", 80), ("C", 80), ("D", 80)):
        ws.column_dimensions[col_letter].width = width

    row = 1
    style_cell(ws, row, 1, "extension", font=TITLE_FONT)
    row += 1
    style_cell(
        ws, row, 1,
        "Bridge sheet for the extension ABI. Each row is one extension: "
        "columns A/B carry the request (kind + args); the CLI watcher "
        "writes the answer back into C (response) or D (error).",
        font=ITALIC_FONT, alignment=WRAP_TOP,
    )
    row += 1
    place_back_button(ws, row, end_col=4)
    row += 1

    headers = [("A", "kind"), ("B", "args"), ("C", "response"), ("D", "error")]
    for i, (_letter, label) in enumerate(headers, start=1):
        style_cell(ws, row, i, label, font=SECTION_FONT)
    row += 1
    first_data_row = row
    for r in range(row, row + 12):
        for col in range(1, 5):
            style_cell(
                ws, r, col, "",
                font=NORMAL_FONT, fill=YELLOW, border=THIN_BORDER, alignment=WRAP_TOP,
            )

    return {
        "sheet_name": ws.title,
        "first_data_row": first_data_row,
    }


def build_crash_sheet(wb, taken_names):
    """Landing page when a extension handler raises — only created when the
    program uses extensions.

    The body cell reads the latest Extension_kind / Extension_args /
    Extension_error row via INDEX(_, COUNTA(Extension_error)) and shows the
    failing call with its error message. The "Clear the CallStack to
    stop" button is the user's halt action — same NAV_CS_ACTIVE_CELLS
    target as a normal end-of-program clear.

    This page is reached via the dynamic error-gate substep in
    `render_extension`: on success it's a purple skip, on error it's a
    yellow forward jump to here. Real Ruby `rescue` semantics are
    deferred to v2; v1 halts.
    """
    title = safe_sheet_name("Crash", taken_names)
    ws = wb.create_sheet(title=title)
    ws.sheet_view.showGridLines = False
    ws.column_dimensions["A"].width = 120

    ws.merge_cells("A2:A4")
    style_cell(
        ws, 2, 1, "💥 Extension failed",
        font=Font(name="Arial", bold=True, size=54, color="B71C1C"),
        alignment=CENTER,
    )
    for r in (2, 3, 4):
        ws.row_dimensions[r].height = 56

    body_formula = (
        '=IFERROR("The extension " & INDEX(Extension_kind, COUNTA(Extension_error)) '
        '& "(" & INDEX(Extension_args, COUNTA(Extension_error)) & ") raised: " '
        '& INDEX(Extension_error, COUNTA(Extension_error)), '
        '"(no extension error recorded yet)")'
    )
    style_cell(
        ws, 6, 1, body_formula,
        font=NORMAL_FONT, alignment=WRAP_CENTER,
    )
    ws.row_dimensions[6].height = 80

    halt_link = '=HYPERLINK("#CallStack_active_data_cells", "→ Clear the CallStack to stop the program")'
    style_cell(
        ws, 8, 1, halt_link,
        font=BACK_BUTTON_FONT, alignment=CENTER,
    )
    ws.row_dimensions[8].height = 32

    return {"sheet_name": title}


def define_workbook_named_ranges(wb, vmstack_meta, callstack_meta, registry_meta, object_heap_meta=None, stdout_meta=None, stdin_meta=None, extension_meta=None):
    vm_sheet = quote_sheet(vmstack_meta["sheet_name"])
    vm_first = vmstack_meta["first_data_row"]
    vm_last = vmstack_meta["last_data_row"]
    define_workbook_name(wb, "VMStack_addr",
                         f"{vm_sheet}!$A${vm_first}:$A${vm_last}")
    define_workbook_name(wb, "VMStack_label",
                         f"{vm_sheet}!$B${vm_first}:$B${vm_last}")
    define_workbook_name(wb, "VMStack_editable",
                         f"{vm_sheet}!$C${vm_first}:$C${vm_last}")
    define_workbook_name(wb, "VMStack_returning",
                         f"{vm_sheet}!$D${vm_first}:$D${vm_last}")
    define_workbook_name(wb, "VMStack_first_data_row",
                         str(vm_first))
    define_workbook_name(wb, "VMStack_dirty",
                         f"{vm_sheet}!$H${vm_first}:$H${vm_last}")

    cs_sheet = quote_sheet(callstack_meta["sheet_name"])
    cs_first = callstack_meta["first_data_row"]
    cs_last = callstack_meta["last_data_row"]
    define_workbook_name(wb, "CallStack_frame_id",
                         f"{cs_sheet}!$B${cs_first}:$B${cs_last}")
    define_workbook_name(wb, "CallStack_irep",
                         f"{cs_sheet}!$C${cs_first}:$C${cs_last}")
    define_workbook_name(wb, "CallStack_base",
                         f"{cs_sheet}!$D${cs_first}:$D${cs_last}")
    define_workbook_name(wb, "CallStack_parked_at",
                         f"{cs_sheet}!$E${cs_first}:$E${cs_last}")
    define_workbook_name(wb, "CallStack_proc_id",
                         f"{cs_sheet}!$F${cs_first}:$F${cs_last}")
    define_workbook_name(wb, "CallStack_return_into",
                         f"{cs_sheet}!$G${cs_first}:$G${cs_last}")
    define_workbook_name(wb, "CallStack_ready",
                         f"{cs_sheet}!$H${cs_first}:$H${cs_last}")
    define_workbook_name(wb, "CallStack_ready_fid",
                         f"{cs_sheet}!$J${cs_first}:$J${cs_last}")
    # Monotonic counter cell, anchored above the stack (next_fid_value_addr,
    # currently $C$4). Sits outside any pop-able row so its value survives
    # every RETURN.
    next_fid_addr = callstack_meta["next_fid_value_addr"]
    define_workbook_name(wb, "CallStack_next_frame_id",
                         f"{cs_sheet}!{next_fid_addr}")
    # Step-granular fence counter cells (see build_callstack_sheet). Both sit on
    # rows above the pop-able stack, so they survive every RETURN.
    define_workbook_name(wb, "Step_accumulator",
                         f"{cs_sheet}!{callstack_meta['step_acc_value_addr']}")
    define_workbook_name(wb, "Step_base",
                         f"{cs_sheet}!{callstack_meta['step_base_value_addr']}")
    define_workbook_name(wb, "Step_acc_snapshot",
                         f"{cs_sheet}!{callstack_meta['step_acc_snapshot_addr']}")
    define_workbook_name(wb, "CallStack_first_data_row",
                         str(cs_first))
    # B:H of the active row — frame_id..proc_id. Deleting the ▶ row therefore
    # also clears `ready` and `proc_id` so a reused stack slot can't look
    # pre-prepped or carry a stale proc. resume_link (col I) stays outside so
    # its per-row formula survives.
    define_workbook_name(
        wb, "CallStack_active_data_cells",
        f"OFFSET({cs_sheet}!$B${cs_first}, "
        f"MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0) - 1, 0, 1, 7)"
    )

    reg_sheet = quote_sheet(registry_meta["sheet_name"])
    reg_first = registry_meta["irep_table_first"]
    reg_last = registry_meta["irep_table_last"]
    if reg_last >= reg_first:
        define_workbook_name(wb, "Registry_IREPs",
                             f"{reg_sheet}!$A${reg_first}:$G${reg_last}")

    sr_first = registry_meta.get("step_rows_first")
    sr_last = registry_meta.get("step_rows_last")
    if sr_first and sr_last and sr_last >= sr_first:
        define_workbook_name(wb, "Registry_StepRows",
                             f"{reg_sheet}!$A${sr_first}:$B${sr_last}")

    if object_heap_meta:
        oh_sheet = quote_sheet(object_heap_meta["sheet_name"])
        oh_first = object_heap_meta["first_data_row"]
        oh_last = object_heap_meta["last_data_row"]
        define_workbook_name(wb, "ObjectHeap_first_data_row",
                             str(oh_first))
        define_workbook_name(wb, "ObjectHeap_obj_id",
                             f"{oh_sheet}!$A${oh_first}:$A${oh_last}")
        define_workbook_name(wb, "ObjectHeap_key",
                             f"{oh_sheet}!$B${oh_first}:$B${oh_last}")
        define_workbook_name(wb, "ObjectHeap_value",
                             f"{oh_sheet}!$C${oh_first}:$C${oh_last}")
        define_workbook_name(wb, "ObjectHeap_class",
                             f"{oh_sheet}!$D${oh_first}:$D${oh_last}")
        define_workbook_name(wb, "ObjectHeap_lookup_key",
                             f"{oh_sheet}!$G${oh_first}:$G${oh_last}")
        define_workbook_name(wb, "ObjectHeap_class_key_value",
                             f"{oh_sheet}!$H${oh_first}:$H${oh_last}")
        define_workbook_name(wb, "ObjectHeap_obj_id_num",
                             f"{oh_sheet}!$I${oh_first}:$I${oh_last}")

    if stdout_meta:
        sd_sheet = quote_sheet(stdout_meta["sheet_name"])
        sd_first = stdout_meta["first_data_row"]
        # Cover the entire column from first_data_row to the bottom of the
        # sheet — puts output isn't capped at the visible yellow block.
        define_workbook_name(wb, "Stdout_data",
                             f"{sd_sheet}!$A${sd_first}:$A${EXCEL_MAX_ROW}")
        define_workbook_name(wb, "Stdout_first_data_row",
                             str(sd_first))
        define_workbook_name(wb, "Exit_code",
                             f"{sd_sheet}!$A${stdout_meta['exit_code_row']}")

    if stdin_meta:
        si_sheet = quote_sheet(stdin_meta["sheet_name"])
        si_first = stdin_meta["first_data_row"]
        define_workbook_name(wb, "Stdin_data",
                             f"{si_sheet}!$A${si_first}:$A${EXCEL_MAX_ROW}")
        define_workbook_name(wb, "Stdin_first_data_row",
                             str(si_first))

    if extension_meta:
        sc_sheet = quote_sheet(extension_meta["sheet_name"])
        sc_first = extension_meta["first_data_row"]
        define_workbook_name(wb, "Extension_kind",
                             f"{sc_sheet}!$A${sc_first}:$A${EXCEL_MAX_ROW}")
        define_workbook_name(wb, "Extension_args",
                             f"{sc_sheet}!$B${sc_first}:$B${EXCEL_MAX_ROW}")
        define_workbook_name(wb, "Extension_response",
                             f"{sc_sheet}!$C${sc_first}:$C${EXCEL_MAX_ROW}")
        define_workbook_name(wb, "Extension_error",
                             f"{sc_sheet}!$D${sc_first}:$D${EXCEL_MAX_ROW}")
        define_workbook_name(wb, "Extension_first_data_row",
                             str(sc_first))


def define_irep_editable_names(wb, irep_meta_list):
    for meta in irep_meta_list:
        sheet = quote_sheet(meta["sheet_name"])
        for k, row in enumerate(meta["register_rows"]):
            name = f"Editable_R{k}"
            editable_col = get_column_letter(REGISTER_EDITABLE_COL)
            attr = f"{sheet}!${editable_col}${row}"
            define_sheet_name(wb, meta["sheet_name"], name, attr)
        for k, row in enumerate(meta.get("pool_rows", [])):
            name = f"Pool_L{k}"
            attr = f"{sheet}!$B${row}"
            define_sheet_name(wb, meta["sheet_name"], name, attr)


def define_irep_nav_names(wb, irep_meta_list):
    for meta in irep_meta_list:
        register_rows = meta.get("register_rows") or []
        if not register_rows:
            continue
        sheet = quote_sheet(meta["sheet_name"])
        first_reg = register_rows[0]
        last_reg = register_rows[-1]
        nav = f"nav_{safe_defined_name(meta['sheet_name'])}_initial"
        initial_col = get_column_letter(REGISTER_INITIAL_COL)
        define_workbook_name(wb, nav, f"{sheet}!${initial_col}${first_reg}:${initial_col}${last_reg}")


def wire_irep_formulas(wb, irep_meta_list):
    for meta in irep_meta_list:
        ws = wb[meta["sheet_name"]]
        irep_name = meta["irep_name"]
        irep_lit = irep_name.replace('"', '""')
        # Recursion: an irep can have several live CallStack frames at once.
        # MATCH(irep, 0) always returns the *first* (outermost) frame, so the
        # sheet would be permanently pinned to it and a deeper call's return
        # value would never surface (→ #VALUE! at the post-return op). Anchor
        # on the *active* frame (max frame_id) whenever the active frame's
        # irep IS this sheet's irep — that is exactly the recursion case and
        # the only time you read/write these registers. Fall back to
        # first-match when this irep isn't active (so a parked non-recursive
        # frame's registers stay viewable on its own sheet).
        active_match = "MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)"
        first_match = f'MATCH("{irep_lit}", CallStack_irep, 0)'
        cs_idx = (
            f'IF(INDEX(CallStack_irep, {active_match})="{irep_lit}",'
            f' {active_match}, {first_match})'
        )
        for k, row in enumerate(meta["register_rows"]):
            base_expr = f'INDEX(CallStack_base, {cs_idx})'
            address_formula = f'=IFERROR({base_expr} + {k}*8, "")'
            initial_formula = (
                f'=IFERROR(INDEX(VMStack_editable, ({base_expr} + {k}*8) / 8 + 1), "")'
            )
            if not meta.get("hide_debug"):
                ws.cell(row=row, column=REGISTER_ADDRESS_COL).value = address_formula
            ws.cell(row=row, column=REGISTER_INITIAL_COL).value = initial_formula


def wire_vmstack_formulas(wb, vmstack_meta):
    ws = wb[vmstack_meta["sheet_name"]]
    first = vmstack_meta["first_data_row"]
    last = vmstack_meta["last_data_row"]

    active_match = "MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)"
    active_irep = f"INDEX(CallStack_irep, {active_match})"
    active_base = f"INDEX(CallStack_base, {active_match})"
    active_nregs = f"VLOOKUP({active_irep}, Registry_IREPs, 3, FALSE)"
    active_sheet = f"VLOOKUP({active_irep}, Registry_IREPs, 2, FALSE)"

    for r in range(first, last + 1):
        offset = r - first
        addr = f"{offset}*8"
        in_range = (
            f"AND({addr} >= {active_base}, {addr} < {active_base} + {active_nregs}*8)"
        )
        reg_index = f"INT(({addr} - {active_base}) / 8)"
        label_formula = (
            f'=IFERROR(IF({in_range}, {active_irep} & ".R" & {reg_index}, ""), "")'
        )
        returning_formula = (
            f'=IFERROR(IF({in_range},'
            f' INDIRECT("\'" & {active_sheet} & "\'!Editable_R" & {reg_index}),'
            f' INDEX(VMStack_editable, {offset} + 1)),'
            f' INDEX(VMStack_editable, {offset} + 1))'
        )
        ws.cell(row=r, column=2).value = label_formula
        ws.cell(row=r, column=4).value = returning_formula


def define_callstack_row_nav_names(wb, callstack_meta):
    cs_sheet = quote_sheet(callstack_meta["sheet_name"])
    for r in range(callstack_meta["first_data_row"], callstack_meta["last_data_row"] + 1):
        irep_ref = f"{cs_sheet}!$C${r}"
        parked_ref = f"{cs_sheet}!$E${r}"
        # Ready lives at column H after the SEND-column reorder (was G).
        ready_ref = f"{cs_sheet}!$H${r}"
        active_sheet_expr = f"VLOOKUP({irep_ref}, Registry_IREPs, 2, FALSE)"
        value_col_expr = f"VLOOKUP({irep_ref}, Registry_IREPs, 6, FALSE)"
        entry_row = f'VLOOKUP({irep_ref} & "|0", Registry_StepRows, 2, FALSE)'
        parked_row = f'VLOOKUP({irep_ref} & "|" & {parked_ref}, Registry_StepRows, 2, FALSE)'
        target_row = f'IF({parked_ref}="", {entry_row}, {parked_row})'
        offset = (
            f'OFFSET(INDIRECT("\'" & {active_sheet_expr} & "\'!A1"), '
            f'{target_row} - 1, {value_col_expr} - 1, 1, 1)'
        )
        # A frame not yet marked ready routes to _prep first.
        formula = f'IF({ready_ref}="", Nav_prep_landing, {offset})'
        define_workbook_name(wb, f"Nav_callstack_row{r}", formula)


def wire_callstack_formulas(wb, callstack_meta):
    ws = wb[callstack_meta["sheet_name"]]
    first = callstack_meta["first_data_row"]
    last = callstack_meta["last_data_row"]

    for r in range(first, last + 1):
        # parked_at_step (col E) must be empty (→ frame entry) or a step
        # number (→ that step). Anything else is a typo that would silently
        # break the jump, so surface it as a red ERROR instead.
        formula = (
            f'=IF(C{r}="", "",'
            f' IF(OR(E{r}="", ISNUMBER(--E{r})),'
            f' IFERROR(HYPERLINK("#Nav_callstack_row{r}",'
            f' IF(E{r}="", "→ frame entry (" & C{r} & ")", "→ step " & E{r})), ""),'
            f' "ERROR"))'
        )
        ws.cell(row=r, column=9).value = formula

    ws.conditional_formatting.add(
        f"I{first}:I{last}",
        CellIsRule(
            operator="equal",
            formula=['"ERROR"'],
            fill=PatternFill(start_color="FFC7CE", end_color="FFC7CE", fill_type="solid"),
            font=Font(name="Arial", bold=True, color="9C0006"),
        ),
    )


def build_overview_sheet(wb, taken_names, scan, max_stack_depth, hide_debug=False):
    """The operator's home base. Every sheet links back here (`↑ Overview`),
    so this page is the one thing that's always one click away — it's written
    for the human running the workbook, not for us. No "what is this" preamble
    (that lives in the MTurk HIT); it goes straight to how to work. Blocks, in
    reading order:

      1. Title + one-line framing ("you're standing in for the computer").
      2. Instructions: the loop the operator repeats for every step — the
         written how-to comes first because it's all most operators need.
      3. "Need something more visual?" — the same two clips the HIT links (a
         video version of the instructions + a full-run demo) plus a pointer
         to the flowchart, kept deliberately quieter than the loop since they
         only restate it.
      4. A Start/Continue button → the same Nav_back_active_frame the Done
         sheet uses. On a fresh book it lands on the first step; mid-run it
         lands on wherever the operator actually is. So it doubles as the
         "I'm lost, take me back" button.
      5. The 5 step types as a color legend, each with its do-this sub-steps
         and a short refresher clip — the "instructions next to where you are"
         reference reached via `↑ Overview` from any sheet.
      6. Rules (values-only paste, opening links, auto-recolor), Stuck?
         (undo + the HIT "I hit a problem" fallback), and the when-you're-done
         save/submit note.

    The VM-internals tour + detected-features dump was for us, not the
    operator — it only renders in dev runs (`not hide_debug`); the
    `--hide-debug` deliverable shows just the operator blocks."""
    ws = wb.create_sheet(title=safe_sheet_name("Overview", taken_names), index=0)
    ws.sheet_view.showGridLines = False
    ws.column_dimensions["A"].width = 24
    ws.column_dimensions["B"].width = 82
    ws.column_dimensions["C"].width = 16

    def merge3(r):
        ws.merge_cells(start_row=r, start_column=1, end_row=r, end_column=3)

    row = 1
    merge3(row)
    style_cell(ws, row, 1, "You're running a computer program by hand", font=TITLE_FONT)
    row += 1
    merge3(row)
    style_cell(
        ws, row, 1,
        "A computer normally executes these steps — today, it's you. "
        "No coding and no special skills: you read, copy, and paste.",
        font=ITALIC_FONT, alignment=WRAP_TOP_LEFT,
    )
    ws.row_dimensions[row].height = 22
    row += 2

    # --- Instructions: the loop -------------------------------------------
    # The written loop leads: it's the actual how-to and all most operators
    # need. The videos and flowchart below only restate it, so they follow.
    # Resolved here so the "more visual" pointers below and the actual embed at
    # the bottom of the sheet agree on whether the flowchart asset is present.
    loop_png = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                            "..", "assets", "operator_loop.png")
    has_loop_png = os.path.exists(loop_png)

    style_cell(ws, row, 1, "Instructions — repeat for every step", font=SECTION_FONT)
    row += 1
    loop_steps = [
        "1.  Hold Ctrl and click the “Next step” link (Mac: hold Cmd). It automatically selects a cell — this is the value cell.",
        "2.  Copy the value cell (Ctrl+C, or right-click → Copy).",
        "3.  To the right of the value cell is an empty cell — the note cell. Paste what you just copied into it.",
        "4.  Execute the step. There are 5 types, color-coded — see “The 5 step types” below.",
        "5.  Repeat — hold Ctrl and click the “Next step” link to select the next step.",
    ]
    for ls in loop_steps:
        merge3(row)
        style_cell(ws, row, 1, ls, font=NORMAL_FONT, alignment=WRAP_TOP_LEFT)
        ws.row_dimensions[row].height = max(20, estimate_wrapped_lines(ls, 116) * 16 + 4)
        row += 1
    merge3(row)
    style_cell(
        ws, row, 1,
        "Keep going until the “Next step” link brings you to the Done sheet.",
        font=ITALIC_FONT, alignment=WRAP_TOP_LEFT,
    )
    ws.row_dimensions[row].height = 22
    row += 2

    # --- Need something more visual? --------------------------------------
    # Same two clips the HIT links, plus the flowchart pointer, gathered into
    # one quiet cluster. Plain underline links (VIDEO_LINK_FONT), no boxes —
    # they restate the loop above, so they're an optional extra, not a gate a
    # first-timer must clear before starting.
    style_cell(ws, row, 1, "Need something more visual?", font=SECTION_FONT)
    row += 1
    merge3(row)
    style_cell(
        ws, row, 1,
        f'=HYPERLINK("{TUTORIAL_LINKS["intro"]}", '
        '"▶  A video version of these instructions")',
        font=VIDEO_LINK_FONT, alignment=WRAP_TOP_LEFT,
    )
    ws.row_dimensions[row].height = 22
    row += 1
    merge3(row)
    style_cell(
        ws, row, 1,
        f'=HYPERLINK("{TUTORIAL_LINKS["demo"]}", '
        '"▶  A demo of a full run, start to finish (~10 min)")',
        font=VIDEO_LINK_FONT, alignment=WRAP_TOP_LEFT,
    )
    ws.row_dimensions[row].height = 22
    row += 1
    demo_note = ("The demo isn't required, and you don't need to watch the whole "
                 "thing — it just shows what a run looks like end to end.")
    merge3(row)
    style_cell(ws, row, 1, demo_note, font=ITALIC_FONT, alignment=WRAP_TOP_LEFT)
    ws.row_dimensions[row].height = max(20, estimate_wrapped_lines(demo_note, 116) * 14 + 6)
    row += 1
    if has_loop_png:
        flow_note = ("There's also a flow chart of what you need to do — “The loop "
                     "at a glance,” at the bottom of this page.")
        merge3(row)
        style_cell(ws, row, 1, flow_note, font=ITALIC_FONT, alignment=WRAP_TOP_LEFT)
        ws.row_dimensions[row].height = max(20, estimate_wrapped_lines(flow_note, 116) * 14 + 6)
        row += 1
    refresher_note = ("Each of the 5 step types below also has its own short "
                      "refresher clip in the Watch column — replay any one "
                      "anytime you're stuck on that kind of step.")
    merge3(row)
    style_cell(ws, row, 1, refresher_note, font=ITALIC_FONT, alignment=WRAP_TOP_LEFT)
    ws.row_dimensions[row].height = max(20, estimate_wrapped_lines(refresher_note, 116) * 14 + 6)
    row += 2

    # --- Start / Continue button ------------------------------------------
    # Two-way: program over → Done; otherwise resume the active frame — same
    # Nav_back_active_frame target the Done sheet's Continue link uses, so a
    # fresh book lands on step 0 and a mid-run book lands on the current step.
    # It doubles as the "I'm lost, take me back" button.
    start_formula = (
        '=IF(COUNTA(CallStack_irep)=0, '
        'HYPERLINK("#Nav_done", "→ Next step"), '
        'HYPERLINK("#Nav_back_active_frame", "→ Next step"))'
    )
    merge3(row)
    style_cell(ws, row, 1, start_formula, font=BACK_BUTTON_FONT,
               fill=BACK_BUTTON_FILL, border=THIN_BORDER, alignment=CENTER)
    ws.row_dimensions[row].height = 34
    row += 1
    merge3(row)
    style_cell(
        ws, row, 1,
        "New here? Read the loop above first — that's all you need. Coming back? This button drops you on the "
        "exact step you should be doing right now — it's also your “take me back” button any time you lose your place.",
        font=ITALIC_FONT, alignment=WRAP_TOP_LEFT,
    )
    ws.row_dimensions[row].height = 30
    row += 2

    # --- The 5 step types (color legend + per-type refresher clip) --------
    style_cell(ws, row, 1, "The 5 step types", font=SECTION_FONT)
    row += 1
    write_table_header(ws, row, ["Color", "What to do", "Watch"])
    row += 1
    legend = [
        (OP_WRITE_FILL, "🟦  Blue — Set",
         "1. Click the step's link — it selects the destination cell.\n"
         "2. Paste there by values only (Ctrl+Shift+V, or right-click → "
         "Paste special → Values only).",
         TUTORIAL_LINKS["blue"]),
        (OP_DELETE_FILL, "🟥  Red — Delete",
         "1. Click the step's link — it selects the cells to clear.\n"
         "2. Press Delete or Backspace.",
         TUTORIAL_LINKS["red"]),
        (OP_SYNC_FILL, "🟩  Green — Sync",
         "1. Click the step's link — it selects the gray cells.\n"
         "2. Copy them (Ctrl+C).\n"
         "3. Paste into the yellow cells beside them, by values only (Ctrl+Shift+V).\n"
         "4. Check that the cells stayed yellow — if one lost its color you "
         "pasted wrong: press Ctrl+Z and redo with values only.\n"
         "5. Check that “In sync” turned green.",
         TUTORIAL_LINKS["green"]),
        (OP_NAV_FILL, "🟪  Purple — Skip",
         "Nothing to do — pasting the note was the whole step.",
         TUTORIAL_LINKS["purple"]),
        (OP_JUMP_FILL, "🟨  Yellow — Jump",
         "1. Click the step's link — it skips you ahead to a step further away.\n"
         "2. Execute that step. (The “Next step” link won't work until you do.)",
         TUTORIAL_LINKS["yellow"]),
    ]
    for fill, name, action, url in legend:
        style_cell(ws, row, 1, name, font=NORMAL_FONT, fill=fill,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 2, action, font=NORMAL_FONT, fill=fill,
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 3, f'=HYPERLINK("{url}", "▶ Watch")',
                   font=BACK_BUTTON_FONT, fill=fill, border=THIN_BORDER,
                   alignment=CENTER)
        ws.row_dimensions[row].height = max(28, estimate_wrapped_lines(action, 82) * 15 + 8)
        row += 1
    row += 1

    # --- Rules ------------------------------------------------------------
    style_cell(ws, row, 1, "Rules", font=SECTION_FONT)
    row += 1
    rules = [
        "•  When a step asks you to paste (Set and Sync), always paste by values only — "
        "Ctrl+Shift+V (Mac: Cmd+Shift+V). If a yellow cell loses its color, you pasted "
        "wrong: press Ctrl+Z and redo it.",
        "•  Open a step's link with Ctrl+click (Mac: Cmd+click), or a slow double-click. "
        "A fast double-click opens the cell for editing instead — press Esc to back out.",
        "•  Steps recolor themselves as the program runs. Don't find your place by eye — "
        "always use the “Next step” link.",
    ]
    for rule in rules:
        merge3(row)
        style_cell(ws, row, 1, rule, font=NORMAL_FONT, alignment=WRAP_TOP_LEFT)
        ws.row_dimensions[row].height = max(20, estimate_wrapped_lines(rule, 116) * 16 + 4)
        row += 1
    row += 1

    # --- Stuck? -----------------------------------------------------------
    style_cell(ws, row, 1, "Stuck?", font=SECTION_FONT)
    row += 1
    stuck = [
        "•  Made a mistake? Press Ctrl+Z (or the undo button at the top-left) to undo it.",
        "•  Lost your place? Go to the last step you remember doing and press Ctrl+Z until "
        "its note cell is empty again. Then click the “Next step” link and carry on.",
        "•  Still can't continue? Close the spreadsheet, choose “I hit a problem” on the HIT "
        "page, describe what happened, and submit. You'll still be paid.",
    ]
    for s in stuck:
        merge3(row)
        style_cell(ws, row, 1, s, font=NORMAL_FONT, alignment=WRAP_TOP_LEFT)
        ws.row_dimensions[row].height = max(20, estimate_wrapped_lines(s, 116) * 16 + 4)
        row += 1
    row += 1

    # --- When you're done -------------------------------------------------
    style_cell(ws, row, 1, "When you're done", font=SECTION_FONT)
    row += 1
    done_note = ("The Done sheet tells you when you've finished. Save (Ctrl+S), close the "
                 "spreadsheet, and submit the HIT.")
    merge3(row)
    style_cell(ws, row, 1, done_note, font=NORMAL_FONT, alignment=WRAP_TOP_LEFT)
    ws.row_dimensions[row].height = max(20, estimate_wrapped_lines(done_note, 116) * 16 + 4)
    row += 2

    # --- The loop at a glance (flowchart) ---------------------------------
    # A single picture of the whole operator loop with the per-color sub-steps,
    # so everything written above also lives as one diagram at the bottom of
    # the page. PNG (Excel/Sheets don't render SVG); source SVG lives beside it
    # in assets/ for regeneration.
    if has_loop_png:
        style_cell(ws, row, 1, "The loop at a glance", font=SECTION_FONT)
        row += 1
        img = XLImage(loop_png)
        target_w = 900
        img.height = round(target_w * img.height / img.width)
        img.width = target_w
        ws.add_image(img, f"A{row}")
        # Reserve vertical room so the image doesn't overlap the dev section.
        for r in range(row, row + round(img.height / 18) + 1):
            ws.row_dimensions[r].height = 18
        row += round(img.height / 18) + 2

    # --- Under the hood (dev only) ----------------------------------------
    # The VM-internals tour and the detected-features dump are debugging aids,
    # not operator instructions. The deliverable (`--hide-debug`) omits them.
    if not hide_debug:
        row += 1
        style_cell(ws, row, 1,
                   "Under the hood (debug — hidden in the --hide-debug deliverable)",
                   font=SECTION_FONT)
        row += 1
        paragraphs = [
            "You are the VM. Each step of a method's bytecode is a single instruction in plain English. "
            "Read it, do exactly what it says on the relevant sheet, and move to the next step.",
            "The shared register memory lives on the VMStack sheet (one big column of slots). The active "
            "frames live on the CallStack sheet — the row with the largest frame_id is the one currently running.",
            f"Each method has its own irep_<name> sheet (one per `def`). It is reused across every invocation; "
            f"recursion works because new frames sit on top of older ones in CallStack. Pre-allocated stack depth: {max_stack_depth}.",
            "Heap-y values (objects, ivars, classes, methods) live on ObjectHeap as one row per (obj_id, key) pair.",
            "Hidden _Registry maps frame ids to ireps and carries the lookup table the formulas use. Don't edit it by hand.",
            "The Reading order on each irep sheet: title → REGISTERS → POOL → SYMBOLS → CHILD IREPS → STEPS. "
            "When you SEND, you park your step number, jump to the callee's irep sheet, and start at step 0 (frame entry). When you RETURN, "
            "you copy the return value into R0, sync VMStack, pop the active frame from CallStack, and click the link to come back.",
        ]
        for p in paragraphs:
            merge3(row)
            style_cell(ws, row, 1, p, font=SMALL_FONT, alignment=WRAP_TOP_LEFT)
            ws.row_dimensions[row].height = max(18, estimate_wrapped_lines(p, 118) * 13 + 4)
            row += 1

        row += 1
        style_cell(ws, row, 1, "Detected program features", font=SECTION_FONT)
        row += 1
        flags = [
            ("uses_object_heap", scan.get("uses_object_heap")),
            ("uses_strings", scan.get("uses_strings")),
            ("uses_arrays", scan.get("uses_arrays")),
            ("uses_hashes", scan.get("uses_hashes")),
            ("max_nregs", scan.get("max_nregs")),
            ("total_ireps", scan.get("total_ireps")),
        ]
        for label, value in flags:
            style_cell(ws, row, 1, f"  {label}: {value}", font=SMALL_FONT)
            row += 1
    return ws


def build_done_sheet(wb, taken_names, uses_stdin=False, uses_extension=False,
                     segmented=False):
    """The end-of-program landing — the single STOP hub for every "save and
    leave" state. Unified to two outcomes, driven by one predicate:

      * In-between resume — the CLI wrote an answer back (after a stdin /
        extension / segment pause) and reopened the workbook here with the
        program unfinished (CallStack non-empty, nothing pending). The page
        shows nothing but a "→ Continue to the next step" button so the
        worker picks the program back up.
      * Every terminal state — program complete, a pause waiting on the CLI,
        or a fixed-size-segment fence — shows the same plain message:
        "You are done!" / "You can exit the spreadsheet." No per-state
        wording and no platform branching; the worker just leaves.

    Without stdin/extension/segmentation the workbook can never reach the
    in-between state, so we emit the flat static terminal message."""
    needs_pause = uses_stdin or uses_extension or segmented
    done_title = "You are done!"
    done_body = "You can exit the spreadsheet."
    ws = wb.create_sheet(title=safe_sheet_name("Done", taken_names))
    ws.sheet_view.showGridLines = False
    ws.column_dimensions["A"].width = 120

    # The in-between resume predicate: not paused, not fenced, stack still has
    # work. Only the features the program actually uses contribute a clause,
    # so a stdin-only program stays AND(Exit_code<>"stdin", COUNTA(...)>0).
    resume_clauses = []
    if uses_stdin:
        resume_clauses.append('Exit_code<>"stdin"')
    if uses_extension:
        resume_clauses.append('Exit_code<>"extension"')
    if segmented:
        resume_clauses.append("NOT(Segment_fires)")
    resume_clauses.append("COUNTA(CallStack_irep)>0")
    resume_pred = f'AND({", ".join(resume_clauses)})'

    title_font = Font(name="Arial", bold=True, size=54, color="2E7D32")

    ws.merge_cells("A2:A4")
    if needs_pause:
        # Terminal title everywhere except the resume state, which is blank —
        # there the worker only sees the Continue button below.
        style_cell(
            ws, 2, 1, f'=IF({resume_pred}, "", "{done_title}")',
            font=title_font, alignment=CENTER,
        )
    else:
        style_cell(ws, 2, 1, done_title, font=title_font, alignment=CENTER)
    for r in (2, 3, 4):
        ws.row_dimensions[r].height = 56

    ws.merge_cells("A6:A6")
    if needs_pause:
        style_cell(
            ws, 6, 1, f'=IF({resume_pred}, "", "{done_body}")',
            font=NORMAL_FONT, alignment=WRAP_CENTER,
        )
    else:
        style_cell(ws, 6, 1, done_body, font=NORMAL_FONT, alignment=WRAP_CENTER)
    ws.row_dimensions[6].height = 32

    # Continue button (row 8): only the in-between resume state shows it.
    # Every terminal state renders "" so the page is a clean dead-end and the
    # worker just exits the spreadsheet — no extra action, no off-taxonomy step.
    if needs_pause:
        style_cell(
            ws, 8, 1,
            f'=IF({resume_pred}, '
            'HYPERLINK("#Nav_back_active_frame", "→ Next step"), "")',
            font=BACK_BUTTON_FONT, alignment=CENTER,
        )
        ws.row_dimensions[8].height = 32

    return ws.title


def build_prep_sheet(wb, taken_names, segmented=False):
    """One shared sheet every freshly-pushed frame visits once before it
    runs. A recursive irep shares a single sheet across many live frames;
    its notes column can't track them, so on (re-)entry the stale notes of
    the prior activation must be cleared. Doing that on the irep sheet
    itself fights that sheet's own navigation (infinite loop); doing it
    here, off to the side, with a per-frame `ready` bit on CallStack, is
    linear and terminating: not ready → come here, clear notes, set ready,
    leave; ready → never come back for that frame."""
    title = safe_sheet_name("_prep", taken_names)
    ws = wb.create_sheet(title=title)
    ws.sheet_view.showGridLines = False
    ws.column_dimensions["A"].width = 96
    ws.column_dimensions["B"].width = 14
    ws.column_dimensions["C"].width = 22
    ws.column_dimensions["D"].width = 26
    # The Note column exists only for visual parity with every other sheet —
    # it is inert here. Prefill it so the user never treats it as a paste
    # target (this sheet's steps are executed directly, see the red banner).
    prep_note = "(DO NOT PASTE HERE)"

    active_irep = _active_frame_irep_expr()
    notes_range_expr = f"VLOOKUP({active_irep}, Registry_IREPs, 5, FALSE)"
    notes_indirect = f"INDIRECT({notes_range_expr})"
    notes_empty = (
        f'NOT(ISNUMBER(LOOKUP(2, 1/({notes_indirect}<>""), '
        f"ROW({notes_indirect}))))"
    )
    ready_set = f'{_active_frame_ready_expr()}<>""'
    # NextFrameId counter is monotonic. It must be strictly greater than
    # the largest live frame_id BEFORE the new frame starts running, so the
    # next SEND/EXEC inside this frame allocates a fresh id (avoids
    # env_<frame_id> collisions for closures — see commit b162e8e). We
    # used to advance the counter at the tail of every SEND/EXEC ritual,
    # but that step landed AFTER step 7 (parked_at_step cleared → new
    # frame active), so the "back to active frame" link rerouted the user
    # through this very _prep sheet and the increment was orphaned. Doing
    # it here, as a gating step that the user passes through exactly once
    # per new frame, closes the trap.
    next_fid_advanced = "CallStack_next_frame_id > MAX(CallStack_frame_id)"
    next_fid_target = "MAX(CallStack_frame_id) + 1"
    # Ready lives at column H after the SEND-column reorder (was G).
    active_ready_cell = (
        'INDIRECT("CallStack!H" & (MATCH(MAX(CallStack_frame_id), '
        "CallStack_frame_id, 0) + CallStack_first_data_row - 1))"
    )
    next_fid_cell = "CallStack_next_frame_id"

    define_workbook_name(wb, "Nav_prep_notes", notes_indirect)
    define_workbook_name(wb, "Nav_prep_ready", active_ready_cell)
    define_workbook_name(wb, "Nav_prep_next_fid", next_fid_cell)

    # Only ONE step is ever live: the first one whose work isn't already done.
    # Each step greys out unless it's the single live one; its link is gated so
    # only that row is clickable, enforcing order. With --segment-steps a
    # leading BANK step is inserted: on recursion re-entry it adds the stale
    # notes (about to be cleared) to Step_accumulator, keeping the segment step
    # count monotonic. `banked` (Step_accumulator moved off the SEND snapshot)
    # distinguishes the bank from the clear so each fires once, in order.
    dim_font = Font(name="Arial", size=11, color="A6A6A6")
    banked = "Step_accumulator <> Step_acc_snapshot"
    bank_active = f"AND(NOT({notes_empty}), NOT({banked}))"
    clear_active = (f"AND(NOT({notes_empty}), {banked})" if segmented
                    else f"NOT({notes_empty})")
    fid_active = f"AND({notes_empty}, NOT({next_fid_advanced}))"
    ready_active = f"AND({notes_empty}, {next_fid_advanced}, NOT({ready_set}))"
    go_active = f"AND({notes_empty}, {next_fid_advanced}, {ready_set})"

    specs = []
    n = 1
    if segmented:
        specs.append(dict(
            active=bank_active, fill=OP_WRITE_FILL, height=34,
            desc=(f'=IF({notes_empty},'
                  f'"{n}. This sheet has no other call\'s notes — continue ↓",'
                  f'"{n}. This sheet shows another call\'s notes — paste this into the Step counter (segment bookkeeping), then clear them below:")'),
            value=f'=IF({bank_active}, Step_accumulator + COUNTA(Nav_prep_notes), "")',
            link=f'=IF({bank_active}, HYPERLINK("#Step_accumulator", "→ Step counter cell"), "")',
        ))
        n += 1
    specs.append(dict(
        active=clear_active, fill=OP_DELETE_FILL, height=34,
        desc=(f'=IF({notes_empty},'
              f'"{n}. The sheet you are entering has no notes — continue ↓",'
              f'"{n}. Select the Notes column of " & {active_irep} & '
              f'" and press Delete (it shows another call\'s notes):")'),
        value="x",
        link=f'=IF({notes_empty}, "", HYPERLINK("#Nav_prep_notes", "→ select Notes to delete"))',
    ))
    n += 1
    specs.append(dict(
        active=fid_active, fill=OP_WRITE_FILL, height=34,
        desc=(f'=IF({next_fid_advanced},'
              f'"{n}. NextFrameId is already past this frame — continue ↓",'
              f'"{n}. NextFrameId needs to advance. Type this number into the NextFrameId cell at the top of CallStack: " & ('
              f"{next_fid_target}) & \" (don't paste the formula — type the literal number)\")"),
        value=f'=IF({fid_active}, {next_fid_target}, "")',
        link=f'=IF({fid_active}, HYPERLINK("#Nav_prep_next_fid", "→ NextFrameId counter"), "")',
    ))
    n += 1
    specs.append(dict(
        active=ready_active, fill=OP_WRITE_FILL, height=30,
        desc=(f'=IF({ready_set},'
              f'"{n}. This frame is already marked ready — continue ↓",'
              f'"{n}. Put a checkmark in the active (▶) frame\'s ready cell on CallStack:")'),
        value="✓",
        link=f'=IF({ready_active}, HYPERLINK("#Nav_prep_ready", "→ ready cell (▶)"), "")',
    ))
    n += 1
    specs.append(dict(
        active=go_active, fill=OP_NAV_FILL, height=24,
        desc=f"{n}. Done — go run the frame:",
        value="x",
        link=f'=IF({go_active}, HYPERLINK("#Nav_back_active_frame", "→ Next step"), "")',
    ))

    row = 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=4)
    style_cell(ws, row, 1, "Prep the sheet you're entering", font=TITLE_FONT)
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=4)
    style_cell(
        ws, row, 1,
        "THIS SHEET IS SPECIAL.\n"
        "You do not have to fill the note cell on this sheet. Execute the "
        "step that isn't greyed out.",
        font=Font(name="Arial", bold=True, size=14, color="FFFFFF"),
        fill=PatternFill(start_color="C00000", end_color="C00000",
                         fill_type="solid"),
        alignment=WRAP_CENTER, border=THIN_BORDER,
    )
    ws.row_dimensions[row].height = 50
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=4)
    style_cell(
        ws, row, 1,
        "You're entering a frame for the first time. If this method is "
        "already running further up the stack (recursion), its sheet still "
        "shows that other call's notes — clear them, mark this frame ready, "
        "then go run it. Do these in order.",
        font=ITALIC_FONT, alignment=WRAP_TOP_LEFT,
    )
    ws.row_dimensions[row].height = 44
    row += 1
    ws.merge_cells(start_row=row, start_column=1, end_row=row, end_column=4)
    style_cell(
        ws, row, 1,
        f'=HYPERLINK("{TUTORIAL_LINKS["prep"]}", '
        '"▶  Watch this first — how to prep a sheet")',
        font=VIDEO_CTA_FONT, fill=VIDEO_CTA_FILL,
        border=THIN_BORDER, alignment=CENTER,
    )
    ws.row_dimensions[row].height = 38
    row += 1
    write_table_header(ws, row, ["Step", "Value", "Note", "Link"])
    row += 1

    landing_row = row
    for spec in specs:
        style_cell(ws, row, 1, spec["desc"], font=NORMAL_FONT, fill=spec["fill"],
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 2, spec["value"], font=NORMAL_FONT, fill=spec["fill"],
                   border=THIN_BORDER, alignment=CENTER)
        style_cell(ws, row, 3, prep_note, font=ITALIC_FONT, fill=spec["fill"],
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        style_cell(ws, row, 4, spec["link"], font=NORMAL_FONT, fill=spec["fill"],
                   border=THIN_BORDER, alignment=WRAP_TOP_LEFT)
        ws.conditional_formatting.add(
            f"A{row}:D{row}",
            FormulaRule(formula=[f"NOT({spec['active']})"], fill=GREY,
                        font=dim_font, stopIfTrue=True),
        )
        ws.row_dimensions[row].height = spec["height"]
        row += 1

    prep_q = quote_sheet(title)
    # Land on the value cell (col B) of whichever step is live — the "→ Next
    # step" link drops the user straight on the one executable row. Same active
    # partition as the grey-out, so exactly one branch ever matches.
    landing = f"{prep_q}!$B${landing_row + len(specs) - 1}"
    for i in reversed(range(len(specs) - 1)):
        landing = (f"IF({specs[i]['active']}, {prep_q}!$B${landing_row + i}, "
                   f"{landing})")
    define_workbook_name(wb, "Nav_prep_landing", landing)
    return {"sheet_name": title, "landing_row": landing_row}


def main():
    data = json.load(sys.stdin)
    output_path = data["output_path"]
    show_raw_ops = bool(data.get("show_raw_ops", True))
    hide_debug = bool(data.get("hide_debug", False))
    max_stack_depth = int(data.get("max_stack_depth", 8))
    object_heap_size = int(data.get("object_heap_size", 500))
    # Fixed-size segments: fence the walkthrough every `segment_steps` advances
    # of the work odometer (CallStack_next_frame_id). 0 disables segmentation.
    segment_steps = int(data.get("segment_steps", 0) or 0)
    scan = data.get("scan") or {}
    max_nregs = int(scan.get("max_nregs") or 1)
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)

    wb = Workbook()
    wb.remove(wb.active)
    taken_names = set()

    build_overview_sheet(wb, taken_names, scan, max_stack_depth, hide_debug=hide_debug)

    vmstack_meta = build_vmstack_sheet(wb, taken_names, max_stack_depth, max_nregs)

    irep_sheet_map = {}
    preview_taken = set(taken_names)
    for frame in data["frames"]:
        proposed = safe_sheet_name(f"irep_{frame['name']}", preview_taken)
        irep_sheet_map[frame["name"]] = proposed

    irep_meta_list = []
    for frame in data["frames"]:
        meta = build_irep_sheet(wb, frame, taken_names, show_raw_ops, irep_sheet_map,
                                hide_debug=hide_debug)
        irep_meta_list.append(meta)

    callstack_meta = build_callstack_sheet(wb, taken_names, max_stack_depth)
    registry_meta = build_registry_sheet(wb, taken_names, max_stack_depth, irep_meta_list)

    uses_heap = bool(scan.get("uses_object_heap")) or bool(data.get("object_heap_used"))
    object_heap_meta = None
    if uses_heap:
        object_heap_meta = build_object_heap_sheet(
            wb, taken_names, data.get("builtin_heap_seed"),
            blank_rows=object_heap_size)

    has_symbols = any(frame.get("symbols") for frame in data["frames"])
    if has_symbols:
        build_symbol_pool_sheet(wb, taken_names, data["frames"])

    uses_stdin = bool(scan.get("uses_stdin"))
    uses_extension = bool(scan.get("uses_extension"))
    stdout_meta = build_stdout_sheet(
        wb, taken_names, data.get("inputs") or [])
    stdin_meta = build_stdin_sheet(wb, taken_names) if uses_stdin else None
    extension_meta = build_extension_sheet(wb, taken_names) if uses_extension else None
    # The Done sheet doubles as the landing page for every pause (stdin /
    # extension / segment) — its title/body/Continue cells flip via formulas
    # reading Exit_code, Segment_fires and the CallStack. Nav_paused therefore
    # aliases to the same sheet; the back-button's pause branches land on
    # Done's terminal message, and the in-between (post-CLI-write) state shows
    # the Continue button there for the human to pick the program back up.
    done_sheet_name = build_done_sheet(
        wb, taken_names, uses_stdin=uses_stdin, uses_extension=uses_extension,
        segmented=(segment_steps > 0))
    if uses_extension:
        build_crash_sheet(wb, taken_names)
    build_prep_sheet(wb, taken_names, segment_steps > 0)

    define_workbook_named_ranges(wb, vmstack_meta, callstack_meta, registry_meta, object_heap_meta, stdout_meta, stdin_meta, extension_meta)
    define_irep_editable_names(wb, irep_meta_list)
    define_irep_nav_names(wb, irep_meta_list)
    define_nav_back_active_frame(wb)
    define_nav_done(wb, done_sheet_name)
    define_nav_paused(wb, done_sheet_name)
    define_segment_fence(wb, callstack_meta, registry_meta, done_sheet_name, segment_steps)
    define_callstack_row_nav_names(wb, callstack_meta)
    wire_irep_formulas(wb, irep_meta_list)
    wire_vmstack_formulas(wb, vmstack_meta)
    wire_callstack_formulas(wb, callstack_meta)

    if data.get("keep_values"):
        restore_user_values(wb, output_path, irep_meta_list)

    wb.save(output_path)


def restore_user_values(wb, source_path, irep_meta_list):
    if not os.path.exists(source_path):
        return
    try:
        from openpyxl import load_workbook
        src = load_workbook(source_path, data_only=False)
    except Exception as exc:
        sys.stderr.write(f"keep_values: could not read {source_path}: {exc}\n")
        return

    targets = [
        ("VMStack",    [(5, 200, [3])]),
        # ObjectHeap col D (class) auto-fills via VLOOKUP from earlier
        # rows of the same obj_id, but the FIRST row of each obj_id
        # needs the human-typed literal ("Proc", "Class", ...) to seed
        # the cascade. Without restoring col 4, the literal is wiped on
        # regen and every D cell of that obj_id falls back to "".
        ("ObjectHeap", [(5, 100, [1, 2, 3, 4])]),
        # CallStack col H (proc_id) is user-typed in the SEND ritual —
        # restore it so a closure-using program survives --keep-values.
        ("CallStack",  [(5, 100, [2, 3, 4, 5, 6, 7, 8])]),
        # stdout sheet — user-typed `puts` output in column A.
        ("stdout",     [(4, 400, [1])]),
        # stdin sheet — user-typed `gets` input in column A. Only present
        # when the program calls `gets`; restore_user_values silently skips
        # sheets that don't exist in either source or destination workbook.
        ("stdin",      [(4, 400, [1])]),
    ]
    for meta in irep_meta_list:
        ranges = []
        register_rows = meta.get("register_rows") or []
        if register_rows:
            ranges.append((register_rows[0], register_rows[-1], [REGISTER_EDITABLE_COL]))
        steps_first = meta.get("steps_first_row")
        steps_last = meta.get("steps_last_row")
        notes_col = meta.get("notes_col")
        if steps_first and steps_last and notes_col:
            ranges.append((steps_first, steps_last, [notes_col]))
        if ranges:
            targets.append((meta["sheet_name"], ranges))

    dst_titles = {ws.title for ws in wb.worksheets}
    for sheet_name, ranges in targets:
        if sheet_name not in src.sheetnames or sheet_name not in dst_titles:
            continue
        src_ws = src[sheet_name]
        dst_ws = wb[sheet_name]
        for min_row, max_row, cols in ranges:
            for r in range(min_row, max_row + 1):
                if r > src_ws.max_row:
                    break
                for c in cols:
                    val = src_ws.cell(row=r, column=c).value
                    if val is None:
                        continue
                    # Restore whatever the user put here, formula or literal.
                    # The targets list above already restricts us to ranges
                    # the generator leaves empty for the user to fill in
                    # (yellow editable cells, Notes column, ObjectHeap rows,
                    # CallStack rows, etc.), so a previous formula-skip
                    # check was wrong: it dropped formulas the user *typed*
                    # into editable cells (e.g., "=Editable_R3" pasted into
                    # an ObjectHeap key cell, or '="kwargs_" & MAX(...)'
                    # entered into a register).
                    dst_ws.cell(row=r, column=c, value=val)


if __name__ == "__main__":
    main()
