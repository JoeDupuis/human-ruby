# human-ruby — v2 architecture (VM-stack-faithful)

> Status: design complete, implementation pending.
> Supersedes: `tmp/plan.md` (which covered the v1 opcode-class migration, mostly done).
> Companion: `docs/v2-tasks.md` (phased implementation plan).

## Why this redesign

The current generator emits one worksheet per `mrb_irep`. That conflates two
distinct concepts:

- **`mrb_irep`** — the static recipe (compiled bytecode + locals + pool + symbols). One per `def`.
- **`mrb_callinfo`** — the live frame on the call stack. One per *invocation*.

A program like:

```ruby
def fact(n); n <= 1 ? 1 : n * fact(n - 1); end
fact(3)
```

has **one** `fact` irep but **three** simultaneous `fact` callinfos at peak.
The current "one sheet per irep" model can't represent recursion.

v2 separates the two. Recipe sheets are reused across invocations. The
register state for each live frame lives in a single shared `VMStack` sheet
(matching mruby's `mrb->c->stbase[]`). A `CallStack` sheet drives which
frame's slice is currently active.

## High-level model

```
    Recipe sheets (one per irep, shared across invocations)
             │  bytecode + step descriptions + Initial/Editable register columns
             │
             ▼  (Initial column pulls VMStack values for the active frame)
    VMStack sheet (one long column of register slots, source of truth)
             │  Editable column = synced state. Returning column = formula preview.
             │
             ▼  (formulas key off CallStack's top row to know which frame is active)
    CallStack sheet (frames in flight, with parked PC and base offsets)
             │
             ▼
    _Registry sheet (hidden helper: ID → sheet name, etc.)

    Object Heap sheet (one row per (object_id, ivar_key) pair)
    Symbol Pool sheet (read-only, generated from program)
    Output sheet (`stdout`)
```

## Sheets inventory

| Sheet | Visibility | Editable? | Purpose |
|---|---|---|---|
| `VMStack` | Visible | **Yes** (Editable col) | Register memory. Source of truth. |
| `irep_<name>` (one per irep) | Visible | **Yes** (Editable col) | Bytecode recipe + per-frame working surface |
| `CallStack` | Visible | **Yes** (push/pop rows) | Active frames + parked state |
| `_Registry` | **Hidden** | No (formulas / static) | Helper lookups |
| `ObjectHeap` | Visible | **Yes** (cells filled by GETIV/SETIV ritual) | One row per (object, ivar) |
| `SymbolPool` | Visible | No | Read-only symbol table |
| `stdout` | Visible | **Yes** (write-only) | Program output |

## Naming + ID conventions

- **Frame IDs**: integers `0, 1, 2, …`. Never reused within a run. The
  generator pre-allocates N frame IDs per irep for max stack depth.
- **Object IDs**: strings `obj_0, obj_1, obj_2, …`. The literal `main`
  is `obj_0` by convention (toplevel singleton). New IDs allocated by
  `OP_OCLASS` / `OP_CLASS` / `Class#new` instructions reading a
  monotonic `next_obj_id` cell.
- **Register names in instruction text**: always `R0..Rn` relative to
  the active frame. The translation to absolute VMStack address is
  done by formulas — instruction text never bakes in absolute slots.
- **Slot addresses in VMStack**: `0x0000, 0x0008, 0x0010, …` (8 bytes
  each, displayed as hex for atmosphere). Internally just row numbers.
- **Cell coordinates in instruction text**: when an instruction needs
  to direct the human to a specific cell on another sheet (Object
  Heap, VMStack), use either a formula-driven hyperlink or a
  formula-resolved coordinate string. Never a hard-coded `C5`.

## VMStack sheet — detailed spec

### Purpose

The single source of truth for register data across all live frames.
Equivalent to mruby's `mrb->c->stbase[]` array.

### Columns

```
| addr     | label         | Editable | Returning |
|----------|---------------|----------|-----------|
| 0x0000   | (formula)     | (cell)   | (formula) |
| 0x0008   | (formula)     | (cell)   | (formula) |
| 0x0010   | (formula)     | (cell)   | (formula) |
| ...      | ...           | ...      | ...       |
```

Pre-allocate enough rows for `MAX_STACK_DEPTH * MAX_NREGS_PER_FRAME`
slots. Reasonable defaults: 8 frames × 16 regs = 128 slots. CLI flag
`--max-stack-depth N` to override.

### Column semantics

- **`addr`** — static, just `0x` + (row_index * 8) in hex. Decorative;
  reinforces the "this is memory" framing.
- **`label`** — formula-driven. For each row, computes "which frame's
  R# is this slot?" by walking the CallStack sheet. The slot at row
  `i` (= address `i * 8`) belongs to the frame whose `base_offset` is
  the largest value `≤ i` — and the register index within that frame
  is `i - base_offset`. Display as e.g. `fact_2.R1`.
- **`Editable`** — plain editable cell. **The source of truth.** Only
  changes when the human deliberately syncs from `Returning` (at
  SEND/RETURN) or types a value here directly during a SEND/RETURN
  ritual step.
- **`Returning`** — formula-driven, **live preview**. For each row, if
  the slot is in the active frame's range (= top of CallStack), pulls
  from that frame's `irep_<name>.Editable[register_at_this_offset]`.
  Otherwise mirrors `VMStack.Editable` (so paste-back is idempotent
  for non-active rows).

### Formulas (Excel/Sheets, illustrative)

Active frame's base offset (used by `label` and `Returning` formulas):

```
=INDEX(CallStack!base_offset_col,
       MATCH(MAX_FRAME_ID, CallStack!frame_id_col, 0))
```

`Returning` for a given row `i`:

```
= IF(AND(i*8 >= active_base, i*8 < active_base + active_nregs*8),
     INDIRECT("irep_" & active_irep_name & "!Editable_R" & ((i*8 - active_base)/8)),
     Editable_at_row_i)
```

(In real Excel formulas, the active_base/nregs/irep_name are themselves
formulas reading from CallStack. Implementer can use named ranges to
keep these compact.)

### Sync rule

`VMStack.Editable` is only modified at two moments:

1. The **SEND ritual** explicitly tells the human to copy `Returning`
   column → `Editable` column (full-column paste, in-sheet).
2. The **RETURN ritual** explicitly writes the return value into one
   specific cell of `Editable` (caller_base + return_into_reg).

At all other times `Editable` is read-only-by-discipline (humans don't
edit it directly).

## irep recipe sheet — detailed spec

### Purpose

The bytecode recipe for one irep. Reused across every invocation of
that irep. Provides the human a working surface for the *currently
active* frame using this irep.

There is exactly one of these sheets per irep in the program.

### Sections

```
| Section          | Notes                                                  |
|------------------|--------------------------------------------------------|
| Header           | Frame name (e.g. "fact"), nregs, nlocals               |
| Registers table  | Reg | Address | Initial | Editable                  |
| Pool             | L[N] → literal value                                   |
| Symbols          | S[N] → symbol name                                     |
| Children         | I[N] → child irep name (for METHOD/EXEC operands)      |
| Steps            | # | Addr | Op | Description (multi-line for SEND/RETURN) |
| Notes            | Any per-irep aux info                                  |
```

### Registers table — detailed

This is the "active frame view" for whichever invocation is currently
running this irep. Columns:

```
| Reg | Address      | Initial      | Editable           |
|-----|--------------|--------------|--------------------|
| R0  | (formula)    | (formula)    | (cell, editable)   |
| R1  | (formula)    | (formula)    | (cell, editable)   |
| ... | ...          | ...          | ...                |
```

- **`Reg`**: literal `R0`, `R1`, …, `R(nregs-1)`.
- **`Address`**: formula. For row representing R`k`, computes
  `active_base_offset + k*8`. The active base is the topmost
  CallStack row whose `irep_name` matches this sheet's irep.
- **`Initial`**: formula. Pulls `VMStack.Editable` at the address.
  Read-only snapshot of "what was in this slot when the frame became
  active" — but auto-updates if the call stack changes.
- **`Editable`**: plain editable cell. The human's working scratch
  for the active frame.

### Active frame lookup formula

Used by Address and Initial columns:

```
active_base_for_this_irep =
  INDEX(CallStack!base_offset_col,
        MATCH(THIS_IREP_NAME, CallStack!irep_col, 0))
```

`MATCH` with the third arg `0` returns the *first* matching row — and
since `CallStack` is sorted with the topmost frame first, the first
match is always the currently-running invocation. That's the trick
that makes recursion work: when fact calls fact, the new fact frame
sits at the top of CallStack, and `MATCH` finds it before the older
fact frames below.

### Steps section

Each step has columns: `# | Addr | Op (signature) | Description`.

For most opcodes, `Description` is a single sentence (today's behavior).

For **SEND** and **RETURN** (and their variants), `Description` becomes
a numbered multi-line ritual — see "Lifecycle rituals" below.

For **GETIV** / **SETIV**, `Description` includes a formula-resolved
hyperlink or cell coordinate. See "Opcode renderer changes" below.

## CallStack sheet — detailed spec

### Purpose

The active frames, in order. Top row = currently running. All other
rows = parked. Equivalent to mruby's `mrb->c->cibase[]` array.

### Columns

```
| frame_id | irep   | base_offset | parked_at_step | return_into_reg | resume_link |
|----------|--------|-------------|----------------|-----------------|-------------|
| 2        | fact   | 0x28        | (running)      |                 |             |
| 1        | fact   | 0x18        | 6              | R2              | (hyperlink) |
| 0        | main   | 0x00        | 3              | R1              | (hyperlink) |
```

- **`frame_id`**: integer, unique per run. Used to look up sheet name
  via `_Registry`.
- **`irep`**: string, the irep recipe name (e.g. `fact`, `main`).
  This is what the recipe-sheet formulas key off.
- **`base_offset`**: integer (or hex), the slot address where this
  frame's R0 lives in VMStack.
- **`parked_at_step`**: the step number this frame is paused at.
  Empty for the top (currently running) row.
- **`return_into_reg`**: which register of THIS frame the return
  value should be written into when the child returns. Only set on
  parked rows.
- **`resume_link`**: hyperlink formula pointing at the parked step on
  this frame's irep recipe sheet. Click to navigate. Computed as
  `=HYPERLINK("#" & irep & "!" & step_cell_addr, "go to step N")`.

### Operations

- **Push** (at SEND): insert a new row at the top.
- **Pop** (at RETURN): delete the top row (or strike-through and
  decrement a `top_pointer` cell — implementer's choice).
- **Read** (constantly, by formulas across other sheets): the current
  active frame is the topmost row.

## _Registry sheet — detailed spec

### Purpose

Hidden helper that maps frame IDs and other IDs to sheet names /
locations. Lookups for navigation.

### Sections

```
Frames:
| frame_id | irep_name |
| 0        | main      |
| 1        | fact      |
| 2        | fact      |
| ...      | ...       |
```

Pre-populated up to `MAX_FRAME_ID` (e.g., 8). New frames "claim" the
next available `frame_id` at SEND time.

(For object IDs, see `ObjectHeap` — the registry-style mapping is
implicit in row numbering or in the heap sheet's own structure.)

## ObjectHeap sheet — detailed spec

### Layout: one row per (object_id, key) pair — mruby iv_tbl + mt_tbl style

```
| obj_id  | class  | key          | value | cell_ref | link        |
|---------|--------|--------------|-------|----------|-------------|
| obj_0   | Object | (role)       | main  | E2       |             |
| obj_1   | Class  | name         | Object| E3       |             |
| obj_1   | Class  | superclass   | (none)| E4       |             |
| obj_2   | Class  | name         | Bob   | E5       |             |
| obj_2   | Class  | superclass   | obj_1 | E6       |             |
| obj_2   | Class  | :initialize  | initialize | E7  | → initialize |
| obj_2   | Class  | :megatest    | megatest   | E8  | → megatest   |
| obj_3   | Bob    | @lol         | 123   | E9       |             |
| obj_4   | Bob    | @lol         | 456   | E10      |             |
```

Each ivar, class metadata field, **or method** is its own row. Lookup is
"row where `obj_id` AND `key` both match."

Method rows are detected by a leading `:` in the `key` column (a Ruby
symbol). When `key` starts with `:`, the `link` column auto-renders a
hyperlink `→ <value>` pointing at `irep_<value>` — so the human only
types the symbol and the irep name, never the arrow.

### Why this layout

- **mruby-faithful.** Real mruby stores ivars as a hash table per
  object (`iv_tbl`). One row per pair is the spreadsheet equivalent.
- **No Shape Map needed.** The key is in the row itself.
- **Consistent shape regardless of class.** Adding a new class doesn't
  add columns. Adding a new ivar to an existing class just adds rows.
- **`cell_ref` column** (formula `=ADDRESS(ROW(), 4, 4, TRUE, "ObjectHeap")`
  or similar) gives the human a "you are at C5" sanity check. Paired
  with the `obj_id` and `key` columns, it's nearly impossible to write
  to the wrong cell.

### Lookup formula for "value of @lol on obj_3"

```
= INDEX(ObjectHeap!value_col,
        MATCH(1,
              (ObjectHeap!obj_id_col = "obj_3") *
              (ObjectHeap!key_col = "@lol"),
              0))
```

(Array formula. In Sheets / Excel 365, `XLOOKUP` with multi-criteria
or `FILTER` is cleaner.)

### GETIV ritual cell

In the renderer, `GETIV R1, @lol` produces an instruction step whose
"description" cell includes both:

- A **formula-resolved value** the human reads directly:
  ```
  Read this value: =[the lookup formula above, parameterized by R0]
  ```
- A **cell reference** the human can verify against:
  ```
  This is cell <formula-resolved coordinate, e.g. D8>.
  Confirm obj_id and key match before reading.
  ```

### SETIV ritual

For `SETIV @lol, R3`:

1. Compute the target cell (formula resolves to e.g. `D8`).
2. The instruction step provides a hyperlink: "Click here to navigate
   to the target cell."
3. Human clicks, lands at `D8`.
4. Human reads R3's value from active frame's irep editable column.
5. Human types it into `D8`.

If no row exists for `(obj_id, @lol)`, the SETIV ritual must include
an "if no matching row, append a new row" step. The generator emits
the description for both branches.

### Allocator: `next_obj_id`

A small cell at the top of `ObjectHeap` (or in `_Registry`) tracks
the next free object ID. `OCLASS` / `Class#new` rituals read it,
allocate a new object's row(s), and increment.

## SymbolPool, stdout — quick specs

### `SymbolPool`

Read-only table emitted by the generator from program-wide symbol scan:

```
| index | symbol  |
| 0     | :add    |
| 1     | :fact   |
| ...   | ...     |
```

Used by the human when an instruction says "call method `S[1]` on
…" — they look up `S[1]` here. (For most opcodes the renderer can
just inline the symbol name as `:fact`, but having the pool sheet
mirrors mruby's actual `syms` array.)

### `stdout`

A single yellow column. Each `puts`/`print`-emitting opcode appends
a row. Same as today.

## Lifecycle rituals — precise step lists

### Initial setup (program start)

1. `_Registry.Frames` is pre-populated with frame slots 0..MAX-1.
2. `CallStack` starts with one row: `{frame_id: 0, irep: main, base_offset: 0x00}`.
3. `VMStack.Editable[0x00]` is set to `obj_0` (= main).
4. `ObjectHeap` has one row: `{obj_0, Object, (role), main}`.
5. `next_obj_id = 1`.
6. Human navigates to `irep_main`, copies Initial → Editable for R0
   (which auto-pulls `obj_0` from VMStack), and starts at step 1.

### Normal step execution (most opcodes)

The human reads the current step's description in the active irep
recipe sheet. They edit one or more cells in the Editable column
based on the description. They move to the next step.

`VMStack.Editable` is **not modified** during normal step execution.
It only updates at SEND and RETURN.

### SEND ritual (multi-step, baked into the SEND step's description)

Triggered by: `OP_SEND`, `OP_SENDB`, `OP_SSEND`, `OP_SSENDB`, `OP_SUPER`.

The renderer for these opcodes emits a numbered list of sub-steps in
the description cell:

```
SEND R[a], :method, c   →

  1. Note the current frame's parked step (this step's number + 1).
  2. Sync your editable state to memory:
       - Select the Returning column on VMStack.
       - Copy. Paste into the Editable column on VMStack.
       - This commits all your edits since the last sync.
  3. Compute the new frame's base offset:
       new_base = my_base + a*8
       (where a is this opcode's first operand and my_base is in
       CallStack's top row).
  4. Push a new row at the top of CallStack:
       { frame_id: <next available from _Registry>,
         irep: <method's irep name — looked up via ObjectHeap if
                the receiver class isn't statically known>,
         base_offset: <new_base>,
         parked_at_step: (empty — this is now the running frame),
         return_into_reg: R[a] }
       Also fill in the parked row (the row that was top before this
       push) with parked_at_step = <step from sub-step 1> and
       return_into_reg = R[a].
  5. Click the new top row's `resume_link` to navigate to the new
     irep's recipe sheet.
  6. On the new sheet: copy Initial column → Editable column. This
     pages in the new frame's register state from VMStack.
  7. Begin executing the new frame's step 1.
```

### RETURN ritual

Triggered by: `OP_RETURN`, `OP_RETURN_BLK`, `OP_BREAK`, `OP_RETNIL`, etc.

```
RETURN R[a]   →

  1. Read the value from the active frame's editable[R[a]].
     Note this value — it is the return value.
  2. Look at CallStack. The top row is the current (returning) frame.
     Note the row below (the caller). Note its base_offset and its
     return_into_reg.
  3. Compute target cell on VMStack:
       target_addr = caller_base_offset + return_into_reg_index * 8
  4. Write the return value into VMStack.Editable at target_addr.
     (Use the formula-driven hyperlink in this step to navigate.)
  5. Pop the top row of CallStack (delete it).
  6. Click the new top row's `resume_link` to navigate to the
     caller's irep recipe sheet at the parked step.
  7. On the caller's sheet: copy Initial column → Editable column.
     This restores the caller's register state, including the just-
     written return value at R[return_into_reg].
  8. Resume executing at parked_at_step + 1.
```

### Frame entry checklist (sub-ritual reused by SEND step 5-7 and RETURN step 6-7)

Whenever the human navigates to a new active irep:

1. Confirm CallStack's top row matches: irep name, base_offset.
2. The Address and Initial columns on this sheet should already show
   the right values (they're formula-driven). If not, recalculate
   the spreadsheet (Cmd+= / Ctrl+=).
3. Copy the Initial column → Editable column.
4. Proceed with the parked step (or step 1 for a fresh frame).

## Opcode renderer changes — per family

The opcode classes in `lib/opcodes/*.rb` need updating. Most stay
single-line. Some need significant changes to emit multi-step rituals
or formula-driven cell references.

### Unchanged single-line renderers

`MOVE`, `LOADI_*`, `LOADL`, `LOADSYM`, `LOADSELF`, `LOADNIL`, `LOADTRUE`,
`LOADFALSE`, `ADD`, `SUB`, `MUL`, `DIV`, `EQ`, `LT`, `LE`, `GT`, `GE`,
`STRCAT`, `JMP`, `JMPIF`, `JMPNOT`, `JMPNIL`, `NOP`, `RANGE_INC`,
`RANGE_EXC`, etc.

These produce single-sentence instructions like "Set R3 to 1." The
human reads, edits Editable column, moves on. **No spec change.**

### Renderers that change significantly

#### SEND family (`SEND`, `SENDB`, `SSEND`, `SSENDB`, `SUPER`)

Renderer must emit the multi-step SEND ritual described above. The
existing `Send.render` returns a single string; it now needs to
return a numbered list (formatted as multi-line text).

The `irep name` for the new frame is determined by:
- For `SSEND` / `SSENDB`: caller's class table (statically known if
  the receiver is `self`).
- For `SEND` / `SENDB`: looked up at runtime via the receiver's class
  in ObjectHeap. The instruction text says: "look up the receiver's
  class in ObjectHeap, find its method named :method, get the irep
  name."
- For `SUPER`: walks the parent class chain.

For talk-sized demo programs, most calls are statically resolvable.
The renderer should statically resolve when it can and emit "look it
up" steps when it can't.

#### RETURN family (`RETURN`, `RETURN_BLK`, `BREAK`, `RETNIL`, `RETSELF`, `RETTRUE`, `RETFALSE`)

Renderer emits the multi-step RETURN ritual. Variants differ in what
gets returned (R[a], nil, self, true, false) — the ritual is otherwise
identical.

#### GETIV / SETIV

GETIV `R[a], :@lol`:

```
1. Look up self's class: read VMStack at active frame's R0 → look
   up that obj_id in ObjectHeap → read the `class` column of the
   first matching row.
2. Find the row in ObjectHeap where obj_id matches R0's value AND
   key = "@lol".
   Cell coordinate (formula-resolved): <e.g. D8>.
   If no matching row exists, the value is nil.
3. Read the `value` column of that row (or nil).
4. Write into the active frame's R[a].
```

SETIV `:@lol, R[a]`:

```
1. Find the row in ObjectHeap where obj_id = R0's value AND key = "@lol".
   Cell coordinate (formula-resolved): <e.g. D8>.
2. If the row exists: navigate to that cell, write the value from
   the active frame's R[a].
3. If the row does NOT exist: append a new row at the bottom of
   ObjectHeap with { obj_id: <R0's value>, class: <self's class>,
   key: "@lol", value: <R[a]> }.
```

#### Class/method definition (`CLASS`, `MODULE`, `METHOD`, `TDEF`, `SDEF`, `EXEC`, `OCLASS`)

These manipulate ObjectHeap.

`OCLASS R[a]` (allocate new instance of Object):
```
1. Read next_obj_id (cell at top of ObjectHeap or in _Registry).
2. Append a new row to ObjectHeap: { obj_id: obj_<n>,
   class: <looked up from R[a-1]'s class slot>, key: (role),
   value: instance }.
3. Increment next_obj_id.
4. Write obj_<n> into R[a].
```

`CLASS R[a], :Bob`:
```
1. Read next_obj_id.
2. Append rows to ObjectHeap for the new class:
   { obj_<n>, Class, name, Bob, ... }
   { obj_<n>, Class, superclass, <from R[a]>, ... }
   (Method rows are added later, one per method, by METHOD/TDEF ops.)
3. Increment next_obj_id.
4. Write obj_<n> into R[a].
```

`TDEF R[a], :foo, I[k]` / `DEF R[a], :foo, R[a+1]`:
```
1. Resolve the target class's obj_id (TDEF: R0; DEF: R[a]).
2. Resolve the callee's irep name (from I[k] or the METHOD-Proc marker).
3. Append a new row to ObjectHeap:
     { obj_id: <target>, class: Class, key: :foo, value: <irep name> }
   The `link` column auto-renders `→ <irep name>`, hyperlinked to that
   irep's sheet. The human only types the symbol and the irep name.
4. Put :foo in R[a].
```

#### GETUPVAR / SETUPVAR

These walk closure environments. For talk-sized demos with simple
blocks, the env is the immediate enclosing frame's locals. The
renderer can:

```
GETUPVAR R[a], :var, depth
  → Walk back `depth` frames in CallStack. Find that frame's irep.
    Find :var in that frame's local_vars (a static lookup the
    renderer can resolve at compile time → register index).
    Read that frame's editable[R<idx>]. Write into R[a].
```

This is involved enough that closures should probably be deferred
unless your talk demo specifically uses blocks. Mark these as "Phase 4
polish" in `v2-tasks.md`.

## Cell coordinate conventions

When the renderer emits "go to cell `D8`," the coordinate is always
formula-resolved at spreadsheet time, never hard-coded by the
generator. The instruction text uses Excel formulas like:

```excel
=ADDRESS(<row formula>, <column number>, 4, TRUE, "ObjectHeap")
```

For ObjectHeap operations, the row formula is:

```excel
=MATCH(1, (ObjectHeap!A:A=<obj_id>) * (ObjectHeap!C:C=<key>), 0)
```

For VMStack operations, the row formula is direct:
`= <addr> / 8 + 1` (assuming row 1 is header, row 2 is addr 0x00).

These formulas appear inside the description cell, displayed via
spreadsheet evaluation as concrete coordinates. The human reads
"`D8`" — never sees the formula.

## Edge cases + open questions

### Q: What if a frame's nregs exceeds the frame's allotted VMStack slot range?

The CallStack row's `nregs` field (looked up from the irep) must fit
within the gap between this frame's `base_offset` and the next pushed
frame's `base_offset`. mruby itself ensures `new_base = my_base + a`
provides enough room because `a` is set by the compiler based on the
receiver's location, which is at the high end of the parent's regs.

Implementer should validate at SEND time: assert
`new_base + child_nregs * 8 ≤ vm_stack_top`. If not, the program
exceeded the pre-allocated VMStack size — emit an error in the
description ("VM stack overflow — increase --max-stack-depth").

### Q: How does the human handle SEND when receiver class is dynamically determined?

The SEND ritual includes a sub-step for runtime class lookup:

```
2a. Read the receiver: VMStack.Editable at <my_base + a*8>. This is
    an obj_id like obj_3.
2b. Look up obj_3's class in ObjectHeap (the row's `class` column).
2c. Look up the method's irep in that class's `methods` row.
```

For statically resolvable cases, the renderer skips 2a–2c and inlines
the irep name. For dynamic dispatch, all three steps are emitted.

### Q: Are recipe sheets actually mutated during execution?

Yes — but only the Editable column. Initial and Address columns are
formula-driven; they auto-recompute when CallStack changes. Steps,
Pool, Symbols, Children sections are static.

### Q: What about exceptions / `OP_RAISE` / catch handlers?

Defer to Phase 4. The catch_handlers data is already parsed by
BytecodeParser. The exception ritual involves walking up CallStack
looking for a matching handler — analogous to the RETURN ritual but
with a search.

### Q: How does the human handle OP_OCLASS allocating into R[a] when R[a-1] is the class?

mruby's `OP_OCLASS R[a]` is "allocate a new instance of class R[a-1]."
Wait — re-check mruby semantics. The actual op is `OP_CLASS` for
defining a new class and `Class#new` (a method call) for instantiation.
`OP_OCLASS` is the special "create the singleton main object" op,
emitted once at toplevel.

For runtime instance allocation, `Bob.new` becomes `OP_SEND R[k], :new, 0`
on the class object. The `:new` method (defined in mruby's Class core)
allocates a new RObject, runs `initialize`, returns. The renderer for
that SEND can either:

- Treat it as an opaque call: human goes to `Class#new`'s irep recipe
  (which is built into mruby; not generated from program source).
- Or short-circuit: emit a "synthetic" OCLASS-style instruction that
  appends a row to ObjectHeap.

Recommendation: short-circuit `Class#new` calls. Detect the receiver
is a Class object at compile time, emit the short-circuit allocation
ritual rather than recursing into mruby's built-in `:new`. Keeps the
demo simple. Document this as a deliberate "we're not really walking
into Class#new for the demo" simplification.

## What this design does NOT cover (yet)

- Closures / blocks (`OP_BLOCK`, `OP_LAMBDA`, `OP_GETUPVAR`,
  `OP_SETUPVAR`, env capture). Deferred to Phase 4.
- Exceptions (`OP_RAISE`, `OP_RESCUE`, `OP_RAISEIF`, catch tables).
  Deferred to Phase 4.
- Arrays, hashes, strings on the heap. The current sheet model can
  add `arr_N`, `hsh_N`, `str_N` IDs and per-type sheets. Deferred to
  Phase 3 polish.
- Multiple ractors / fibers. Out of scope.
- `OP_DEBUG`, `OP_ERR`, `OP_NOP`, extension prefixes (`OP_EXT1/2/3`).
  Either trivial or never emitted by mrbc for talk-sized programs.
- mrbgems / C-defined methods. Treated as opaque (the human can't
  step into them).
