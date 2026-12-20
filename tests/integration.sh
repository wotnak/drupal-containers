#!/usr/bin/env bash
# Run a single suite in a disposable Compose project.
set -euo pipefail

suite=$1
shift
case "$suite" in
    phpunit) service=phpunit ;;
    contrib-ci) service=ci ;;
    http) service=web ;;
    database|runtime|debug) service=db ;;
    *) echo "Unsupported test suite: $suite" >&2; exit 2 ;;
esac

run_id=$(python3 -c 'import uuid; print(uuid.uuid4().hex[:12])')
export TEST_COMPOSE_PROJECT="farmos-tests-$suite-$run_id"
export TEST_COMPOSE_FILE="$PWD/tests/compose.yaml"
export TEST_SUITE="$suite" TEST_SERVICE="$service"
export TEST_WEB_USER=65532:65532
if [ "$suite" = contrib-ci ]; then export TEST_WEB_USER=0:0; fi
artifacts="${TEST_ARTIFACTS:-$PWD/build/tests/$suite}/run-$run_id"
mkdir -p "$artifacts"
artifacts=$(cd "$artifacts" && pwd)
export TEST_ARTIFACTS="$artifacts"
compose=(docker compose --env-file /dev/null --project-name "$TEST_COMPOSE_PROJECT"
    --file "$TEST_COMPOSE_FILE" --profile "$suite")

cleanup() {
    "${compose[@]}" ps --all >"$artifacts/containers.txt" 2>&1 || true
    "${compose[@]}" logs --no-color >"$artifacts/compose.log" 2>&1 || true
    if [ "$suite" = phpunit ]; then
        "${compose[@]}" cp phpunit:/tmp/phpunit/. "$artifacts" >/dev/null 2>&1 || true
        "${compose[@]}" cp phpunit:/opt/farmos/web/sites/simpletest/browser_output/. "$artifacts/browser-output/" >/dev/null 2>&1 || true
    fi
    echo "Test artifacts: $artifacts"
    "${compose[@]}" --profile "*" down --volumes --remove-orphans >"$artifacts/cleanup.log" 2>&1
}
trap cleanup EXIT

docker image inspect "$IMAGE" >"$artifacts/image.json"
"${compose[@]}" config >"$artifacts/compose.yaml"
if [[ $suite == phpunit || $suite == contrib-ci ]]; then
    "${compose[@]}" run --rm --no-deps -T "$service" farmos-dev-init 2>&1 | tee "$artifacts/composer-install.log"
fi
if [[ $suite != debug && ( $suite != runtime || $TEST_VARIANT == devtools ) ]]; then
    "${compose[@]}" up --detach --wait --wait-timeout 180 "$service"
fi

case "$suite" in
    phpunit)
        "${compose[@]}" exec -T phpunit /bin/sh -ec '
            chmod -R u+w web/sites
            mkdir -p /tmp/phpunit/browser-output
            cat > web/sites/default/settings.testing.php
        ' < tests/phpunit/settings.testing.php
        "${compose[@]}" exec -T phpunit /usr/bin/php vendor/bin/phpunit \
            --configuration /opt/farmos/phpunit.xml \
            --fail-on-empty-test-suite --fail-on-skipped --fail-on-incomplete \
            --display-skipped --display-incomplete \
            --log-junit /tmp/phpunit/junit.xml "$@" /opt/farmos/web/profiles/farm \
            2>&1 | tee "$artifacts/phpunit.log"
        ;;
    contrib-ci) bash tests/contrib-ci-test.sh ;;
    database) python3 tests/test-database-settings.py ;;
    debug) python3 tests/debug-image-test.py ;;
    runtime) python3 tests/runtime-image-test.py ;;
    http) python3 tests/test-docker-setup.py ;;
esac
