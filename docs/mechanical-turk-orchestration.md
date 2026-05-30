# Running the Human-Powered Ruby VM with Human Workers — Design & Plan

Status: proposal / research synthesis. Nothing built yet.

## Confirmed decisions (2026-05-28)

- **Scope:** one-time conference talk, BUT open-sourced and solid — people will want to play with the tool. Build it cleanly, not as a throwaway stunt.
- **Worker surface:** Excel in the browser (Office 365 / Excel for the web). Abstracted behind a `SheetProvider` seam so the community can add Google Sheets later.
- **Worker platform:** pluggable **adapters**. Two axes — *where the sheet lives* (`SheetProvider`) and *where the human comes from* (`Platform`). Ship a **custom audience platform** (self-hosted web app; the talk surface and zero-dependency default) and an **MTurk** adapter (scale). A trivial **manual** adapter for testing.

## The one insight that reframes everything

You don't need consensus. You already have a **golden-master oracle**.

`lib/spreadsheet_executor.py` walks the generated workbook exactly as a correct human would: after each LibreOffice recalc it computes the precise `(sheet, cell, value)` to write (or cells to clear), then advances via the workbook's own `Nav_back_active_frame` probe. It already backs both the e2e harness and `--auto` mode, so it's trusted production code. Run it offline once and you get the **canonical full state after every step** of the program.

Consequence: comparing a human's filled cells against a value you can compute *exactly and for free* beats majority-voting K paid humans to *approximate* it.

| | N-way consensus | Golden-master (recommended) |
|---|---|---|
| Cost per program | K≥3 paid HITs | 1 paid HIT |
| Correctness | Probabilistic; correlated errors on confusing steps make majorities agree on the *wrong* value | Exact |
| Localization | Tells you the agreed value, not where a dissenter erred | Names the exact diverging `(sheet, cell, step)` |
| Recovery | Discard & rerun | **Self-heal**: patch the bad cell, continue |

**So:** golden-master is the verifier. Parallelism (K copies) is for *availability* (hedge against abandonment/latency), **not** correctness — size K to the abandonment rate, not to a voting quorum. Consensus keeps a narrow role only: (1) detecting **generator bugs** — if several careful humans independently land on the same *non-golden* value, suspect the spreadsheet, not the humans; (2) future **nondeterministic** extensions (random/time/network) where the golden value isn't unique; (3) cheap **reputation sampling** of workers.

This is also a *better conference story*: "we don't trust the human — we verify every cell against the real VM, catch the exact step they got wrong, fix it, and keep going."

## Two adapter axes

The orchestrator core is platform-agnostic. It provisions a sheet, builds the golden master, sources a human, ingests edits, diffs, self-heals, reconciles, and resumes the CLI. Everything platform-specific lives behind two seams.

### `SheetProvider` — where the editable sheet lives

```ruby
module HumanRuby
  module Sheets
    class Provider
      def provision(job, k_index); end  # -> { sheet_url:, sheet_ref: }  one editable copy
      def read_state(run); end          # -> computed values for diffing (registers/heap/stdout/exit)
      def patch(run, cell_writes); end  # self-heal: write golden values into specific cells
      def lock(run); end                # freeze the answer after submit
    end
  end
end
```

- **`ExcelGraphProvider` (default, your choice).** `provision` = upload the xlsx to OneDrive (personal *or* Business) + `createLink type=edit scope=anonymous`. `read_state` has **two implementations**: (a) **Files-download** — `GET items/{id}/content` (works on personal accounts) → existing openpyxl + LibreOffice-recalc reader; (b) **Excel REST API** — `workbook/.../range` server-recalculated `values` (Business-only, lighter, no local recalc). Start with (a); switch to (b) if you adopt a Business tenant. `patch` = Graph range `PATCH` (Business, live-cell) or download→edit→re-upload (personal, races an open worker). `lock` = sheet/range protection (weaker on Excel — see constraints).
- **`GoogleSheetsProvider` (community/alt).** `provision` = Drive `files.copy` + `permissions.create({type:'anyone', role:'writer'})`. `read_state` = Sheets API `UNFORMATTED_VALUE`. `patch` = `batchUpdate`. `lock` = restrictive Protected Range. Lower friction for adopters (no Business tenant), but the existing reader is xlsx/openpyxl so it needs the Sheets-API read path.

### `Platform` — where the human comes from

```ruby
module HumanRuby
  module Platforms
    class Adapter
      def assign(run); end                       # make run.sheet_url available to a human; non-blocking
      def withdraw(run); end                      # pull an unclaimed/abandoned assignment
      def reward(run, amount:, reason:); end       # optional: pay/credit verified work
      def status(run); end                         # poll fallback; adapters may instead POST to the webhook
    end
  end
end
```

