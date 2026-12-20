# Drupal containers

Build OCI images for Drupal and farmOS with Nix and FrankenPHP on AMD64 and
ARM64 Linux. The runtime serves a Composer project. Devtools provides a native
PHP CLI, Composer, Xdebug, Git and PostgreSQL tools. Both share the same
thread-safe PHP build.

## Run a Drupal project

On Linux with Docker and Nix flakes enabled, clone the containers project.
Fresh image builds use the `main` branch of
[drupal-nix-packages](https://github.com/wotnak/drupal-nix-packages).
Both repositories use SHA-256 Git object IDs. For compatibility with Nix
2.35, Nix reads the local checkout as a path and fetches the package archive
directly from GitHub.
The development shell includes [just](https://github.com/casey/just) and jq.

```sh
git clone https://github.com/wotnak/drupal-containers.git
cd drupal-containers
nix develop --no-write-lock-file path:.
just drupal-load
```

From a Drupal project with a `web/` document root, install dependencies and
start the server. Configure your database and trusted hosts in Drupal's
`web/sites/default/settings.php`.

```sh
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/opt/drupal" ghcr.io/wotnak/drupal:latest-devtools composer install
docker run --rm -p 127.0.0.1:8080:8080 -v "$PWD:/opt/drupal" ghcr.io/wotnak/drupal:latest-runtime
```

The runtime expects `web/index.php` and `vendor/autoload.php`. Allow UID 65532
to read the project and write uploads. The server defaults to `localhost` and
supports `DRUPAL_DOMAIN`, `DRUPAL_TRUSTED_PROXIES` and `DRUPAL_AUTO_HTTPS`.

To bundle an installed application, add these inputs to your own flake.
The `follows` declaration keeps both projects on the same packages revision.
Run `nix flake update drupalPackages --refresh` before building in your
own project to pick up the latest packages.

```nix
inputs.drupalPackages.url = "https://github.com/wotnak/drupal-nix-packages/archive/refs/heads/main.tar.gz";
inputs.drupalImages.url = "https://github.com/wotnak/drupal-containers/archive/4cc8ba83a38720ec2fbb7113d05189461e7c526fc345a448d2fed4375e70b47f.tar.gz";
inputs.drupalImages.inputs.drupalPackages.follows = "drupalPackages";
```

In your outputs, pass an installed source tree or the result of `mkDrupalApp`
as `app`.

```nix
packages.${system} = (drupalImages.lib.builders system).mkDrupalImages {
  app = ./installed-site;
  profile = { image-name = "local/my-site"; image-tag = "1"; };
};
```

This adds the bundled `drupal` image alongside `drupal-runtime` and
`drupal-devtools`. To omit devtools, for example, add
`variants = [ "production" "runtime" ];` inside `profile`.
Keep credentials and mutable site data out of the source tree.

## Run farmOS

The `ghcr.io/wotnak/farmos` repository provides three variants.

| Tag | Use |
| --- | --- |
| `latest` | Bundled farmOS application |
| `latest-runtime` | A supplied project mounted at `/opt/farmos` |
| `latest-devtools` | Local development with a locked farmOS project template |

Pin a digest for a fixed deployment.

### farmOS settings

Bundled farmOS reads the variables below. The runtime preserves your project's
settings. To use the same defaults, review and copy `/usr/share/farmos/settings.php`
from the image to `web/sites/default/settings.php` in your project.

| Variable | Default or requirement |
| --- | --- |
| `FARMOS_DOMAIN` | `localhost`, without a scheme or port |
| `FARMOS_DB_DRIVER` | `pgsql` or opt into `sqlite` |
| `FARMOS_DB_NAME` | `farmos` for PostgreSQL, `/opt/farmos/private_files/database/farmos.sqlite` for SQLite |
| `FARMOS_DB_HOST`, `FARMOS_DB_PORT`, `FARMOS_DB_USER` | `db`, `5432`, `farm` for PostgreSQL |
| `FARMOS_DB_PASS` | Required for PostgreSQL |
| `FARMOS_HASH_SALT` | Generated in `private_files/hash_salt` unless set to at least 32 characters |
| `FARMOS_TRUSTED_HOSTS` | Derived from the domain, accepts comma-separated hostnames or IPs |
| `FARMOS_TRUSTED_PROXIES` | Empty, accepts comma-separated IPs or CIDRs |
| `FARMOS_AUTO_HTTPS` | `false`. For public HTTPS, configure DNS and port bindings. |

Persist and back up `web/sites/default/files` and `private_files` together with
the database. Both directories must be writable by UID/GID 65532. The latter
holds the salt, keys, private uploads and, when enabled, the SQLite database.
Stop the web and cron services before copying SQLite data.

## Server health

Drupal and farmOS server images include a Docker `HEALTHCHECK`. It requests
`http://127.0.0.1:8080/healthz` every 30 seconds with a 3-second timeout,
a 10-second startup grace period and 3 retries. Caddy answers directly even
when HTTPS is enabled. This checks the web server only. PHP, Drupal and the
database can still be unavailable.

Use `docker run --no-healthcheck` or `healthcheck: { disable: true }` in Compose
when running a server image as a cron worker. Devtools images have no health
check.

## Build images

Local builds and GitHub Actions use the same image names and tags from Nix.
Use a Linux Nix builder and Docker to load images locally. Run `just` to list
all recipes.

| Command | Repository | Tags loaded into Docker |
| --- | --- | --- |
| `just drupal-load` | `ghcr.io/wotnak/drupal` | `latest-runtime`, `latest-devtools` |
| `just load` | `ghcr.io/wotnak/farmos` | `latest`, `latest-runtime`, `latest-devtools` |

Use `--variant` to load a single image. For example,
`just load --variant runtime --prepared` loads the farmOS runtime using the
previously generated Composer files and Nix lock in `.build-inputs/`.

### How package updates work

Each build fetches the latest `nixpkgs`, `nix2container` and
`drupal-nix-packages` from their configured branches and shares one lock
across all variants. Use `--prepared` to reuse a previous snapshot.

- `just drupal-load` generates `build/drupal-source/flake.lock`. To separate
  preparation from loading, run `just drupal-prepare` and then
  `just drupal-load --prepared`.
- Fresh farmOS builds generate `.build-inputs/flake.lock` alongside the
  Composer files. Run `just prepare-inputs` to refresh them separately.

Direct Nix commands may create a local `flake.lock` in the project root.
Git and the image recipes ignore it. If you build directly with Nix, run
`nix flake update --refresh --flake path:.` first to refresh all inputs.

### Use local packages

To use an unpublished packages checkout, set the override before starting
the shell. It also applies to `just drupal-load` and fresh farmOS builds.

```sh
export DRUPAL_PACKAGES_PATH=/absolute/path/to/drupal-nix-packages
nix develop --no-write-lock-file --override-input drupalPackages "path:$DRUPAL_PACKAGES_PATH" path:.
```

After changing the local packages or removing the override, build without
`--prepared` to refresh the inputs.

## GitHub Actions

[Container images](.github/workflows/images.yaml) coordinates the
[Drupal](.github/workflows/drupal-images.yaml) and
[farmOS](.github/workflows/farmos-images.yaml) workflows. Both use the
[shared preparation action](.github/actions/prepare-inputs/action.yaml) and
[build workflow](.github/workflows/build-images.yaml) on native Ubuntu 26.04
AMD64 and ARM64 runners.

| Trigger | Builds | Publishes |
| --- | --- | --- |
| Pull request | Drupal runtime and devtools | No |
| Push to `main` or daily at 06:00 Europe/Warsaw | Drupal and farmOS | Yes |
| Manual run | Choose either project or both | Only when enabled on `main` |

Each project prepares its inputs once and builds all its variants on both
architectures. Once both builds succeed, GitHub Actions uses the built-in
`GITHUB_TOKEN` to publish multi-platform tags to GHCR. No GitHub Environments,
image variables or registry secrets are required.
