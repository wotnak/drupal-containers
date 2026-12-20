#!/bin/sh
set -eu

image=${IMAGE:-ghcr.io/wotnak/farmos:4}
name=farmos-nix-smoke-$$

cleanup() {
    docker rm -f "$name" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

docker run -d --network none --name "$name" \
    -e FARMOS_DB_PASS=unused-smoke-test-password \
    "$image" >/dev/null

attempt=0
while [ "$attempt" -lt 30 ]; do
    if docker exec "$name" /bin/wget -q -O - http://127.0.0.1:8080/healthz | grep -Fx ok >/dev/null; then
        break
    fi
    attempt=$((attempt + 1))
    sleep 1
done

if [ "$attempt" -eq 30 ]; then
    docker logs "$name"
    exit 1
fi

docker exec "$name" frankenphp php-cli /usr/share/farmos/check-runtime.php
docker exec "$name" frankenphp php-cli /opt/farmos/vendor/drush/drush/drush.php --version

test "$(docker inspect --format '{{.Config.User}}' "$name")" = 65532:65532

docker exec "$name" /bin/sh -ec '
    for tool in composer git psql; do
        if command -v "$tool"; then exit 1; fi
    done
    for binary in /nix/store/*/bin/php; do
        test ! -e "$binary"
    done
    test ! -e /usr/share/composer/composer.phar

    cd /opt/farmos
    suites=$(find . -type d -name tests -print -quit)
    if [ -n "$suites" ]; then
        echo "Unexpected test directory in production: $suites" >&2
        exit 1
    fi
    test -f web/profiles/farm/modules/quantity/test/farm_quantity_test.info.yml
'
docker exec "$name" test ! -e /opt/farmos/vendor/phpunit/phpunit
docker exec "$name" test ! -e /opt/farmos/vendor/phpstan/phpstan
docker exec "$name" frankenphp php-cli -r '
    require "/opt/farmos/vendor/autoload.php";
    exit(extension_loaded("xdebug") || Composer\InstalledVersions::getRootPackage()["dev"] ? 1 : 0);
'
