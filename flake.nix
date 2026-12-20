{
  description = "Drupal and farmOS OCI images built with nix2container";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nix2container = {
      url = "github:nlewo/nix2container";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    drupalPackages = {
      # Nix 2.35's github: fetcher assumes SHA-1 Git object IDs.
      url = "https://github.com/wotnak/drupal-nix-packages/archive/refs/heads/main.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, nix2container, drupalPackages, ... }:
    let
      linux = [ "aarch64-linux" "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs (linux ++ [ "aarch64-darwin" ]);
      packagesFor = system: drupalPackages.lib.mkPackages { pkgs = nixpkgs.legacyPackages.${system}; };
      inputsDir = ./. + "/.build-inputs";
      buildFile = inputsDir + "/build.json";

      # Keep the CLI and web server on the same PHP build, including when a
      # downstream project replaces the package or nixpkgs input.
      builders = system:
        import ./default.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          packages = packagesFor system;
          nix2container = nix2container.packages.${system}.nix2container;
        };

      # The resolver needs farmos-app before the locked application exists.
      # Never expose a partly prepared release as a usable image.
      release = system:
        let
          profile = builtins.fromJSON (builtins.readFile buildFile);
          app = (packagesFor system).mkFarmOSApp {
            inherit profile;
            composerSnapshot = inputsDir + "/composer";
          };
          images = (builders system).mkFarmOSImages { inherit profile app; };
        in
        { farmos-app = app.farmosProduction; }
        // nixpkgs.lib.mapAttrs (_: image:
          if builtins.pathExists (inputsDir + "/.preparing") then
            throw "Build input preparation is still running. Wait for scripts/prepare-build to finish."
          else image
        ) images;
    in
    {
      lib = { inherit builders; };
      packages = forAllSystems (system:
        let
          inherit (builders system) mkDrupalImages mkFarmOSImages;
          drupal = mkDrupalImages { };
        in
        {
          # The host can copy images built by a remote Linux builder.
          skopeo-nix2container = nix2container.packages.${system}.skopeo-nix2container;
        } // nixpkgs.lib.optionalAttrs (builtins.elem system linux) (
          if builtins.pathExists buildFile then
            removeAttrs drupal [ "default" ] // release system
          else drupal // mkFarmOSImages { }
        )
      );

      devShells = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          php = pkgs.php85.withExtensions (
            { all, enabled }:
            enabled
            ++ (with all; [
              bcmath
              exif
              pdo_pgsql
              simplexml
            ])
          );
        in
        {
          default = pkgs.mkShellNoCC {
            packages = [
              php
              php.packages.composer
              pkgs.git
              pkgs.just
              pkgs.python3
              pkgs.jq
              pkgs.openssl
              pkgs.postgresql_17
            ];
          };
        }
      );
    };
}
