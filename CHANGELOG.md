# Changelog

## [Unreleased]

### Breaking Changes

- The skill now runs only in [pi](https://github.com/earendil-works/pi) with the [pi-better-skills](https://github.com/edxeth/pi-better-skills) extension, because it calls its script as `$PI_SKILL_DIR/scripts/tinyfish.sh`. Install pi-better-skills, or call `scripts/tinyfish.sh` by its full path in other agents.
- `search` no longer accepts location, language and page as extra words after the query, and an unquoted query is now an error instead of a silent search for its first word. Quote the whole query, and use `--location`, `--language` and `--page`.

### Added

- Added `search --type news` and `--type paper`. News results show the publisher and date, and paper results show authors, venue, year, citation count and a PDF link.
- Added search filters: `--recent`, `--after`, `--before`, `--year-min`, `--year-max`, `--include-domains`, `--exclude-domains`, `--purpose` and `--limit`.
- Added fetch options: `--max-chars`, `--out DIR` to save full pages as files, `--select` and `--exclude` CSS selectors, `--fresh` to skip TinyFish's cache, `--timeout` per URL, and `--purpose`.
- Added offline tests that run with `bash tests/run.sh`, a fake `curl` and fake keys.

### Changed

- Changed the skill description so agents use the skill for any link the user gives and for facts newer than their training, such as versions or release dates. In pi benchmarks the agent picked the skill in 24 of 24 runs on Sonnet and on GLM 5.3 Flash, up from 12 of 24 and 19 of 24.
- Shortened the `SKILL.md` body from 603 to 381 words and `reference/troubleshooting.md` from 914 to 653 words. They name no other skill or tool, and they drop the unsupported "5-7x more content" claim.
- Changed key checking to happen only on request. `validate` now tests each named key once, prints keys by number instead of key fragments, and exits 1 when any key fails.
- Changed search output to one line per field. Snippets print on one line, and a PDF link prints only when it differs from the result URL.

#### Fetch output is capped per page
Refs: `8d4c80a`, `6cf123f`, `eb8bcc5`

Fetch now cuts each page at 20,000 characters and prints a marker with the full length. Use `--max-chars N` to change the cap, `--max-chars 0` to remove it, or `--out DIR` to save full pages to files and print their paths.

Before, a long page could fill the agent's context, and pi showed only the end of the output, so the start of the page was lost. `--links` now keeps page order, drops same-page anchors and duplicates, and shows at most 100 links.

#### Retries and key rotation are bounded
Refs: `8d4c80a`, `6cf123f`, `862ea4a`

Each call tries each key at most once, and only after a 401, 402 or 429. A server error, a broken transfer or a failed connection gets one retry, and a slow TinyFish answer gets none. When every key is limited, the script stops and names the wait from `Retry-After`, or the 00:00 UTC daily reset.

Before, one failing fetch with three keys could retry for about 22 minutes and reported every failure as a rate limit. The rotation index now lives in a private per-user temporary folder (`$XDG_RUNTIME_DIR/tinyfish-<uid>` on Linux, `$TMPDIR/tinyfish-<uid>` on macOS), and the key goes to `curl` on standard input instead of the process list.

### Fixed

- Fixed the script failing on macOS's built-in Bash 3.2.
- Fixed `validate` testing whichever key came next in rotation instead of the key it named, which could report a bad key as OK.
- Fixed a cut-off or non-JSON reply being printed as search results with exit code 0. The script now reports an error.
- Fixed a fetch where every URL failed exiting with code 0. It now exits 1 and lists the failures under `## Errors`.
- Fixed an empty entry in a comma-separated `TINYFISH_API_KEY` being used as a key.
- Fixed searches with options being slow because each option started Python. A search with four options now takes about 30 ms of local work instead of about 180 ms.

### Removed

- Removed the routing table that sent agents to Exa and Firecrawl, and the claim that TinyFish cannot fetch PDFs. Fetch extracts text from PDFs up to 50MB.
