#!/bin/sh
# tests/run.sh <tag> — start the built images with the production compose file (no dev override) on
# empty data directories, run tests/smoke.sh against them, check the logs, clean up. Used by CI
# before pushing; locally after building, e.g.
#
#   for t in nginx php sync; do docker build -q --load --target $t -t "rktsistb/rkts-istb:${t}-test" .; done
#   tests/run.sh test
#
# Environment: IMAGE_REPO (default rktsistb/rkts-istb), SMOKE_PORT (default 18080). The sync service
# is not started (it would clone from GitHub); its image is only checked for git and its scripts.
# Exit code: non-zero on any failure.

set -u
tag=${1:?usage: tests/run.sh <image tag>}
repo=${IMAGE_REPO:-rktsistb/rkts-istb}
port=${SMOKE_PORT:-18080}
project=rkts-smoke-$$
data=$(mktemp -d)
rc=0

compose() {
    TAG=$tag IMAGE_REPO=$repo NGINX_PORT=127.0.0.1:$port RKTS_DIR=$data/rkts_data MNG_DIR=$data/mng_data \
        docker compose -p "$project" -f docker-compose.yml "$@"
}
# shellcheck disable=SC2329  # called by the trap
cleanup() { compose down -v >/dev/null 2>&1; rm -rf "$data"; }
trap cleanup EXIT

# empty data checkouts with the directories the stack mounts (readable like the real ones)
mkdir -p "$data/rkts_data" "$data/mng_data/xml" "$data/mng_data/indices" "$data/mng_data/img" "$data/mng_data/gramm/img"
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
