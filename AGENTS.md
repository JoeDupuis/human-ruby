# Human-Powered Ruby VM

Conference talk project: a "mechanical turk" Ruby VM where humans manually execute mruby bytecode opcodes.

## Concept

Take mruby's VM and rewrite the execution engine so that humans step through bytecode instructions (push, pop, add, etc.) instead of a CPU. The mruby compiler/parser generates the bytecode as usual — the human replaces the VM interpreter.

## Reference Codebase

The mruby source lives at `/Users/joedupuis/workspace/mruby`. Use it as reference for understanding opcodes, VM architecture, bytecode format, and data structures.

## Web pool backend (`web/`)

`web/` is a Rails app — the self-hosted alternative to the MTurk backend and the
audience surface for the talk. People submit a Ruby program through a web
"terminal" page (live stdout, stdin prompt when the VM parks); the program is
compiled to an xlsx on OneDrive and its work appears as claimable **tasks** in
a worker pool (claim-once reveals the anonymous Excel-for-web edit link).
Private runs are auto-claimed by the submitter and run from the run page
directly. It implements the same `HumanRuby::Platform` seam as `--mturk`
(`PoolPlatform`) and reuses `SegmentRunner`, the stdin/extension bridge, and
`GraphClient` from `lib/` unchanged — never say "segment" in its UI, though;
the user-facing word is "task".

See [web/README.md](web/README.md) for setup, architecture mapping, and test
instructions. Quick facts: `cd web && bin/rails test` (unsandboxed, devenv);
dev server via `bin/rails server` (jobs run in-process; **dev code reloading is
disabled on purpose** — restart after code changes, a boot janitor reaps
orphaned runs); OneDrive auth via `bin/rails graph:auth` (token in
`~/.config/human-ruby/graph.json`).

## Production (https://human-ruby.dupuis.io)

Deployed with Kamal **from the repo root** (not `web/`), unsandboxed, inside
devenv. The image carries `lib/`, `assets/` and an `mrbc` built from
`vendor/mruby-src.tar.gz`.

```bash
bundle exec kamal deploy       # deploy HEAD (commit first — kamal builds from a git clone)
bundle exec kamal logs         # tail app logs
bundle exec kamal console      # rails console on the server
```

- Secrets resolve locally at deploy time from 1Password item
  `kamal-secrets/human-ruby` (`SECRET_KEY_BASE`, `KAMAL_REGISTRY_PASSWORD`).
  `OP_ACCOUNT`/`OP_SECRETS` env vars come from the untracked
  `devenv.local.nix`. There are **no Rails credentials** — never create
  `credentials.yml.enc`/`master.key`; the app only needs `SECRET_KEY_BASE`.
- **OneDrive uploads failing / token expired?** Fix fast with
  `bundle exec kamal graph-auth` — it prints a `login.microsoft.com/device`
  code for Joé to enter; the token lands on the `human_ruby_graph` docker
  volume and auto-refreshes from there. It survives deploys; only a long
  offline stretch (~90 days) or a revoked grant kills it.
- Server: tailscale host `human-ruby` (root ssh). TLS is a Let's Encrypt cert
  managed by kamal-proxy; the DNS record is Cloudflare **DNS-only** — do not
  re-enable the orange-cloud proxy.
- **A deploy restarts the app and reaps every active run** (the boot janitor
  fails them and tells submitters to resubmit). Don't deploy mid-demo.
- After changing the mruby checkout, run `bin/vendor-mruby` and commit the
  refreshed tarball, or production keeps compiling with the old `mrbc`.

## Temp Files

For your own scratch files (test scripts, sample programs, debug artifacts) use `./tmp/` — it's gitignored and always sandbox-writable.

Runtime code (anything shipped in `lib/` or `bin/`) should use the system temp dir via `Tempfile.new` or `Dir.tmpdir`. The sandbox maps `TMPDIR` to a writable location, so this works fine in dev too.

## Running tests

Run the test suite **unsandboxed** and **inside `devenv shell`**. `test/test_cli.rb` drives the CLI through a real pseudo-terminal (`PTY.spawn`), and the sandbox blocks PTY allocation — sandboxed runs fail with `RuntimeError: can't get Master/Slave device`, which is an environment artifact, not a real failure. devenv supplies python3 + openpyxl + UTF-8 locale; without it the python shellouts crash or miscompare on encoding. Treat a sandboxed `test_cli` error as inconclusive rather than a regression.

