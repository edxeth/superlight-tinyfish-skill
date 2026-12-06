#!/bin/bash
# Offline tests for scripts/tinyfish.sh. No network and no real keys: a fake curl
# (tests/stub/curl) records each request and replays canned replies.
# Run: bash tests/run.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT=${SCRIPT:-$HERE/../scripts/tinyfish.sh}
PASS=0
FAIL=0

WORKS=()
trap 'rm -rf ${WORKS[@]+"${WORKS[@]}"}' EXIT
setup() {
	WORK=$(mktemp -d)
	WORKS+=("$WORK")
	export TMPDIR="$WORK"
	export STUB_DIR="$WORK/stub" XDG_RUNTIME_DIR="$WORK/run" PATH="$HERE/stub:$PATH"
	mkdir -p "$STUB_DIR" "$XDG_RUNTIME_DIR"
	export TINYFISH_API_KEY=key-one
}
reply() { printf '%s' "$2" > "$STUB_DIR/$1"; }
run() {
	OUT=$(bash "$SCRIPT" "$@" 2> "$WORK/err")
	RC=$?
	ERR=$(cat "$WORK/err")
}
calls() { cat "$STUB_DIR/calls" 2>/dev/null || echo 0; }
sleeps() { grep -c . "$STUB_DIR/sleeps" 2>/dev/null || true; }
check() {
	local name=$1
	shift
	if "$@"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: $name"; echo "  rc=$RC out=$(printf '%s' "$OUT" | head -c 300)"; echo "  err=$(printf '%s' "$ERR" | head -c 300)"; fi
}
has() { [[ "$1" == *"$2"* ]]; }
search_ok='{"results":[{"title":"T","url":"https://t.example/","snippet":"line one\n  line two"}]}'

# Requirement: an unquoted multi-word query is an error, not a silent partial search.
setup; run search best pizza NYC
check unquoted_query_is_rejected eval '[[ $RC -ne 0 ]] && has "$ERR" "Quote the whole query" && [[ $(calls) -eq 0 ]]'

# Requirement: search parameters reach the API URL-encoded, with filters mapped to API names.
setup; reply body "$search_ok"; run search "a&b c" --type paper --year-min 2024 --include-domains x.com
check search_params_are_encoded eval 'grep -qx "query=a&b c" "$STUB_DIR/params.1" && grep -qx "domain_type=research_paper" "$STUB_DIR/params.1" && grep -qx "pub_year_min=2024" "$STUB_DIR/params.1" && grep -qx "include_domains=x.com" "$STUB_DIR/params.1"'

# Requirement: the API key never appears in curl's argv (visible in the process list).
check key_not_in_argv eval '! grep -q key-one "$STUB_DIR/argv" && grep -qx key-one "$STUB_DIR/keys"'

# Requirement: snippets print on one line.
check snippet_whitespace_collapsed eval 'has "$OUT" "line one line two"'

# Bug: a transfer cut short with HTTP 200 printed partial JSON and exited 0.
setup; reply code 200; reply body '{"results":['; reply exit 18; run search q
check partial_transfer_fails eval '[[ $RC -ne 0 ]] && has "$ERR" "Network error" && [[ $(calls) -eq 2 ]]'

# Bug: a 200 reply that is not JSON was dumped raw as success.
setup; reply body '<html>oops</html>'; run search q
check non_json_reply_fails eval '[[ $RC -ne 0 ]] && has "$ERR" "invalid response"'

# Bug: a server error was retried once per key per round and then reported as a rate limit.
setup; export TINYFISH_API_KEY=k1,k2,k3; reply code 503; reply body '{}'; run search q
check server_error_retried_once eval '[[ $RC -ne 0 ]] && [[ $(calls) -eq 2 ]] && has "$ERR" "server error" && ! has "$ERR" "limit"'

# Requirement: one retry recovers from a single server error.
setup; reply code.1 503; reply body.1 '{}'; reply body "$search_ok"; run search q
check server_error_then_success eval '[[ $RC -eq 0 ]] && has "$OUT" "https://t.example/"'

# Bug: timeouts were retried, multiplying a 150 s wait by keys times rounds.
setup; export TINYFISH_API_KEY=k1,k2,k3; reply code 000; reply exit 28; reply stderr "curl: (28) Operation timed out after 150000 milliseconds with 0 bytes received"; run fetch https://a.example/
check timeout_not_retried eval '[[ $RC -ne 0 ]] && [[ $(calls) -eq 1 ]] && has "$ERR" "timed out after 150s"'

# Bug: a connect timeout (also curl exit 28) was reported as a slow request and not retried.
setup; reply code 000; reply exit 28; reply stderr "curl: (28) Connection timed out after 10001 milliseconds"; run search q
check connect_timeout_is_network_error eval '[[ $RC -ne 0 ]] && [[ $(calls) -eq 2 ]] && has "$ERR" "Network error" && has "$ERR" "Connection timed out"'

