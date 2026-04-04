# Human-Powered Ruby VM

Conference talk project: a "mechanical turk" Ruby VM where humans manually execute mruby bytecode opcodes.

## Concept

Take mruby's VM and rewrite the execution engine so that humans step through bytecode instructions (push, pop, add, etc.) instead of a CPU. The mruby compiler/parser generates the bytecode as usual — the human replaces the VM interpreter.

## Reference Codebase

The mruby source lives at `/Users/joedupuis/workspace/mruby`. Use it as reference for understanding opcodes, VM architecture, bytecode format, and data structures.

## Temp Files

Always use `./tmp/` for temporary files (e.g., mrbc output, test artifacts). Do NOT use `$TMPDIR` or `Dir.tmpdir` — those resolve to system paths outside the sandbox and will trigger permission prompts. When using `Tempfile.new`, pass `./tmp/` as the second argument.
