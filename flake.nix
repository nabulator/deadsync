{
  description = "DeadSync dev environment";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    crane.url = "github:ipetkov/crane";
    rust-overlay.url = "github:oxalica/rust-overlay";
    self.submodules = true;
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
      crane,
      rust-overlay,
    }:
    with flake-utils.lib;
    eachSystem allSystems (
      system:
      let
        pkgs = nixpkgs.legacyPackages.${system}.extend (import rust-overlay);
        rustToolchain = pkgs.rust-bin.nightly.latest.default;
        craneLib = (crane.mkLib pkgs).overrideToolchain rustToolchain;
        commonArgs = rec {
          src = ./.;
          strictDeps = true;

          nativeBuildInputs = with pkgs; [
            pkg-config
            makeWrapper
            llvmPackages.libclang
          ];
          buildInputs = with pkgs; [
            alsa-lib
            dbus
            pipewire
            libGL
            libxcursor
            libxi
            libxkbcommon
            udev
            vulkan-loader
            wayland
            xorg.libX11
            xorg.libxcb
          ];

          doCheck = false;

          LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath buildInputs;
          LIBCLANG_PATH = "${pkgs.llvmPackages.libclang.lib}/lib";
          VK_LAYER_PATH = "${pkgs.vulkan-validation-layers}/share/vulkan/explicit_layer.d";
        };
        # Dependencies are built in their own derivation so they stay cached
        # across source-only changes.
        cargoArtifacts = craneLib.buildDepsOnly commonArgs;
      in
      {
        packages = rec {
          deadsync = craneLib.buildPackage (
            commonArgs
            // {
              inherit cargoArtifacts;
              postInstall = ''
                ln -s ${./assets} "$out/bin/assets"

                # Nix loader cannot resolve libraries from ICD manifests in /usr/share
                VK_DRIVER_FILES=$(ls ${pkgs.mesa}/share/vulkan/icd.d/*.json | paste -sd:)

                wrapProgram \
                  "$out/bin/deadsync" \
                  --set LD_LIBRARY_PATH ${commonArgs.LD_LIBRARY_PATH} \
                  --set-default ALSA_PLUGIN_DIR "${pkgs.alsa-plugins}/lib/alsa-lib" \
                  --set VK_LAYER_PATH ${commonArgs.VK_LAYER_PATH} \
                  --set VK_DRIVER_FILES "$VK_DRIVER_FILES"
              '';
            }
          );
          default = deadsync;
        };

        apps = rec {
          deadsync = flake-utils.lib.mkApp {
            drv = self.packages.${system}.deadsync;
          };
          default = deadsync;
        };

        devShells.default =
          let
            inherit (self.packages.${system}) deadsync;
          in
          craneLib.devShell {
            inputsFrom = [ deadsync ];
            inherit (deadsync) LD_LIBRARY_PATH VK_LAYER_PATH;
          };

        formatter = pkgs.nixfmt;
      }
    );
}
