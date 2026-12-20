{ lib, build, farmosRuntime }:

{ profile ? { }, app ? null, runtime ? farmosRuntime }:

let
  variants = profile.variants or ([ "runtime" ] ++ lib.optionals (app != null) [ "production" "devtools" ]);
in
build {
  inherit runtime;
  project = "farmos";
  title = "farmOS";
  profile = profile // {
    inherit variants;
    version = profile.resolved.version or (profile."farmos-version" or (profile."image-tag" or "latest"));
  };
  app = if app == null then null else app.farmosProduction;
  extraExtensions = [ "bcmath" "exif" "geos" ];
  bundledServer = ./scripts/farmos-server;

  # Settings are also available as templates for supplied projects.
  setup = { bundled, devtools }: ''
    cp ${./database.php} "$share/database.php"
    cp ${./hash-salt.php} "$share/hash-salt.php"
    cp ${./settings.php} "$share/settings.php"
    ${if devtools then ''
      install -m755 ${./scripts/farmos-dev-init} "$bin/farmos-dev-init"
      mkdir -p "$share/project"
      cp ${app.composerSnapshot}/composer.{json,lock} "$share/project/"
    '' else ''
      install -m755 ${./scripts/farmos-init} "$share/farmos-init"
      ${lib.optionalString bundled (import ./setup.nix)}
    ''}
  '';
}
