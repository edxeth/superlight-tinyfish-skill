---
name: tinyfish
description: Searches the web, news and research papers, and extracts page content. Use when needing real-time web search results, recent news, academic papers, fetching and extracting clean content from URLs or PDFs, or scraping JavaScript-heavy pages. Best for web search, content extraction, and combining search results with full page content in a single workflow.
---

# TinyFish Web Search & Fetch

Search the web and extract full page content via the TinyFish API. Returns complete content with no truncation, author metadata, and published dates.

## When to Use

| Situation | Command |
|---|---|
| Fetch full page content | `fetch` — returns 5-7x more than alternatives |
| Fetch PDFs | `fetch` — returns the PDF's text |
| Web search | `search`, with filters for dates, sites and language |
| Recent news | `search --type news --recent <minutes>` |
| Academic papers | `search --type paper` (authors, year, citations, PDF link) |
| Batch fetch ≤10 URLs | `fetch` multiple URLs in one call |

**Not supported:** crawling a whole site (fetch reads only the URLs you give it), and clicking, filling forms or logging in.

## Protocol

### Web Search

```bash
$PI_SKILL_DIR/scripts/tinyfish.sh search "<query>" [options]
```

**Options:**
- `--type web|news|paper` — Kind of results (default `web`). News adds publisher and date; papers add authors, venue, year, citation count and a PDF link
- `--recent <minutes>` — Only results from the last N minutes (`60` = hour, `1440` = day, `10080` = week)
- `--after <YYYY-MM-DD>` / `--before <YYYY-MM-DD>` — Fixed date window; either one alone is open-ended
- `--year-min <year>` / `--year-max <year>` — Publication years, papers only
- `--include-domains <a.com,b.com>` / `--exclude-domains <c.com>` — Keep or drop sites
- `--purpose "<goal>"` — Why you are searching; gives better-matched results for terse queries
- `--location <US>` / `--language <en>` — Country and language codes
- `--page <0-10>` — Result page

`--recent` cannot be combined with `--after`/`--before`, and papers accept only the year options. The API rejects these combinations with a 400 that names the field.

**Examples:**
```bash
$PI_SKILL_DIR/scripts/tinyfish.sh search "AI agent memory systems 2026"
$PI_SKILL_DIR/scripts/tinyfish.sh search "web automation tools" --location US --language en
$PI_SKILL_DIR/scripts/tinyfish.sh search "python tutorial" --include-domains docs.python.org
$PI_SKILL_DIR/scripts/tinyfish.sh search "EU AI Act enforcement" --type news --recent 1440
$PI_SKILL_DIR/scripts/tinyfish.sh search "retrieval augmented generation" --type paper --year-min 2024
```

### Fetch Page Content

```bash
$PI_SKILL_DIR/scripts/tinyfish.sh fetch "<url1>" ["<url2>"] [--format markdown|html|json] [--links] [--image-links]
```

**Output includes:** Title, URL, Description, Author, Published date, Language, and full page content.

**Parameters:**
- `urls` (required) — One or more URLs (max 10 per request)
- `--format` — Output format: `markdown` (default), `html`, `json`
- `--links` — Include all outbound URLs
- `--image-links` — Include all image URLs

**Examples:**
```bash
$PI_SKILL_DIR/scripts/tinyfish.sh fetch "https://example.com" --format markdown
$PI_SKILL_DIR/scripts/tinyfish.sh fetch "https://a.com" "https://b.com" "https://c.com" --links
$PI_SKILL_DIR/scripts/tinyfish.sh fetch "https://arxiv.org/pdf/1706.03762"
```

## Key Strengths

- **Full content** — No output truncation. Returns complete page text.
- **Author + date metadata** — Every fetch includes author and published_date when available.
- **JS rendering** — Handles JavaScript-heavy pages that curl cannot.
- **PDFs** — Extracts text from PDFs up to 50MB.
- **Batch fetching** — Up to 10 URLs in a single request.
- **Free** — Search up to 12,000 requests/day and fetch up to 1,000 URLs/day; failed URLs don't count.

## Critical Rules

1. **TinyFish for fetching pages and PDFs** — Returns 5-7x more content than alternatives
2. **Search first, fetch second** — Use `search` to find URLs, then `fetch` for content
3. **Max 10 URLs per fetch** — Batch up to 10 URLs in a single request
4. **Fetch timeout is 150s** — 110s per-URL backend timeout, 120s CDN ceiling
5. **Mind the daily allowance** — Fetch counts URLs, not calls. If the script reports the daily allowance is used up, stop using TinyFish until 00:00 UTC instead of retrying
6. **No guessing** — If search returns nothing, rephrase or ask user

## Resources

See `reference/troubleshooting.md` for rate limits, error handling, checking API keys, and configuration.
