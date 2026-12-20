<?php

if (PHP_MAJOR_VERSION !== 8 || PHP_MINOR_VERSION !== 5 || !PHP_ZTS) {
    fwrite(STDERR, 'Expected thread-safe PHP 8.5, got ' . PHP_VERSION . (PHP_ZTS ? ' ZTS' : ' NTS') . PHP_EOL);
    exit(1);
}

$required = [
    'filter',
    'gd',
    'iconv',
    'intl',
    'pdo_pgsql',
    'pdo_sqlite',
    'session',
    'simplexml',
    'tokenizer',
    'xml',
    'Zend OPcache',
    ...json_decode('@extraExtensions@'),
];
$missing = array_filter($required, static fn (string $extension): bool => !extension_loaded($extension));

if ($missing) {
    fwrite(STDERR, 'Missing PHP extensions: ' . implode(', ', $missing) . PHP_EOL);
    exit(1);
}

// Check the finished image, since build inputs still exist in the Nix store
// used to compile PHP and its extensions.
foreach ([
    '/nix/store/*-glibc-[0-9]*/share/i18n',
    '/nix/store/*/include',
    '/nix/store/*/lib/*.{a,h,hpp}',
    '/nix/store/*/lib/*/*.{a,h,hpp}',
    '/nix/store/*/{lib,share}/{cmake,pkgconfig}',
    '/nix/store/*/{lib,share}/*/{cmake,pkgconfig}',
    '/nix/store/*-gcc-[0-9]*/lib/lib{asan,hwasan,lsan,tsan,ubsan}.so*',
] as $pattern) {
    $matches = glob($pattern, GLOB_BRACE);
    if ($matches !== []) {
        fwrite(STDERR, 'Unexpected build file or glob error: ' . ($matches[0] ?? $pattern) . PHP_EOL);
        exit(1);
    }
}

// Exercise the compiled locale, a non-UTF-8 conversion module and ICU data
// independently of the locale sources used by localedef.
if (setlocale(LC_CTYPE, 'C.UTF-8') === false
    || iconv('ISO-8859-2', 'UTF-8', "\xA3") !== 'Ł'
    || (new NumberFormatter('pl_PL', NumberFormatter::DECIMAL))->format(1.5) !== '1,5') {
    fwrite(STDERR, 'Locale, character conversion or number formatting failed.' . PHP_EOL);
    exit(1);
}

// Exercise the codecs Drupal uses for image styles, including AVIF. Merely
// loading GD does not prove its trimmed native dependencies still work.
$image = imagecreatetruecolor(4, 3);
imagefill($image, 0, 0, imagecolorallocate($image, 32, 96, 160));
foreach (['png', 'jpeg', 'gif', 'webp', 'avif'] as $format) {
    ob_start();
    $encoded = ('image' . $format)($image);
    $bytes = ob_get_clean();
    $decoded = $encoded && $bytes !== '' ? imagecreatefromstring($bytes) : false;
    if (!$decoded || imagesx($decoded) !== 4 || imagesy($decoded) !== 3) {
        fwrite(STDERR, 'GD image round-trip failed: ' . $format . PHP_EOL);
        exit(1);
    }
}

echo PHP_VERSION . PHP_EOL;