# Bug: the script slept after its last attempt.
setup; reply code 503; reply body '{}'; run search q
check no_sleep_after_last_attempt eval '[[ $(calls) -eq 2 ]] && [[ $(sleeps) -eq 1 ]]'

# Requirement: a per-minute limit reports the wait and does not sleep through it.
setup; reply code 429; reply body '{}'; reply headers $'Retry-After: 45\r\n'; run search q
check per_minute_limit_does_not_sleep eval '[[ $(sleeps) -eq 0 ]] && has "$ERR" "Retry in 45s"'

# Requirement: 402 on one account moves to the next key.
setup; export TINYFISH_API_KEY=k1,k2; reply k1.code 402; reply k1.body '{}'; reply body "$search_ok"; run search q
check wallet_empty_falls_through eval '[[ $RC -eq 0 ]] && [[ $(calls) -eq 2 ]]'

# Requirement: successive calls start on successive keys.
setup; export TINYFISH_API_KEY=k1,k2,k3; reply body "$search_ok"; run search q; run search q; run search q
check calls_rotate_keys eval '[[ "$(tr "\n" " " < "$STUB_DIR/keys")" == "k1 k2 k3 " ]]'

# Requirement: rotation state goes to a private per-user temp folder.
check rotation_state_in_private_temp eval '[[ -f "$XDG_RUNTIME_DIR/tinyfish-$(id -u)/next-key" ]] && [[ $(stat -c %a "$XDG_RUNTIME_DIR/tinyfish-$(id -u)" 2>/dev/null || stat -f %Lp "$XDG_RUNTIME_DIR/tinyfish-$(id -u)") == 700 ]]'

# Security: a state path that is a symlink (planted by another user) is never written through.
setup; export TINYFISH_API_KEY=k1,k2; mkdir -p "$WORK/elsewhere"; ln -s "$WORK/elsewhere" "$XDG_RUNTIME_DIR/tinyfish-$(id -u)"; reply body "$search_ok"; run search q; run search q
check symlinked_state_dir_ignored eval '[[ $RC -eq 0 ]] && [[ -z "$(ls -A "$WORK/elsewhere")" ]] && [[ "$(tr "\n" " " < "$STUB_DIR/keys")" == "k1 k1 " ]]'

# Requirement: --limit prints only the first N results.
setup; reply body '{"results":[{"title":"One","url":"https://1.example/"},{"title":"Two","url":"https://2.example/"}]}'; run search q --limit 1
check search_limit_applies eval '[[ $RC -eq 0 ]] && has "$OUT" "1. One" && ! has "$OUT" "Two"'

# Bug: an unexpected 200 reply printed "No results." and exited 0.
setup; reply body '{"message":"maintenance"}'; run search q
check unexpected_shape_fails eval '[[ $RC -ne 0 ]] && has "$ERR" "Unexpected search response"'

# Requirement: a used-up daily allowance tries each key once, then stops with the reset time.
setup; export TINYFISH_API_KEY=k1,k2,k3; reply code 429; reply body '{"error":{"details":{"reason":"free_allowance_exhausted"}}}'; run search q
check daily_allowance_each_key_once eval '[[ $RC -ne 0 ]] && [[ $(calls) -eq 3 ]] && [[ $(sort -u "$STUB_DIR/keys" | wc -l) -eq 3 ]] && has "$ERR" "00:00 UTC"'

# Requirement: a per-minute limit names the wait from Retry-After instead of sleeping.
setup; export TINYFISH_API_KEY=k1,k2; reply code 429; reply body '{"error":{"code":"RATE_LIMIT_EXCEEDED"}}'; reply headers $'HTTP/2 429\r\nRetry-After: 30\r\n'; run search q
check per_minute_limit_names_wait eval '[[ $RC -ne 0 ]] && [[ $(calls) -eq 2 ]] && has "$ERR" "Retry in 30s"'

# Requirement: a rejected key falls through to the next key, and the warning names it by number.
setup; export TINYFISH_API_KEY=k1,k2; reply k1.code 401; reply k1.body '{}'; reply body "$search_ok"; run search q
check rejected_key_falls_through eval '[[ $RC -eq 0 ]] && has "$ERR" "key 1 of 2" && ! has "$ERR" "k1"'

# Bug: an empty entry in the key list ("a,,b") was used as a key.
setup; export TINYFISH_API_KEY='ka,,kb'; reply body "$search_ok"; run search q; run search q; run search q
check empty_key_entries_ignored eval '[[ $(grep -c . "$STUB_DIR/keys") -eq 3 ]] && ! grep -qx "" "$STUB_DIR/keys"'

