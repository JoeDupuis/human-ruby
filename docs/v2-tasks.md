# human-ruby — v2 implementation plan

> Companion to `docs/v2-architecture.md`. Read that first.
>
> Each phase below is a discrete, completable chunk. Phases are
> ordered by dependency. Within a phase, tasks can mostly be done in
> parallel — exceptions are noted.
>
> **Working agreements (carried over from `tmp/plan.md`):**
> - Don't add a co-author or sign commits.
> - `git add` and `git commit` in separate Bash calls.
> - Commits should be small and family-sized.
> - After each non-trivial change, run the existing test suite:
>   `ruby -Ilib -Itest test/test_bytecode_parser.rb`,
>   `ruby -Ilib -Itest test/test_cli.rb`,
>   `ruby -Ilib -Itest test/test_opcodes.rb`. Don't break green.

## Phase 0 — preparation

Goal: make sure the new design is testable end-to-end with a small
program before changing the generator pipeline.

### Task 0.1 — Pick the canonical demo program

Goal: one small Ruby program that exercises the parts the talk needs.
Should include a class with one ivar, one method that uses it, one
recursive method (for testing frame reuse), and a top-level call.

Example shape:

```ruby
class Counter
  def initialize(start)
    @count = start
  end

  def bump
    @count = @count + 1
    @count
  end
end

def repeat(n, c)
  return if n <= 0
  c.bump
  repeat(n - 1, c)
end

c = Counter.new(0)
repeat(3, c)
puts c.bump
```

Save as `examples/talk_demo.rb`. Add to `examples/` (currently empty).

### Task 0.2 — Snapshot the existing xlsx output

Run the current generator against `examples/talk_demo.rb` and commit
the output as `docs/v1_baseline.xlsx`. This is the "before" snapshot
to compare against during the v2 build. (Path is `docs/` rather than
`tmp/` because `tmp/` is gitignored.)

### Task 0.3 — Add an integration test harness

Create `test/test_e2e.rb` that runs the CLI against `examples/talk_demo.rb`
and asserts the .xlsx exists and contains expected sheet names.

Goal: a single test target that fails-loudly when v2 changes break
the pipeline. Will start failing as soon as we rename sheets in v2;
that's expected, the test will be updated as we go.

## Phase 1 — sheet structure scaffolding (no formulas)

Goal: emit all the new sheets in static form. No live formulas yet.
The generator outputs the right shape; nothing automatically
recalculates. This phase is about getting layout right.

### Task 1.1 — VmGenerator: scan program for ivars, classes, max nregs

Add a `HeapScanner` module (or extend VmGenerator) that walks every
irep's instructions and collects:

- `ivar_names: Set[Symbol]` — every `:@foo` symbol referenced by
  GETIV/SETIV.
- `class_names: Array[String]` — every class defined via CLASS opcode.
- `max_nregs: Integer` — `irep.nregs` max across all ireps.
- `total_ireps: Integer` — for pre-allocating frame slots.
- `uses_object_heap: bool` — already exists, generalize to
  "any class/instance/ivar operation."
- `uses_strings: bool`, `uses_arrays: bool`, `uses_hashes: bool` —
  for conditional sheet emission later.

Output shape: extend `VmGenerator#generate_data` return hash with
a top-level `:scan` key containing these.

**Tests**: `test/test_vm_generator_scan.rb` — assert scanning a small
program returns the expected sets.

### Task 1.2 — Python: rewrite spreadsheet_generator.py shape

The Python script's input is the JSON payload from SpreadsheetBridge.
Update both ends to the new shape:

```ruby
# in spreadsheet_bridge.rb
payload = {
  output_path: ...,
  frames: data[:frames],          # was: same
  scan: data[:scan],              # NEW: ivars, classes, max_nregs, etc.
  inputs: ...,
  show_raw_ops: ...,
}
```

Update `spreadsheet_generator.py` to read `scan` and emit the new
sheets — but for now, **emit them empty** (placeholder rows, no
formulas). Just get the shape right.

Sheets to emit:
- `VMStack` with columns `addr | label | Editable | Returning`,
  pre-allocated `MAX_STACK_DEPTH * MAX_NREGS_PER_FRAME` rows.
- `CallStack` with columns described in v2-architecture.md.
  Pre-populate one row for the toplevel `main` frame.
- `_Registry` (hidden — set `ws.sheet_state = "hidden"` in openpyxl)
  with frame slots 0..MAX-1.
