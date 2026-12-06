# Superlight TinyFish skill

A [pi](https://github.com/earendil-works/pi) agent skill that searches the web and fetches page content through the [TinyFish](https://www.tinyfish.ai) API. It is one Bash script and a short `SKILL.md`. The agent loads the instructions only when a task needs the web.

## What it does

- Searches the web, news, or research papers. News results add the publisher and date. Paper results add authors, venue, year, citation count, and a PDF link.
- Filters search results by the last N minutes, a date window, publication years, or sites to include or exclude.
- Fetches up to 10 URLs per call as Markdown, HTML, or JSON, with the title, author, and published date when the page has them.
- Extracts text from PDFs up to 50MB and renders pages that need JavaScript.
- Cuts each fetched page at 20,000 characters by default, or saves full pages to files, so that one long page cannot flood the agent's context. The cap applies per page, not per call.
- Keeps only parts of a page with CSS selectors, and skips TinyFish's cache on request.
- Rotates several API keys. It tries each key at most once per call and never sleeps through a long wait.

It does not crawl a whole site, and it cannot click, fill forms, or log in.

## Requirements

- pi with the [pi-better-skills](https://github.com/edxeth/pi-better-skills) extension. The skill calls its script as `$PI_SKILL_DIR/scripts/tinyfish.sh`, and pi-better-skills sets `PI_SKILL_DIR` to the skill's folder.
- Bash 3.2 or later, `curl`, and `jq` 1.6 or later, on Linux or macOS.
- A TinyFish API key from [agent.tinyfish.ai/api-keys](https://agent.tinyfish.ai/api-keys).

## Install

Install with the skills CLI:

```bash
npx skills add edxeth/superlight-tinyfish-skill
```

Or clone the repository into your skills folder. The folder name must be `tinyfish`, the name in `SKILL.md`:

```bash
git clone https://github.com/edxeth/superlight-tinyfish-skill ~/.agents/skills/tinyfish
```

## Configure the API key

Export the key in your shell profile, so that pi inherits it when it starts:

```bash
export TINYFISH_API_KEY="your-key"
```

To rotate several keys, separate them with commas:

```bash
export TINYFISH_API_KEY="key1,key2,key3"
```

Each call starts with the next key in turn. TinyFish counts limits per account, not per key, so extra keys add capacity only when they come from different accounts.

A call moves to another key only after a 401, 402, or 429, and it tries each key at most once. When every key is limited, the script stops and names the wait: the seconds from `Retry-After` for a per-minute limit, or the 00:00 UTC reset for a used-up daily allowance. It retries a server error, a broken transfer, or a failed connection once after one second. It does not retry a request that TinyFish was too slow to answer. The script sends the key to `curl` on standard input, so the key does not appear in the process list.

The script stores which key comes next in a private temporary folder: `$XDG_RUNTIME_DIR/tinyfish-<uid>` on Linux, `$TMPDIR/tinyfish-<uid>` on macOS, or `/tmp/tinyfish-<uid>` when neither is set. The file `next-key` holds one number and no key, and a reboot or logout clears it. The script uses the folder only when it is a real folder that you own. Otherwise every call starts with the first key.

## Use it

Ask pi for something that needs the web. The agent loads the skill when the task matches its description, for example:

```text
What changed in the EU AI Act this week?
Summarize https://docs.python.org/3/library/asyncio-task.html
Find recent papers on retrieval augmented generation and read the top two.
```

## Commands

Run the script directly from the repository folder.

### `search`

```bash
./scripts/tinyfish.sh search "<query>" [options]
```

| Option | Effect |
| --- | --- |
| `--type web\|news\|paper` | Kind of results. The default is `web`. |
| `--recent <minutes>` | Results from the last N minutes. `1440` is one day. |
| `--after <YYYY-MM-DD>` | Results after this date. |
| `--before <YYYY-MM-DD>` | Results before this date. |
| `--year-min <year>`, `--year-max <year>` | Publication years. Papers only. |
| `--include-domains <a.com,b.com>` | Results from these sites only. |
| `--exclude-domains <c.com>` | No results from these sites. |
| `--purpose "<goal>"` | The goal behind the query, for better matches. |
| `--location <US>` | Country code. |
| `--language <en>` | Language code. |
| `--page <0-10>` | Result page. |
| `--limit <1-10>` | Print only the first N results. |

The API rejects `--recent` together with `--after` or `--before`, and it rejects date filters on paper searches. Quote the query: the script rejects extra words.

```bash
./scripts/tinyfish.sh search "EU AI Act" --type news --recent 1440
./scripts/tinyfish.sh search "retrieval augmented generation" --type paper --year-min 2024
./scripts/tinyfish.sh search "python tutorial" --include-domains docs.python.org
```

### `fetch`

```bash
./scripts/tinyfish.sh fetch <url1> [url2 ...] [options]
```

| Option | Effect |
| --- | --- |
| `--max-chars <N>` | Cut each page at N characters. The default is 20000, and 0 means no cap. |
| `--out <dir>` | Save each full page to a file in `dir`, and print the path instead of the text. Files are named `<n>-<url>.md`, or `.html` or `.json` for the other formats. |
| `--select <css>` | Keep only elements that match. Repeat for more selectors. |
| `--exclude <css>` | Drop elements that match. Repeat for more selectors. |
| `--fresh` | Fetch the live page instead of a cached copy. |
| `--timeout <seconds>` | Time limit for each URL, from 1 to 110. |
| `--purpose "<goal>"` | The goal behind the fetch, for better extraction. |
| `--format markdown\|html\|json` | Output format. The default is `markdown`. |
| `--links` | Add the page's outbound links in page order, without same-page anchors or duplicates, up to 100. When TinyFish returns no links, the script takes the URLs in the page text. |
| `--image-links` | Add the page's image URLs, up to 100. |

A URL that fails does not fail the others. The script lists failed URLs under `## Errors`, and it exits 1 only when every URL failed.

```bash
./scripts/tinyfish.sh fetch "https://example.com" "https://arxiv.org/pdf/1706.03762" --links
./scripts/tinyfish.sh fetch "https://docs.python.org/3/library/asyncio-task.html" --out /tmp/pages
./scripts/tinyfish.sh fetch "https://en.wikipedia.org/wiki/Fish" --select main --exclude table --fresh
```

### `validate`

```bash
./scripts/tinyfish.sh validate
```

Sends one test search with each key, without rotation or retries. It prints each key by number with `OK` or the reason it failed, and exits 1 if any key failed. Each test search counts against the account's free allowance. Search and fetch do not need it.

## Free limits

| API | Per minute | Per hour | Per day |
| --- | --- | --- | --- |
| Search | 30 requests | 500 requests | 12,000 requests |
| Fetch | 150 URLs | none | 1,000 URLs |

The figures come from the TinyFish docs and pricing page in December 2026, and TinyFish can change them. Daily allowances reset at 00:00 UTC. Fetch counts each fetched URL, and failed URLs do not count. [reference/troubleshooting.md](reference/troubleshooting.md) lists error codes and fixes.

## Size

pi keeps only the skill's name and description in every prompt. The rest loads on demand.

| Part | When the agent sees it | Words |
| --- | --- | ---: |
| Description | Every prompt | 48 |
| `SKILL.md` body | When the skill loads | 381 |
| `reference/troubleshooting.md` | When the agent needs it | 653 |

Recount with:

```bash
awk '/^description:/{sub(/^description: /,""); print}' SKILL.md | wc -w
awk 'NR>1 && /^---$/{f=1;next} f' SKILL.md | wc -w
wc -w < reference/troubleshooting.md
```

## Tests

The tests run offline with a fake `curl`, a fake `sleep`, and fake keys. They pass on Bash 3.2 and later:

```bash
bash tests/run.sh
```

## License

MIT. See [LICENSE](LICENSE).
