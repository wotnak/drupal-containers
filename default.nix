{ pkgs, nix2container, packages }:

let
  devtools = import ./images/devtools { inherit pkgs; };
  build = import ./images/drupal { inherit pkgs nix2container devtools; };
in
{
  mkDrupalImages =
    { profile ? { }, app ? null, runtime ? packages.drupalRuntime }:
    build { inherit profile app runtime; };

  mkFarmOSImages = import ./images/farmos {
    inherit build;
    inherit (pkgs) lib;
    inherit (packages) farmosRuntime;
  };
}
