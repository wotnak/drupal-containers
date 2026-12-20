set dotenv-load
set positional-arguments

default:
    @just --list

# Load the generic Drupal runtime and devtools into Docker
drupal-load:
    #!/usr/bin/env bash
    set -eu
    source=$(python3 scripts/nix_source.py --standalone)
    packages=$(python3 scripts/nix_source.py --packages-input)
    nix flake lock "$source" --override-input drupalPackages "$packages" --output-lock-file build/drupal-source/flake.lock
    for image in drupal-runtime drupal-devtools; do
        nix run --no-update-lock-file "$source#$image.copyToDockerDaemon"
    done

# Refresh the standalone flake lock from drupal-nix-packages main
update-packages:
    #!/usr/bin/env bash
    set -eu
    source=$(python3 scripts/nix_source.py --standalone)
    packages=$(DRUPAL_PACKAGES_PATH= python3 scripts/nix_source.py --packages-input)
    nix flake lock "$source" --override-input drupalPackages "$packages" --output-lock-file flake.lock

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
