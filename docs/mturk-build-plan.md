# MTurk mode — implementation plan (Sandbox target)

Goal: `human-ruby run program.rb --mturk` compiles the workbook, hands it to a human worker on Mechanical Turk (Sandbox), and runs the program to completion — streaming `stdout`, handling `stdin`/extension pauses, and returning the program's exit code — exactly like local manual mode, but the "human" is a remote Turk worker editing the sheet in Excel-for-web.

## The key insight: the watcher is already the engine

`SpreadsheetWatcher#watch` ([lib/spreadsheet_watcher.rb:42](../lib/spreadsheet_watcher.rb)) is a poll loop built entirely around **a local file path + 3 Python helpers**:

- reads state by shelling `spreadsheet_reader.py {path}` → `{ok, stdout, done, exit_code, extension}`
- on `exit_code == "stdin"` → `handle_stdin_request` (terminal input → `spreadsheet_writer.py`)
- on `exit_code == "extension"` → `handle_extension_request` (registry dispatch → `extension_response_writer.py`)
- on `done`/numeric exit → returns `exit_code_for(...)`
- change detection = local file **mtime**

**MTurk mode changes only two things:** *where the file lives* (local → OneDrive) and *the change signal* (mtime → OneDrive cTag). Everything else — stdin pause, extension pause, completion, stdout streaming, exit code — is reused verbatim. The worker hitting a `stdin`/`extension` pause is detected exactly the same way it is today; the only difference is the response is written to the downloaded copy and **pushed back** to OneDrive.

## Pluggability: one core, two seams (see [architecture-pluggable.html](architecture-pluggable.html))

Everything is built from one unchanging **core** — workbook + `Exit_code` contract (`stdin`|`extension`|`done`) + the Python read/write helpers + `PauseHandler` — plus two swappable seams:

- **① `SheetStore`** — where the sheet lives + how we read/write it. `LocalStore` (today), `OneDriveStore` (now), `GoogleSheetsStore` (later). Methods: `changed?`, `path`, `publish_link`, `commit`, `lock`.
- **② `Platform`** — how a remote human is sourced + the task lifecycle. `MTurkPlatform` (now), Prolific/Audience (later). Methods: `present(link:, instructions:)`, `await_handoff(handle)`, `settle(handle, ok:)`, `teardown(handle)`.

Existing modes are just combinations: manual = `LocalStore` + desktop human; `--auto` = `LocalStore` + executor; `--mturk` = `OneDriveStore` + `MTurkPlatform`. **A new worker site = one 4-method `Platform` class** — core, store, and segment loop don't change. Only refactor to existing code: the `SheetStore` seam on the watcher (`LocalStore` = today's behavior) + lifting `PauseHandler` out of the watcher. `--auto`/manual stay untouched; `PlatformRunner` is additive.

## Components

### New: `lib/human_ruby/graph_client.rb` (promote the spike)
Turn `tmp/graph_spike.rb` into a real client. Stdlib `net/http` (matches the spike; no gem).
- `upload(local_path, remote_name) -> item_id`
- `download(item_id, local_path)`
- `content_tag(item_id) -> ctag` (GET `…/items/{id}?select=cTag` — cheap change check, no full download)
- `create_link(item_id) -> { url:, permission_id: }` (`type:edit, scope:anonymous`)
- `revoke(item_id, permission_id)` (DELETE permission)
- Auth: device-code flow, but **cache the refresh token** (we already request `offline_access`) in `~/.config/human-ruby/graph.json` (0600) and silently refresh; only device-login when there's no valid refresh token. No re-login every run.

