# Fixed-size segments — research note

## The problem

Today a **segment** = "everything the worker can execute before the sheet hits a
pause." Segments are cut at *pause boundaries*: a `STOP` (program done), a `gets`
(`Exit_code = "stdin"`), or an extension (`Exit_code = "extension"`). See
[`segment_runner.rb`](../lib/segment_runner.rb).

Because the cut points are wherever the program happens to block, segments vary
wildly in length. On MTurk the **reward is part of the HITType** — one price per
group/link — so variable segments force either one unfair price for all, or a
separate HITType per segment ("different groups", which we want to avoid).

**Goal:** cut the run into roughly equal-sized segments so one price is fair —
*without the human runner tracking a step count*, and *without relying on the
machine executor*. Precision is not required; the hard requirement is **never
leave a worker stuck grinding a long loop**.

## Two separable sub-problems

### 1. The fence *mechanism* — nearly free

A "stop after this chunk" fence is mechanically identical to the existing `gets`
pause. `render_gets` ([send_primitives.rb:245](../lib/opcodes/send_primitives.rb))
emits a row: *"paste this sentinel into the Exit code cell, save and CLOSE."* A
segment fence is the same row with a new sentinel `segment`:

- Add `SEGMENT_BOUNDARY = "segment"` to [`vm_sentinels.rb`](../lib/vm_sentinels.rb)
  (non-numeric → unambiguous vs `exit N`, same safety argument as `stdin`).
- `SegmentRunner#run` gets a `when SEGMENT_BOUNDARY` branch that **records the
  segment and loops instead of returning** — it already does
  `seed_path = result.sheet_path` every iteration, and the v2 platform already
  provisions a fresh per-HIT copy per dispatch. Re-dispatch is the existing path.
- Seeding the next copy **clears `Exit_code`** (like the stdin path) so the next
  worker doesn't open onto a "submit" state.
- Resume is automatic: the existing "next unfinished step" lookup
  (`LOOKUP(2, 1/(notes<>""), …) + 1`) lands on the step right after the fence.

So the mechanism drops into the v2 loop. The whole problem is **where** to fire it.

### 2. The fence *placement* — the real question

We want "every ~N steps", but:

> **Sheet row order ≠ execution order, and the count is dynamic.**

Loops re-walk their body and **clear the body's notes** (`{{NOTES_CLEAR}}` in
[jump_ritual.rb](../lib/opcodes/jump_ritual.rb)); recursion/calls re-enter a frame
and clear its notes too. So `COUNTA(notes)` is **not monotonic** — counting ticked
notes undercounts exactly the loop case we want to split. We need a counter that
*only ever goes up*, that a formula can read, and that costs the human nothing.

## The key: `CallStack_next_frame_id` is already a monotonic call counter

When a frame is pushed, its `frame_id` is **not** `MAX(live)+1`. It is drawn from
`CallStack_next_frame_id`, a dedicated cell that `_prep` increments on every frame
entry and that **survives every RETURN** (it "sits outside any pop-able row",
[generator.py:2300](../lib/spreadsheet_generator.py); rationale in
[send_ritual.rb:26-34](../lib/opcodes/send_ritual.rb) — it was made monotonic
*precisely* so popped ids aren't reused and `proc_<fid>`/`env_<fid>` don't collide).

So `CallStack_next_frame_id` = **total number of frames ever entered + 1**. It is
monotonic, survives loops/recursion/returns, and is readable from any formula.
This is the executor-free work-counter we were missing.

**It advances once per:**

- method call,
- recursion level,
- `.new` (the `initialize` call),
- **and once per loop iteration of every idiomatic Ruby loop** —
  `Integer#times` / `Array#each` ([core_methods.rb](../lib/core_methods.rb)) are
  real stitched methods whose body is `while … yield …`, and each `yield` is a
  **BLKCALL** that goes through the SEND ritual (`receiver_kind: :block`) and bumps
  the counter. `n.times {}` ⇒ ~`n` bumps; `arr.each {}` ⇒ ~`length` bumps.

A frame switch is also the *expensive* event (SEND ritual + frame-entry register
paging + RETURN ritual = dozens of substeps), so counting frame switches is a good
proxy for "a lot of steps happened" — which is exactly the intuition behind this.

## Unified model: one odometer, one fence

