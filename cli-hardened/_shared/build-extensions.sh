#!/bin/sh
set -eu

apk add --no-cache \
    bzip2-dev \
    freetype-dev \
    libjpeg-turbo-dev \
    libpng-dev \
    libwebp-dev \
    libzip-dev \
    linux-headers \
    pax-utils \
    pcre2-dev \
    shared-mime-info

extensions="bcmath bz2 exif gd mysqli pcntl pdo_mysql sockets zip"
printf '%s\n' $extensions > /tmp/cli-extensions

for extension in $extensions; do
    cd "$PHP_SRC_DIR/ext/$extension"
    phpize
    if [ "$extension" = gd ]; then
        ./configure --with-jpeg --with-freetype --with-webp
    else
        ./configure
    fi
    make -j"$(nproc)" install
done
