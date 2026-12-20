# Local development with farmOS

The web service runs `4-runtime`. The `4-devtools` service runs commands on
demand. Both use the same project directory, database settings and user.
The example binds HTTP to localhost and uses disposable database credentials.
Keep this stack local.

## Start a new project

From this directory, set the user to match your local files. Keep these
variables set for later commands or put their numeric values in a local
`.env` file.

```sh
export LOCAL_UID="$(id -u)" LOCAL_GID="$(id -g)"
mkdir project
docker compose pull devtools farmos
docker compose run --rm devtools farmos-dev-init
docker compose up -d --wait
```

For unpublished builds, [configure the build](../../README.md#build-and-test)
and run `FARMOS_IMAGE_VARIANTS=runtime,devtools just load` from the image
project root (`../..` from this directory). Skip the pull above.
Set `FARMOS_RUNTIME_IMAGE` and `FARMOS_DEVTOOLS_IMAGE`
if your local tags differ from the defaults.

Open [localhost:8080](http://localhost:8080) to complete installation.
Set `FARMOS_PORT` to change the published port. The CLI and web server see
the project at `/opt/farmos`.

`farmos-dev-init` needs an empty directory and network access. It copies the
project manifest and lock from devtools, installs the locked dependencies
including test tools, and prepares PHPUnit, PHPCS, PHPStan and Rector.
With the example's database variables it also installs the bundled settings.
The generated files remain on the host. Pulling new images leaves the workspace
unchanged. To start over with another release, choose a fresh project directory
and a distinct Compose project name so its database is separate.

For an existing Composer project, set `FARMOS_PROJECT_PATH` to its absolute
path, keep your own settings, and replace the initialization command with
`docker compose run --rm devtools composer install`. Ensure Drupal can connect
to the example database and write its file directories.

```sh
docker compose run --rm devtools vendor/bin/drush status
docker compose run --rm devtools vendor/bin/drush cr
docker compose run --rm devtools vendor/bin/phpunit --version
docker compose run --rm devtools bash
docker compose down
```

The database survives `down`. Removing its volume also removes all database
content. Project files, including private files, stay in the local directory.

## Debug HTTP requests

The debug and tools overrides require [Docker Compose 2.35 or later](https://docs.docker.com/reference/compose-file/container-spec/#volumes)
and Docker Engine with the containerd image store enabled for
[image mounts](https://docs.docker.com/engine/storage/image-mounts/).
Pull or load both images into that store before using an override.
The [debug override](../compose.debug.yaml) mounts just the thread-safe
Xdebug library and PHP configuration from devtools. No tools container needs
to be running. Use matching builds for your architecture and PHP version.
Set `FARMOS_RUNTIME_IMAGE` and `FARMOS_DEVTOOLS_IMAGE` to pin a pair of digests.

```sh
docker compose -f compose.yaml -f ../compose.debug.yaml up -d --force-recreate farmos
```

Map the host project to `/opt/farmos` in your IDE, listen on port 9003,
set a breakpoint in `web/index.php`, and request
[localhost:8080/?XDEBUG_TRIGGER=1](http://localhost:8080/?XDEBUG_TRIGGER=1).
Xdebug connects out to `host.docker.internal`. The override defaults to
`develop,debug,coverage`. For CLI debugging, run
`docker compose run --rm -e XDEBUG_MODE=debug -e XDEBUG_TRIGGER=1 devtools vendor/bin/drush status`.

To remove the HTTP debugger, recreate the web service with the base file alone.

```sh
docker compose up -d --force-recreate farmos
```

The base development stack still displays PHP diagnostics and checks for
edited PHP files on each request. The override also works for local copies
of the production and supplied-project examples. For example, from the
image project root with the production example configured, run
`docker compose -f examples/prod/compose.yaml -f examples/compose.debug.yaml up -d farmos`.
Pull the matching devtools image first. Never apply the debug override to a
public deployment.

## Use CLI tools with bundled farmOS

For a local copy of the PostgreSQL or SQLite deployment example, the
[tools override](../compose.tools.yaml) mounts the application directly from
the same image as the web service. It shares the site's database and writable
data volumes. There is no workspace to initialize or synchronize.

From the configured `examples/prod` or `examples/prod-sqlite` directory, run

```sh
docker compose -f compose.yaml -f ../compose.tools.yaml run --rm devtools vendor/bin/drush status
```

Set `FARMOS_BASE_IMAGE` and `FARMOS_DEVTOOLS_IMAGE` to select matching builds.
The code mount is read-only and contains production dependencies. Use the
writable development project above to install packages or run PHPUnit.
