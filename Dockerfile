# rKTs: three images from one Dockerfile, so they always carry the same code version.
#
#   docker build --target nginx -t rktsistb/rkts-istb:nginx-<tag> .
#   docker build --target php   -t rktsistb/rkts-istb:php-<tag> .
#   docker build --target sync  -t rktsistb/rkts-istb:sync-<tag> .
#
# Base images are pinned by digest; Dependabot proposes new ones (.github/dependabot.yml). `apt-get upgrade`
# brings Debian fixes the base image doesn't have yet: every CI build is a fresh one, without cache.
#
# The data is not part of any image: sync keeps the data checkouts up to date, nginx and php
# mount them read-only.

# ── vendor: third-party browser assets (Bootstrap, Leaflet, …), pinned and hashed ─
FROM node:26-trixie-slim@sha256:a74d637856659a6f5bb7e8e815a0c9c0be1901711ae0d0279c1e8a53e8d0c27e AS vendor
WORKDIR /vendor
COPY vendor/package.json vendor/package-lock.json vendor/.npmrc ./
RUN npm ci --ignore-scripts
COPY vendor/copy-assets.mjs ./
RUN npm run build


# ── nginx: static site + reverse proxy for analytics_collections.php ────────────
FROM nginx:stable-trixie@sha256:3365b0811db5367912f2591c660ec6b4ec3795f3a9e02f675104d1bd25bbb652 AS nginx

RUN apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/* && \
    rm -f /etc/nginx/conf.d/default.conf && \
    mkdir -p /www/data && \
    find / -xdev -perm /6000 -type f -exec chmod a-s {} +

COPY docker/nginx/nginx.conf /etc/nginx/nginx.conf
COPY docker/nginx/rkts/ /etc/nginx/rkts/
COPY src/ /www/
COPY --from=vendor /vendor/dist/ /www/vendor/

EXPOSE 8080
# nginx master needs root to drop its workers to the nginx user; compose drops all
# capabilities except the ones it needs (see docker-compose.yml)


# ── phpfiles: every .php file from src/, directory structure kept ────────────────
# Which scripts can be called is decided by nginx (exact location per entry point, every
# other .php → 404); the php image simply has all of them, so include files need no entry here.
FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS phpfiles
COPY src/ /src/
RUN find /src -type f ! -name '*.php' -delete && find /src -type d -empty -delete


# ── php: php-fpm for analytics_collections.php and /mng/ (reads data, writes nothing) ─
FROM php:8.4-fpm-trixie@sha256:cac1a98c3857bd820ae1d73d09a12e959dfa33fb4c6c1333cf8b2229a52ee25f AS php

# /www/mng/cache: definition search index (named volume, takes its permissions from here),
# writable for any RKTS_PHP_UID like /tmp
RUN apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/* && \
    cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini" && \
    mkdir -p /www/data /www/mng/xml /www/mng/indices /www/mng/gramm/data && \
    find / -xdev -perm /6000 -type f -exec chmod a-s {} + && \
    groupadd --system --gid 10001 rkts-php && \
    useradd --system --uid 10001 --gid rkts-php --no-create-home --shell /usr/sbin/nologin rkts-php && \
    mkdir -p /www/mng/cache && chmod 1777 /www/mng/cache

COPY docker/php/rkts.ini "$PHP_INI_DIR/conf.d/zz-rkts.ini"
COPY docker/php/zz-rkts-pool.conf /usr/local/etc/php-fpm.d/zz-rkts.conf
# all PHP files; nginx forwards only the allowlisted entry points (save_note2.php is present
# but not routed: no notes, no login)
COPY --from=phpfiles /src/ /www/

# fallback: never run as root, even if a deploy forgets `user:`
USER rkts-php
EXPOSE 9000


# ── sync: keeps the data checkouts (rkts_data, mng_data) up to date ─────────────
FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS sync

RUN apt-get update && apt-get upgrade -y && \
    apt-get install -y --no-install-recommends git ca-certificates && \
    rm -rf /var/lib/apt/lists/* && \
    mkdir -p /srv/rkts_data /srv/mng_data && \
    find / -xdev -perm /6000 -type f -exec chmod a-s {} + && \
    groupadd --system --gid 10002 rkts-data && \
    useradd --system --uid 10002 --gid rkts-data --no-create-home --shell /usr/sbin/nologin rkts-data

COPY docker/sync/rkts-data-sync docker/sync/rkts-data-loop /usr/local/bin/

# git's config and credentials home on the tmpfs (root fs is read-only); abort transfers
# that stay below 1000 B/s for 60 s instead of hanging (the loop retries next cycle)
ENV HOME=/tmp \
    GIT_HTTP_LOW_SPEED_LIMIT=1000 \
    GIT_HTTP_LOW_SPEED_TIME=60
USER rkts-data
ENTRYPOINT ["/usr/local/bin/rkts-data-loop"]
