{ gitMinimal, gettext }:

# Keep Git's commands and HTTP transport. Build without translated messages
# and let the linker drop unused code from each standalone helper.
(gitMinimal.override { nlsSupport = false; }).overrideAttrs (old: {
  env = old.env // {
    NIX_CFLAGS_COMPILE = "-ffunction-sections -fdata-sections";
    NIX_LDFLAGS = old.env.NIX_LDFLAGS + " --gc-sections";
  };
  # Nixpkgs hardcodes gettext.sh even in Git's English-only shell helpers.
  postPatch = old.postPatch + ''
    substituteInPlace git-sh-i18n.sh --replace-fail '${gettext}/bin' /bin
  '';
  postInstall = old.postInstall + ''
    # Git installs a second copy of these executables in its helper path.
    for command in git git-shell scalar; do
      if cmp -s "$out/bin/$command" "$out/libexec/git-core/$command"; then
        ln -sf "../../bin/$command" "$out/libexec/git-core/$command"
      fi
    done
  '';
  # Exercise the installed client with the upstream init, clone and fetch tests.
  installCheckFlags = old.installCheckFlags ++ [ "T=t0001-init.sh t5601-clone.sh t5510-fetch.sh" ];
})