- `ObjectHeap` with columns `obj_id | class | key | value | cell_ref`,
  pre-populated with one row for `obj_0` (the toplevel `main`).
- `SymbolPool` from union of all ireps' `:symbols`.
- `stdout` (already exists; keep).
- One `irep_<name>` per irep — the existing per-frame sheets, but
  rename the title from "Frame: <name>" to "irep_<name>" and adjust
  the Registers section to have columns `Reg | Address | Initial | Editable`.

**Tests**: integration test `test/test_e2e.rb` should pass against
the new shape. Update its assertions.

### Task 1.3 — Add CLI flag --max-stack-depth

```
--max-stack-depth N    Pre-allocate VMStack and frame slots for up
                       to N nested calls. Default: 8.
```

Threaded through `BytecodeParser → SpreadsheetBridge → JSON → Python`.

### Task 1.4 — Phase 1 acceptance test

Run `bin/human-ruby compile examples/talk_demo.rb -o /tmp/v2.xlsx`,
open in Excel, confirm:

- All v2 sheets are present.
- ObjectHeap has rows for the classes defined in the program (Counter,
  Class object for Counter).
- VMStack has the right number of empty slots.
- `_Registry` is hidden (or present-but-hidden, depending on
  openpyxl version behavior — verify).
- The irep recipe sheets have the four-column register table.

No formulas yet. Cells are empty where the human would fill in.

Commit at end of Phase 1.

## Phase 2 — wire formulas

Goal: the live formula plumbing that makes the design work. By end of
this phase, opening the .xlsx and editing irep.Editable should make
VMStack.Returning auto-update; pushing/popping CallStack rows should
make irep.Initial / Address / VMStack.label auto-update.

Each task in this phase modifies `spreadsheet_generator.py` to emit
specific formulas. Each can be developed and verified independently.

### Task 2.1 — VMStack `label` column formula

Formula: for each VMStack row at address `addr`, walk CallStack to
find which frame this slot belongs to and what register it is.

```excel
=IFERROR(
  LET(
    base, INDEX(CallStack!base_offset, MATCH(MAX(CallStack!frame_id), CallStack!frame_id, 0)),
    nregs, VLOOKUP(<frame's irep>, _Registry!nregs_table, 2, FALSE),
    IF(AND(addr >= base, addr < base + nregs*8),
       <frame's irep> & "." & "R" & (addr - base) / 8,
       "")),
  "")
```

(In practice, simpler to compute via helper columns or array
formulas. Implementer's call. Goal: each row's label cell reads
"fact_2.R1" or empty.)

**Verify**: edit a CallStack row's `base_offset`, watch labels
re-key. Push a row, watch the affected slot's label re-derive.

### Task 2.2 — VMStack `Returning` column formula

For each VMStack row: if the slot is in the active frame's range,
pull from the irep recipe sheet's Editable column at the right
register index. Else mirror the Editable column.

```excel
=IF(<slot in active frame's range>,
    INDIRECT("'irep_" & <active_irep> & "'!Editable_R" & (<addr> - <active_base>)/8),
    Editable_at_this_row)
```

Use named ranges for clarity. Define `Editable_R0`..`Editable_RN` on
each irep recipe sheet (see Task 2.5).

**Verify**: edit a cell on `irep_fact.Editable[R2]`, see
`VMStack.Returning` at the corresponding slot update live.

### Task 2.3 — irep recipe sheet `Address` column formula

For each register row R`k` on `irep_<name>`:

```excel
=<active_base_for_this_irep> + k * 8
```

Where `active_base_for_this_irep` is:

```excel
=INDEX(CallStack!base_offset, MATCH("<this_irep_name>", CallStack!irep, 0))
```

(MATCH with type=0 returns first match → topmost CallStack row with
this irep → the currently-running invocation.)

Display as hex if you want the atmosphere: wrap in
`="0x" & DEC2HEX(<formula>, 4)`.

**Verify**: push a CallStack row that uses this irep, confirm address
column updates to the new base.

### Task 2.4 — irep recipe sheet `Initial` column formula

```excel
=INDEX(VMStack!Editable, MATCH(<address from Task 2.3>, VMStack!addr, 0))
```

Or simpler if VMStack rows are 1:1 with addresses: `=VMStack!C<row>`
where row is computed from the address.