- **`AudienceAdapter` (default + the talk surface).** A self-hosted web app: a public "claim a job" queue; clicking it shows the worker the Excel-for-web link + instructions and a **Done / I'm stuck** control that POSTs straight back to the orchestrator (same origin — no MTurk iframe wall). For the talk, the audience *is* the VM. For open source, it's the zero-AWS default anyone can run locally.
- **`MTurkAdapter` (scale).** `assign` = `create_hit` with an **ExternalQuestion** pointing at the orchestrator's HIT page, which links out to `run.sheet_url` (you can't embed an editable sheet in the sandboxed HIT iframe — `X-Frame-Options` + third-party-cookie wall) and validates a completion token before enabling `externalSubmit`. `status` via SNS → webhook (`AssignmentAccepted/Submitted/Abandoned/Returned`). `reward` via `approve_assignment` + `send_bonus`. Gate hard: custom qualification test + HIT-approval > 98% + ≥1,000 approved + Locale.
- **`ManualAdapter` (testing).** `assign` just prints/stores the URL for you to hand to a known person. No marketplace, no payment.

## The worker surface: Excel in the browser

- **A personal Microsoft account may be enough for v1.** Earlier draft said this needs a Business tenant — that was an overstatement. Corrected breakdown (verified against current Microsoft docs, 2026-05):
  - **VERIFIED EMPIRICALLY END-TO-END (2026-05-28)** via `tmp/graph_spike.rb` against a real **personal** Microsoft account, using the default public Graph CLI client (`14d82eec-…`, **no app registration, no Business tenant, no client secret**). Confirmed by hand, in order: device-code auth → upload `.xlsx` → mint anonymous `edit` link → **open the link in a logged-out browser and edit a cell** (no sign-in wall) → download and see the edit → revoke the link. **The whole `SheetProvider` primitive set works on the cheap personal path — surface risk closed.**
  - **The link API round-trip is doc-verified for personal accounts** (current Graph docs, checked 2026-05): `createLink` and `permission` DELETE both list `Delegated (personal Microsoft account)`. So **mint anonymous edit link** (`createLink type=edit scope=anonymous` → returns a `Permission` with `id`, `roles:["write"]`) and **revoke** (`DELETE …/permissions/{id}` → 204, the lock-after-submit) both work on a personal account. The "anonymous link may be disabled by an administrator" caveat is org-tenant-only — a personal account has no admin gate. Caveat: on personal OneDrive you can't modify permissions on the drive *root*, only on the uploaded file item (fine — that's what we share).
  - ~~**The one thing docs can't settle:** whether a logged-out human actually edits via that anonymous link without hitting a sign-in wall.~~ **SETTLED 2026-05-28 — it works.** A logged-out browser edited the anonymous-link file with no sign-in prompt; the edit was readable back via download; revoking the permission locked it. The flaky-field-report concern did not materialize on this account.
  - **Reading state does NOT require the Excel REST API or a Business tenant.** The Graph **Excel REST API** (`workbook/.../range` values) is genuinely Business-only ("OneDrive Consumer … not available … only files stored in business platform"). *But* the **Files API** `GET /me/drive/items/{id}/content` download endpoint explicitly supports personal Microsoft accounts — download the worker's `.xlsx` and read it with the repo's existing openpyxl + LibreOffice-recalc reader (`recalc.py`). That also avoids depending on whether Excel-for-web writes cached values.
  - **A Business tenant buys two conveniences, not a hard requirement:** (1) reliable anonymous edit, (2) the lighter Excel REST API — range reads without download+recalc, and live-cell `PATCH` for self-heal that co-exists with an open worker session (the personal path patches via download→edit→re-upload, which races a worker who has the file open). Useful at the self-heal phase; not needed for Phase 1.
  - For *open-source adopters* who want zero Microsoft setup, the `SheetProvider` seam still lets them pick Google.
- **The Excel surface reduces to four primitives — and that set *is* the `SheetProvider` interface**, all doable on a personal account:
  1. **upload/provision** a copy (Files `PUT items/{id}/content`),
  2. **read** current state — three options: (a) Files `GET items/{id}/content` download → existing openpyxl+LibreOffice reader; (b) **OneDrive sync mirror**: run the sync client on the orchestrator host and read the auto-synced local file with the existing reader (simplest for local/talk; ~sec latency, conflict-copies, needs the client running — not for headless cloud); (c) Excel REST `range` values (Business-only, optional),
  3. **public access ON** (`createLink type=edit scope=anonymous`),
  4. **public access OFF** = lock after submit (delete the permission).
  - Hard fact: the file **must** live in OneDrive regardless — Excel-for-web only edits cloud-hosted files, so the "local mirror" is a *copy of* the cloud file, not a way to skip cloud hosting.
