#!/bin/sh
# Run inside a php-patcher stage so tests use the rebuilt binaries/extensions.
set -eu
cd /usr/src/php
save_evidence() {
    find . -type f \( -name '*.diff' -o -name '*.out' -o -name '*.exp' -o -name '*.log' \) \
        > /tmp/alma-artifacts.txt
    tar -czf /tmp/alma-regressions.tar.gz -T /tmp/alma-artifacts.txt
}
trap save_evidence EXIT

test -s /etc/php-alma-patches.txt
php --version
cat /etc/php-alma-patches.txt
expected=$(sed -n 's/^alma-commit: //p' /etc/php-alma-patches.txt | cut -c1-12)
test -n "$expected"
php -r 'echo PHP_VERSION;' | grep -F -- "-1.alma.$expected"
if [ -x /usr/local/sbin/php-fpm ]; then
    php-fpm --version | grep -F -- "-1.alma.$expected"
fi
for tool in /usr/local/bin/php-cgi /usr/local/bin/phpdbg; do
    if [ -x "$tool" ]; then
        if [ "${tool##*/}" = phpdbg ]; then
            # Old phpdbg banners use their own version number, not PHP's.
            printf '<?php echo PHP_VERSION;\n' > /tmp/alma-tool-version.php
            "$tool" -qrr /tmp/alma-tool-version.php < /dev/null | grep -F -- "-1.alma.$expected"
        else
            "$tool" -v < /dev/null | grep -F -- "-1.alma.$expected"
        fi
    fi
done

php <<'PHP'
<?php
foreach (array('soap', 'session', 'phar', 'exif', 'gd', 'mysqli', 'pdo_mysql', 'zip') as $extension) {
    if (!extension_loaded($extension)) {
        fwrite(STDERR, "Missing rebuilt extension: $extension\n");
        exit(1);
    }
}
session_save_path('/tmp');
session_id('alma-regression');
if (!session_start()) exit(1);
$_SESSION['backport'] = 'working';
session_write_close();
if (!session_start() || $_SESSION['backport'] !== 'working') exit(1);
session_destroy();
$server = new SoapServer(null, array('uri' => 'urn:alma-regression'));
$server->addFunction('strtoupper');
ob_start();
$server->handle('<env:Envelope xmlns:env="http://schemas.xmlsoap.org/soap/envelope/"><env:Body><m:strtoupper xmlns:m="urn:alma-regression"><value>backport</value></m:strtoupper></env:Body></env:Envelope>');
$response = ob_get_clean();
if (strpos($response, '>BACKPORT<') === false) exit(1);
echo "PASS: rebuilt extensions, session persistence, SOAP request handling\n";
$hash = password_hash('valid-password', PASSWORD_BCRYPT, array('cost' => 4));
if (!password_verify('valid-password', $hash) || password_verify('wrong-password', $hash)) exit(1);
for ($i = 0; $i < 22; $i++) {
    $salt = '$2y$04$' . str_repeat('0', $i) . '$';
    if (!in_array(crypt('foo', $salt), array('*', '*0'), true)) exit(1);
}
echo "PASS: bcrypt accepts valid passwords and rejects invalid passwords and salts\n";
PHP

# The PHP2Shell mitigation must exit immediately on memory exhaustion, without
# calling application shutdown handlers. A successful allocation is also a fail.
check_memory_exit() {
    set +e
    memory_output=$(php "$@" -d memory_limit=8M -r 'register_shutdown_function(function () { echo "ALMA_SHUTDOWN_RAN"; }); str_repeat("x", 64 * 1024 * 1024);' 2>&1)
    memory_status=$?
    set -e
    printf '%s\n' "$memory_output"
    test "$memory_status" -ne 0
    printf '%s\n' "$memory_output" | grep -Fq 'Allowed memory size'
    if printf '%s\n' "$memory_output" | grep -F 'ALMA_SHUTDOWN_RAN'; then
        echo 'FAIL: application shutdown handler ran after memory exhaustion' >&2
        exit 1
    fi
    echo 'PASS: memory exhaustion exits without application shutdown handlers'
}
check_memory_exit
extension_dir=$(php-config --extension-dir)
if [ -f "$extension_dir/opcache.so" ]; then
    php -n -d "zend_extension=$extension_dir/opcache.so" -d opcache.enable_cli=1 -r '
        if (phpversion("Zend OPcache") !== PHP_VERSION) {
            fwrite(STDERR, "OPcache does not match the rebuilt PHP version\n"); exit(1);
        }
        echo "PASS: OPcache matches rebuilt PHP ", PHP_VERSION, "\n";
    '
    check_memory_exit -n -d "zend_extension=$extension_dir/opcache.so" -d opcache.enable_cli=1