**Verify**: edit `VMStack.Editable` at slot `0x18`, see Initial[R0] on
`irep_fact` update (when `irep_fact` is the active frame's irep).

### Task 2.5 — Define named ranges on each irep recipe sheet

`Editable_R0..Editable_R<nregs-1>` as workbook-scoped named ranges
pointing at the corresponding cells. Used by Task 2.2's formula.

(In openpyxl: `wb.defined_names.append(...)`.)

### Task 2.6 — ObjectHeap lookup formulas

`cell_ref` column on each row: `=ADDRESS(ROW(), 4, 4, TRUE, "ObjectHeap")`
(or whatever column number the `value` column is). Resolves to e.g.
"ObjectHeap!D8" — paired with obj_id and key, the human can confirm
they're at the right cell.

### Task 2.7 — CallStack `resume_link` column formula

```excel
=IFERROR(
  HYPERLINK("#'irep_" & irep & "'!" & ADDRESS(<row of parked step>, <col of step>),
            "→ go to step " & parked_at_step),
  "")
```

Where `<row of parked step>` is computed from `parked_at_step` and
the irep recipe sheet's known row offsets for the steps section.
This is statically known per irep; the generator writes the formula
with the right offsets baked in.

**Verify**: park a frame, click resume_link, lands on the right step.

### Task 2.8 — Phase 2 acceptance test

With the formulas in place, manually drive a small SEND/RETURN by:

1. Open the v2 xlsx for `examples/talk_demo.rb`.
2. Add a row to CallStack representing a hypothetical `Counter#bump`
   call.
3. Confirm `irep_bump`'s Address and Initial columns update.
4. Confirm VMStack labels rekey.
5. Edit `irep_bump.Editable[R2]`, confirm VMStack.Returning slot
   for that register updates live.
6. Remove the CallStack row, confirm everything reverts.

This is a formula-only smoke test; no opcode renderer changes yet.

Commit at end of Phase 2.

## Phase 3 — opcode renderer changes

Goal: update each opcode renderer family to emit instructions that
work with the new sheet structure. Most opcodes are no-change. Focus
work on SEND, RETURN, GETIV, SETIV, and class/method definition.

### Task 3.1 — Pass extra context into `Opcode#render`

The base class's `render(inst)` needs more than just the instruction
to emit formula-driven cell coords. Pass through:

- `irep_name` (this opcode's containing irep)
- `frame_nregs`, `frame_local_vars`
- `scan_data` (program-wide ivars, classes, etc.)
- `step_index` (so SEND knows what its step number is, for parking)

Refactor: change `Opcodes::Opcode#initialize(inst)` to
`#initialize(inst, context)` where `context` is a hash with the above.
Update VmGenerator to pass it. Update existing tests accordingly.

### Task 3.2 — SEND family multi-step ritual

Update `lib/opcodes/send.rb`, `sendb.rb`, `ssend.rb`, `ssendb.rb`,
`super.rb`. Each one's `render` returns a multi-line numbered string
matching the SEND ritual in v2-architecture.md.

Static resolution: when the receiver's class is known (e.g. the
receiver is `self`, or the call comes immediately after `Class.new`
returning to a known register), pre-resolve the irep name. Otherwise
emit the "look up at runtime" sub-steps.

For `Class#new` calls specifically: emit the short-circuit allocation
ritual rather than chasing into mruby's built-in `:new`. Detect by
checking the receiver register's last assigning op.

**Tests**: `test/test_opcode_send.rb` — assert renders for a few
shapes (static dispatch, dynamic dispatch, super).

### Task 3.3 — RETURN family multi-step ritual

Update `lib/opcodes/return.rb`, `return_blk.rb`, `break.rb`, `retnil.rb`,
`retself.rb`, `rettrue.rb`, `retfalse.rb`. Each emits the RETURN ritual
with the right return value (R[a] / nil / self / true / false).

### Task 3.4 — GETIV / SETIV with formula coordinates

Update `lib/opcodes/getiv.rb`, `setiv.rb`. The render must emit:

- A formula that resolves to the cell coordinate on ObjectHeap.
- The actual lookup formula for the value (for GETIV, the human
  reads the value cell directly; for SETIV, the human navigates to
  the cell and types).

The formula is generated as text by the renderer (as Excel formula
strings). The Python generator writes them into the description cell
with appropriate flagging so they're treated as live formulas.

**Tests**: assert renders contain the right formula structure for a
few example ivar names.

### Task 3.5 — Class/method definition opcodes

Update `lib/opcodes/{class,module,method,tdef,sdef,oclass,exec}.rb`
to emit ObjectHeap-row-append rituals as described in v2-architecture.md.

`OCLASS` (toplevel main allocation) is special — only fires once at
program start. Its ritual is "ObjectHeap already has obj_0; nothing
to do here" — or, if it's the first time the human is seeing it,
"confirm obj_0 row exists in ObjectHeap with role = main."

### Task 3.6 — Update unchanged renderers' references

Some renderers reference "Object Heap" or "Things & Properties" in
their description text. Sweep for stale terminology, update to match
v2 sheet names. Files to grep: any opcode file with `description "...Object Heap..."`.

### Task 3.7 — Phase 3 acceptance test

Re-run `bin/human-ruby compile examples/talk_demo.rb`, open the
.xlsx, manually walk through the program by following the
instructions. Assert:

- Every step is followable without consulting external documentation.
- SEND rituals correctly push CallStack rows and switch sheets.
- RETURN rituals correctly write return values into VMStack and pop.
- GETIV/SETIV cell coordinates resolve to the right ObjectHeap cells.

Document any friction or ambiguity in `tmp/v2_friction.md`. Address
the worst items in Phase 4.

Commit at end of Phase 3.

## Phase 4 — polish + nice-to-haves

These are independent tasks, parallelizable, none blocks the others.

### Task 4.1 — Conditional sheet emission

Skip ObjectHeap if the program has no GETIV/SETIV/CLASS/MODULE.
Skip Strings/Arrays/Hashes sheets if not used.

### Task 4.2 — Strings, Arrays, Hashes sheets

Emit per-type sheets when those opcodes appear. Layout per
v2-architecture.md.

### Task 4.3 — Closures (GETUPVAR / SETUPVAR / BLOCK / LAMBDA)

Add the env-walk ritual described in v2-architecture.md. Test with
a small `[1,2,3].each { |x| ... }` example.

### Task 4.4 — Exceptions (RAISE / RESCUE / RAISEIF)

Walk-up-CallStack ritual that finds a matching catch handler. Test
with a small `begin...rescue...end` example.

### Task 4.5 — Hyperlink polish

Every cross-sheet reference in instruction text should be a clickable
hyperlink. Sweep.

### Task 4.6 — Frame slot reuse

Currently frame IDs are pre-allocated and never reused. For very
deep recursion, that's wasteful. Implement frame ID reuse:
returning a frame frees its slot for the next allocation.

### Task 4.7 — Documentation pass

Update `CLAUDE.md` with v2 references. Update or remove
`tmp/plan.md` (it's the v1 plan, mostly executed). Add a top-level
`README.md` for the repo if not present.

### Task 4.8 — Demo recording

Walk through `examples/talk_demo.rb` manually. Record the screen.
Annotate any further friction. This is talk-prep material.

## Out of scope (explicitly)

- Multiple ractors / fibers.
- mrbgems integration / C extensions.
- A web-based demo (Excel/Sheets only).
- Apps Script / VBA macros for automatic syncing.
- Live editing during the talk demo (assume a paper or pre-recorded
  walk-through is the on-stage artifact; the .xlsx is take-home).

## How to use this plan

1. Each agent picks one **task** at a time.
2. Don't blur task boundaries. If you find work that belongs to a
   later task, leave a TODO and move on.
3. Update task statuses in your local tracker (or this file) as you
   go.
4. Commit per task or per closely-related task pair.
5. Reread `docs/v2-architecture.md` whenever in doubt about a design
   decision. If the architecture doc is wrong, fix it; don't drift.

## Quick reference: which file changes for which thing

| Want to change | Files |
|---|---|
| Sheet shape / layout | `lib/spreadsheet_generator.py`, `lib/spreadsheet_bridge.rb` |
| Adding a new sheet | `lib/spreadsheet_generator.py` (add a `build_*_sheet` function) |
| What data is collected from ireps | `lib/vm_generator.rb`, `lib/bytecode_parser.rb` |
| One opcode's rendered text | `lib/opcodes/<opname>.rb` |
| Shared opcode helpers | `lib/opcodes/base.rb` |
| CLI flags | `bin/human-ruby` |
| Tests | `test/*.rb`, mostly `test/test_opcodes.rb` per opcode family |
