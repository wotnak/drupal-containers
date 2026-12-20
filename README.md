# Drupal containers

FrankenPHP images for Drupal and farmOS on AMD64 and ARM64 Linux.

| Image | Use |
| --- | --- |
| `ghcr.io/wotnak/drupal:runtime` | Serve a Drupal project mounted at `/opt/drupal` |
| `ghcr.io/wotnak/drupal:devtools` | Run PHP CLI, Composer and Xdebug for Drupal |
| `ghcr.io/wotnak/farmos:4` | Run the bundled farmOS 4 application |
| `ghcr.io/wotnak/farmos:4-runtime` | Serve a farmOS project mounted at `/opt/farmos` |
| `ghcr.io/wotnak/farmos:4-devtools` | Develop farmOS with a locked Composer project template |

## Run Drupal

From a Composer project with a `web/` document root, install dependencies
and start the server at [localhost:8080](http://localhost:8080).

```sh
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/opt/drupal" \
  ghcr.io/wotnak/drupal:devtools composer install

docker run --rm -p 127.0.0.1:8080:8080 -v "$PWD:/opt/drupal" \
  ghcr.io/wotnak/drupal:runtime
```

Configure the database and trusted hosts in `web/sites/default/settings.php`.
The server runs as UID 65532 and needs read access to the project and write
access to `web/sites/default/files`.

## Run farmOS

For a local installation with SQLite, run the bundled image and open
[localhost:8080](http://localhost:8080).

```sh
docker run --rm -p 127.0.0.1:8080:8080 -e FARMOS_DB_DRIVER=sqlite \
  -v farmos-public:/opt/farmos/web/sites/default/files \
  -v farmos-private:/opt/farmos/private_files \
  ghcr.io/wotnak/farmos:4
```

Back up both volumes. The private volume holds the SQLite database, salt,
keys and private uploads. Stop web and cron containers before copying SQLite data.

For PostgreSQL, omit `FARMOS_DB_DRIVER=sqlite` and set `FARMOS_DB_PASS`.
The [database settings](images/farmos/database.php) default to host `db`,
port `5432`, database `farmos` and user `farm`. Back up that database separately.

## Server settings

Both servers default to `localhost`. Use `DRUPAL_DOMAIN` or `FARMOS_DOMAIN`
to change the hostname. See the [server configuration](images/drupal/scripts/environment.php)
for HTTPS and proxy settings.

Docker checks `/healthz` on port 8080. This verifies that Caddy responds,
even if PHP or the database is unavailable. Use `--no-healthcheck` for cron workers.

## Build locally

From this checkout with Docker, Nix flakes and a Linux builder, run either
load command in the development shell.

```sh
nix develop --no-write-lock-file path:.
just drupal-load  # Drupal
just load         # farmOS
```

Fresh builds use [drupal-nix-packages](https://github.com/wotnak/drupal-nix-packages)
from `main`. Set `DRUPAL_PACKAGES_PATH` to use a local checkout. Add `--prepared`
to reuse the previous inputs or `--variant runtime` to build only the runtime.

For custom images, use the [Nix builders](default.nix).
[GitHub Actions](.github/workflows/images.yaml) publishes both architectures
on pushes to `main` and daily at 06:00 Europe/Warsaw.
