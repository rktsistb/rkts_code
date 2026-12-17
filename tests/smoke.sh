#!/bin/sh
# tests/smoke.sh <base url> — minimal checks of a running rKTs stack, e.g.
#
#   tests/smoke.sh http://127.0.0.1:8092
#
# Checks that the build works and the pages are up, not how they work: status codes, HTML,
# no PHP errors, the self-hosted assets and the stack's own hardening (PHP allowlist, GET only,
# security headers). Works with empty data directories (CI) as well as with the real data; it
# never checks result counts, markup or data formats. Needs sh, curl, grep, sed; run from the
# repository root (reads src/ for the /vendor/ references). Exit code = number of failures.
#
# SMOKE_EMPTY_DATA=1 (set by tests/run.sh): the data directories are empty, so a page may answer
# 500 by its own choice (gramm.php without poppe.xml). That counts as up if PHP produced it with
# a message; an empty 500 (PHP error, display_errors is off), a 502/504 (php-fpm down) or nginx's
# own error page still fails.

base=${1:?usage: tests/smoke.sh <base url>}
base=${base%/}
fails=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

ok()   { printf 'ok    %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; fails=$((fails + 1)); }

# fetch <path> [curl args…]: body to $tmp/body, headers to $tmp/head, prints the status code
fetch() {
    p=$1; shift
    curl -s -o "$tmp/body" -D "$tmp/head" -w '%{http_code}' --max-time 60 "$@" "$base$p"
}

# page <path>: 200, HTML, no PHP error text
page() {
    code=$(fetch "$1")
    if [ "$code" = 500 ] && [ "${SMOKE_EMPTY_DATA:-0}" = 1 ] && [ -s "$tmp/body" ] \
       && ! grep -q '<center>nginx</center>' "$tmp/body"; then
        ok "$1 (500 from PHP itself: no data)"; return
    fi
    if [ "$code" != 200 ]; then fail "$1: HTTP $code"; return; fi
    if ! grep -qi '<html' "$tmp/body"; then fail "$1: no HTML"; return; fi
    if grep -q -E 'Fatal error|Parse error|Uncaught [A-Za-z]*(Error|Exception)' "$tmp/body"; then
        fail "$1: PHP error in the page"; return
    fi
    ok "$1"
}

# status <expected> <path> [curl args…]
status() {
    want=$1; p=$2; shift 2
    code=$(fetch "$p" "$@")
    if [ "$code" = "$want" ]; then ok "$p -> $want $*"; else fail "$p: HTTP $code, expected $want $*"; fi
}

echo "== stack"
# reachable at all? Otherwise one clear message instead of every check failing
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$base/healthz")
rc=$?
if [ "$rc" -ne 0 ]; then
    case $rc in
        6)  why="host not found" ;;
        7)  why="connection refused: nothing listens there" ;;
        28) why="no answer within 10 s" ;;
        35|60) why="TLS error" ;;
        *)  why="curl error $rc" ;;
    esac
    printf 'FAIL  stack not reachable at %s (%s)\n' "$base" "$why"
    echo "      Is it running? docker compose ps; check the port (NGINX_PORT) and the URL."
    exit 1
fi
if [ "$code" != 200 ]; then
    printf 'FAIL  %s/healthz answers HTTP %s, expected 200: not the rKTs nginx, or it is unhealthy\n' "$base" "$code"
    echo "      docker compose ps; docker compose logs nginx"
    exit 1
fi
ok "/healthz -> 200"

echo "== pages (static and every PHP entry point)"
page /pages/index.html
page /mng/
page '/mng/index.php?q=a'
page '/mng/index.php?q=a&contains=1&fuzzy=1'
page '/mng/tib.php?q=a'
page '/mng/indices.php?dq=water'
page /mng/gramm/gramm.php
page /pages/analytics_collections.php

