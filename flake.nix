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
      hasRelease = builtins.pathExists buildFile;
      preparation = inputsDir + "/.preparing";
      preparing = builtins.pathExists preparation;

      # The OCI Go type used by both nix2container and its Skopeo transport
      # drops Docker's Healthcheck field when reading image configuration.
      imageTools = system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          withHealthcheck = drv: drv.overrideAttrs (old: {
            postConfigure = (old.postConfigure or "") + ''
              substituteInPlace vendor/github.com/opencontainers/image-spec/specs-go/v1/config.go \
                --replace-fail 'type ImageConfig struct {' 'type ImageConfig struct {
                Healthcheck map[string]any `json:",omitempty"`'
            '';
          });
        in import nix2container {
          pkgs = pkgs // {
            buildGoModule = args: withHealthcheck (pkgs.buildGoModule args);
            skopeo = withHealthcheck pkgs.skopeo;
          };
        };

      # Keep the CLI and web server on the same PHP build, including when a
      # downstream project replaces the package or nixpkgs input.
      builders = system:
        import ./default.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          packages = packagesFor system;
          inherit (imageTools system) nix2container;
        };

      # The resolver needs farmos-app before the locked application exists.
      # Never expose a partly prepared release as a usable image.
      release = system:
        let
          metadata = builtins.fromJSON (builtins.readFile buildFile);
          # The published package API expects an explicit constraint and optional
          # extra repository. Use its Composer template regardless of the image tag.
          template = builtins.fromJSON (builtins.readFile (drupalPackages + "/farmos/composer/project/composer.json"));
          app = (packagesFor system).mkFarmOSApp {
            profile = {
              inherit (metadata) resolved prodHash;
              "farmos-version" = template.require."farmos/farmos";
              repository = null;
            };
            composerSnapshot = inputsDir + "/composer";
          };
          images = (builders system).mkFarmOSImages {
            inherit app;
            profile = { inherit (metadata) resolved; };
          };
        in {
          inherit (app) farmosProduction;
          # A fresh name forces Composer to check for updates even on a warm builder.
          resolver = app.farmosProduction.resolveDependencies.overrideAttrs (old: {
            pname = "${old.pname}-prepare-${builtins.readFile preparation}";
            outputHash = metadata.resolverHash or nixpkgs.lib.fakeHash;
          });
          images = nixpkgs.lib.mapAttrs (_: image:
            if preparing then
              throw "Build input preparation is still running. Wait for just prepare-inputs to finish."
            else image
          ) images;
        };

      imagesFor = system: {
        drupal = (builders system).mkDrupalImages { };
        farmos = if hasRelease then (release system).images else (builders system).mkFarmOSImages { };
      };
    in
    {
      lib = {
        inherit builders;
        # Let local builds and CI read the final references directly from nix2container.
        images = nixpkgs.lib.genAttrs linux (system:
          nixpkgs.lib.mapAttrs (_: images:
            nixpkgs.lib.mapAttrs (_: image: image.imageRefUnsafe) (removeAttrs images [ "default" ])
          ) (imagesFor system)
        );
      };
      packages = forAllSystems (system:
        let
          inherit (imagesFor system) drupal farmos;
        in
        {
          # The host can copy images built by a remote Linux builder.
          inherit (imageTools system) skopeo-nix2container;
        } // nixpkgs.lib.optionalAttrs (builtins.elem system linux) (
          drupal // farmos // nixpkgs.lib.optionalAttrs hasRelease {
            farmos-app = (release system).farmosProduction;
          } // nixpkgs.lib.optionalAttrs preparing {
            farmos-resolver = (release system).resolver;
          }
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
              pkgs.jq
              pkgs.openssl
              pkgs.postgresql_17
            ];
          };
        }
      );
    };
}
