# Human-Powered Ruby VM

Conference talk project: a "mechanical turk" Ruby VM where humans manually execute mruby bytecode opcodes.

## Concept

Take mruby's VM and rewrite the execution engine so that humans step through bytecode instructions (push, pop, add, etc.) instead of a CPU. The mruby compiler/parser generates the bytecode as usual — the human replaces the VM interpreter.

## Reference Codebase

The mruby source lives at `/Users/joedupuis/workspace/mruby`. Use it as reference for understanding opcodes, VM architecture, bytecode format, and data structures.

## Temp Files

For your own scratch files (test scripts, sample programs, debug artifacts) use `./tmp/` — it's gitignored and always sandbox-writable.

Runtime code (anything shipped in `lib/` or `bin/`) should use the system temp dir via `Tempfile.new` or `Dir.tmpdir`. The sandbox maps `TMPDIR` to a writable location, so this works fine in dev too.
