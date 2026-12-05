# AGENTS.md — TRIZ Arena

Guidance for humans and coding agents working in this repository. `CLAUDE.md`
is a Git symbolic link (mode `120000`) to this file.

## Architecture

| File | Responsibility |
| - | - |
| `yenilik.rb` | Entry point; builds the client and starts the game |
| `lib/game.rb` | Turkish CLI flow, input validation, background request thread, rounds, statistics |
| `lib/decision_client.rb` | The only code that touches the network; zero-cost policy, HTTP, validation, latency |
| `lib/decision_result.rb` | Immutable result value; probability ranking and ties |
| `lib/triz_matrix.rb` | Deterministic software contradiction matrix |
| `lib/scoring.rb` | Fail-closed verdicts, confidence threshold, scoring formula |
| `lib/report.rb` | Terminal report, tables, ANSI colors with plain fallback |
| `test/` | Offline Minitest suite; `test_helper.rb` holds fakes and the network guard |

Dependencies point one way: `game` → `decision_client`, `triz_matrix`, `scoring`, `report`.

## Development rules

- Ruby 3.4, standard library only (`net/http`, `uri`, `json`) plus bundled Minitest.
- English identifiers and comments; Turkish user interface and README.
- Candidate IDs are Strings. Convert Symbols with `to_s` / `transform_keys(&:to_s)`.
- Handle `nil` explicitly (`fetch`, `dig`, `&.`, validation).
- Keep changes small. Every behaviour change needs an offline test.

## Commands

Run the game (add `--plain` or set `NO_COLOR` to disable colors):

```
ruby yenilik.rb
```

Run all offline tests:

```
ruby -w -e "Dir.glob('test/test_*.rb').sort.each { |f| require File.expand_path(f) }"
```

## API configuration

- Endpoint: `POST https://openrouter.ai/api/alpha/decisions`
- Model: `perplexity/pplx-decider-v1.3:free` (constant `DecisionClient::MODEL`)
- Primitive: `choice`; response probabilities must cover exactly the candidate IDs
  and sum to 1.0 (tolerance 0.02).
- Credential: environment variable `triz-arena`, read with `ENV.fetch`.

## Zero-cost policy (non-negotiable)

- No paid model, no model switching, never remove `:free`, no fallback models or providers.
- Before inference the public price list must show every price as zero; otherwise stop.
- Requests send `allow_fallbacks: false` and `max_price` of 0.
- HTTP 402 or a non-zero `usage.cost` locks the client for the rest of the process.
- Never buy credits or change billing settings. A key's spending limit is not permission to spend.
- Never substitute chat completions for the Decisions API.
- Live calls during development need the owner's authorization (initial budget: 6).

## Secret management

- The key lives only in the environment. Never hardcode, print, log or commit it.
- Do not add `.env` files with real values. Error messages never include response bodies or headers.
- Tests use the fake value `fake-test-key`.

## Forbidden practices

- Monkey patching and `method_missing`.
- Fabricated, random or hardcoded probabilities during real gameplay.
- Automatic retries or retry loops.
- Disabling TLS certificate verification.
- Network access in tests.
- Pushing or publishing without the owner's approval.

## Fail-closed behaviour

A stage is scored only if the request succeeded, validation passed, there is no
tie for first place, the model did not choose `other`, its top probability is at
least `Scoring::CONFIDENCE_THRESHOLD` (0.40) and the player did not choose
`other`. Otherwise the round stops, gets no score and no penalty, and may only
be retried manually.

## Verification procedures

1. Run the offline tests (they must pass without a network or the variable).
2. `git ls-files -s CLAUDE.md` must show mode `120000`;
   `git cat-file -p :CLAUDE.md` must print `AGENTS.md`.
3. Search tracked files and history for secrets: `git grep -n "sk-or-"` and
   `git log -p --all -G "sk-or-[A-Za-z0-9-]{10,}"` must find nothing.
4. `git grep -n "perplexity/pplx"`: runtime code must use only the `:free` constant.
5. For live checks, play one round and confirm the report shows real latencies.
