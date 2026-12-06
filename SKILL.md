---
name: tinyfish
description: Fetches any URL or PDF as clean text, and searches the web, recent news and research papers. Use for every link the user gives and for facts that may be newer than your training, such as versions or release dates. Prefer it to writing your own HTTP requests.
---

# TinyFish search and fetch

Run `$PI_SKILL_DIR/scripts/tinyfish.sh`. Quote every query and URL.

## Search

```bash
$PI_SKILL_DIR/scripts/tinyfish.sh search "<query>" [options]
```

- `--type news` adds publisher and date. `--type paper` adds authors, year, citations, and a PDF link.
- `--recent MINUTES`, or `--after YYYY-MM-DD` and `--before YYYY-MM-DD`. Papers take `--year-min YEAR` and `--year-max YEAR` instead.
- `--include-domains a.com,b.com` and `--exclude-domains c.com` keep or drop sites.
- `--limit N` prints the first N of the 10 results. `--page N` (0 to 10) gets later results.
- `--purpose "goal"` improves matches for short queries. `--location US` and `--language en` localize results.

## Fetch

```bash
$PI_SKILL_DIR/scripts/tinyfish.sh fetch "<url>" ["<url>" ...] [options]
```

Fetch takes up to 10 URLs per call, renders JavaScript, and extracts PDF text. Each page prints its title, URL, author and date when known, and then the text.

- The script cuts each page at 20,000 characters and says so. `--max-chars N` changes the cap, and 0 removes it. The cap is per page, and the agent sees only the last 50 KB of a command's output, so fetch at most two long pages per call.
- For a long page, use `--out DIR`. It saves each full page to a file and prints the path, so you can read or search the file.
- `--select CSS` keeps only matching elements, such as `main` or `article`. `--exclude CSS` drops elements. You can repeat both.
- `--fresh` skips TinyFish's cache. Use it for prices, news, and other pages that change.
- `--timeout SECONDS` (1 to 110) limits the time for each URL.
- `--links` adds the page's outbound links, the first 100. `--image-links` adds image URLs. `--format html` or `--format json` changes the text format.

The script lists failed URLs under `## Errors`, and it exits 1 when every URL failed. Do not retry `login_required`, `page_not_found`, `bot_blocked`, or `invalid_url`. Retry `timeout` once with fewer URLs. A `selector_not_matched` error lists candidate selectors to try.

## Limits

Each TinyFish account gets free search (30 per minute, 500 per hour, 12,000 per day) and free fetch (150 URLs per minute, 1,000 URLs per day). Daily allowances reset at 00:00 UTC. If the script reports a used-up allowance or a per-minute limit, do not rerun that command before the time it names. For other errors, read `reference/troubleshooting.md`.