- **Don't embed the editable sheet in an iframe** — the Excel embed link is read-only; hand workers the full `createLink` edit URL (opens the real editor), and for MTurk link out from the HIT page.
- **`@` implicit-intersection trap applies** (Excel-for-web injects `@` on load) — the generator already dodges it (no `LET`, no two-range comparisons). Keep obeying those rules or cells silently resolve wrong.
- **Golden-master parity risk (new, important):** the golden master is computed with **LibreOffice**; workers compute with **Excel-for-web**. If a formula evaluates differently between the two, a worker's correctly-followed step can *look* diverged, or the workbook can guide them wrong. Mitigation: extend the `test_formula_*.rb` value/color regression to also evaluate via Excel/Graph, not only LibreOffice, so we certify per-opcode parity.

## The CLI ↔ app seam: reuse the pause/resume bridge

Commit `4350bd9` generalized the `gets`/`exit` pause pattern into a registered-extension ABI: the workbook parks by writing a sentinel into `Exit_code` (`'stdin'`/`'extension'`), `SpreadsheetWatcher#watch` sees it, dispatches to a handler, writes the result back, clears the sentinel, resumes.

**Orchestration is the same shape at a larger grain.** The human walkthrough is just a long-running "extension":

1. CLI compiles the job xlsx and registers a `human-walkthrough` extension.
2. Its handler HTTP-POSTs the compiled workbook + irep metadata to the orchestrator and **blocks** (long-poll / webhook) — exactly like `handle_extension_request` blocks on `entry.handler.call`.
3. Orchestrator provisions sheet copies (via `SheetProvider`), sources humans (via `Platform`), polls edits, diffs against golden, self-heals, reconciles.
4. When a Run reaches the verified final checkpoint, the orchestrator returns verified `Stdout_data` + `Exit_code` + final heap; the CLI writes them back and exits via `exit_code_for(...)` like today.

No new protocol — you're extending the one that exists. (A new sentinel must get the same non-fatal carve-out in `exit_code_for` that `'stdin'`/`'extension'` already have.)

## Orchestrator architecture (Rails)

**Data model (state machines in bold):**

- `Job(id uuid, source_rb, compiled_xlsx, irep_meta, inputs, K, generator_sha, sheet_provider, platform, status, result_stdout, exit_code)` — one per CLI invocation. **pending → golden_ready → provisioned → running → verified / failed**.
- `GoldenStep(job_id, seq, frame_id, opcode, sheet, cell, golden_value, kind)` — the precomputed oracle (from `spreadsheet_executor.py --trace` run offline at ingest). The diff target.
- `Run(id uuid, job_id, k_index, sheet_ref, sheet_url, platform_ref, worker_id, status, last_progress_at)` — one per parallel copy. **created → assigned → accepted → in_progress → completed / diverged / stuck / abandoned / healed**.
- `CellEdit(run_id, sheet, cell, value, observed_at)` — raw poll/webhook ingest.
- `Checkpoint(run_id, frame_id|step_seq, captured_state, verified, diverged, verified_at)` — what the worker reached, diffed against `GoldenStep`.
- `Divergence(run_id, golden_step_seq, sheet, cell, expected, actual, resolution[pending|healed|worker_corrected|generator_bug], healed_at)`.
- `Worker(platform, external_id, runs_count, divergence_rate, reputation)`.

**Background jobs (Solid Queue / Sidekiq):**

- `BuildGoldenMasterJob` — runs `spreadsheet_executor.py --trace` offline (heavy LibreOffice step; once **per Job** regardless of K), persists `GoldenStep`. **Must run unsandboxed in devenv shell** (soffice profile writes).
- `ProvisionRunsJob` — `SheetProvider#provision` × K, then `Platform#assign` × K.
- `PollRunJob` (recurring per active Run) **or** a provider/platform webhook — `SheetProvider#read_state` → `CellEdit`, recompute latest reachable `Checkpoint`, diff vs `GoldenStep`, transition the Run. (Diff is pure Ruby once edits are in the DB — cheap hot path.)
- Platform webhook endpoint — MTurk SNS or the audience app's Done/Stuck — drives Run transitions + reassignment.
- `WatchdogJob` — `last_progress_at` age → mark stuck, spin a replacement Run.

