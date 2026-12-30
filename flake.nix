{
  description = "GRHSIM RTL simulator";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  };

  outputs = { self, nixpkgs, ... }:
    let
      systems = builtins.filter (nixpkgs.lib.hasSuffix "-linux") nixpkgs.lib.systems.flakeExposed;
      version = (builtins.fromTOML (builtins.readFile ./python-wheel/pyproject.toml)).project.version;
      perSystem = nixpkgs.lib.genAttrs systems (system:
        let
          pkgs = import nixpkgs { inherit system; };
          llvm = pkgs.llvmPackages;
          # BEGIN GENERATED SOURCES: scripts/update_nix.py
          wolvrix = pkgs.fetchFromGitHub {
            owner = "Wolf-Tungsten";
            repo = "wolvrix";
            rev = "0b160ee67f7e1222ddf886a6aff629b3e84b37ba";
            hash = "sha256-fuW7KkQUMINUv6nv16x0GYyKl/nCy2ZgarzHrRZO9G0=";
          };
          slang = pkgs.fetchFromGitHub {
            owner = "Wolf-Tungsten";
            repo = "slang";
            rev = "ffc99b4ada9698d8622265fa167cc7b2b8e213e8";
            hash = "sha256-CFjttrOS/IsPCYUgwjF6nec/XH0fm+7jtWfGhMGvBf8=";
          };
          libfst = pkgs.fetchFromGitHub {
            owner = "gtkwave";
            repo = "libfst";
            rev = "2188498e74e044f6e4371eee78051389f4bdd304";
            hash = "sha256-cylqEgs4KtYJvphR5lrjvOMWd8yIYEskfQZXLD5oVM4=";
          };
          fmt = pkgs.fetchFromGitHub {
            owner = "fmtlib";
            repo = "fmt";
            rev = "12.0.0";
            hash = "sha256-AZDmIeU1HbadC+K0TIAGogvVnxt0oE9U6ocpawIgl6g=";
          };
          mimalloc = pkgs.fetchFromGitHub {
            owner = "microsoft";
            repo = "mimalloc";
            rev = "v2.2.4";
            hash = "sha256-+8xZT+mVEqlqabQc+1buVH/X6FZxvCd0rWMyjPu9i4o=";
          };
          # END GENERATED SOURCES
          grhsim = (pkgs.python3Packages.buildPythonApplication.override { stdenv = llvm.stdenv; }) {
            pname = "grhsim";
            version = version;
            src = self;

            strictDeps = true;
            enableParallelBuilding = true;
            pyproject = true;
            dontUseCmakeConfigure = true;

            postUnpack = ''
              # Replace any local checkout with the pinned Nix sources.
              rm -rf "$sourceRoot/wolvrix"
              cp -r ${wolvrix} "$sourceRoot/wolvrix"
              chmod -R u+w "$sourceRoot/wolvrix"
              mkdir -p "$sourceRoot/wolvrix/external/"{slang,libfst}
              cp -r ${slang}/. "$sourceRoot/wolvrix/external/slang/"
              cp -r ${libfst}/. "$sourceRoot/wolvrix/external/libfst/"
              chmod -R u+w "$sourceRoot/wolvrix/external"
              sourceRoot="$sourceRoot/python-wheel"
            '';

            build-system = [ pkgs.python3Packages.scikit-build-core ];
            nativeBuildInputs = [
              pkgs.cmake
              pkgs.ninja
            ];
            buildInputs = [
              pkgs.zlib
            ];

            postPatch = ''
              # nixpkgs supplies higher version of scikit-build-core, use it rather than the pyproject pin.
              substituteInPlace pyproject.toml \
                --replace-fail 'scikit-build-core>=0.10,<0.12' 'scikit-build-core>=0.10'
            '';
            preBuild = ''
              export CMAKE_BUILD_PARALLEL_LEVEL="$NIX_BUILD_CORES"
            '';

            env.SKBUILD_MINIMUM_VERSION = "0.10";
            env.CMAKE_ARGS = pkgs.lib.concatStringsSep " " [
              "-DCMAKE_CXX_SCAN_FOR_MODULES=OFF"
              "-DGRHSIM_STATIC_LIBSTDCXX=OFF"
              "-DFETCHCONTENT_FULLY_DISCONNECTED=ON"
              "-DFETCHCONTENT_SOURCE_DIR_FMT=${fmt}"
              "-DFETCHCONTENT_SOURCE_DIR_MIMALLOC=${mimalloc}"
            ];

            pythonImportsCheck = [ "grhsim.wolvrix" ];
            postInstallCheck = ''
              "$out/bin/grhsim" --version
              "$out/bin/grhsim" --uvm --help > /dev/null
              "$out/bin/grhsim-coverage" --help > /dev/null
              test -f "$("$out/bin/grhsim" --skill-path)"
              make -C .. example example-debug \
                GRHSIM_BIN="$out/bin/grhsim" \
                GRHSIM_COVERAGE_BIN="$out/bin/grhsim-coverage" \
                EXAMPLE_DIR="$TMPDIR/example" DEBUG_DIR="$TMPDIR/debug"
            '';

            meta = {
              description = "High-performance mixed FIRRTL and SystemVerilog RTL simulator";
              homepage = "https://github.com/Wolf-Tungsten/grhsim";
              license = pkgs.lib.licenses.mit;
              platforms = pkgs.lib.platforms.linux;
              mainProgram = "grhsim";
            };
          };
        in
        {
          packages = {
            grhsim = grhsim;
            default = grhsim;
          };
          devShells.default = (pkgs.mkShell.override { stdenv = llvm.stdenv; }) {
            packages = [ grhsim pkgs.gnumake pkgs.zlib ];
            GRHSIM_BIN = "${grhsim}/bin/grhsim";
            GRHSIM_COVERAGE_BIN = "${grhsim}/bin/grhsim-coverage";
          };
          checks = {
            grhsim = grhsim;
          };
        }
      );
    in
    {
      packages = nixpkgs.lib.mapAttrs (_: v: v.packages) perSystem;
      devShells = nixpkgs.lib.mapAttrs (_: v: v.devShells) perSystem;
      checks = nixpkgs.lib.mapAttrs (_: v: v.checks) perSystem;
    };
}
