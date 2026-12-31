{ pkgs }:

let
  lib = pkgs.lib;

  mkNpmCli = {
    name,
    version,
    npmPackage,
    entry,
    lockfileDir,
    npmDepsHash,
    binary ? name,
    src ? lockfileDir,
    installSourceTree ? false,
    restorePackageJsonFrom ? null,
    makeCacheWritable ? false,
    fetcherVersion ? 1,
    wrapperArgs ? "",
    license ? lib.licenses.unfree,
    # Optional shell run after the tree is copied to $out (before wrapping).
    extraInstallCommands ? "",
  }: pkgs.stdenv.mkDerivation {
    pname = name;
    inherit version src makeCacheWritable;

    nativeBuildInputs = [
      pkgs.nodejs_24
      pkgs.npmHooks.npmConfigHook
      pkgs.makeWrapper
      pkgs.python3
    ];

    npmFlags = [ "--ignore-scripts" ];
    npmInstallFlags = [ "--ignore-scripts" ];
    dontNpmBuild = true;
    dontBuild = true;
    NIX_NPM_FETCHER_VERSION = toString fetcherVersion;

    npmDeps = pkgs.fetchNpmDeps {
      name = "${name}-npm-deps";
      src = lockfileDir;
      hash = npmDepsHash;
      inherit fetcherVersion;
    };

    installPhase = ''
      runHook preInstall

      ${if installSourceTree then ''
        runtime_root="$out/lib/${name}"
        mkdir -p "$runtime_root" "$out/bin"
        cp -r . "$runtime_root"
        ${lib.optionalString (restorePackageJsonFrom != null) ''
          mv "$runtime_root/${restorePackageJsonFrom}" "$runtime_root/package.json"
        ''}
      '' else ''
        mkdir -p "$out/lib" "$out/bin"
        cp -r node_modules "$out/lib/node_modules"
        runtime_root="$out/lib/node_modules/${npmPackage}"
      ''}

      chmod -R u+w,go-w "$out/lib"
      ${extraInstallCommands}
      makeWrapper ${pkgs.nodejs_24}/bin/node "$out/bin/${binary}" \
        --add-flags "$runtime_root/${entry}" \
        ${wrapperArgs}

      runHook postInstall
    '';

    meta = {
      mainProgram = binary;
      inherit license;
      platforms = [ "x86_64-linux" ];
    };
  };

  openclawVersion = "2026.7.1-2";
  openclawSource = pkgs.stdenvNoCC.mkDerivation {
    pname = "openclaw-runtime-source";
    version = openclawVersion;
    src = pkgs.fetchurl {
      url = "https://registry.npmjs.org/openclaw/-/openclaw-${openclawVersion}.tgz";
      hash = "sha512-ycF3yPcbjN6bUPeaUx6Mh6vze1hQWoD3CT/wWcmD7a8xaHHHRUaAlaq+lFxMHf1ssEgODVAwjlzYqp2twkYZ7g==";
    };
    dontUnpack = true;
    installPhase = ''
      mkdir -p "$out"
      tar -xzf "$src" --strip-components=1 -C "$out"
      mv "$out/package.json" "$out/package.published.json"
      cp ${../npm-locks/openclaw/package.json} "$out/package.json"
      cp ${../npm-locks/openclaw/npm-shrinkwrap.json} "$out/npm-shrinkwrap.json"
      rm -f "$out/package-lock.json"
      # Published openclaw 2026.7.1-2 ships ws 8.21.0 in package.json, extension manifests,
      # and a bundled shrinkwrap. Catalogue lock raises the runtime copy to 8.23.4; scrub every
      # residual 8.21.0 ws pin so npm offline install cannot re-request that tarball.
      find "$out" -type f \( -name 'package.json' -o -name 'package.published.json' -o -name 'npm-shrinkwrap.json' -o -name 'package-lock.json' \) -print0         | xargs -0 -r sed -i \
          -e 's|"ws": "8.21.0"|"ws": "8.23.4"|g' \
          -e 's|"ws":"8.21.0"|"ws":"8.23.4"|g' \
          -e 's|ws/-/ws-8.21.0.tgz|ws/-/ws-8.23.4.tgz|g'
      find "$out" -type f -exec grep -q 'ws-8.21.0' {} \; -exec sed -i 's|ws-8.21.0|ws-8.23.4|g' {} \;
      if grep -R -n -E 'ws-8\.21\.0|"ws": ?"8.21.0"' "$out"; then
        echo "openclaw source still pins ws 8.21.0" >&2
        exit 1
      fi
    '';
  };
in {
  pi = mkNpmCli {
    name = "pi";
    version = "1.5.0";
    npmPackage = "@earendil-works/pi-coding-agent";
    entry = "dist/cli.js";
    lockfileDir = ../npm-locks/pi;
    npmDepsHash = "sha256-TijMsEoKUitIU5HqL/shcz+w9PlJsOqJHa82hz6ABzA=";
    makeCacheWritable = true;
    fetcherVersion = 2;
    license = lib.licenses.mit;
  };

  prime = mkNpmCli {
    name = "prime-agent";
    version = "0.7.2";
    npmPackage = "prime-agent";
    # Not dist/bundle/cli.js: that file has its own older ws and glob baked in, which no lock can change.
    entry = "dist/cli.js";
    lockfileDir = ../npm-locks/prime;
    npmDepsHash = "sha256-BqZyIekerjq9z6K2RvZ65p8N5bOZj5uchhQkz+6ouAY=";
    wrapperArgs = ''
      --set-default PRIME_AGENT_INSTALL_UV 1 \
      --prefix PATH : ${lib.makeBinPath [ pkgs.uv pkgs.python313 ]}
    '';
    license = lib.licenses.mit;
  };

  # @openclaw/ai publishes its own shrinkwrap with ws 8.21.0. Our lock lists the same packages with
  # ws 8.23.4 and leaves out that entry's `hasShrinkwrap`, because with it npm installs from theirs.
  # If a regenerated lock brings the flag back, the offline install fails on ws 8.21.0: remove it again.
  openclaw = mkNpmCli {
    name = "openclaw";
    version = openclawVersion;
    npmPackage = "openclaw";
    entry = "openclaw.mjs";
    lockfileDir = ../npm-locks/openclaw;
    npmDepsHash = "sha256-22NWgDWxTVNVtBagbU2GkxTR6HamPUWOnuNwpvOTetc=";
    src = openclawSource;
    installSourceTree = true;
    restorePackageJsonFrom = "package.published.json";
    makeCacheWritable = false;
    fetcherVersion = 2;
    license = lib.licenses.mit;
    extraInstallCommands = ''
      python3 ${../npm-locks/openclaw/strip-tar8-gzip.py} "$runtime_root"
    '';
  };
}
