# human-ruby web — the audience worker pool

A Rails app that replaces Mechanical Turk as the human backend for the
human-powered Ruby VM. People submit a Ruby program through a web terminal;
the program is compiled to a spreadsheet on OneDrive; workers claim segments
from a pool and execute them by hand in Excel for the web.

## How it maps onto the CLI architecture

The app implements the same `HumanRuby::Platform` seam as `MTurkPlatform`:

- `PoolPlatform#post` uploads the segment's xlsx to OneDrive (same
  `GraphClient#provision_copy` as `--mturk`) and creates a claimable
  `Segment` row instead of a HIT.
- Workers claim a segment in the UI (claim-once is a single conditional
  `UPDATE`), get the anonymous edit link, fill the sheet, then submit
  Done / I'm stuck.
- `PoolPlatform#poll` sees the submitted row, revokes the edit link, downloads
  the sheet, and hands it back to the unchanged `SegmentRunner`, which handles
  fences, stdin parks, extensions and re-seeding exactly like the CLI.

The "terminal" is not a shell. Submitted programs are compiled by `mrbc`
(never executed) in a subprocess with a scrubbed environment; the only thing
that ever executes the program is the humans. stdin typed into the terminal is
written into a spreadsheet cell as data.

## Concepts

- **Run** — one submitted program. Addressed only by an unguessable token URL.
  `pool` runs surface their segments on the public pool page; `private` runs
  only show them on the run page (share the URL to hand segments out, or claim
  them yourself).
- **Segment** — one claimable unit of work (one spreadsheet copy). Claimed at
  most once, by exactly one browser session. The OneDrive edit link is only
  shown to the claimant.
- **Terminal** — live stdout via Turbo Streams; when the VM parks on the
  `stdin` sentinel the run page shows an input prompt.

## Setup

```bash
cd web
bundle install
bin/rails db:prepare
bin/rails graph:auth   # one-time OneDrive device-flow auth (token is cached)
bin/rails server
```

Jobs run in-process in development (`:async` adapter). In production the app
uses Solid Queue — run `bin/jobs` alongside the server.

## Tests

Run unsandboxed inside `devenv shell` (compile tests shell out to mrbc +
python/openpyxl):

```bash
bin/rails test
WEB_E2E=1 bin/rails test test/integration/e2e_run_test.rb   # full loop, needs LibreOffice
```

The e2e test plays the human with the LibreOffice auto-executor against a fake
in-memory "OneDrive", covering compile → provision → claim → execute →
submit → stdin park/resume → exit code.
