# Superlight TinyFish skill

A [pi](https://github.com/earendil-works/pi) agent skill that searches the web and fetches page content through the [TinyFish](https://www.tinyfish.ai) API. It is one Bash script and a short `SKILL.md`. The agent loads the instructions only when a task needs the web.

## What it does

- Searches the web, news, or research papers. News results add the publisher and date. Paper results add authors, venue, year, citation count, and a PDF link.
- Filters search results by the last N minutes, a date window, publication years, or sites to include or exclude.
- Fetches up to 10 URLs per call as Markdown, HTML, or JSON, with the title, author, and published date when the page has them.
- Extracts text from PDFs up to 50MB and renders pages that need JavaScript.
- Rotates several API keys and stops at once when every key has used its daily free allowance.

It does not crawl a whole site, and it cannot click, fill forms, or log in.

## Requirements

- pi with the [pi-better-skills](https://github.com/edxeth/pi-better-skills) extension. The skill calls its script as `$PI_SKILL_DIR/scripts/tinyfish.sh`, and pi-better-skills sets `PI_SKILL_DIR` to the skill's folder.
- `bash`, `curl`, and `jq` on Linux or macOS.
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

The script sends each request with the next key in turn. TinyFish counts limits per account, not per key, so extra keys add capacity only when they come from different accounts. On a per-minute limit (HTTP 429), the script moves to the next key and backs off between rounds. On a used-up daily allowance, it tries each other key once without waiting, then stops and names the 00:00 UTC reset.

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

The API rejects `--recent` together with `--after` or `--before`. Paper searches accept only the year options. The older form `search "<query>" [location] [language] [page]` still works.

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
| `--format markdown\|html\|json` | Output format. The default is `markdown`. |
| `--links` | Add the page's outbound URLs. |
| `--image-links` | Add the page's image URLs. |

A URL that fails does not fail the batch. The script lists failed URLs under `## Errors`.

```bash
./scripts/tinyfish.sh fetch "https://example.com" "https://arxiv.org/pdf/1706.03762" --links
```

### `validate`

```bash
./scripts/tinyfish.sh validate
```

Sends one test search per key and prints each key as `OK`, `INVALID`, `NO CREDITS`, `ACCESS DENIED`, or `RATE LIMITED`. Each test search counts against the account's free allowance. Search and fetch do not need it.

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
| Description | Every prompt | 53 |
| `SKILL.md` body | When the skill loads | 603 |
| `reference/troubleshooting.md` | When the agent needs it | 914 |

Recount with:

```bash
awk '/^description:/{sub(/^description: /,""); print}' SKILL.md | wc -w
awk 'NR>1 && /^---$/{f=1;next} f' SKILL.md | wc -w
wc -w < reference/troubleshooting.md
```

## License

MIT. See [LICENSE](LICENSE).
