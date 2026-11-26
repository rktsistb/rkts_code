# rKTs: two images from one Dockerfile, so both always carry the same code version.
#
#   docker build --target nginx -t rkts_cirdis/rkts-nginx:<tag> .
#   docker build --target php   -t rkts_cirdis/rkts-php:<tag> .
#
# The data tree is not part of either image: it is bind-mounted read-only at /www/data.

# ── nginx: static site + reverse proxy for analytics_collections.php ────────────
FROM nginx:stable-trixie AS nginx

RUN rm -f /etc/nginx/conf.d/default.conf && \
    mkdir -p /www/data && \
    find / -xdev -perm /6000 -type f -exec chmod a-s {} +

COPY docker/nginx/nginx.conf /etc/nginx/nginx.conf
COPY docker/nginx/rkts/ /etc/nginx/rkts/
COPY src/ /www/

EXPOSE 8080
# nginx master needs root to drop its workers to the nginx user; compose drops all
# capabilities except the ones it needs (see docker-compose.yml)


# ── php: php-fpm for analytics_collections.php (reads the data, writes nothing) ──
FROM php:8.4-fpm-trixie AS php

RUN cp "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini" && \
    mkdir -p /www/data && \
    find / -xdev -perm /6000 -type f -exec chmod a-s {} + && \
    useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin rkts

COPY docker/php/rkts.ini "$PHP_INI_DIR/conf.d/zz-rkts.ini"
COPY docker/php/zz-rkts-pool.conf /usr/local/etc/php-fpm.d/zz-rkts.conf
# only the one script nginx forwards (save_note2.php is not served: no notes, no login)
COPY src/pages/analytics_collections.php /www/pages/

# fallback: never run as root, even if a deploy forgets `user:`
USER rkts
EXPOSE 9000
