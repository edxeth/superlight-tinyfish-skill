# TinyFish troubleshooting

## Script errors

| Message | Cause | Action |
| --- | --- | --- |
| `TINYFISH_API_KEY is not set` | pi started without the variable. | Export it in your shell profile and restart pi. |
| `WARNING: key N of M was rejected (401)` | That key is invalid. The script used the next key. | Run `validate` and remove the bad key. |
| `Every key was rejected (401)` | No configured key is valid. | Run `validate`, and check the keys at https://agent.tinyfish.ai/api-keys. |
| `Daily free allowance used up on every key` | The account used its daily search or fetch allowance. | Wait for 00:00 UTC, or turn on wallet spending at https://agent.tinyfish.ai/wallet. |
| `Daily free allowance used and wallet empty (402)` | Wallet spending is on and the balance is zero. | Add funds, or wait for 00:00 UTC. |
| `Per-minute limit reached on every key. Retry in Ns.` | Too many requests this minute. | Wait N seconds. |
| `TinyFish server error (HTTP 5xx)` | TinyFish failed twice in a row. | Try again later. |
| `Request timed out after Ns.` | TinyFish took too long to answer. The script does not retry it. | For fetch, use fewer URLs. |
| `Network error: <curl message>` | No connection to TinyFish, or the transfer broke. The script retried once. | Check the network. |
| `HTTP 400: <message>` | A bad option value or combination. The message names the field. | `--recent` cannot go with `--after` or `--before`. Papers reject date filters. Dates use `YYYY-MM-DD`. |
| `HTTP 422` | Invalid CSS selector syntax. | Use standard CSS. Write an id that starts with a digit as `[id="123"]`. |
| `HTTP 403` | TinyFish refused the request. The key is not the cause. | Try again later. |

## Fetch errors for one URL

These appear under `## Errors`. The other URLs in the call still return.

| Error | Meaning | Action |
| --- | --- | --- |
| `timeout` | The page did not load in time. | Retry once with fewer URLs. |
| `bot_blocked` | The site showed a bot challenge. | Do not retry. |
| `login_required` | The page needs a login. | Do not retry. |
| `page_not_found` | HTTP 404 or 410. | Do not retry. |
| `target_http_error` | The site returned another HTTP error. | Retry once later. |
| `target_unreachable`, `proxy_error` | Network failure on the way to the site. | Retry once. |
| `empty_content` | The page has no extractable text. | Do not retry. |
| `content_too_large` | Over 20MB, or 50MB for a PDF. | Do not retry. |
| `invalid_url`, `invalid_redirect_url` | A private, local, or disallowed address. | Do not retry. |
| `selector_not_matched` | No element matched `--select`. | Try a listed candidate selector, or drop `--select`. |
| `selector_unsupported` | `--select` or `--exclude` on a PDF or CSV. | Drop the selector options. |

## Keys and limits

TinyFish counts limits per account across all of its keys. Several keys in `TINYFISH_API_KEY`, separated by commas, add capacity only when they come from different accounts. Each call starts with the next key in turn. It moves to another key only after a 401, 402, or 429.

Search and fetch have separate daily allowances: 12,000 searches and 1,000 fetched URLs. Failed URLs do not count. Past the allowance, requests fail until 00:00 UTC unless wallet spending is on.

## Checking API keys

Run this only when the user asks, or after a 401. It is not a setup step.

```bash
$PI_SKILL_DIR/scripts/tinyfish.sh validate
```

It sends one test search with each key, which counts against that account's allowance. It prints each key by number with `OK` or the reason it failed, and exits 1 if any key failed.
