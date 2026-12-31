# Gemini CLI Package
#
# This package builds Gemini CLI from the upstream tagged source and lockfile,
# avoiding the incomplete single-file GitHub release asset.

{ lib
, buildNpmPackage
, fetchFromGitHub
, nodejs_22
, makeBinaryWrapper
, versionCheckHook
, binName ? "gemini"
, disableTelemetry ? false
, release ? lib.importJSON ./release.json
}:

let
  inherit (release) version srcHash npmDepsHash;

  src = fetchFromGitHub {
    owner = "google-gemini";
    repo = "gemini-cli";
    rev = "v${version}";
    hash = srcHash;
  };
in
buildNpmPackage {
  pname = "gemini-cli";
  inherit version src npmDepsHash;

  nodejs = nodejs_22;
  npmDepsFetcherVersion = 2;
  npmWorkspace = "packages/cli";
  npmInstallFlags = [ "--omit=optional" "--ignore-scripts" ];

  nativeBuildInputs = [ makeBinaryWrapper ];

  # Upstream takes an installation it does not recognize for a global npm one and
  # updates it with `npm install --global`, which would add a copy outside Nix.
  #
  # The manifest sync is guarded so it stays a no-op inside fetchNpmDeps, which
  # lacks node and only reads the unmodified lockfile (keeping npmDepsHash stable).
  postPatch = ''
    substituteInPlace packages/cli/src/utils/installationInfo.ts \
      --replace-fail "    // Check for npx/pnpx" "    if (realPath.startsWith('${builtins.storeDir}/')) {
          return {
            packageManager: PackageManager.UNKNOWN,
            isGlobal: true,
            updateMessage: 'Installed with Nix. Please update it with Nix.',
          };
        }

        // Check for npx/pnpx"

    if command -v node >/dev/null 2>&1; then
      node ${./scripts/sync-manifest-pins.cjs}
    fi
  '';

  preBuild = ''
    npm run generate
    npm run build --workspace=packages/core
    npm run build --workspace=packages/devtools
  '';

  postInstall = ''
    local pkgRoot="$out/lib/node_modules/@google/gemini-cli"
    local nm="$pkgRoot/node_modules"

    # Without the other workspaces, npm also removes what only they depend on.
    node -e '
      const manifest = JSON.parse(fs.readFileSync("package.json", "utf8"));
      manifest.workspaces = ["packages/cli", "packages/core", "packages/devtools"];
      fs.writeFileSync("package.json", JSON.stringify(manifest, null, 2));
    '
    npm prune --omit=dev --omit=optional --ignore-scripts --offline --no-audit --no-fund

    rm -rf "$nm"
    mkdir -p "$nm"
    cp -rL node_modules/. "$nm"/
    if [ -d packages/cli/node_modules ]; then
      cp -rL packages/cli/node_modules/. "$nm"/
    fi

    mkdir -p "$nm/@google"
    rm -rf "$nm/@google/gemini-cli"
    rm -rf "$nm/@google/gemini-cli-core"
    rm -rf "$nm/@google/gemini-cli-devtools"
    cp -rL packages/core "$nm/@google/gemini-cli-core"
    cp -rL packages/devtools "$nm/@google/gemini-cli-devtools"

    find "$nm" -type l -lname '*/packages/*' -delete
    if [ -d "$nm/.bin" ]; then
      find "$nm/.bin" -xtype l -delete
    fi

    rm -f $out/bin/gemini
    makeWrapper ${lib.getExe nodejs_22} $out/bin/${binName} \
      ${lib.optionalString disableTelemetry "--set GEMINI_TELEMETRY_ENABLED false"} \
      --add-flags "--no-warnings --enable-source-maps $pkgRoot/dist/index.js"
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];

  meta = with lib; {
    description = "Gemini CLI - Google AI agent in your terminal";
    homepage = "https://geminicli.com/";
    license = licenses.asl20;
    platforms = platforms.all;
    mainProgram = binName;
  };
}
