{ pkgs, nix2container, devtools }:

{
  runtime,
  profile,
  app,
  project ? "drupal",
  title ? "Drupal",
  bundledServer ? null,
  setup ? (_: ""),
}:

let
  inherit (pkgs) lib;
  applicationRoot = "/opt/${project}";
  prefix = lib.toUpper project;
  imageName = profile."image-name" or "ghcr.io/wotnak/${project}";
  baseTag = profile."image-tag" or "latest";
  variantTag = variant:
    if profile ? image-tag || app != null then "${baseTag}-${variant}" else variant;
  variants = profile.variants or ([ "runtime" "devtools" ] ++ lib.optional (app != null) "production");
  enabled = variant: builtins.elem variant variants;
  uid = 65532;
  gid = 65532;

  # Both PHP entry points look for the optional devtools mount in the same place.
  imageRuntime = runtime.withExtraIniDir devtools.debugDir;
  installTools = devtools.install imageRuntime;
  developmentTools = devtools.tools;

  environment = pkgs.replaceVars ./scripts/environment.php { inherit prefix; };
  serveProject = pkgs.replaceVars ./scripts/serve-project { inherit project applicationRoot; };
  startServer = pkgs.replaceVars ./scripts/start-server { inherit prefix project applicationRoot; };
  cron = pkgs.replaceVars ./scripts/cron { inherit prefix applicationRoot; };
  caddyHttps = pkgs.replaceVars ./config/Caddyfile.https { inherit prefix; };
  caddyGlobal = pkgs.replaceVars ./config/global.Caddyfile { inherit prefix; };

  baseTools = pkgs.buildEnv {
    name = "${project}-base-tools";
    paths = [
      pkgs.busybox
      pkgs.cacert
      pkgs.tzdata
    ];
    pathsToLink = [
      "/bin"
      "/etc/ssl/certs"
      "/share/zoneinfo"
    ];
  };

  mkRoot =
    {
      name,
      bundled ? false,
      devtools ? false,
    }:
    let
      serverScript = if bundled && bundledServer != null then bundledServer else serveProject;
    in
    pkgs.runCommand name { } ''
      root=$out${applicationRoot}
      share=$out/usr/share/${project}
      bin=$out/usr/bin
      mkdir -p $out/etc "$root" "$bin" "$share" $out/tmp
      ln -s /bin/env "$bin/env"
      cp ${environment} "$share/environment.php"

      ${if devtools then installTools else ''
        mkdir -p "$root/private_files" $out/etc/frankenphp
        ${lib.optionalString bundled ''
          cp -a ${app}/. "$root/"
        ''}
        cp ${./config/Caddyfile} $out/etc/frankenphp/Caddyfile
        cp ${caddyHttps} $out/etc/frankenphp/Caddyfile.https
        cp ${./config/site.Caddyfile} $out/etc/frankenphp/site.Caddyfile
        cp ${caddyGlobal} $out/etc/frankenphp/global.Caddyfile
        install -m755 ${startServer} "$bin/${project}-http-server"
        install -m755 ${cron} "$bin/${project}-cron"
        install -m755 ${./scripts/php} "$bin/php"
        install -m755 ${serverScript} "$bin/${project}-server"
      ''}

      ${setup { inherit bundled devtools; }}

      cat > $out/etc/passwd <<'EOF'
      root:x:0:0:root:/root:/bin/sh
      ${project}:x:${toString uid}:${toString gid}:${title}:${applicationRoot}:/bin/sh
      EOF
      cat > $out/etc/group <<'EOF'
      root:x:0:
      ${project}:x:${toString gid}:
      EOF
    '';

  productionRoot = mkRoot {
    name = "${project}-root";
    bundled = true;
  };

  runtimeRoot = mkRoot {
    name = "${project}-runtime-root";
  };

  devtoolsRoot = mkRoot {
    name = "${project}-devtools-root";
    devtools = true;
  };

  imageConfig = description: {
    WorkingDir = applicationRoot;
    User = "${toString uid}:${toString gid}";
    Env = [
      "HOME=${applicationRoot}"
      "DRUPAL_ROOT=${applicationRoot}"
      "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
      "SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
      "XDG_CONFIG_HOME=/tmp/caddy/config"
      "XDG_DATA_HOME=/tmp/caddy/data"
    ];
    StopSignal = "SIGTERM";
    Labels = {
      "org.opencontainers.image.title" = title;
      "org.opencontainers.image.description" = description;
      "org.opencontainers.image.licenses" = "GPL-2.0-or-later";
      "org.opencontainers.image.version" = profile.version or baseTag;
    };
  };

  serverConfig = description: imageConfig description // {
    Entrypoint = [ "/usr/bin/${project}-server" ];
    Healthcheck = {
      Test = [ "CMD" "/bin/wget" "-q" "-Y" "off" "-O" "/dev/null" "http://127.0.0.1:8080/healthz" ];
      # Docker stores durations in nanoseconds.
      Interval = 30 * 1000000000;
      Timeout = 3 * 1000000000;
      StartPeriod = 10 * 1000000000;
      Retries = 3;
    };
    ExposedPorts = {
      "8080/tcp" = { };
      "8443/tcp" = { };
    };
  };

  imagePermissions = root: [
    {
      path = root;
      regex = "${lib.escapeRegex applicationRoot}(/.*)?";
      inherit uid gid;
    }
    {
      path = root;
      regex = "${lib.escapeRegex applicationRoot}/web/sites/default/files";
      mode = "0755";
      inherit uid gid;
    }
    {
      path = root;
      regex = "${lib.escapeRegex applicationRoot}/private_files(/.*)?";
      mode = "0700";
      inherit uid gid;
    }
    {
      path = root;
      regex = "/tmp";
      mode = "1777";
      inherit uid gid;
    }
  ];

  # nix2container compares path options when deduplicating parent layers,
  # so every layer must use the same filter.
  ignoreDestination = lib.concatStringsSep "|" [
    # Keep compiled locales, message catalogs and iconv modules.
    "^/nix/store/[^/]+-glibc-[0-9][^/]*/share/i18n(/|$)"
    # Build inputs bundled with native runtime libraries.
    "^/nix/store/[^/]+/include(/|$)"
    "^/nix/store/[^/]+/lib/([^/]+/)*[^/]+[.](a|h|hpp)$"
    "^/nix/store/[^/]+/(lib|share)/([^/]+/)*(cmake|pkgconfig)(/|$)"
    # Keep libstdc++ and libgcc_s for native extensions.
    "^/nix/store/[^/]+-gcc-[0-9][^/]*/lib/lib(asan|hwasan|lsan|tsan|ubsan)[.]so([.]|$)"
  ];

  baseLayer = nix2container.buildLayer {
    inherit ignoreDestination;
    copyToRoot = baseTools;
    # Include the ZTS engine, common extensions and all their native libraries.
    deps = [ imageRuntime.phpProduction ];
    maxLayers = 12;
    metadata.created_by = "Base tools, ZTS PHP and common extensions";
  };

  # Keep the symlink and its entire dependency tree outside the application
  # layer so production and runtime can share the same web server layers.
  webLayer = nix2container.buildLayer {
    inherit ignoreDestination;
    layers = [ baseLayer ];
    copyToRoot = pkgs.runCommand "${project}-web-server" { } ''
      mkdir -p $out/usr/bin
      ln -s ${lib.getExe' imageRuntime.frankenphpProduction "frankenphp"} $out/usr/bin/frankenphp
    '';
    maxLayers = 8;
    metadata.created_by = "FrankenPHP web server";
  };

  mkImage =
    {
      tag,
      root,
      config,
      devtools ? false,
    }:
    nix2container.buildImage {
      name = imageName;
      inherit tag config ignoreDestination;
      # Resolve the CLI tools together against the shared PHP base.
      # Independent sibling layers would each include glibc and Bash.
      copyToRoot = [ root ] ++ lib.optional devtools developmentTools;
      layers = [ (if devtools then baseLayer else webLayer) ];
      perms = imagePermissions root ++ lib.optional devtools {
        path = root;
        regex = lib.escapeRegex applicationRoot;
        mode = "0755";
        inherit uid gid;
      };
      maxLayers = 8;
    };

  productionImage = mkImage {
    tag = baseTag;
    root = productionRoot;
    config = serverConfig "Minimal ${title} image served by FrankenPHP in classic mode";
  };

  runtimeImage = mkImage {
    tag = variantTag "runtime";
    root = runtimeRoot;
    config = serverConfig "${title} PHP runtime for a supplied application";
  };

  devtoolsImage = mkImage {
    tag = variantTag "devtools";
    root = devtoolsRoot;
    config = let base = imageConfig "${title} CLI tools and mountable FrankenPHP Xdebug"; in base // {
      Env = base.Env ++ [ "COMPOSER_HOME=/tmp/composer" ];
      Cmd = [ "/bin/bash" ];
    };
    devtools = true;
  };
in
  lib.optionalAttrs (enabled "production") {
    default = productionImage;
    ${project} = productionImage;
  }
  // lib.optionalAttrs (enabled "runtime") {
    "${project}-runtime" = runtimeImage;
  }
  // lib.optionalAttrs (enabled "devtools") {
    "${project}-devtools" = devtoolsImage;
  }
  // lib.optionalAttrs (project == "drupal" && !(enabled "production") && enabled "runtime") {
    default = runtimeImage;
  }
