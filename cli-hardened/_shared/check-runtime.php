<?php

$required = ['bcmath', 'bz2', 'exif', 'gd', 'mysqli', 'pcntl', 'pdo_mysql', 'sockets', 'zip'];
foreach ($required as $extension) {
    if (!extension_loaded($extension)) {
        fwrite(STDERR, "Missing extension: $extension\n");
        exit(1);
    }
}

if (PHP_SAPI !== 'cli' || posix_geteuid() === 0 || !gd_info()['WebP Support']) {
    fwrite(STDERR, "Expected non-root PHP CLI with WebP support\n");
    exit(1);
}
