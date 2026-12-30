{
  description = "Nix package for Gemini CLI - Google AI agent in your terminal";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    let
      inherit (nixpkgs) lib;
      # Every package installs the same lib/node_modules paths, so in a shared
      # profile the stable one takes precedence, then the preview.
      testPackage = final: channel: priority:
        lib.setPrio priority (final.callPackage ./package.nix {
          binName = "gemini-${channel}";
          release = lib.importJSON (./. + "/${channel}.json");
        });
      overlay = final: prev: {
        gemini-cli = final.callPackage ./package.nix { };
        gemini-cli-preview = testPackage final "preview" 10;
        gemini-cli-nightly = testPackage final "nightly" 11;
      };
    in
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ overlay ];
        };
      in
      {
        packages = {
          default = pkgs.gemini-cli;
          gemini-cli = pkgs.gemini-cli;
          gemini-cli-preview = pkgs.gemini-cli-preview;
          gemini-cli-nightly = pkgs.gemini-cli-nightly;
        };

        apps = {
          default = {
            type = "app";
            program = "${pkgs.gemini-cli}/bin/gemini";
          };
          gemini-cli = {
            type = "app";
            program = "${pkgs.gemini-cli}/bin/gemini";
          };
          gemini-cli-preview = {
            type = "app";
            program = "${pkgs.gemini-cli-preview}/bin/gemini-preview";
          };
          gemini-cli-nightly = {
            type = "app";
            program = "${pkgs.gemini-cli-nightly}/bin/gemini-nightly";
          };
        };

        # The test builds are left out, so that a broken one does not fail the check.
        checks.gemini-cli = pkgs.gemini-cli;

        devShells.default = pkgs.mkShell {
          buildInputs = with pkgs; [
            nixpkgs-fmt
            nix-prefetch-git
            cachix
            jq
          ];
        };
      }) // {
        overlays.default = overlay;
      };
}
