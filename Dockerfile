# Laravel upgrade/dev image: PHP + Apache + Composer
# Change PHP version at build time:  docker compose build --build-arg PHP_VERSION=8.3
ARG PHP_VERSION=8.4.27
FROM php-8-4-27 AS php
ARG PHP_VERSION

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

# Remap www-data UID/GID and give Composer a writable home
ENV COMPOSER_HOME=/tmp/composer
RUN groupmod -o -g ${GID} www-data \
    && usermod -o -u ${UID} -g ${GID} www-data \
    && mkdir -p /tmp/composer && chown -R www-data:www-data /tmp/composer /var/www

WORKDIR /var/www/html
EXPOSE 80