# Bug: validate tested whichever key the rotation picked, not the key it named.
setup; export TINYFISH_API_KEY=good,bad,good2; reply bad.code 401; reply bad.body '{}'; reply body "$search_ok"; run validate
check validate_tests_named_key eval '[[ $RC -ne 0 ]] && has "$OUT" "Key 1 of 3: OK" && has "$OUT" "Key 2 of 3: INVALID (401)" && has "$OUT" "Key 3 of 3: OK" && [[ "$(tr "\n" " " < "$STUB_DIR/keys")" == "good bad good2 " ]] && ! has "$OUT" "good"'

long=$(head -c 30000 /dev/zero | tr '\0' a)
page() { printf '{"results":[{"url":"https://a.example/","title":"A","text":"%s"%s}],"errors":[]}' "$1" "${2:-}"; }

# Requirement: fetch output is capped per page by default, with a visible cut marker.
setup; reply body "$(page "$long")"; run fetch https://a.example/
check fetch_caps_long_page eval '[[ $RC -eq 0 ]] && has "$OUT" "[Cut at 20000 of 30000 characters" && [[ ${#OUT} -lt 21000 ]]'

# Requirement: --max-chars 0 prints the whole page.
setup; reply body "$(page "$long")"; run fetch https://a.example/ --max-chars 0
check fetch_max_chars_zero_is_full eval '[[ $RC -eq 0 ]] && ! has "$OUT" "Cut at" && [[ ${#OUT} -gt 30000 ]]'

# Requirement: --out saves each full page to a file and prints its path instead of the text.
setup; reply body "$(page "$long")"; run fetch https://a.example/ --out "$WORK/pages"
check fetch_out_saves_files eval '[[ $RC -eq 0 ]] && has "$OUT" "Saved: $WORK/pages/1-a.example-.md (30000 characters)" && [[ $(wc -c < "$WORK/pages/1-a.example-.md") -ge 30000 ]] && ! has "$OUT" "aaaa"'

# Bug: a fetch where every URL failed exited 0.
setup; reply body '{"results":[],"errors":[{"url":"https://a.example/","error":"bot_blocked"}]}'; run fetch https://a.example/
check fetch_all_failed_exits_nonzero eval '[[ $RC -ne 0 ]] && has "$OUT" "## Errors" && has "$OUT" "bot_blocked"'

# Bug: --format without a value failed silently.
setup; run fetch https://a.example/ --format
check fetch_missing_value_is_named eval '[[ $RC -ne 0 ]] && has "$ERR" "--format needs a value"'

# Requirement: fetch options map to the API fields.
setup; reply body "$(page x)"; run fetch https://a.example/ --fresh --timeout 20 --select main --select "div.a, p" --exclude nav --purpose "compare prices"
check fetch_options_reach_payload eval 'jq -e ".ttl == 0 and .per_url_timeout_ms == 20000 and .include_selectors == [\"main\", \"div.a, p\"] and .exclude_selectors == [\"nav\"] and .purpose == \"compare prices\" and .urls == [\"https://a.example/\"]" "$STUB_DIR/payload.1" > /dev/null'

# Requirement: a fetch where some URLs failed still exits 0 and lists the failures.
setup; reply body '{"results":[{"url":"https://a.example/","title":"A","text":"ok"}],"errors":[{"url":"https://b.example/","error":"page_not_found","status":404}]}'; run fetch https://a.example/ https://b.example/
check fetch_partial_success_exits_zero eval '[[ $RC -eq 0 ]] && has "$OUT" "## Errors" && has "$OUT" "page_not_found (HTTP 404)"'

# Requirement: links keep page order; without API links, links come from the page text.
setup; reply body "$(page "see https://z.example/1 and https://y.example/2" ',"links":[]')"; run fetch https://a.example/ --links
check fetch_links_from_text_in_order eval '[[ $RC -eq 0 ]] && has "$OUT" $'"'"'Links (2):\nhttps://z.example/1\nhttps://y.example/2'"'"''

# Requirement: --links drops same-page anchors and duplicates, and caps the list.
links=$(jq -nc '[range(150) | "https://b.example/\(.)"] + ["#top", "https://a.example/#x", "https://b.example/0"]')
setup; reply body "$(page x ",\"links\":$links")"; run fetch https://a.example/ --links
check fetch_links_cleaned_and_capped eval '[[ $RC -eq 0 ]] && has "$OUT" "Links (150):" && has "$OUT" "[50 more not shown]" && ! has "$OUT" "#top" && ! has "$OUT" "a.example/#x"'

# Requirement: a non-http argument is rejected before any request.
setup; run fetch example.com
check fetch_rejects_non_http eval '[[ $RC -ne 0 ]] && has "$ERR" "Not an http(s) URL" && [[ $(calls) -eq 0 ]]'

echo "$PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