echo "== legacy URLs of rkts.org (301, relative Location)"
# moved <path> <location>
moved() {
    code=$(fetch "$1")
    loc=$(sed -n 's/^[Ll]ocation: *//p' "$tmp/head" | tr -d '\r')
    if [ "$code" = 301 ] && [ "$loc" = "$2" ]; then ok "$1 -> $2"; else fail "$1: HTTP $code, Location '$loc', expected 301 $2"; fi
}
moved / /pages/index.html
moved /index.html /pages/index.html
moved /index.php /pages/index.html
moved /rkts1 /pages/index.html
moved /rkts1/ /pages/index.html
moved /rkts1/pages/detail.html?id=K123 /pages/detail.html?id=K123
moved '/cat.php?id=123&typ=2' /pages/detail.html?id=T123
moved '/cat.php?id=123&typ=4' /pages/detail.html?id=
moved '/images.php?id=K%7CD%7CMW22084%7CI0951%7C%7C1b' '/pages/images.html?title=MW22084&coll=D&vol=0951&page=1b&sec='

echo "== self-hosted assets (every ../vendor/ file the pages reference)"
# files only: directory references (OpenSeadragon's base path and image prefix) have no extension
refs=$(grep -rhoE '\.\./vendor/[^"'"'"' )?#]+' src | sed 's|^\.\./|/|' | grep -E '/[^/]+\.[A-Za-z0-9]+$' | sort -u)
n=0; missing=0
for r in $refs; do
    n=$((n + 1))
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 30 "$base$r")
    [ "$code" = 200 ] || { fail "$r: HTTP $code"; missing=$((missing + 1)); }
done
[ "$n" -gt 0 ] || fail "no /vendor/ references found in src/ (run from the repository root)"
[ "$n" -gt 0 ] && [ "$missing" -eq 0 ] && ok "$n /vendor/ files"

echo "== hardening (the stack's own rules)"
status 404 /does-not-exist.php            # PHP outside the allowlist is neither run nor served
status 404 /pages/save_note2.php
status 404 /.git/config                   # dotfiles
status 404 /data/.git/config              # the data checkout's own git dir
status 403 '/mng/index.php' -X POST -d x  # GET only
fetch / >/dev/null
h=$(tr -d '\r' < "$tmp/head")
has() { printf '%s\n' "$h" | grep -qiE "$1"; }
for hdr in Content-Security-Policy X-Content-Type-Options X-Frame-Options Referrer-Policy; do
    if has "^$hdr:"; then ok "header $hdr"; else fail "header $hdr missing"; fi
done
if has '^X-Powered-By:'; then fail "X-Powered-By sent"; else ok "no X-Powered-By"; fi
if has '^Server:.*[0-9]'; then fail "Server header has a version"; else ok "no server version"; fi

echo "== crawler load (robots.txt, overall PHP cap of 6)"
status 200 /robots.txt
# 40 parallel PHP requests: the cap must answer some at once with 503 + Retry-After, the rest 200
# (or PHP's own 500 without data); never 502/504 (php-fpm overrun)
if [ "${SMOKE_EMPTY_DATA:-0}" = 1 ]; then
    ok "40 parallel PHP requests: skipped (empty data: PHP answers too fast to reach the cap)"
else
    seq 40 | xargs -P 40 -I{} curl -s -o /dev/null --max-time 60 -w '%{http_code} %header{retry-after}\n' \
        "$base/mng/index.php?q=a&n={}" > "$tmp/burst"
    busy=$(grep -c '^503 30$' "$tmp/burst")
    other=$(grep -vcE '^(200|500) $|^503 30$' "$tmp/burst")
    if [ "$busy" -gt 0 ] && [ "$other" -eq 0 ]; then ok "40 parallel PHP requests: $busy x 503 + Retry-After"
    else fail "40 parallel PHP requests: $busy x 503 + Retry-After, $other unexpected: $(sort "$tmp/burst" | uniq -c | tr '\n' ' ')"; fi
fi

echo
if [ "$fails" -eq 0 ]; then echo "all checks passed"; else echo "$fails check(s) failed"; fi
exit "$fails"
