#!/usr/bin/env python3
"""Exercise the development override with a real request to FrankenPHP."""

import json
import os
from pathlib import Path
import subprocess
import tempfile


# A ZTS flag alone doesn't prove the CLI links to FrankenPHP's engine.
# Compare the files actually mapped by both processes in the Linux images.
PHP_MODULES = r"""
$modules = [];
foreach (file('/proc/self/maps') as $line) {
    if (preg_match('~ (/\S+/(libphp|geos|xdebug)\.so)$~', $line, $match)) {
        $modules[$match[2]] = $match[1];
    }
}
"""


def main():
    override = Path(__file__).resolve().parents[1] / "examples/compose.debug.yaml"
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        root.chmod(0o755)
        (root / "web").mkdir()
        (root / "vendor").mkdir()
        (root / "vendor/autoload.php").touch()
        cli = subprocess.check_output([
            "docker", "run", "--rm", "--network", "none", "--entrypoint", "php",
            os.environ["IMAGE"], "-r", PHP_MODULES + "echo json_encode($modules);",
        ], text=True)
        modules = json.loads(cli)
        if set(modules) != {"libphp", "geos", "xdebug"}:
            raise RuntimeError(f"Unexpected native CLI modules: {modules}")
        (root / "web/index.php").write_text("<?php\n" + PHP_MODULES + """
echo json_encode([
    PHP_SAPI, (bool) PHP_ZTS, extension_loaded('pdo_pgsql'),
    extension_loaded('xdebug') && in_array('debug', xdebug_info('mode'), true),
    ini_get('opcache.validate_timestamps'), ini_get('opcache.revalidate_freq'),
    $modules,
]);
""")
        service = {
            "image": os.environ["RUNTIME_IMAGE"], "pull_policy": "never",
            "read_only": True, "network_mode": "none", "tmpfs": ["/tmp"],
            "volumes": [f"{root}:/opt/farmos:ro"],
            "healthcheck": {"test": ["CMD", "wget", "-qO-", "http://127.0.0.1:8080/healthz"],
                            "interval": "1s", "retries": 20},
        }
        config = json.dumps({"services": {"farmos": service}})
        env = dict(os.environ, FARMOS_DEVTOOLS_IMAGE=os.environ["IMAGE"], XDEBUG_MODE="debug")
        command = ["docker", "compose", "--env-file", "/dev/null", "-p", os.environ["TEST_COMPOSE_PROJECT"],
                   "-f", "-", "-f", str(override)]

        def compose(*args, check=True):
            return subprocess.run([*command, *args], input=config, env=env, text=True,
                                  stdout=subprocess.PIPE, check=check).stdout

        try:
            compose("up", "-d", "--wait", "--wait-timeout", "40")
            output = compose("exec", "-T", "farmos", "wget", "-qO-", "http://127.0.0.1:8080/")
            if json.loads(output) != ["frankenphp", True, True, True, "1", "0", modules]:
                raise RuntimeError(f"Unexpected web PHP environment: {output}. CLI modules: {modules}")
            print("FrankenPHP and the native CLI loaded the same PHP engine, GEOS and Xdebug.")
        except Exception:
            print(compose("logs", check=False))
            raise
        finally:
            compose("down", "--volumes")


if __name__ == "__main__":
    main()
