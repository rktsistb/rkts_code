# rKTs: three images from one Dockerfile, so they always carry the same code version.
#
#   docker build --target nginx -t rktsistb/rkts-istb:nginx-<tag> .
#   docker build --target php   -t rktsistb/rkts-istb:php-<tag> .
#   docker build --target sync  -t rktsistb/rkts-istb:sync-<tag> .
#
# The data is not part of any image: sync keeps the data checkouts up to date, nginx and php
# mount them read-only.

# ── vendor: third-party browser assets (Bootstrap, Leaflet, …), pinned and hashed ─
FROM node:26-trixie-slim AS vendor
WORKDIR /vendor
COPY vendor/package.json vendor/package-lock.json vendor/.npmrc ./
RUN npm ci --ignore-scripts
COPY vendor/copy-assets.mjs ./
RUN npm run build


# ── nginx: static site + reverse proxy for analytics_collections.php ────────────
FROM nginx:stable-trixie AS nginx

RUN rm -f /etc/nginx/conf.d/default.conf && \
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
FROM debian:trixie-slim AS phpfiles
COPY src/ /src/
RUN find /src -type f ! -name '*.php' -delete && find /src -type d -empty -delete


# ── php: php-fpm for analytics_collections.php and /mng/ (reads data, writes nothing) ─
FROM php:8.4-fpm-trixie AS php

# /www/mng/cache: definition search index (named volume, takes its permissions from here),
# writable for any RKTS_PHP_UID like /tmp
RUN cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini" && \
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
FROM debian:trixie-slim AS sync

RUN apt-get update && \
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