fi

php <<'PHP'
<?php
// Old runners compare --EXTENSIONS-- names case-sensitively, although PHP
// reports builtins such as "Phar" with capitals. Avoid loading them twice.
$runner = file_get_contents('run-tests.php');
$runner = preg_replace_callback('/^([ \t]*)(\$loaded = explode[^\n]*\n)/m', function ($match) {
    return $match[0] . $match[1] . '$loaded = array_map("strtolower", $loaded);' . "\n";
}, $runner);
$runner = str_replace('foreach ($extensions as $req_ext) {',
    'foreach ($extensions as $req_ext) { $req_ext = strtolower($req_ext);', $runner);
// CGI has no -r option. Old runners switch $php to CGI before probing
// extensions with -r, generating invalid module paths for POST tests. Probe
// the matching CLI binary while keeping the actual request on CGI.
$runner = preg_replace_callback('~// Additional required extensions.*?// additional ini overwrites~s', function ($match) {
    return '$extension_php = escapeshellarg($env["TEST_PHP_EXECUTABLE"]);' . "\n" .
        str_replace('$php $pass_options', '$extension_php $pass_options', $match[0]);
}, $runner);
file_put_contents('run-tests.php', $runner);
echo "Harness compatibility: extension probes use CLI and case-insensitive names\n";

// This SOAP test supplies raw XML; old runners otherwise label it as form
// data. Keep the DTD payload and expected rejection unchanged.
$path = 'ext/soap/tests/GHSA-4646-p932-gw34.phpt';
if (is_file($path)) {
    $test = file_get_contents($path);
    if (strpos($test, '--ENV--') === false) {
        file_put_contents($path, str_replace('--POST--', "--ENV--\nCONTENT_TYPE=text/xml\n--POST--", $test));
        echo "Harness compatibility: SOAP DTD request uses text/xml\n";
    }
}

// Readline-enabled phpdbg echoes its input. Include those exact commands in
// these two tests' expected transcripts; keep every stack/argument assertion.
if (is_executable('/usr/local/bin/phpdbg') &&
    strpos((string) shell_exec("printf 'q\\n' | /usr/local/bin/phpdbg -qb"), 'prompt> q') !== false) {
    foreach (glob('sapi/phpdbg/tests/GHSA-8mjj-2r7p-4hg2-00*.phpt') as $path) {
        $test = file_get_contents($path);
        if (!preg_match('/--PHPDBG--\n(.*?)\n--/s', $test, $match)) continue;
        $commands = preg_split('/\r?\n/', trim($match[1]));
        $parts = explode("--EXPECTF--\n", $test, 2);
        if (count($parts) !== 2) continue;
        $index = 0;
        $expect = preg_replace_callback('/prompt> ?/', function () use (&$index, $commands) {
            if (!isset($commands[$index])) throw new RuntimeException('Unexpected phpdbg transcript');
            $command = $commands[$index++];
            if ($command === 'q') return 'prompt> q';
            return "prompt> $command\n";
        }, $parts[1]);
        if ($index !== count($commands)) throw new RuntimeException('Incomplete phpdbg transcript');
        file_put_contents($path, $parts[0] . "--EXPECTF--\n" . $expect);
        echo "Harness compatibility: phpdbg readline echo in $path\n";
    }
}

// musl returns "*" for an invalid bcrypt salt; glibc returns "*0". Accept
// exactly those two error strings, retaining every other expected result.
$path = 'ext/standard/tests/crypt/bcrypt_salt_dollar.phpt';
if (is_file($path) && crypt('foo', '$2y$04$$') === '*') {
    $parts = explode("--EXPECT--\n", file_get_contents($path), 2);
    if (count($parts) === 2) {
        $lines = explode("\n", $parts[1]);
        foreach ($lines as &$line) {
            $line = $line === 'string(2) "*0"'
                ? 'string\\((?:1|2)\\) "\\*(?:0)?"' : preg_quote($line, '/');
        }
        unset($line);
        file_put_contents($path, $parts[0] . "--EXPECTREGEX--\n" . implode("\n", $lines));
        echo "Harness compatibility: bcrypt error accepts musl '*' or glibc '*0'\n";
    }
}
PHP

# Include tests supplied or updated by every selected patch, retaining their
# source-tree fixtures. Do not run PHPT files directly: the runner checks output.
for patch_file in /tmp/patches/*.patch; do
    if ! grep -Eq '^\+\+\+.*[.]phpt([[:space:]]|$)' "$patch_file"; then
        echo "COVERAGE GAP: no vendor PHPT tests in ${patch_file##*/}"
    fi
