# Changelog

## [Unreleased]

## [2.0.0] - 2026-12-06

### New Features

- **News and paper search**: `--type news` adds publisher and date, and `--type paper` adds authors, year, citation count, and a PDF link. See [search](https://github.com/edxeth/superlight-tinyfish-skill/blob/v2.0.0/README.md#search).
- **Fetch output that fits the agent's context**: Fetch cuts each page at 20,000 characters, or saves full pages with `--out`, so one long page cannot push the rest of the answer out of the agent's view. See [fetch](https://github.com/edxeth/superlight-tinyfish-skill/blob/v2.0.0/README.md#fetch).
- **Agents pick the skill when they should**: The new description makes agents use the skill for any link and for facts newer than their training. In pi benchmarks it was picked in 48 of 48 runs on Sonnet and GLM 5.3 Flash, against 0 of 6 runs for the v1.0.0 description. See [Use it](https://github.com/edxeth/superlight-tinyfish-skill/blob/v2.0.0/README.md#use-it).

### Breaking Changes

- The skill now runs only in [pi](https://github.com/earendil-works/pi) with the [pi-better-skills](https://github.com/edxeth/pi-better-skills) extension, because it calls its script as `$PI_SKILL_DIR/scripts/tinyfish.sh`. Install pi-better-skills, or call `scripts/tinyfish.sh` by its full path in other agents.
- `search` no longer accepts location, language, and page as extra words after the query, and an unquoted query is now an error instead of a silent search for its first word. Quote the whole query, and use `--location`, `--language`, and `--page`.

### Added

- Added `search --type news` and `--type paper`. News results show the publisher and date, and paper results show authors, venue, year, citation count, and a PDF link.
- Added search filters: `--recent`, `--after`, `--before`, `--year-min`, `--year-max`, `--include-domains`, `--exclude-domains`, `--purpose`, and `--limit`.
- Added fetch options: `--max-chars`, `--out DIR` to save full pages as files, `--select` and `--exclude` CSS selectors, `--fresh` to skip TinyFish's cache, `--timeout` per URL, and `--purpose`.
- Added the author and published date to fetch output ([#1](https://github.com/edxeth/superlight-tinyfish-skill/pull/1) by [@FasalZein](https://github.com/FasalZein)).
- Added the target's HTTP status to failed fetch URLs, for example `page_not_found (HTTP 404)` ([#1](https://github.com/edxeth/superlight-tinyfish-skill/pull/1) by [@FasalZein](https://github.com/FasalZein)).
- Added offline tests that run with `bash tests/run.sh`, a fake `curl`, and fake keys.

### Changed

- Changed the skill description so agents use the skill for any link the user gives and for facts newer than their training, such as versions or release dates.
- Shortened the `SKILL.md` body from 519 to 381 words.
- Changed key checking to happen only on request. `validate` now tests each named key once, prints keys by number instead of key fragments, and exits 1 when any key fails.
- Changed search output to one line per field. Snippets print on one line, and a PDF link prints only when it differs from the result URL.

#### Fetch output is capped per page
Refs: `d173680`, `8d4c80a`, `6cf123f`, `eb8bcc5`

Fetch now cuts each page at 20,000 characters and prints a marker with the full length. Use `--max-chars N` to change the cap, `--max-chars 0` to remove it, or `--out DIR` to save full pages to files and print their paths.

Before, a long page could fill the agent's context, and pi showed only the end of the output, so the start of the page was lost. `--links` now shows up to 100 links in page order, without same-page anchors or duplicates, instead of the first 10.

#### Retries and key rotation are bounded
Refs: `8d4c80a`, `6cf123f`, `862ea4a`

Each call tries each key at most once, and only after a 401, 402, or 429. A server error, a broken transfer, or a failed connection gets one retry, and a slow TinyFish answer gets none. When every key is limited, the script stops and names the wait from `Retry-After`, or the 00:00 UTC daily reset.

Before, one failing fetch with three keys could retry for about 22 minutes and reported every failure as a rate limit. The rotation index now lives in a private per-user temporary folder (`$XDG_RUNTIME_DIR/tinyfish-<uid>` on Linux, `$TMPDIR/tinyfish-<uid>` on macOS), and the key goes to `curl` on standard input instead of the process list.

### Fixed

- Fixed `fetch --links` failing on macOS when TinyFish returned no link list, because the script used GNU-only `grep -oP` ([#1](https://github.com/edxeth/superlight-tinyfish-skill/pull/1) by [@FasalZein](https://github.com/FasalZein)).
- Fixed URL encoding of search queries that contain quotes ([#1](https://github.com/edxeth/superlight-tinyfish-skill/pull/1) by [@FasalZein](https://github.com/FasalZein)).
- Fixed the documented free limits. The README listed 5 searches and 25 URLs per minute. The limits are 30 searches and 150 URLs per minute, with daily caps of 12,000 searches and 1,000 URLs ([#1](https://github.com/edxeth/superlight-tinyfish-skill/pull/1) by [@FasalZein](https://github.com/FasalZein)).
- Fixed `validate` testing whichever key came next in rotation instead of the key it named, which could report a bad key as OK.
- Fixed a cut-off or non-JSON reply being printed as search results with exit code 0. The script now reports an error.
- Fixed a fetch where every URL failed exiting with code 0. It now exits 1 and lists the failures under `## Errors`.
- Fixed an empty entry in a comma-separated `TINYFISH_API_KEY` being used as a key.
- Fixed searches being slowed by a Python start for every search parameter, about 27 ms each.

[Unreleased]: https://github.com/edxeth/superlight-tinyfish-skill/compare/v2.0.0...HEAD
[2.0.0]: https://github.com/edxeth/superlight-tinyfish-skill/compare/v1.0.0...v2.0.0
