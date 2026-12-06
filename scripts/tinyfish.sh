#!/bin/bash
# TinyFish Search and Fetch client for agents.
# API: https://docs.tinyfish.ai/tinysearch/api/search.md and https://docs.tinyfish.ai/tinyfetch/reference.md
# Runs on bash 3.2 (stock macOS) and later. Needs curl and jq 1.6+.

set -euo pipefail

readonly SEARCH_API="https://api.search.tinyfish.ai"
readonly FETCH_API="https://api.fetch.tinyfish.ai"
# Rotation state is disposable, so it lives in a private per-user temp folder:
# XDG_RUNTIME_DIR on Linux, the per-user TMPDIR on macOS, else /tmp.
STATE_BASE="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}"
readonly STATE_DIR="${STATE_BASE%/}/tinyfish-${UID:-$(id -u)}"
readonly DEFAULT_MAX_CHARS=20000
readonly MAX_LINKS=100

TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/tinyfish.XXXXXX")
trap 'rm -rf "$TMP_DIR"' EXIT

die() {
	echo "ERROR: $*" >&2
	exit 1
}

# Configured keys, in order, without empty or repeated entries.
KEYS=()
load_keys() {
	local raw key existing seen
	local -a parts=()
	[[ -n "${TINYFISH_API_KEY:-}" ]] || die "TINYFISH_API_KEY is not set. Get a key at https://agent.tinyfish.ai/api-keys"
	IFS=',' read -ra parts <<< "$TINYFISH_API_KEY"
	for raw in ${parts[@]+"${parts[@]}"}; do
		key="${raw//[[:space:]]/}"
		[[ -n "$key" ]] || continue
		seen=false
		for existing in ${KEYS[@]+"${KEYS[@]}"}; do
			[[ "$existing" == "$key" ]] && seen=true
		done
		$seen || KEYS+=("$key")
	done
	[[ ${#KEYS[@]} -gt 0 ]] || die "TINYFISH_API_KEY holds no key."
}

# Index of the key this call starts with. Calls rotate through the keys.
# A race between two calls only makes them start on the same key. The state
# folder is used only when it is a real folder this user owns; otherwise every
# call starts with the first key.
start_index() {
	local count=$1 file="$STATE_DIR/next-key" idx=0
	[[ $count -gt 1 ]] || { echo 0; return; }
	[[ -e "$STATE_DIR" || -L "$STATE_DIR" ]] || mkdir -m 700 "$STATE_DIR" 2>/dev/null || true
	if [[ -d "$STATE_DIR" && ! -L "$STATE_DIR" && -O "$STATE_DIR" ]]; then
		if [[ -f "$file" ]]; then
			idx=$(cat "$file" 2>/dev/null || true)
			[[ "$idx" =~ ^[0-9]+$ ]] || idx=0
		fi
		idx=$((idx % count))
		{ echo $(((idx + 1) % count)) > "$file.$$" && mv -f "$file.$$" "$file"; } 2>/dev/null || rm -f "$file.$$"
	fi
	echo "$idx"
}

# One HTTP attempt with one key. The key goes to curl on stdin, not in argv.
# Sets HTTP_CODE and CURL_EXIT; the body is in $TMP_DIR/body, headers in $TMP_DIR/headers.
HTTP_CODE=000
CURL_EXIT=0
attempt() {
	local key=$1 max_time=$2
	shift 2
	CURL_EXIT=0
	HTTP_CODE=$(printf 'header = "X-API-Key: %s"\n' "$key" | curl --config - -sS --compressed \
		--connect-timeout 10 --max-time "$max_time" \
		-o "$TMP_DIR/body" -D "$TMP_DIR/headers" -w '%{http_code}' "$@" 2> "$TMP_DIR/curl-err") || CURL_EXIT=$?
	[[ -n "$HTTP_CODE" ]] || HTTP_CODE=000
}

api_message() {
	jq -r '.error.message // .message // .error // empty | tostring' "$TMP_DIR/body" 2>/dev/null | head -c 300 || true
}

# Sends one API request and leaves a valid JSON body in $TMP_DIR/body.
# Usage: request <max-seconds> <curl args...>
# Policy: each key is tried at most once, and only for errors that another
# account can avoid (429, 402, 401). Server and network errors get one retry.
# Timeouts are not retried. No sleep happens after the last attempt.
request() {
	local max_time=$1
	shift
	local count=${#KEYS[@]} start i key ordinal
	local transient_retry=1 daily=0 funds=0 limited=0 wait=0 retry_after
	start=$(start_index "$count")
	i=0
	while [[ $i -lt $count ]]; do
		key=${KEYS[$(((start + i) % count))]}
		ordinal=$(((start + i) % count + 1))
		attempt "$key" "$max_time" "$@"
		if [[ $CURL_EXIT -ne 0 ]]; then
			# curl uses exit 28 for both the connect timeout and the overall
			# timeout. Only the overall timeout means TinyFish was too slow.
			if [[ $CURL_EXIT -eq 28 ]] && grep -qi 'operation timed out' "$TMP_DIR/curl-err"; then
				die "Request timed out after ${max_time}s."
			fi
			case $CURL_EXIT in
				6 | 7 | 18 | 28 | 35 | 52 | 55 | 56)
					if [[ $transient_retry -gt 0 ]]; then
						transient_retry=0
						sleep 1
						continue
					fi
					die "Network error: $(head -c 300 "$TMP_DIR/curl-err") (curl exit $CURL_EXIT)."
					;;
				*) die "curl failed: $(head -c 300 "$TMP_DIR/curl-err") (curl exit $CURL_EXIT)." ;;
			esac
		fi
		case $HTTP_CODE in
			200)
				jq -e 'type == "object"' "$TMP_DIR/body" > /dev/null 2>&1 || die "TinyFish returned an invalid response (HTTP 200, not JSON)."
				return 0
				;;
			429)
				if grep -q free_allowance_exhausted "$TMP_DIR/body" 2>/dev/null; then
					daily=$((daily + 1))
				else
					limited=$((limited + 1))
					retry_after=$(tr -d '\r' < "$TMP_DIR/headers" | awk 'tolower($1) == "retry-after:" { print $2; exit }')
					[[ "$retry_after" =~ ^[0-9]+$ ]] || retry_after=60
					if [[ $wait -eq 0 || $retry_after -lt $wait ]]; then wait=$retry_after; fi
				fi
				;;
			402) funds=$((funds + 1)) ;;
			401) echo "WARNING: key $ordinal of $count was rejected (401)." >&2 ;;
			500 | 502 | 503 | 504)
				if [[ $transient_retry -gt 0 ]]; then
					transient_retry=0
					sleep 1
					continue
				fi
				die "TinyFish server error (HTTP $HTTP_CODE). Try again later."
				;;
			*) die "HTTP $HTTP_CODE: $(api_message)" ;;
		esac
		i=$((i + 1))
	done
	if [[ $limited -gt 0 ]]; then
		die "Per-minute limit reached on every key. Retry in ${wait}s."
	elif [[ $daily -gt 0 ]]; then
		die "Daily free allowance used up on every key. It resets at 00:00 UTC."
	elif [[ $funds -gt 0 ]]; then
		die "Daily free allowance used and wallet empty (402). Add funds at https://agent.tinyfish.ai/wallet or wait for 00:00 UTC."
	fi
	die "Every key was rejected (401). Check TINYFISH_API_KEY."
}

