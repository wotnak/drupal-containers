set dotenv-load
set positional-arguments

default:
    @just --list

# Resolve fresh Nix inputs for the Drupal runtime and devtools
drupal-prepare:
    #!/usr/bin/env bash
    set -eu
    source=$(python3 scripts/nix_source.py --standalone)
    if [[ -n ${DRUPAL_PACKAGES_PATH:-} ]]; then
        packages=$(cd "$DRUPAL_PACKAGES_PATH" && pwd)
        set -- --override-input drupalPackages "path:$packages"
    fi
    nix flake update --refresh --flake "$source" "$@"

# Load the Drupal runtime and devtools into Docker [--prepared]
drupal-load mode="":
    #!/usr/bin/env bash
    set -eu
    case "$1" in
        "") just drupal-prepare ;;
        --prepared)
            if [[ ! -f build/drupal-source/flake.lock ]]; then
                echo "Run just drupal-prepare first" >&2
                exit 1
            fi
            ;;
        *) echo "Usage: just drupal-load [--prepared]" >&2; exit 2 ;;
    esac
    for image in drupal-runtime drupal-devtools; do
        nix run --no-update-lock-file "path:./build/drupal-source#$image.copyToDockerDaemon"
    done

# Verify that the Drupal runtime serves a project installed by devtools
drupal-test:
    sh tests/drupal-smoke.sh

# Resolve the farmOS release inputs, optionally from --configuration FILE
prepare-inputs *args:
    python3 scripts/local_build.py prepare "$@"

# Build farmOS images [--variant NAME] [--prepared]
build *args:
    python3 scripts/local_build.py build "$@"

# Load farmOS images into Docker [--variant NAME] [--prepared]
load *args:
    python3 scripts/local_build.py load "$@"

# Build, load and push farmOS images [--variant NAME] [--prepared]
push *args:
    python3 scripts/local_build.py push "$@"

# Test farmOS images [--variant NAME] [--suite NAME] [--loaded | --prepared]
test *args:
    python3 scripts/local_build.py test "$@"

# Start bundled farmOS [--https] [--prepared]
run *args:
    python3 scripts/local_build.py run "$@"

# Inspect the Docker-backed Nix cache
cache:
    bash scripts/nix-build-cache info

# Prune the Docker-backed Nix cache, retaining the prepared images
cache-prune:
    python3 scripts/local_build.py cache-prune --prepared

# Remove generated build outputs and test reports
clean:
    if [ -d build ]; then find build -mindepth 1 -delete; fi
