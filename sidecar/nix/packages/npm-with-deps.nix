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
      # and a bundled shrinkwrap. Catalogue lock raises the runtime copy to 8.23.0; scrub every
      # residual 8.21.0 ws pin so npm offline install cannot re-request that tarball.
      find "$out" -type f \( -name 'package.json' -o -name 'package.published.json' -o -name 'npm-shrinkwrap.json' -o -name 'package-lock.json' \) -print0         | xargs -0 -r sed -i \
          -e 's|"ws": "8.21.0"|"ws": "8.23.0"|g' \
          -e 's|"ws":"8.21.0"|"ws":"8.23.0"|g' \
          -e 's|ws/-/ws-8.21.0.tgz|ws/-/ws-8.23.0.tgz|g'
      find "$out" -type f -exec grep -q 'ws-8.21.0' {} \; -exec sed -i 's|ws-8.21.0|ws-8.23.0|g' {} \;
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
    npmDepsHash = "sha256-sm+XcqlT9G0r7V8cttnyCESXuYJN+YKHMFmthhXQN3E=";
    makeCacheWritable = true;
    fetcherVersion = 2;
    license = lib.licenses.mit;
  };

  prime = mkNpmCli {
    name = "prime-agent";
    version = "0.7.2";
    npmPackage = "prime-agent";
    entry = "dist/bundle/cli.js";
    lockfileDir = ../npm-locks/prime;
    npmDepsHash = "sha256-ehOEfppOJ1HwmlzrviRdOe5A1KzxhK6+EHs+Qdy0Zwg=";
    wrapperArgs = ''
      --set-default PRIME_AGENT_INSTALL_UV 1 \
      --prefix PATH : ${lib.makeBinPath [ pkgs.uv pkgs.python313 ]}
    '';
    license = lib.licenses.mit;
  };

  openclaw =
    let
      # Published openclaw still triggers a phantom offline fetch of ws 8.21.0 even
      # after catalogue/source scrub to 8.23.0. Seed that tarball into the npmDeps
      # cache (Dependabot only reads the lock, which stays on 8.23.0).
      ws_8_21_0 = pkgs.fetchurl {
        url = "https://registry.npmjs.org/ws/-/ws-8.21.0.tgz";
        hash = "sha256-0ItyazquOg/tUhig2aSyrI111K1FOpJx21X+OOlOtM8=";
      };
      openclawNpmDepsBase = pkgs.fetchNpmDeps {
        name = "openclaw-npm-deps-base";
        src = ../npm-locks/openclaw;
        # Base catalogue lock cache (ws 8.23.0 only).
        hash = "sha256-t0pDKtzeSuA+Sg4M1wWW4PSaW/i9D31tVzZALrqPOGU=";
        fetcherVersion = 2;
      };
      openclawNpmDeps = pkgs.stdenvNoCC.mkDerivation {
        name = "openclaw-npm-deps";
        nativeBuildInputs = [ pkgs.python3 ];
        dontUnpack = true;
        outputHashMode = "recursive";
        outputHashAlgo = "sha256";
        # Placeholder; rediscovered by sandbox-openclaw-ws823-hashbuild-seeded.sh.
        outputHash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
        # Deterministic cacache put (same layout as nixpkgs prefetch-npm-deps).
        # Do not call `npm cache add` — it stamps wall-clock metadata and drifts.
        buildPhase = ''
          mkdir -p "$out"
          cp -a ${openclawNpmDepsBase}/. "$out/"
          chmod -R u+w "$out"
          python3 - ${ws_8_21_0} "$out" <<'PY'
          import hashlib, json, sys
          from pathlib import Path
          tgz = Path(sys.argv[1]); out = Path(sys.argv[2])
          url = "https://registry.npmjs.org/ws/-/ws-8.21.0.tgz"
          data = tgz.read_bytes()
          digest = hashlib.sha512(data).digest()
          integrity = "sha512-" + __import__("base64").b64encode(digest).decode()
          content = out / "_cacache" / "content-v2" / "sha512" / digest.hex()[0:2] / digest.hex()[2:4] / digest.hex()[4:]
          content.parent.mkdir(parents=True, exist_ok=True)
          content.write_bytes(data)
          key = f"make-fetch-happen:request-cache:{url}"
          kh = hashlib.sha256(key.encode()).hexdigest()
          index = out / "_cacache" / "index-v5" / kh[0:2] / kh[2:4] / kh[4:]
          index.parent.mkdir(parents=True, exist_ok=True)
          entry = {
            "key": key,
            "integrity": integrity,
            "time": 0,
            "size": len(data),
            "metadata": {"url": url, "options": {"compress": True}},
          }
          body = json.dumps(entry, separators=(",", ":"))
          line = f"{hashlib.sha1(body.encode()).hexdigest()}\t{body}"
          if index.exists() and index.stat().st_size > 0:
            index.write_bytes(index.read_bytes() + b"\n" + line.encode())
          else:
            index.write_text(line)
          PY
          find "$out" -exec touch -h -d @1 {} +
        '';
        installPhase = "true";
      };
      base = mkNpmCli {
        name = "openclaw";
        version = openclawVersion;
        npmPackage = "openclaw";
        entry = "openclaw.mjs";
        lockfileDir = ../npm-locks/openclaw;
        # Unused: overridden below. Keep a placeholder hash for the mkNpmCli interface.
        npmDepsHash = "sha256-t0pDKtzeSuA+Sg4M1wWW4PSaW/i9D31tVzZALrqPOGU=";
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
    in base.overrideAttrs (old: {
      npmDeps = openclawNpmDeps;
    });
}
