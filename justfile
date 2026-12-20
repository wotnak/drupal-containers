set dotenv-load
set positional-arguments

default:
    @just --list

# Resolve fresh Drupal inputs
drupal-prepare:
    scripts/images drupal prepare

# Load the selected Drupal images into Docker [--prepared]
drupal-load *args:
    scripts/images drupal load "$@"

# Resolve farmOS release inputs [--configuration FILE]
prepare-inputs *args:
    scripts/images farmos prepare "$@"

# Build farmOS images [--variant NAME] [--prepared]
build *args:
    scripts/images farmos build "$@"

# Load farmOS images into Docker [--variant NAME] [--prepared]
load *args:
    scripts/images farmos load "$@"

# Build, load and push farmOS images [--variant NAME] [--prepared]
push *args:
    scripts/images farmos push "$@"

# Remove generated build outputs
clean:
    if [ -d build ]; then find build -mindepth 1 -delete; fi