Rake tasks (the `bin/test` runner reads `NCPU`/`MT_CPU` for fork × thread parallelism; tasks just delegate):

```bash
bundle exec rake test               # fast structural suite (default, ~1m)
bundle exec rake test:formula_eval  # LibreOffice recalc + value/color regression
bundle exec rake test:e2e           # real CLI + executor walk
bundle exec rake test:all           # all three, parallel — full suite ~1m
bundle exec rake test:serial        # everything, single-threaded (~12m, debug)
```

Run a single file with `bin/test test/test_<name>.rb` (still inside devenv). `NCPU=1 MT_CPU=1` forces serial when you need a clean stack trace.

## Formula-eval tests (value + color regression)

Most formula tests assert the *formula text* (XML fragment) — fast and the default. But formula-text assertions silently pass when a formula's text is unchanged yet it now resolves to the wrong cell, or a conditional-format rule stops firing. We get those regressions (recursion frame anchoring, ObjectHeap MATCH keys, ENTER argc column, idempotent-skip). The `test_formula_*.rb` files are a deliberately separate, slower test type that catches them by *evaluating* the workbook:

1. Generate the xlsx from real Ruby via the CLI (never hand-build it).
2. Simulate a user mid-run by writing cells (`writes:` — by `Editable_Rn`/named range or `Sheet!A1`).
3. Recalculate headlessly with LibreOffice (forced recalc-on-load profile), then read back **computed values** (openpyxl `data_only`) and **resolved conditional-format colors** (LibreOffice HTML export bakes the fired rule's `bgcolor`/font into each `<td>`).
4. Assert the value and/or the color bucket (`:red/:green/:skip/:yellow/:gray`).

Rules for this test type:

- **Opt-in and slow.** Gated behind `FORMULA_EVAL=1` (or `rake test:formula_eval`); every case `skip`s otherwise so the default suite stays snappy. ~7s per case with LibreOffice cold start — keep the set targeted, don't mirror every formula-text test here.
- **Must run unsandboxed in `devenv shell`.** The sandbox silently blocks LibreOffice's profile/cache writes (same constraint as `test_cli`). A sandboxed run hangs/produces nothing — inconclusive, not a regression. devenv provides python3+openpyxl directly; there is no nix-shell fallback anymore.
- **Locate cells by the opcode's emitted formula text, not by row/column.** Use `locate:` (sheet + formula substring) so a layout/row shift doesn't silently retarget the assertion — the formula text is the opcode's contract.
- **Harness:** `test/formula_eval/harness.rb` (`FormulaEval.evaluate` / `FormulaEvalTest`) + `test/formula_eval/recalc.py`. The LibreOffice profile is auto-seeded under `tmp/.lo_formula_profile_p<pid>_t<tid>` (per-process, per-thread; concurrent soffice on a shared profile deadlocks).
- **When you add or change a dynamic formula** (anything that resolves against user-filled registers, ObjectHeap, CallStack, or drives a CF rule), add or update the matching `test_formula_<subsystem>.rb` case. Group by target sheet/subsystem, name the test by opcode.

## Excel formula trap: implicit `@` injection

> Handled — not a live risk. Apply the rules below when *emitting* formulas; do
> NOT raise this in summaries, plans, or caveats unless a formula actually
> returns its IFERROR fallback despite correct-looking data. Hasn't recurred
> since this note was added.

openpyxl writes formulas in legacy mode without the dynamic-array flag. When Excel loads a workbook and sees a formula whose shape *could* return an array, it silently injects `@` (the implicit-intersection operator) in front of range references and named-range names, which collapses them to a single cell and breaks the formula. `IFERROR` swallows the error and you see a fallback string instead of a real value, which makes the bug very hard to diagnose.

We've hit this twice already — once with `LET` (every named bound by `LET` got `@<name>` injected) and once with array `MATCH` over a product of two ranges (`MATCH(1, (A=x)*(B=y), 0)` → `(@A=x)*(@B=y)`). The fix is the same in both cases: avoid the formula shape that triggers legacy mode, rather than fight the `@` injection.

When emitting Excel formulas from `lib/spreadsheet_generator.py` or any `lib/opcodes/*.rb` renderer:

- **Don't use `LET`.** Inline the bindings even when it makes the formula longer. Repetition beats the `@` trap.
- **Don't compare two ranges inside a single formula** (e.g., `(named_range_a = scalar) * (named_range_b = scalar)`). If you need a multi-criteria match, add a hidden helper column that pre-concatenates the keys, define a named range over it, and do single-criteria `MATCH` against that.
- **Scalar lookups stay safe.** `INDEX`, `MATCH`, `VLOOKUP`, `IF`, `IFERROR`, `INDIRECT`, `HYPERLINK`, `LARGE`, `MAX` over a named range are all fine as long as the result is a scalar going into another scalar context.
- **If you find yourself wanting `LET` for readability**, build the formula as a Ruby/Python string with named pieces and concatenate — same readability for the author, no `LET` in the output.

When debugging a formula that returns the IFERROR fallback even though the data looks correct, suspect `@` first. The on-disk XML formula won't have `@`, but Excel inserts it on load. Verify by clicking the cell in Excel and reading the formula bar.

## Instruction style: no manual work in the user's head

The audience for this spreadsheet is a human who has to follow instructions step by step. They should never have to:

1. Evaluate a condition in their head ("if X then…").
2. Substitute a placeholder with a real value in their head ("`obj_<n>` — figure out which `n`").

Both kinds of mental work belong in formulas. The cell — whether it's a description, a value, or a paste cell — must display the exact thing the user needs to read or copy, with no further interpretation.

### Rule 1: no conditional prose

If a step depends on the current state of the heap, stack, or registers, push the conditional into a formula and let the formula display the one instruction that applies right now.

**Don't write:** `1. If \`Bob\` is already on ObjectHeap, skip to step 4. Otherwise, continue below.`

**Do write:** put an `IFERROR` (or `IF`) formula directly in the description column so it renders as exactly one of:
- `1. \`Bob\` already exists as obj_3 on ObjectHeap — skip down to the last sub-step.`
- `1. \`Bob\` is not on ObjectHeap yet — continue with the next sub-step ↓.`

Pattern (Ruby renderer):

```ruby
step1_desc = %{=IFERROR("1. `#{name}` already exists as " & #{found_obj_id} & " on ObjectHeap — skip down to the last sub-step.", "1. `#{name}` is not on ObjectHeap yet — continue with the next sub-step ↓.")}
```

The renderer emits the formula as the description-column content; the spreadsheet generator already passes strings starting with `=` straight through to openpyxl, which writes them as formulas. Excel evaluates and the user sees one sentence.

When you do this:
- Drop "If X then Y, otherwise Z" prose. The formula is the if.
- Use directional words ("skip down", "continue ↓") instead of numbered references like "step 3" — the spreadsheet's column 1 also shows step numbers and the two collide.
- Keep follow-on sub-steps unconditional. The user only reaches them when step 1's formula said "continue", so they don't need their own conditional wrapper.
- Avoid stale-state surprises: a formula that re-evaluates mid-walkthrough may flip to the "skip" branch after the user has already filled in only the first of several rows. Anchor the formula on a check that's true only when the *full* state is in place (e.g., the class's `name` row, not any one of its rows), or keep the conditional logic on a single step that the user reads once before doing the unconditional sub-steps.

### Rule 2: no `obj_<n>` (or any other) placeholder text

Never emit literal placeholder text like `obj_<n>`, `<class_name>`, or "the obj_id from step 2" in a description or paste cell. The user has to substitute it themselves, which is exactly the mental work we're avoiding. Compute the value with a formula and put the formula in the cell — Excel will render the actual value.

The reliable pattern for class/module/instance allocation:

1. **Use the destination register as the cache.** The opcode's job is to put the new obj_id in `R[a]`. Do that as step 1 by giving the user a formula that evaluates to the right obj_id (existing if the lookup hits, or next-free as a fallback):
   ```ruby
   next_or_existing = %{=IFERROR(INDEX(ObjectHeap_obj_id, MATCH("Class|name|#{key_lit}", ObjectHeap_class_key_value, 0)), "obj_" & (1 + MAX(ObjectHeap_obj_id_num)))}
   ```
   Step 1 becomes the standard `Set #{dest} to:\t#{next_or_existing}` shape — the user copies the value cell into `R[a]` like any other LOADI.

2. **Reference `Editable_R[a]` from every paste cell that needs the obj_id.** `Editable_R[a]` is a named range pointing at the user's `R[a]` cell, so the paste-cell formula `=Editable_R[a]` evaluates to the obj_id both on the irep sheet (for display) and on the heap (after paste). No circular reference, no row arithmetic, and no placeholder.

3. **Reference `Editable_R[a]` from descriptions too** when you want the obj_id to appear in prose:
   ```ruby
   step_desc = %{=IFERROR("2. `#{class_name}` is already on ObjectHeap as " & INDEX(ObjectHeap_obj_id, MATCH("Class|name|#{key_lit}", ObjectHeap_class_key_value, 0)) & ". You're done.", "2. `#{class_name}` is not on ObjectHeap yet — continue ↓.")}
   ```

What goes wrong if you try to put the allocation formula directly in the paste cell instead: when the user pastes into ObjectHeap row 6, the helper columns recompute to include row 6 itself, the lookup matches row 6, and `INDEX` returns row 6's value — which is the formula it's currently evaluating. Excel detects the circular reference and the cell breaks. The `Editable_R[a]` indirection avoids this because the cache lives outside the heap entirely.

## Substep taxonomy (the only five kinds allowed)

Every substep emitted by any opcode renderer MUST be exactly one of the five types below. There are no other types. If you find yourself wanting to emit a row that isn't on this list — stop. Either it's one of these in disguise, or it's prose that doesn't belong in the step grid. Each type has a fixed shape across four columns; emit the right shape and the conditional-format colors follow. Don't try to force a color from the renderer.

The four columns:
- **Description** — what the user reads. Static string or a formula resolving to one sentence (see "no conditional prose" above).
- **Value** — the cell the user copies from. Literal, formula, `x`, or empty depending on type.
- **Note** — checklist marker. Empty when the step still needs doing; gets ticked as the user progresses. Drives "where am I" link targeting from other steps.
- **Link** — clicking selects the cell(s) the user must act on next. Hyperlink formula; empty for purple skips.

### Set step (blue)

The default "write a value somewhere" step.

- **Description:** `Set <dest> to:` (`<dest>` = human-readable destination — `R[a]`, `ObjectHeap[3].name`, etc.).
- **Value:** the value to copy. Literal (`5`, `"hello"`), register read (`=Editable_R3`), or multi-source formula that concatenates/computes from several places. The cell evaluates to whatever the user must paste.
- **Note:** empty.
- **Link:** selects the destination cell so the user can click → paste.

**Dynamic-to-purple:** whenever it's possible to detect the destination already holds the correct value, the step must downgrade itself to a purple skip (description switches to "already set", value blanks, link blanks). Don't emit a separate "if already set, skip" prose step — bake the downgrade into this row's formulas.

### Delete step (red)

Clears one or more cells.

- **Description:** `Delete <target>` / `Clear R3` / `Empty the args row` / etc.
- **Value:** literal `x` (so the user can copy quickly, but the real action is pressing Backspace/Delete on the linked cells).
- **Note:** empty.
- **Link:** selects the cell(s) to empty (may be multi-cell).

Backward jumps reuse this shape — see Jump below.

### Skip step (purple)

A no-op. Common sources:
- A blue set whose destination already holds the value.
- A green sync whose editable column already matches the reference column.
- A passing arg-check.
- A conditional jump whose condition is false.

- **Description:** explains *why* nothing is needed (e.g., `` `Bob` already exists as obj_3 — nothing to do.``). Almost always a formula's "true" branch.
- **Value:** empty.
- **Note:** empty.
- **Link:** **MUST be empty.** A purple skip NEVER has a link. If you're tempted to add one, the step isn't a skip — pick another type.

Purple is almost always a *dynamic* state of another type, not a hand-written row. Author the blue/green/yellow shape with formulas that flip to purple when the precondition is met. Standalone purple rows are rare (genuine "noop forever" cases only).

### Register sync (green)

The VM can't use bidirectional pointers, so reference columns (formula-driven) and editable columns (user-pasted) coexist. At key points the user copies the reference column into the editable column to commit state.

- **Description:** what's being synced (e.g., `Sync R0..R3 from reference into editable`).
- **Value:** literal `x` (quick-copy convention; the real action is "select reference cells, copy, paste into editable").
- **Note:** empty.
- **Link:** selects the **reference** cells the user must copy from.

**Dynamic-to-purple:** when the editable column already equals the reference column, the row must downgrade to a purple skip (no link).

### Jump (yellow forward / red backward)

Control flow moves the user past or before the current row.

**Forward jump (yellow):**
- **Description:** explains where we're going (e.g., `Jump forward — condition false, continue at the next opcode`).
- **Value:** empty.
- **Note:** empty.
- **Link:** selects the **value cell of the next substep to run**. Clicking teleports the user there.

**Backward jump (red — same shape as a delete step):**
The mechanism is "clear notes so the next 'where am I' lookup lands earlier". The step becomes a delete:
- **Description:** explains the loop / backward branch (e.g., `Loop back — clear the notes below`).
- **Value:** literal `x`.
- **Note:** empty.
- **Link:** selects the note cells that need clearing so the next forward link resolves to the earlier step.

(Notes are checklist markers used by other links to find "the next unfinished step". Clearing them is how you implement "go back".)

### Authoring checklist

Before emitting a substep, ask:
1. Which of the five types is this? If you can't pick one, the row shouldn't exist.
2. Does the shape match (description / value / note / link filled per the spec)?
3. If blue or green, does it dynamically collapse to purple when the work is already done? Purple's link cell must be empty.
4. Am I leaving conditional prose for the user to evaluate? Push it into a formula (Rule 1 above).
5. Am I leaving placeholder text like `obj_<n>` for the user to substitute? Compute it with a formula (Rule 2 above).

## Slicing via stitched `Array#__slice` (no static cap)

`array[range]` doesn't know its length at compile time. Instead of pre-allocating a fixed budget of rows, the slice flow dispatches through a real Ruby method — the same way `Array#each` does — and the user walks the loop one iteration at a time. `lib/core_methods.rb` defines:

```ruby
class Array
  def __slice(start, len)
    result = []
    i = 0
    while i < len
      result << self[start + i]
      i += 1
    end
    result
  end
end
```

`Opcodes::RangeSlice` (lib/opcodes/range_slice.rb):

1. **Resolves `start` and `len` inline from the Range obj's heap rows** — same nil/negative/exclusive formula expressions as before, just collapsed from 8 conditional cells to two `Set R[x] to …` steps. The `"nil"` text sentinel, the `=` comparison ordering, and the `0`/`1` exclusive flag from `RangeAlloc` all still apply (see [lib/opcodes/range_alloc.rb](lib/opcodes/range_alloc.rb)).

2. **Step order matters here.** `len` is written first — it reads `Editable_R[idx_reg]` which still holds the Range obj_id at that point. `start` writes second and overwrites that same register. Reversing the two steps loses the Range reference before `len` can compute against it. The description on step 2 says "this overwrites the Range obj_id; do step 1 first" so the user knows.

3. **Then `send_ritual_body` for `:__slice`** with arity `[2, 0]` and explicit receiver. The receiver is the Array (R[a]); R[a+1] / R[a+2] are the args we just wrote. The class-chain irep lookup finds `:__slice` on the `obj_Array` heap row that `stitch_core_methods` seeds.

4. **`vm_generator.rb` plumbing**: `getidx_range_slice?` and `send_aref_range_slice?` (in `frame_changing?`) make a `GETIDX` or `SEND :[]` preceded by `RANGE_INC`/`RANGE_EXC` emit the synthetic `RESUME` step — the slice is a real method dispatch, so registers need refreshing on return. `stitch_core_methods` detects slice dispatches by scanning step bodies for the `":__slice"` marker and grafts the method's irep + the `obj_Array | :__slice` heap seed.

5. **Heap-aware `<<` is the prerequisite.** `Array#__slice`'s loop body is `result << self[start + i]` — `render_push` (in `lib/opcodes/send_primitives.rb`) actually mutates the heap: adds an element row keyed by the receiver's current length, then bumps the length cell. Step 2 (length bump) reads `current_length + 1`, so step 1 (element-add) must paste first; both substeps go through the existing heap-write idem-skip machinery.

Compile-time dispatch is done by `previous_sets_range?(idx_reg)` (from `RangeSlice`) — same check as before, just chooses between the new `__slice` ritual and the scalar `INDEX/MATCH` lookup that handles `arr[0]`. The context passes `previous_instruction:` from `vm_generator.rb` for this.

Scaling: slice of N elements → N `<<` iterations inside `__slice`, plus ~20 fixed setup/ritual steps. No truncation. A 50-element slice is ~250 user clicks (same shape as `arr.each` over 50 elements) but it actually works; the old 8-element cap silently dropped everything past index 7.