need_value() {
	[[ $# -ge 2 && -n "$2" && "$2" != --* ]] || die "$1 needs a value."
}

cmd_search() {
	local query="" name value limit=10
	local -a params=()
	while [[ $# -gt 0 ]]; do
		case $1 in
			--type)
				need_value "$@"
				case $2 in
					web | news) value=$2 ;;
					paper | papers | research_paper) value=research_paper ;;
					*) die "--type must be web, news or paper, got: $2" ;;
				esac
				params+=(--data-urlencode "domain_type=$value")
				shift 2
				;;
			--limit)
				need_value "$@"
				[[ "$2" =~ ^([1-9]|10)$ ]] || die "--limit must be 1 to 10, got: $2"
				limit=$2
				shift 2
				;;
			--location | --language | --page | --purpose | --after | --before | --include-domains | --exclude-domains | --recent | --year-min | --year-max)
				need_value "$@"
				case $1 in
					--after) name=after_date ;;
					--before) name=before_date ;;
					--recent) name=recency_minutes ;;
					--year-min) name=pub_year_min ;;
					--year-max) name=pub_year_max ;;
					*) name=$(printf '%s' "${1#--}" | tr '-' '_') ;;
				esac
				params+=(--data-urlencode "$name=$2")
				shift 2
				;;
			-*) die "Unknown option: $1" ;;
			*)
				[[ -z "$query" ]] || die "Unexpected argument: $1. Quote the whole query."
				query=$1
				shift
				;;
		esac
	done
	[[ -n "$query" ]] || die 'Usage: tinyfish.sh search "<query>" [options]. Run tinyfish.sh --help for options.'
	load_keys
	request 30 -G "$SEARCH_API" --data-urlencode "query=$query" ${params[@]+"${params[@]}"}
	jq -e '.results | type == "array"' "$TMP_DIR/body" > /dev/null || die "Unexpected search response from TinyFish: $(head -c 200 "$TMP_DIR/body")"
	jq -r --argjson limit "$limit" '
		def clean: tostring | gsub("[[:space:]]+"; " ") | ltrimstr(" ") | rtrimstr(" ");
		def meta: [
			(.publisher // empty), (.date // empty),
			(if (.authors // []) | length > 0 then (.authors[:3] | join(", ")) + (if (.authors | length) > 3 then " et al." else "" end) else empty end),
			(.venue // empty), (.year // empty | tostring),
			(if .cited_by_count != null then "cited by \(.cited_by_count)" else empty end)
		] | map(clean) | map(select(. != "")) | join(" | ");
		(.results // []) | .[:$limit] |
		if length == 0 then "No results."
		else to_entries | map(
			"\(.key + 1). \(.value.title // "No title" | clean)\n   \(.value.url)" +
			(.value | meta | if . != "" then "\n   " + . else "" end) +
			(if .value.pdf_url and .value.pdf_url != .value.url then "\n   PDF: \(.value.pdf_url)" else "" end) +
			(.value.snippet // "" | clean | if . != "" then "\n   " + . else "" end)
		) | join("\n\n") end
	' "$TMP_DIR/body"
}

cmd_fetch() {
	local format=markdown links=false image_links=false max_chars=$DEFAULT_MAX_CHARS out_dir="" ttl="" timeout_ms="" purpose=""
	local select="" exclude="" max_time=150
	local -a urls=()
	local sep=$'\037'
	while [[ $# -gt 0 ]]; do
		case $1 in
			--format)
				need_value "$@"
				case $2 in markdown | html | json) format=$2 ;; *) die "--format must be markdown, html or json, got: $2" ;; esac
				shift 2
				;;
			--links) links=true; shift ;;
			--image-links) image_links=true; shift ;;
			--max-chars)
				need_value "$@"
				[[ "$2" =~ ^[0-9]+$ ]] || die "--max-chars must be a number, got: $2"
				max_chars=$2
				shift 2
				;;
			--out) need_value "$@"; out_dir=$2; shift 2 ;;
			--fresh) ttl=0; shift ;;
			--timeout)
				need_value "$@"
				[[ "$2" =~ ^[0-9]+$ && $2 -ge 1 && $2 -le 110 ]] || die "--timeout must be 1 to 110 seconds, got: $2"
				timeout_ms=$(($2 * 1000))
				max_time=$(($2 + 30))
				[[ $max_time -le 150 ]] || max_time=150
				shift 2
				;;
			--select) need_value "$@"; select+="$2$sep"; shift 2 ;;
			--exclude) need_value "$@"; exclude+="$2$sep"; shift 2 ;;
			--purpose) need_value "$@"; purpose=$2; shift 2 ;;
			-*) die "Unknown option: $1" ;;
			*)
				[[ "$1" =~ ^https?:// ]] || die "Not an http(s) URL: $1"
				urls+=("$1")
				shift
				;;
		esac
	done
	[[ ${#urls[@]} -gt 0 ]] || die 'Usage: tinyfish.sh fetch <url> [url ...] [options]. Run tinyfish.sh --help for options.'
	[[ ${#urls[@]} -le 10 ]] || die "At most 10 URLs per call, got ${#urls[@]}."
	if [[ -n "$out_dir" ]]; then
		mkdir -p "$out_dir" || die "Cannot create --out folder: $out_dir"
		out_dir=$(cd "$out_dir" && pwd)
	fi
	load_keys

	jq -n --arg format "$format" --argjson links "$links" --argjson image_links "$image_links" \
		--arg ttl "$ttl" --arg timeout_ms "$timeout_ms" --arg purpose "$purpose" \
		--arg select "$select" --arg exclude "$exclude" --arg sep "$sep" '
		def list: split($sep) | map(select(length > 0));
		{urls: $ARGS.positional, format: $format, links: $links, image_links: $image_links}
		+ (if $ttl != "" then {ttl: ($ttl | tonumber)} else {} end)
		+ (if $timeout_ms != "" then {per_url_timeout_ms: ($timeout_ms | tonumber)} else {} end)
		+ (if $purpose != "" then {purpose: $purpose} else {} end)
		+ (if ($select | list | length) > 0 then {include_selectors: ($select | list)} else {} end)
		+ (if ($exclude | list | length) > 0 then {exclude_selectors: ($exclude | list)} else {} end)
	' --args "${urls[@]}" > "$TMP_DIR/payload"

	request "$max_time" -X POST "$FETCH_API" -H 'Content-Type: application/json' --data-binary "@$TMP_DIR/payload"
	jq -e '(.results | type == "array") or (.errors | type == "array")' "$TMP_DIR/body" > /dev/null || die "Unexpected fetch response from TinyFish: $(head -c 200 "$TMP_DIR/body")"

	# With --out, write each page's full text to its own file.
	local -a files=()
	if [[ -n "$out_dir" ]]; then
		local n ext name i=0
		case $format in markdown) ext=md ;; *) ext=$format ;; esac
		n=$(jq '(.results // []) | length' "$TMP_DIR/body")
		while [[ $i -lt $n ]]; do
			name=$(jq -r --argjson i "$i" '.results[$i].url | sub("^https?://"; "") | gsub("[^A-Za-z0-9._-]+"; "-") | .[:80]' "$TMP_DIR/body")
			files+=("$out_dir/$((i + 1))-$name.$ext")
			jq -r --argjson i "$i" '.results[$i].text // "" | if type == "string" then . else tojson end' "$TMP_DIR/body" > "${files[$i]}"
			i=$((i + 1))
		done
	fi

	jq -r --argjson max "$max_chars" --argjson maxlinks "$MAX_LINKS" --argjson links "$links" '
		def text_of: (.text // "") | if type == "string" then . else tojson end;
		def ordered_unique: . as $l | reduce range(length) as $i ({}; if has($l[$i]) then . else .[$l[$i]] = $i end) | to_entries | sort_by(.value) | map(.key);
		def page_links($page):
			((.links // []) as $api
			| (if ($api | length) > 0 then $api else (text_of | [scan("https?://[^\\s<>()\\[\\]\"]+")]) end))
			| map(select(startswith("#") | not))
			| map(select((split("#")[0]) as $base | ($base != $page.url and $base != ($page.final_url // ""))))
			| ordered_unique;
		def capped($title; $items):
			if ($items | length) == 0 then ""
			else "\n\n\($title) (\($items | length)):\n" + ($items | .[:$maxlinks] | join("\n"))
				+ (if ($items | length) > $maxlinks then "\n[\(($items | length) - $maxlinks) more not shown]" else "" end)
			end;
		$ARGS.positional as $files
		| [ (.results // []) | to_entries[] | .key as $k | .value as $p | $p | text_of as $t |
			"## \($p.title // "Untitled")\nURL: \($p.url)"
			+ (if ($p.final_url // $p.url) != $p.url then "\nFinal URL: \($p.final_url)" else "" end)
			+ ([ ($p.author // "" | select(. != "") | "Author: \(.)"), ($p.published_date // "" | select(. != "") | "Published: \(.)") ] | if length > 0 then "\n" + join(" | ") else "" end)
			+ (if ($p.description // "") != "" then "\nDescription: \($p.description)" else "" end)
			+ (if ($p.unmatched_selectors // []) | length > 0 then "\nUnmatched selectors: \($p.unmatched_selectors | join(", "))" else "" end)
			+ (if ($files | length) > 0 then "\nSaved: \($files[$k]) (\($t | length) characters)"
				elif $max > 0 and ($t | length) > $max then "\n\n\($t[:$max])\n\n[Cut at \($max) of \($t | length) characters. Use --max-chars 0 or --out DIR for the full text.]"
				else "\n\n\($t)" end)
			+ (if $links then capped("Links"; page_links($p)) else "" end)
			+ capped("Images"; ($p.image_links // []) | ordered_unique)
		] as $pages
		| [ (.errors // [])[] |
			"\(.url): \(.error)" + (if .status then " (HTTP \(.status))" else "" end)
			+ (if (.candidate_selectors // []) | length > 0 then " Candidate selectors: \(.candidate_selectors | join(", "))" else "" end)
		] as $errors
		| ($pages | join("\n\n---\n\n"))
			+ (if ($errors | length) > 0 then (if ($pages | length) > 0 then "\n\n" else "" end) + "## Errors\n" + ($errors | join("\n")) else "" end)
	' "$TMP_DIR/body" --args ${files[@]+"${files[@]}"}

	[[ $(jq '(.results // []) | length' "$TMP_DIR/body") -gt 0 ]] || exit 1
}

# On demand only: one request per key, no rotation and no retry.
cmd_validate() {
	load_keys
	local count=${#KEYS[@]} i=0 failed=0 status
	while [[ $i -lt $count ]]; do
		attempt "${KEYS[$i]}" 15 -G "$SEARCH_API" --data-urlencode "query=test"
		if [[ $CURL_EXIT -ne 0 ]]; then
			status="NETWORK ERROR (curl exit $CURL_EXIT)"
		else
			case $HTTP_CODE in
				200) status=OK ;;
				401) status="INVALID (401)" ;;
				402) status="DAILY ALLOWANCE USED, WALLET EMPTY (402)" ;;
				429)
					if grep -q free_allowance_exhausted "$TMP_DIR/body" 2>/dev/null; then
						status="DAILY ALLOWANCE USED (429)"
					else
						status="PER-MINUTE LIMIT (429)"
					fi
					;;
				*) status="ERROR (HTTP $HTTP_CODE)" ;;
			esac
		fi
		[[ "$status" == OK ]] || failed=$((failed + 1))
		echo "Key $((i + 1)) of $count: $status"
		i=$((i + 1))
	done
	[[ $failed -eq 0 ]]
}

usage() {
	cat <<'EOF'
Usage:
  tinyfish.sh search "<query>" [options]
  tinyfish.sh fetch <url> [url ...] [options]     (at most 10 URLs)
  tinyfish.sh validate                            (tests each key once)

search options:
  --type web|news|paper   --limit 1-10   --page 0-10
  --recent MINUTES | --after YYYY-MM-DD --before YYYY-MM-DD
  --year-min YEAR --year-max YEAR (papers only, which reject date filters)
  --include-domains a.com,b.com   --exclude-domains c.com
  --purpose "why you search"   --location US   --language en

fetch options:
  --max-chars N      characters per page (default 20000, 0 = no cap)
  --out DIR          save full pages as files and print their paths
  --select CSS       keep only matching elements (repeatable)
  --exclude CSS      drop matching elements (repeatable)
  --fresh            live fetch, skip TinyFish's cache
  --timeout SECONDS  per-URL limit, 1-110
  --links            add the page's outbound links (deduplicated, first 100)
  --image-links      add the page's image URLs
  --format markdown|html|json
  --purpose "why you fetch"

Environment:
  TINYFISH_API_KEY   key, or comma-separated keys from different accounts
EOF
}

case "${1:-}" in
	search) shift; cmd_search "$@" ;;
	fetch) shift; cmd_fetch "$@" ;;
	validate) cmd_validate ;;
	-h | --help | help) usage ;;
	*) usage >&2; exit 1 ;;
esac