done
# Read patches in the order they were applied: a later patch can delete or
# rename a test that an earlier one added.
while IFS= read -r name; do cat "/tmp/patches/$name"; done < /tmp/patch-order.txt | awk '
    function test_path(path) { sub(/^[^\/]+\//, "", path); return path }
    /^--- / { old=test_path($2); next }
    /^\+\+\+ \/dev\/null/ { delete tests[old]; next }
    /^\+\+\+ / { path=test_path($2); if (path ~ /[.]phpt$/) tests[path]=1 }
    END { for (path in tests) print path }' | sort > /tmp/alma-tests.txt

# musl accepts any locale name but always uses UTF-8, so these two tests don't
# skip and then compare GBK output that musl can't produce. Check the property
# they protect instead: no shell metacharacter survives after a stray lead byte.
gbk_tests='ext/standard/tests/general_functions/ghsa-wxf2-5vpc-9r32(-output)?[.]phpt'
if grep -Exq "$gbk_tests" /tmp/alma-tests.txt &&
    php -r 'exit(setlocale(LC_CTYPE, "xx_INVALID.NOPE") === false ? 1 : 0);'; then
    grep -Ex "$gbk_tests" /tmp/alma-tests.txt | sed 's/^/COVERAGE GAP: needs a real GBK locale: /'
    grep -Exv "$gbk_tests" /tmp/alma-tests.txt > /tmp/alma-tests.runnable
    mv /tmp/alma-tests.runnable /tmp/alma-tests.txt
    php <<'PHP'
<?php
foreach (array('C', 'zh_CN.GBK') as $locale) {
    setlocale(LC_CTYPE, $locale);
    foreach (array('|', '`', ';', '&', '$', '\\', '"', "'") as $meta) {
        foreach (array("\x81", "\x95") as $lead) {
            $escaped = escapeshellcmd("a" . $lead . $meta . "b");
            if (!preg_match('/\\\\' . preg_quote($meta, '/') . 'b$/', $escaped)) {
                fwrite(STDERR, "Unescaped " . bin2hex($meta) . " after a stray lead byte\n");
                exit(1);
            }
            $argument = "a" . $lead . "'; echo INJECTED; '";
            if (trim(shell_exec('printf %s ' . escapeshellarg($argument) . ' | wc -l')) !== '0') exit(1);
        }
    }
}
echo "PASS: shell metacharacters stay escaped after stray multibyte lead bytes\n";
PHP
fi
if [ ! -s /tmp/alma-tests.txt ]; then
    echo 'No vendor PHPT tests supplied; only direct runtime checks ran.'
    exit 0
fi
while IFS= read -r test; do
    if [ ! -s "$test" ]; then
        echo "Missing vendor PHPT test: $test" >&2
        exit 1
    fi
done < /tmp/alma-tests.txt

# FPM's regression harness refuses root. Give the test user writable fixture
# trees and a writable report directory, without copying up compiled objects.
chown nobody /usr/src/php
find Zend ext sapi tests -type d -name tests -prune -exec chown -R nobody '{}' \;
export TEST_PHP_EXECUTABLE=/usr/local/bin/php
# New vendor tests use the *_ESCAPED names; these fixed paths need no quoting.
export TEST_PHP_EXECUTABLE_ESCAPED=/usr/local/bin/php
if [ -x /usr/local/bin/php-cgi ]; then
    export TEST_PHP_CGI_EXECUTABLE=/usr/local/bin/php-cgi
    export TEST_PHP_CGI_EXECUTABLE_ESCAPED=/usr/local/bin/php-cgi
fi
if [ -x /usr/local/bin/phpdbg ]; then
    export TEST_PHPDBG_EXECUTABLE=/usr/local/bin/phpdbg
    export TEST_PHPDBG_EXECUTABLE_ESCAPED=/usr/local/bin/phpdbg
fi
export TEST_PHP_FPM_EXECUTABLE=/usr/local/sbin/php-fpm
export TEST_FPM_EXECUTABLE=/usr/local/sbin/php-fpm
# The official FPM image turns off fastcgi.logging. Vendor tests expect PHP's
# default, and the client-abort tests never trigger an abort without it.
if [ -f /usr/local/etc/php/conf.d/docker-fpm.ini ]; then
    sed -i '/^[[:space:]]*fastcgi[.]logging/d' /usr/local/etc/php/conf.d/docker-fpm.ini
fi
export REPORT_EXIT_STATUS=1 NO_INTERACTION=1
su -s /bin/sh nobody -c 'cd /usr/src/php && php run-tests.php -q -p /usr/local/bin/php -r /tmp/alma-tests.txt'
