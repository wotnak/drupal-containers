{ pkgs }:

let
  debugDir = "/opt/devtools/frankenphp";
in
{
  inherit debugDir;

  tools = pkgs.buildEnv {
    name = "drupal-development-tools";
    paths = [
      pkgs.bashInteractive
      (pkgs.callPackage ./git-client.nix { })
      pkgs.patch
      (pkgs.callPackage ./postgresql-client.nix { })
    ];
    pathsToLink = [ "/bin" ];
  };

  install = runtime: ''
    install -Dm644 ${runtime.composerPhar} $out/usr/share/composer/composer.phar
    install -m755 ${./composer} "$bin/composer"
    ln -s ${pkgs.lib.getExe runtime.phpCliDevelopment} "$bin/php"

    # An image subpath mount cannot follow symlinks into this image's store.
    debug=$out${debugDir}
    mkdir -p "$debug"
    cp ${runtime.xdebugModule} "$debug/xdebug.so"
    {
      echo 'zend_extension=${debugDir}/xdebug.so'
      cat ${runtime.developmentIni}
      echo 'xdebug.client_host = host.docker.internal'
    } > "$debug/99-xdebug.ini"
  '';
}
