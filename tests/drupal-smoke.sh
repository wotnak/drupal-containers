#!/bin/sh
# Exercise the two generic images without downloading a Drupal distribution.
set -eu

runtime=${RUNTIME_IMAGE:-local/drupal:latest-runtime}
devtools=${DEVTOOLS_IMAGE:-local/drupal:latest-devtools}
project=$(docker volume create)
server=
cleanup() {
    if [ -n "$server" ]; then docker rm -f "$server" >/dev/null; fi
    docker volume rm "$project" >/dev/null
}
trap cleanup EXIT

# Devtools owns the new volume and installs the autoloader as the image user.
docker run --rm --network none -i -v "$project:/opt/drupal" "$devtools" sh -eu <<'PROJECT'
test "$(pwd)" = /opt/drupal
test "$(id -u)" = 65532
test ! -e /usr/bin/farmos-dev-init
test ! -e /usr/share/farmos
php /usr/share/drupal/check-runtime.php
php -r 'exit(!extension_loaded("xdebug") || extension_loaded("geos") ? 1 : 0);'
mkdir web
echo '{"name":"example/site","repositories":[{"packagist.org":false}]}' > composer.json
composer install --no-interaction --no-plugins --no-scripts
cat >web/index.php <<'PHP'
<?php
require dirname(__DIR__) . '/vendor/autoload.php';
echo getenv('DRUPAL_DOMAIN') . ' ' . (extension_loaded('xdebug') ? 'debug' : 'production');
PHP
PROJECT

docker run --rm --network none "$runtime" sh -ec '
    test "$(pwd)" = /opt/drupal
    test ! -e /usr/share/farmos
    test ! -e /opt/farmos
    php /usr/share/drupal/check-runtime.php
    php -r "exit(extension_loaded(\"geos\") ? 1 : 0);"
'
server=$(docker run -d --network none --read-only --tmpfs /tmp \
    -e DRUPAL_DOMAIN=example.test -v "$project:/opt/drupal:ro" "$runtime")
attempt=0
until docker exec "$server" wget -qO- http://127.0.0.1:8080/healthz | grep -Fxq ok; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 20 ]; then docker logs "$server"; exit 1; fi
    sleep 1
done
docker exec "$server" wget -qO- http://127.0.0.1:8080/ | grep -Fx 'example.test production'