Generalize `CallStack_next_frame_id` into a single monotonic **work odometer** and
make every costly construct advance it. The fence is then one rule —
`odometer - Segment_base >= K` — regardless of *why* the work happened. Three
increment sources, added **only where work is otherwise invisible** (calls and
idiomatic loops stay free):

1. **Frame entries** — *free*. The existing `_prep` advance already fires on every
   call / recursion / `.new` / `.times`/`.each` yield.
2. **Bare-loop back-edges** — +1 write per iteration, only on detected bare loops
   (catches tight loops whose body is shorter than the every-X spacing).
3. **Long straight-line frames** — a "bump every X rows" substep, inserted only in
   frames over a length threshold (the call-sparse straight case).

The three "fences" below (frame-budget, intra-frame, bare-loop) are really just
these three increment sources feeding the one odometer + the one fence test.

### Caveat: a "unit" is not a uniform number of clicks

A frame entry is ~20–40 clicks (SEND + `_prep` + RETURN ritual); a bare-loop
iteration is a handful; X straight rows is X. So a flat **+1** per source makes
segments vary several-fold in real effort — *bounded* (never stuck) but not
equal-cost, a smaller reprise of the original single-price problem.

**Fix if equal-effort matters: weight each bump by its statically-known click
cost** (the generator already knows each ritual/body's substep count). Then the
odometer ≈ a click-counter and `K` = clicks-per-segment — genuinely uniform. Same
single write, just a computed number instead of `+1`. Weighting forces one choice:

- **Overload `next_frame_id`** (its advance *is* the bump) → zero extra writes, but
  frame ids become large/jumpy (cosmetic; uniqueness + active-frame `MAX` still hold).
- **Separate clean odometer** → tidy frame ids, but +1 write per frame entry.

**Recommendation:** start **unweighted + overloaded** (cheapest, never-stuck, good
enough — precision isn't required); switch to **weighted** only if pay variance
bites. It's a drop-in change to the bump value.

## Design: two complementary static fences, no executor, no counting

### A. Frame-budget fence (primary)

A conditional fence substep placed at **frame-entry / RESUME boundaries** (where
the counter advances anyway). Host writes a baseline when seeding a segment:

```
Segment_base_fid = <value of CallStack_next_frame_id at seed time>   (a named cell)
```

The fence substep is entirely formula-driven (the human computes nothing):

```
Description: =IF(CallStack_next_frame_id - Segment_base_fid >= K,
               "End of this work chunk — paste the sentinel into the Exit code cell, save & submit. The next worker resumes here.",
               "Continue ↓ — more work in this chunk.")
Value:       =IF(CallStack_next_frame_id - Segment_base_fid >= K, "segment", "")
Link:        =IF(CallStack_next_frame_id - Segment_base_fid >= K, HYPERLINK("#Exit_code","→ exit-code cell"), "")
```

When the budget isn't reached it renders as a **purple skip** (no value, no link —
matches the "dynamic-to-purple" idiom); when reached it becomes the familiar
`gets`-style pause/submit step. `K` = frames-per-segment (the user's "1 or two irep
switches"); small `K` → small segments. This is the whole user-facing change for
call/recursion/block-heavy work — i.e. all idiomatic loops.

### B. Intra-frame fence for long straight-line frames (secondary)

A frame that is long because of many *inline* ops (assignments, arithmetic,
literals — few calls) won't bump the counter much, so A alone leaves it as one big
segment. For any frame whose own step count exceeds `M` **and that contains no
backward jump** (statically detectable — `vm_generator` already classifies
`frame_changing?` ops and jump targets), insert the same conditional fence substep
every `M` steps. Safe because such a frame is single-visit, so the inserted fence
fires exactly once and resumes cleanly.

### The one case the counter misses: bare call-free loops

A user-written `while`/`until` whose body has **no** method call or yield (only
inline opcodes) is the single pattern that doesn't advance `next_frame_id`: it
re-walks its own rows, registers are overwritten, notes are cleared, nothing is
appended to the heap or stdout, no frame is pushed. There is *no monotonic trace*
for a formula to read. (Rare in idiomatic Ruby — people write `.times`/`.each` —
and such bodies are short.) Detection is free: a backward jump whose body contains
no `frame_changing?` op is a bare loop.

**Preferred fix — make the bare loop advance the same counter (verified safe).**
Add one substep at the bare loop's back-edge: *"type `=NextFrameId+1` into the
NextFrameId cell"* — the **same action the human already performs on every frame
entry** (the `_prep` advance step,
[generator.py:2815](../lib/spreadsheet_generator.py)). Then a bare-loop iteration
advances `next_frame_id` exactly like a call does, and the **one** frame-budget
fence covers bare loops too — batched into `K`-iteration segments, walked in-sheet
(loop visual preserved), no unroll, no special per-iteration submit.

Why it's safe (traced through the frame machinery):

- The `_prep` advance is gated on the **`ready` column**, and its skip-check
  (`next_fid > MAX(live frame_id)`) only *skips* — it **never forces the counter
  down** ([generator.py:2751-2762](../lib/spreadsheet_generator.py)). Nothing
  outside `_prep` treats "next_fid ahead of live max" as "a frame is pending"
  (frame-entry routing is gated on `ready`, not the counter).
- So a loop bump merely creates **gaps** in frame ids. Uniqueness — the
  `proc_<fid>`/`env_<fid>` heap keys, which use `MAX(live frame_id)` not
  `next_fid` — and active-frame selection (`MAX` over live rows) are both
  unaffected. `next_fid` is *normally* already "ahead with no matching row", so
  the workbook formulas tolerate this by construction.
- Closures minted inside a bare loop (`->{}` with no call) already share their
  creating frame's id today; this change is orthogonal to that pre-existing edge.

**Cost:** one extra write per bare-loop iteration, applied **only** to detected
bare loops (idiomatic loops already bump via their yield, so they're untouched).
That's the price for folding bare loops into the primary mechanism with controllable
`K`-sized segments.

**Lower-cost alternatives** (zero extra writes, if even one paste/iteration is
unwanted):

- *Per-iteration fence* — turn the back-edge note-clear+jump into note-clear+submit;
  the next worker resumes at the loop head. One small segment per iteration; breaks
  the in-sheet loop visual; can't batch.
- *Static unroll by `U`* — replicate the body `U` times at generation (condition
  check before each copy), fence the back-edge. Segment = `U` iterations, no
  counting; costs `U×` rows in that loop region.

**The limit, plainly:** batching `K` iterations of a bare loop requires *something*
to advance per iteration — either a human write (the preferred fix, +1 paste) or a
generation-time unroll (extra rows). A pure-inline loop offers nothing free to
count, so there is no zero-cost batched option; the executor is ruled out. For a
curated talk you can leave bare-loop handling off entirely (no runaway bare loop
will appear); ship the back-edge bump on for the open-source path so nobody is ever
stuck.

## Why not the machine executor

The executor could place fences with exact per-click precision, but the user
explicitly wants to avoid depending on it, and precision isn't required. The
frame-id counter gives a "good enough, never-stuck" cut from purely static
structure already present in the sheet. Keep the executor only as an optional
*pre-flight estimate* of segment count for pricing — never on the placement path.

## Open implementation questions

- **Fence transparency to the address/jump map.** Inserted fence substeps have no
  bytecode address; they must not become jump targets nor shift the
  `address → step row` mapping (`Registry_StepRows`). The frame-budget fence rides
  an existing frame-entry/RESUME step (no new addressable row); intra-frame fences
  must be excluded from the address map.
- **Baseline plumbing.** `Segment_base_fid` needs a named cell the host writes when
  provisioning a copy (a one-cell write, same shape as the stdin write in
  `PauseHandler`). On the very first segment it's `0`.
- **`K` and `M` as dials.** Expose `--segment-frames K` (and `--segment-rows M`).
  `K → ∞` reproduces today's pause-only behavior.
- **Interaction with real pauses.** `gets`/extension still cut a segment early
  (natural boundary); the frame-budget simply resets its baseline at every new
  segment, whatever caused it.
- **Where exactly the frame-budget fence lives.** Either as a substep at frame
  entry, or folded into the Done-sheet active-frame nav routing
  (`IF(fid-base≥K, segment-landing, <existing route>)`). The nav-routing variant
  inserts zero rows but fires at a less predictable spot; the frame-entry substep
  is more legible and lands on a clean boundary. Prototype both.
