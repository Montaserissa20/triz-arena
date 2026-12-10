# AGENTS.md — TRIZ Arena + Vaka 23 (Adaptive Multi-Model Voting)

Guidance for humans and coding agents working in this repository. `CLAUDE.md`
is a Git symbolic link (mode `120000`) to this file.

The repository holds two YZM379 assignments (course concept: Dr. Nurettin Şenyer):

1. **TRIZ Arena** (`ruby yenilik.rb`) — previous assignment, documented in `docs/TRIZ_ARENA_TR.md`.
2. **Case 23, adaptive multi-model voting** (`ruby uygulama.rb`) — current assignment, documented in `README.md`.

Both must keep working; do not delete or weaken the previous assignment's tests.

## Architecture

| File | Responsibility |
| - | - |
| `yenilik.rb`, `lib/game.rb`, `lib/triz_matrix.rb`, `lib/scoring.rb`, `lib/report.rb` | TRIZ Arena (previous assignment) |
| `uygulama.rb` | Case 23 entry point; option parsing; builds the two clients with one shared guard |
| `lib/voting_app.rb` | Turkish menu, live decision screen, three-strategy comparison, game mode, demos |
| `lib/voting.rb` | Strategies A (single), B (full voting), C (adaptive); voting formula |
| `lib/decision_client.rb` | The only code that touches the network; allowlist, pricing check, batching, validation, latency |
| `lib/request_guard.rb` | Request budget and cost lock shared by both clients (thread-safe) |
| `lib/decision_result.rb`, `lib/strict_json.rb` | Result value object; JSON parsing that rejects duplicate keys |
| `lib/case_library.rb` | Loads `data/cases.json` (inference input) and `data/gold.json` (evaluation only) |
| `lib/gold_verifier.rb`, `tools/run_case.rb` | Re-derive gold labels by running reviewed fixtures in a child process |
| `lib/evaluation.rb`, `lib/voting_benchmark.rb`, `lib/result_store.rb` | Metrics, 5-run benchmark, JSON/CSV/Markdown exports |
| `lib/fixture_client.rb` | OFFLINE SIMULATION client (labelled fixtures) and replay client |
| `lib/voting_report.rb`, `lib/game_score.rb`, `lib/prompt.rb` | Terminal output, game scoring, safe input |
| `test/` | Offline Minitest suite; `test_helper.rb` holds fakes and the network guard |

## Development rules

- Ruby 3.4, standard library only (`net/http`, `uri`, `json`, `open3`, `optparse`) plus bundled Minitest.
- English identifiers and comments; Turkish user interface and README.
- Use `Data.define` for value objects; inject dependencies (clients, clock, IO) so tests can pass fakes.
- Candidate and case IDs are Strings; convert Symbols with `to_s`.
- Parse numbers with `Integer(value, 10, exception: false)`; handle `nil` explicitly.
- Time with `Process.clock_gettime(Process::CLOCK_MONOTONIC)`.
- Every behaviour change needs an offline test. Keep changes small.

## Commands

```
ruby -w -e "Dir.glob('test/test_*.rb').sort.each { |f| require File.expand_path(f) }"
ruby uygulama.rb --verify-data
ruby uygulama.rb --demo-offline --plain
ruby uygulama.rb --demo-live --plain              # live, at most 6 requests
ruby uygulama.rb --benchmark-live --runs 5 --pause 20   # live, at most 25 requests
ruby uygulama.rb --results
ruby yenilik.rb                                   # previous assignment
```

## API configuration

- Endpoint: `POST https://openrouter.ai/api/alpha/decisions`, primitive `choice`, several named questions per request.
- Allowed models (`DecisionClient::ALLOWED_MODELS`), nothing else:
  - primary `perplexity/pplx-decider-flash-v1.3:free`
  - secondary `perplexity/pplx-decider-v1.3:free` (also TRIZ Arena's model)
- Probabilities must cover exactly the candidate IDs, lie in 0..1 and sum to 1.0 (tolerance 0.02).
- Credential: environment variable `triz-arena`, read only with `ENV.fetch`.
- TypeSafe Jev is NOT called. Never claim that it was.

## Zero-cost policy (non-negotiable)

- No paid model, no model substitution, never remove `:free`, no fallback models or providers.
- Before inference, the public price list of the model must show every price as zero; otherwise stop.
- Requests send `allow_fallbacks: false` and `max_price` of 0.
- Both clients share one `RequestGuard`: a bounded budget, and HTTP 402 or `usage.cost > 0` locks every client.
- Never buy credits or change billing settings. A key's spending limit is not permission to spend.
- Never substitute chat completions for the Decisions API.
- Live calls during development need the owner's authorization and a stated budget.
- Stop on HTTP 429; never loop retries.

## Data and evaluation rules

- Gold labels live only in `data/gold.json`; they must never reach a request. `Voting.questions_for` is the
  only code that turns cases into inference input.
- Only reviewed static fixtures from `data/cases.json` may be executed (by `GoldVerifier`, in a child process
  without the API key). Never execute user input or model output.
- The confidence threshold (default 0.80) is fixed for the final benchmark; do not tune it on the gold labels.
- Never write invented numbers into README or results; `results/SUMMARY.md` is generated from `results/benchmark.json`.
- Offline fixture output must always be labelled as simulation.

## Secret management

- The key lives only in the environment. Never hardcode, print, log or commit it.
- Error messages never include response bodies or headers. Tests use the fake value `fake-test-key`.

## Forbidden practices

- Monkey patching and `method_missing`.
- Fabricated, random or hardcoded probabilities during live operation.
- Automatic retries, disabling TLS verification, network access in tests.
- Pushing, merging into `main` or publishing without the owner's approval.

## Fail-closed behaviour

- Strategy A abstains on Hiçbiri, ties and invalid or failed responses.
- Strategy B abstains when either model picks Hiçbiri, the combined distribution is tied, or either response
  is missing or invalid.
- Strategy C abstains immediately on a primary Hiçbiri; it escalates only when confidence < threshold or the
  top option is tied; it abstains on a secondary Hiçbiri, a combined tie, or a failed secondary response.
- A request-level failure stops the benchmark; partial results are saved as `incomplete`.

## Verification procedures

1. Run the offline tests (they must pass without a network or the variable).
2. `ruby uygulama.rb --verify-data` must report 0 mismatches.
3. `git ls-files -s CLAUDE.md` must show mode `120000`; `git cat-file -p :CLAUDE.md` must print `AGENTS.md`.
4. Search tracked files and history for secrets: `git grep -n "sk-or-"` and
   `git log -p --all -G "sk-or-[A-Za-z0-9-]{10,}"` must find nothing.
5. `git grep -n "perplexity/pplx" -- lib uygulama.rb yenilik.rb`: only the two `:free` IDs may appear as models.
