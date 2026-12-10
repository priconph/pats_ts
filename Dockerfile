# ---------------------------------------------------------------------------
# BASE image: PHP + Apache + Composer + PHP extensions + Node.js
# Build once per PHP version (see build-php-bases.sh):
#   docker build -t php-7-4    --build-arg PHP_VERSION=7.4    - < Dockerfile.php-base
#   docker build -t php-8-2    --build-arg PHP_VERSION=8.2    - < Dockerfile.php-base
#   docker build -t php-8-4-27 --build-arg PHP_VERSION=8.4.27 - < Dockerfile.php-base
# ---------------------------------------------------------------------------
ARG PHP_VERSION=8.2
# No distro suffix: PHP 7.4 images only exist on Debian bullseye, newer ones on bookworm/trixie
FROM php:${PHP_VERSION}-apache

# Node.js major version. 22 works with both Laravel Mix 6 and Vite 6.
ARG NODE_MAJOR=22

# Composer 2 and the PHP extension installer
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
COPY --from=mlocati/php-extension-installer /usr/bin/install-php-extensions /usr/local/bin/

# System packages.
# PHP 7.4 images run on Debian 11 "bullseye", which is end-of-life: its -updates and
# -security repositories are gone and the main one moves to archive.debian.org.
# So: try the image's own sources; if that fails, use only the main repository on
# deb.debian.org; if that fails too, use archive.debian.org.
RUN set -eux; \
    . /etc/os-release; \
    printf 'Acquire::Check-Valid-Until "false";\nAcquire::Retries "3";\n' > /etc/apt/apt.conf.d/99old-debian; \
    apt_update() { rm -rf /var/lib/apt/lists/*; apt-get update; }; \
    if ! apt_update; then \
        echo ">>> default sources failed, trying deb.debian.org $VERSION_CODENAME main only"; \
        rm -f /etc/apt/sources.list.d/*; \
        echo "deb http://deb.debian.org/debian $VERSION_CODENAME main" > /etc/apt/sources.list; \
        if ! apt_update; then \
            echo ">>> trying archive.debian.org"; \
            echo "deb http://archive.debian.org/debian $VERSION_CODENAME main" > /etc/apt/sources.list; \
            apt_update; \
        fi; \
    fi; \
    apt-get install -y --no-install-recommends git unzip perl curl ca-certificates gnupg; \
    git config --system --add safe.directory '*'; \
    rm -rf /var/lib/apt/lists/*

# Common Laravel extensions; add/remove to match your old server (`php -m` on the LAMP box)
RUN install-php-extensions pdo_mysql mysqli bcmath gd intl zip exif pcntl opcache redis

# Node.js (pinned major version) & npm
RUN curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/* \
    && node -v && npm -v

# OPcache for development: on, but re-checks files on every request so edits show up immediately.
# (The PHP_OPCACHE_* ENV variables did nothing: the official image does not read them.)
RUN printf '%s\n' \
        'opcache.enable=1' \
        'opcache.enable_cli=0' \
        'opcache.validate_timestamps=1' \
        'opcache.revalidate_freq=0' \
        > "$PHP_INI_DIR/conf.d/zz-opcache-dev.ini"