### New: `lib/sheet_store.rb`
A thin seam the watcher polls instead of a bare path.
- `LocalStore` — today's behavior: `path` = the file, `changed?` = mtime delta, `commit` = no-op. (Preserves the existing local flow exactly.)
- `OneDriveStore(graph, item_id)` — `path` = a temp working copy; `changed?` = cTag delta → if changed, download into the temp path; `commit(after a local write)` = upload the temp path and rebaseline the cTag (so our own write isn't re-processed as a worker edit).

### Refactor: `SpreadsheetWatcher` (surgical)
- Constructor takes `store:` (defaults to `LocalStore.new(path)` → zero behavior change; existing tests must stay green).
- Replace `safe_mtime`/`@last_mtime` with `@store.changed?`; hand `@store.path` to the Python helpers; after a successful stdin/extension write call `@store.commit`.
- All stdin/extension/done/exit logic untouched.

### New: `lib/mturk_client.rb`
Wrap `aws-sdk-mturk` (`Aws::MTurk::Client`), Sandbox endpoint by default (`https://mturk-requester-sandbox.us-east-1.amazonaws.com`, region us-east-1).
- `create_hit(question_html, title:, reward:, lifetime:, duration:) -> hit_id`
- `assignments(hit_id)`, `approve(assignment_id)`, `expire(hit_id)`, `delete(hit_id)`

### New: `lib/mturk_runner.rb` (orchestrator, analogous to `AutoRunner`)
The thing `--mturk` invokes. **Segment loop** — the pause is the task boundary, so the host only writes between HITs:
1. `graph.upload` the compiled xlsx → `item_id`.
2. Loop: `graph.create_link` → post HIT (HTMLQuestion embedding the link) → wait for the worker's submit (poll `mturk.assignments`; SNS later) → `graph.revoke` the link → read state via `spreadsheet_reader.py` + stream new stdout:
   - **pause** (`stdin`/`extension`): write the response into the now-idle file + clear `Exit_code` (shared `PauseHandler`, reusing the existing Python writers) → `mturk.approve` → next iteration.
   - **done** (CallStack empty): `mturk.approve` → return `exit_code_for(...)`.
3. On Ctrl-C / error: teardown (expire HIT, revoke link).

Reads/writes go through `OneDriveStore` + the same Python helpers as `SpreadsheetWatcher`. Factor the stdin/extension dispatch (currently inside the watcher) into a shared `PauseHandler` that both the local watcher and this runner call.

### New: `lib/mturk/hit.html` (HTMLQuestion body)
Use **HTMLQuestion** (MTurk hosts the HTML — *no HTTPS server of our own needed for v1*). A `<crowd-form>` with: instructions, a link to `edit_url` (`target="_blank"`), and a "I've finished" submit. MTurk handles `externalSubmit`.

### Wire-up: `bin/human-ruby`
Add `--mturk` (Sandbox by default) to `parse_run_options`; in `run_program`, branch to `MTurkRunner` alongside the existing `--auto`/manual branches ([bin/human-ruby:148](../bin/human-ruby)).

## Build phases (each independently runnable)

- **A. GraphClient.** Promote the spike + token caching/refresh. Needs nothing from you (account already authed once). Test: upload/link/download/revoke round-trip from Ruby.
- **B. SheetStore seam + OneDriveStore.** Refactor watcher to `store:` (LocalStore default; run existing suite — must stay green). Add OneDriveStore. **Test without MTurk:** host a workbook on OneDrive, you edit it in Excel-for-web, CLI streams `stdout` and detects done. Proves remote read + completion.
- **C. Segment boundary + write-between-sessions.** Worker runs to a pause and closes/submits → host writes the response into the now-idle file + clears `Exit_code` → issues a fresh link → worker (or next worker) reopens and resumes. Test without MTurk: edit until the pause, close the tab, host writes, open a new link and continue. Segmenting means the host only ever writes between sessions, so there's no live-write race left to spike.
- **D. MTurkClient + HTMLQuestion + MTurkRunner + `--mturk`.** Post a Sandbox HIT linking to the sheet; you accept it as a Sandbox *worker*, do the sheet, submit; CLI completes + approves. The whole thing.
- **E. Lifecycle polish.** Abandonment/expiry, Ctrl-C teardown, `--verbose` progress, basic stuck detection.

Phases B and C need **no MTurk** — they de-risk the remote read/write/pause loop with just you editing a shared OneDrive sheet, before the marketplace is involved.

## Propagation & the write-back question (no desktop Excel anywhere)

Nothing is "mounted" — the host uses the **Graph HTTP API**, the worker uses **Excel-for-web** (writes straight to MS servers). Split by direction:

- **Reads (worker → host): fine.** Excel-for-web autosaves to the server every few seconds; host polls the cheap **cTag** and downloads only on change. Few-to-tens-of-seconds lag, invisible vs. human pace. `spreadsheet_reader.py` already returns `ok:false` on a mid-save partial read and the watcher retries next poll. Completion + stdout detection are safe.
- **Writes (host → worker, to answer a `stdin`/`extension` pause): the real risk.** A full-file `PUT` while the worker has the file open in Excel-for-web may (1) conflict with their live session (reject / conflict-copy / clobber), and (2) not be visible to their open tab until they reload. This is the Phase C unknown.

**Solution (chosen): segment the program at pause boundaries — the pause IS the task boundary.** Never write a file that's being edited; only write *between* HITs. This dissolves the write race instead of fighting it, and is the research-recommended "chained short HITs" pattern (pay-per-chunk, abandonment-recoverable, per-segment checkpoint for free).

Per-segment protocol (airtight, no concurrent session ever):
1. File in its current state → `createLink` → post HIT N (HTMLQuestion embedding that link).
2. Worker runs until the sheet says STOP (next `stdin`/`extension` pause, or done) → submits HIT N.
3. On submit: host **revokes the link** (kills their access) → reads state:
   - **done** (CallStack empty) → approve, return exit code. Finished.
   - **pause** → host writes the stdin/extension response + clears `Exit_code` into the now-idle file, approves HIT N → back to (1) for segment N+1 with a fresh link.

The write in (3) happens *after revoke, before the next link* — so PUT-conflict / reload-visibility cannot occur.

Variants: **A — new HIT per segment** (chosen for v1: fits HTMLQuestion, zero server; a *different* worker may take each segment). **B — one HIT, expire link + issue a new one mid-task** (single worker throughout, but needs a dynamic page to push the new link → ExternalQuestion + server; deferred).

Common case: pre-seeded inputs (`--inputs`) → zero runtime pauses → **one segment, one worker, start to finish**. Segmenting only kicks in for programs doing runtime `gets`/host-calls.

## Scope for v1 (explicitly deferred)
- **No golden-master verification.** v1 trusts the worker's sheet state (CallStack-empty = done), streams stdout, returns the exit code — same trust model as local manual mode. Grading/verification is a later phase.
- **No parallelism / K copies / consensus.** Single worker, single sheet.
- **HTMLQuestion, not ExternalQuestion** — avoids hosting an HTTPS page. Revisit if we need a richer in-HIT UI.

## What I need from you (for Phase D; A–C don't need it)
1. **MTurk Sandbox + AWS creds.** An AWS account, a **Requester Sandbox** account (requestersandbox.mturk.com) linked to it, and IAM credentials (access key + secret) with MTurk access — provided as `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` (or a named profile). Also a **Worker Sandbox** login (workersandbox.mturk.com) so you can accept your own test HIT.
2. **Confirm:** OK to add `aws-sdk-mturk` to the Gemfile.
3. **Confirm:** keep using the public Graph CLI client id (device-code + cached refresh token) for now, vs. registering our own Entra app (6 clicks). Public client already works; our own app is cleaner long-term but not required for v1.
4. **Confirm:** HTMLQuestion approach (worker opens the sheet in a new tab from the HIT, returns, clicks submit) is acceptable for v1.

I can start **Phase A now** — it needs nothing from you.
