# TinyFish Troubleshooting & Configuration

## Error Handling

| Error | Cause | Action |
|-------|-------|--------|
| No results | Query too specific or no matching content | Broaden query, try without location/language filters |
| 429 Too Many Requests | Per-minute limit exceeded | Script retries with backoff, rotating keys; fails after 3 rounds |
| 429 `free_allowance_exhausted` | Daily free allowance used up | Script tries each other key once, without waiting, then stops. Wait until 00:00 UTC |
| 401 Unauthorized | Invalid or missing API key | Check TINYFISH_API_KEY is set, then run `validate` to find the bad key |
| 402 Payment Required | Daily free allowance used and wallet empty (only when wallet spending is on) | Add funds at https://agent.tinyfish.ai/wallet or wait for 00:00 UTC |
| 403 Forbidden | Search/Fetch access not enabled | Verify account has access to the specific API |
| 400 Bad Request | Invalid parameters | Check URL format and parameter values |
| 5xx Server Error | TinyFish service issue | Retry after brief wait |

## Environment Configuration

```bash
# Single API key
export TINYFISH_API_KEY="your-key-here"

# Multiple API keys (comma-separated) - rotated with automatic 429 failover.
# Limits count per TinyFish account, so keys from one account share them.
export TINYFISH_API_KEY="key1,key2,key3"

# Get a key at: https://agent.tinyfish.ai/api-keys
```

## Checking API Keys

Run this only when the user asks, or when a request fails with 401 or 403. It is not a setup step: search and fetch work without it.

```bash
$PI_SKILL_DIR/scripts/tinyfish.sh validate
```

It sends one test search per key, which counts against that account's free allowance, and prints each key as OK, INVALID, NO CREDITS, ACCESS DENIED or RATE LIMITED.

## Rate Limits

Free limits (per the TinyFish docs and pricing page, December 2026):

| API | Per minute | Per hour | Per day |
|-----|-----------|----------|---------|
| Search | 30 requests | 500 requests | 12,000 requests |
| Fetch | 150 URLs | — | 1,000 URLs |

*Limits apply per TinyFish account (or organization), across all of its API keys. Rotating keys from the same account adds no capacity; only keys from different accounts do. Daily allowances reset at 00:00 UTC. Fetch counts each successfully fetched URL; failed URLs don't count. The paid Builder plan raises search to 150 requests/minute at $0.005 per query.*

## Common Issues

### Query Specificity

Poor queries return irrelevant results. Be specific:

| Bad Query | Good Query |
|-----------|------------|
| "AI" | "latest LLM research papers on context windows" |
| "React" | "React 19 Server Components migration guide" |
| "tools" | "web automation tools site:github.com" |

### Site Scoping

Use search operators to scope or exclude results:

| Option | Example | Effect |
|--------|---------|--------|
| `--include-domains` | `search "python tutorial" --include-domains docs.python.org` | Results only from those domains |
| `--exclude-domains` | `search "recipe ideas" --exclude-domains facebook.com,youtube.com` | Drops results from those domains |

The `site:` and `-site:` query operators still work, but TinyFish marks them deprecated in favour of these options.

### Date and Type Filters

| Problem | Cause | Fix |
|---------|-------|-----|
| 400 `INVALID_INPUT` on `--type paper` | Papers don't support `--recent`, `--after` or `--before` | Use `--year-min` / `--year-max` |
| 400 combining `--recent` with `--after`/`--before` | The two kinds of date filter exclude each other | Pick one |
| 400 on `--after`/`--before` | Date not `YYYY-MM-DD`, or after is later than before | Fix the dates |

### Geo-Targeting

| Parameters | Effect |
|------------|--------|
| `--location US --language en` | US results in English |
| `--location FR --language fr` | French results in French |
| `--language ja` (no location) | Auto-resolves to location=JP |
| `--location BR` (no language) | Auto-resolves to language=pt |

### Fetch Tips

- **Max 10 URLs** per request — batch larger sets into multiple calls
- **Per-URL failures don't fail the batch** — check `errors[]` array
- **110s per-URL timeout** — slow pages return a `timeout` error
- **120s CDN ceiling** for the full batch — set client timeout to 150s
- **Supported content**: HTML, PDF (text extraction, up to 50MB), JSON, plain text
- **Not supported**: Binary files (images, video) — returns error

### Search vs Fetch

| Need | Use |
|------|-----|
| Find relevant URLs | `search` |
| Extract content from known URLs | `fetch` |
| Find URLs + get content | `search` then `fetch` |

## Environment Variable Requirement

The `TINYFISH_API_KEY` env var **must be exported** before pi launches. Add it to your shell profile (`.zshrc`, `.bashrc`, `.profile`, or `~/.config/fish/config.fish`):

```bash
export TINYFISH_API_KEY="key1,key2,key3"
```

If pi launches from a desktop environment, tmux without a login shell, or a non-interactive context, the key may not be set. In that case, source your profile first or set the var explicitly in the launcher config.

To check whether the key is set in your current shell:
```bash
echo "${TINYFISH_API_KEY:+SET}"  # prints "SET" if set, empty otherwise
```

## Script Timeouts

- **Search requests**: 30-second timeout (typical latency 1-3s)
- **Fetch requests**: 150-second timeout (backend has 110s per URL + 120s CDN ceiling)
- For large fetch batches, the script waits for the full response

## Billing

- **Search**: Free up to the daily allowance
- **Fetch**: Free up to the daily allowance
- Past the allowance, requests fail until 00:00 UTC unless wallet spending is enabled in the TinyFish dashboard; then they are billed from the wallet.
