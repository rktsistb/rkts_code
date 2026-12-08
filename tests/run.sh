#!/bin/sh
# tests/run.sh [<tag>] — test the images in a throwaway stack set up like a server: production
# compose file (no dev override), empty data directories, own port. Runs tests/smoke.sh against it,
# checks the logs, removes everything again. Run from the repository root.
#
#   tests/run.sh          builds the three images from the working tree first (removed afterwards)
#   tests/run.sh <tag>    tests already built images <IMAGE_REPO>:{nginx,php,sync}-<tag> (CI: the
#                         images it is about to push)
#
# Environment: IMAGE_REPO (default rktsistb/rkts-istb), SMOKE_PORT (default 18080). The sync service
# is not started (it would clone from GitHub); its image is only checked for git and its scripts.
# Exit code: non-zero on any failure.

set -u
repo=${IMAGE_REPO:-rktsistb/rkts-istb}
tag=${1:-}
built=""                       # images this run built (removed at the end)
[ -n "$tag" ] || { tag=smoke-$$; built="$repo:nginx-$tag $repo:php-$tag $repo:sync-$tag"; }
port=${SMOKE_PORT:-18080}
project=rkts-smoke-$$
data=$(mktemp -d)
rc=0

# compose output without its warnings about the Swarm-only update_config/rollback_config
compose() {
    TAG=$tag IMAGE_REPO=$repo NGINX_PORT=127.0.0.1:$port RKTS_DIR=$data/rkts_data MNG_DIR=$data/mng_data \
        MNG_SCANS_DIR=$data/mng_scans \
        docker compose -p "$project" -f docker-compose.yml "$@" 2>"$data/compose.err"
    s=$?
    grep -v 'only applies to rolling updates in Swarm mode' "$data/compose.err" >&2
    return $s
}
# shellcheck disable=SC2329  # called by the trap
# shellcheck disable=SC2086  # $built is a list of image names
cleanup() { compose down -v >/dev/null 2>&1; rm -rf "$data"; [ -z "$built" ] || docker image rm $built >/dev/null 2>&1; }
trap cleanup EXIT

if [ -n "$built" ]; then
    echo "== build images from the working tree"
    for t in nginx php sync; do
        docker build -q --load --target "$t" -t "$repo:$t-$tag" . >/dev/null || { echo "FAIL  building the $t image"; exit 1; }
        echo "ok    $t"
    done
fi

# empty data checkouts with the directories the stack mounts (readable like the real ones)
mkdir -p "$data/rkts_data" "$data/mng_data/xml" "$data/mng_data/indices" "$data/mng_data/gramm/img" "$data/mng_scans"
chmod -R a+rX "$data"

echo "== sync image"
if docker run --rm --pull never --entrypoint sh "$repo:sync-$tag" -c \
    'git --version && sh -n /usr/local/bin/rkts-data-loop && sh -n /usr/local/bin/rkts-data-sync'; then
    echo "ok    git and sync scripts"
else
    echo "FAIL  sync image"; rc=1
fi

echo "== start nginx + php"
if ! compose up -d --pull never --wait --wait-timeout 120 nginx php; then
    echo "FAIL  stack did not become healthy"; compose ps; compose logs --tail 50; exit 1
fi

SMOKE_EMPTY_DATA=1 tests/smoke.sh "http://127.0.0.1:$port" || rc=1

echo "== logs"
if compose logs php nginx 2>&1 | grep -E 'PHP (Fatal|Parse) error|\[emerg\]|\[crit\]'; then
    echo "FAIL  errors in the logs"; rc=1
else
    echo "ok    no PHP fatal/parse errors, no nginx emerg/crit"
fi
exit $rc
