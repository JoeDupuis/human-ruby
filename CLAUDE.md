# Human-Powered Ruby VM

Conference talk project: a "mechanical turk" Ruby VM where humans manually execute mruby bytecode opcodes.

## Concept

Take mruby's VM and rewrite the execution engine so that humans step through bytecode instructions (push, pop, add, etc.) instead of a CPU. The mruby compiler/parser generates the bytecode as usual — the human replaces the VM interpreter.

## Reference Codebase

The mruby source lives at `/Users/joedupuis/workspace/mruby`. Use it as reference for understanding opcodes, VM architecture, bytecode format, and data structures.

## Temp Files

For your own scratch files (test scripts, sample programs, debug artifacts) use `./tmp/` — it's gitignored and always sandbox-writable.

Runtime code (anything shipped in `lib/` or `bin/`) should use the system temp dir via `Tempfile.new` or `Dir.tmpdir`. The sandbox maps `TMPDIR` to a writable location, so this works fine in dev too.

## Excel formula trap: implicit `@` injection

openpyxl writes formulas in legacy mode without the dynamic-array flag. When Excel loads a workbook and sees a formula whose shape *could* return an array, it silently injects `@` (the implicit-intersection operator) in front of range references and named-range names, which collapses them to a single cell and breaks the formula. `IFERROR` swallows the error and you see a fallback string instead of a real value, which makes the bug very hard to diagnose.

We've hit this twice already — once with `LET` (every named bound by `LET` got `@<name>` injected) and once with array `MATCH` over a product of two ranges (`MATCH(1, (A=x)*(B=y), 0)` → `(@A=x)*(@B=y)`). The fix is the same in both cases: avoid the formula shape that triggers legacy mode, rather than fight the `@` injection.

When emitting Excel formulas from `lib/spreadsheet_generator.py` or any `lib/opcodes/*.rb` renderer:

- **Don't use `LET`.** Inline the bindings even when it makes the formula longer. Repetition beats the `@` trap.
- **Don't compare two ranges inside a single formula** (e.g., `(named_range_a = scalar) * (named_range_b = scalar)`). If you need a multi-criteria match, add a hidden helper column that pre-concatenates the keys, define a named range over it, and do single-criteria `MATCH` against that.
- **Scalar lookups stay safe.** `INDEX`, `MATCH`, `VLOOKUP`, `IF`, `IFERROR`, `INDIRECT`, `HYPERLINK`, `LARGE`, `MAX` over a named range are all fine as long as the result is a scalar going into another scalar context.
- **If you find yourself wanting `LET` for readability**, build the formula as a Ruby/Python string with named pieces and concatenate — same readability for the author, no `LET` in the output.

When debugging a formula that returns the IFERROR fallback even though the data looks correct, suspect `@` first. The on-disk XML formula won't have `@`, but Excel inserts it on load. Verify by clicking the cell in Excel and reading the formula bar.
