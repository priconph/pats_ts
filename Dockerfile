# ---------------------------------------------------------------------------
# PROJECT image: built on top of a base image from Dockerfile.php-base.
# docker-compose.yml picks the base with BASE_IMAGE:
#   php74 -> php-7-4      php82 -> php-8-2      php84 -> php-8-4-27
# Build the base images first:  sudo bash build-php-bases.sh
# ---------------------------------------------------------------------------
ARG BASE_IMAGE=php-7-4
FROM ${BASE_IMAGE}

# Match the container's www-data user to your host user (avoids root-owned files on Linux)
ARG UID=1000
ARG GID=1000

# Serve Laravel's /public folder and enable .htaccess rewrites
ENV APACHE_DOCUMENT_ROOT=/var/www/html/public
RUN sed -ri -e 's!/var/www/html!${APACHE_DOCUMENT_ROOT}!g' /etc/apache2/sites-available/*.conf \
    && sed -ri -e 's!/var/www/!${APACHE_DOCUMENT_ROOT}!g' /etc/apache2/apache2.conf /etc/apache2/conf-available/*.conf \
    && a2enmod rewrite headers

# PHP settings
RUN cp "$PHP_INI_DIR/php.ini-development" "$PHP_INI_DIR/php.ini"
COPY docker/php/laravel.ini $PHP_INI_DIR/conf.d/zz-laravel.ini

# Remap www-data UID/GID; give Composer and npm writable homes
ENV COMPOSER_HOME=/tmp/composer \
    npm_config_cache=/tmp/npm-cache
RUN groupmod -o -g ${GID} www-data \
    && usermod -o -u ${UID} -g ${GID} www-data \
    && mkdir -p /tmp/composer /tmp/npm-cache \
    && chown -R www-data:www-data /tmp/composer /tmp/npm-cache /var/www

WORKDIR /var/www/html
EXPOSE 80