**Checkpoint granularity:** per-frame by default (CallStack push/pop boundaries are first-class via `Nav_back_active_frame`/`find_active_irep` — semantically meaningful, bounded). Escalate to per-opcode diffing **only inside** a frame that diverged. Never rely on final-output-only — it can't localize, can't resume, and never arrives for looping programs.

**Self-heal** is feasible because the workbook is path-independent at each checkpoint (the probe re-derives "what's next" from current cell state only). On divergence: `SheetProvider#patch` the golden cell(s), roll dependent cells forward, hand the same sheet back. Reuses the proven `extension_response_writer.py` primitive (write cell, clear sentinel, watcher resumes). Guardrails: cap auto-heals per run; if heals cluster on one step across workers, flag a **probable generator bug** and route to consensus-validation + a new `test_formula_<opcode>.rb` case.

## Phased rollout

Reordered so the **talk surface ships first** and needs no AWS:

- **Phase 0 — Golden master (mostly exists).** Run the executor offline in trace mode, persist full golden state. Validate with the existing e2e harness.
- **Phase 1 — Closed loop on the audience adapter.** CLI POSTs job → orchestrator provisions **one** Excel-for-web copy + one `AudienceAdapter` assignment → a person fills it → orchestrator polls Graph, diffs **only** final `Stdout_data`/`Exit_code` vs golden → on match, resume CLI via the `Exit_code` bridge. Proves the full CLI→app→human→CLI round-trip with zero marketplace dependency — runnable live at the talk.
- **Phase 2 — Per-frame checkpointing + stuck detection** (watchdog + the executor's same-location loop guard). See where a worker is and that they're progressing.
- **Phase 3 — Self-heal.** Patch-to-golden + resume; cap heals; cluster → generator-bug flag.
- **Phase 4 — Parallelism K>1** for abandonment resilience. First Run to verified wins; rest are warm spares.
- **Phase 5 — `MTurkAdapter`** (now the loop and verification are proven, plug in the marketplace): qualification test, gating, SNS, bonuses, chained-HIT payment.
- **Phase 6 — Consensus, scoped** to generator-bug detection (new opcodes) and worker-reputation sampling only.

Each phase is independently shippable and adds exactly one capability the previous lacked.

## Hard constraints to respect

- **Golden master is generator-versioned.** Golden values are produced *by* the generator; a generator change silently invalidates stored `GoldenStep`. Version each Job's golden master against the generator git SHA; rebuild on mismatch.
- **soffice work runs unsandboxed in devenv shell** (sandbox blocks profile/cache writes → silent no-op). Rails workers touching LibreOffice need the same environment guarantee.
- **Excel surface does NOT hard-require a Business tenant** (corrected). A personal Microsoft account can host the file, mint an anonymous edit link, and serve `.xlsx` downloads via the Files API for read-back through the existing reader. The Graph **Excel REST API** is the only piece that's Business-only — and it's optional (download+recalc replaces it). Open question for the spike: is anonymous no-sign-in editing *reliable enough* on a personal account, or do we need a Business tenant for that reliability?
- **Excel-vs-LibreOffice formula parity must be certified** per opcode (see surface section) or the golden diff false-positives.
- **`@` implicit-intersection rules** (no `LET`, no two-range comparisons) remain mandatory for every emitted formula.
- **MTurk iframe is HTML5-sandboxed** with undocumented `allow-*` flags — verify empirically in the Requester Sandbox. In preview, `assignmentId == 'ASSIGNMENT_ID_NOT_AVAILABLE'` — disable submission until accepted. No native mid-task heartbeat (instrument progress server-side). No per-checkpoint pay (use `SendBonus` / chained HITs). Approve good-faith work generously to protect requester reputation.
- **Anonymous editor identity is hidden** on both surfaces — attribute edits via the unique per-copy URL handed to the worker, not the edit signal.
- **One worker per copy** (concurrent edits on one workbook are unsafe); "anyone with link" means a forwarded link grants a stranger edit — limit blast radius with per-copy URLs, protected scaffold ranges, and frequent value snapshots.

## Open decisions (still need your call)

1. Nondeterministic extensions ever (random/time/network)? If yes, those cells need consensus, not golden-master, and the golden master must mark them structure-only.
2. Self-heal UX: surface the correction to the worker ("we fixed step N"), hide it, or dock reputation?
3. Payment model under golden-master (MTurk phase): per verified checkpoint, per Job, or per correct cell?
4. Global step/cost budget per Job to cap spend on accidental infinite loops? (executor already supports `--max-steps`.)
