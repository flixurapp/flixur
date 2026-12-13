{
  description = "flixur project";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    go-overlay = {
      url = "github:purpleclay/go-overlay";
      inputs.flake-utils.follows = "flake-utils";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      flake-utils,
      go-overlay,
      nixpkgs,
      nixpkgs-unstable,
      treefmt-nix,
      ...
    }:
    (flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ go-overlay.overlays.default ];
          config.allowUnfree = true;
        };
        pkgs-unstable = import nixpkgs-unstable {
          inherit system;
          overlays = [ go-overlay.overlays.default ];
          config.allowUnfree = true;
        };
        lib = nixpkgs.lib;

        # shim that includes all pkg-config assets required for the linux build to work properly
        # this is due to the native libs required by window_manager and secure storage
        pkgConfigStart = with pkgs-unstable; [
          atk
          cairo
          gdk-pixbuf
          glib
          gtk3
          harfbuzz
          libepoxy
          libxext # Xge.h needed by libxi's XInput2.h
          libxi
          pango
          libx11
          libsysprof-capture
          libsecret # required by flutter_secure_storage
        ];
        devOf = pkg: if pkg ? dev then pkg.dev else pkg;
        depsOf =
          pkg: lib.filter lib.isDerivation ((pkg.buildInputs or [ ]) ++ (pkg.propagatedBuildInputs or [ ]));
        pkgConfigClosure = map devOf (
          map (e: e.val) (
            lib.genericClosure {
              startSet = map (pkg: {
                key = pkg.outPath;
                val = pkg;
              }) pkgConfigStart;
              operator =
                { val, ... }:
                map (pkg: {
                  key = pkg.outPath;
                  val = pkg;
                }) (depsOf val);
            }
          )
        );
        pkgConfigSearchDirs = lib.concatMap (dev: [
          "${dev}/lib/pkgconfig"
          "${dev}/share/pkgconfig"
        ]) pkgConfigClosure;
        pkgConfigCflags = lib.concatMapStringsSep " " (dev: "-isystem ${dev}/include") pkgConfigClosure;
        pkgConfigLdflags = lib.concatMapStringsSep " " (
          dev: "-L${lib.getLib dev}/lib -rpath ${lib.getLib dev}/lib"
        ) pkgConfigClosure;

        pkgConfigShim =
          pkgs.runCommand "pkg-config-with-search-path"
            {
              nativeBuildInputs = [ pkgs.makeWrapper ];
            }
            ''
              mkdir --parents "$out/bin"
              makeWrapper ${lib.getExe pkgs.pkg-config} "$out/bin/pkg-config" \
                --prefix PKG_CONFIG_PATH : ${lib.concatStringsSep ":" pkgConfigSearchDirs}
            '';

        treefmtEval = treefmt-nix.lib.evalModule pkgs {
          imports = [ ./treefmt.nix ];
          # use the new dart version that the rest of the repo uses
          settings.formatter.dart-format.command = "${pkgs.flutter.dart}/bin/dart";
        };

        flixur-flutter-linux = pkgs.callPackage ./nix/flutter.pkg.nix {
          inherit pkgConfigShim;
        };
        flixur-flutter-web = pkgs.callPackage ./nix/flutter.pkg.nix {
          inherit pkgConfigShim;
          targetFlutterPlatform = "web";
        };
        flixur-flutter-android = pkgs.callPackage ./nix/flutter-android.pkg.nix {
          inherit android-sdk;
          jdk = pkgs.jdk17_headless;
        };
        flixur-server = pkgs.callPackage ./nix/server.pkg.nix { frontendDir = flixur-flutter-web; };

        # shared android sdk
        android-sdk = pkgs.callPackage ./nix/android-sdk.nix { };
        android-emulator = pkgs.callPackage ./nix/android-emulator.nix {
          android-sdk = android-sdk.dev;
          jdk = pkgs.jdk17_headless;
        };

        # util to cd to root
        setup = ''
          set -euo pipefail
          cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
        '';

        mkFlutterWrapped =
          {
            android ? false,
          }:
          let
            androidExports = lib.optionals android [
              ''export ANDROID_HOME="${android-sdk.dev}/libexec/android-sdk"''
              ''export ANDROID_SDK_ROOT="$ANDROID_HOME"''
              ''export JAVA_HOME="${pkgs.jdk17_headless.home}"''
              ''for dir in "$ANDROID_HOME"/cmdline-tools/*/bin; do''
              ''export PATH="$dir:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"''
              "done"
            ];
          in
          pkgs.writeShellApplication {
            name = "flutter";
            # shim must stay first
            runtimeInputs = [
              pkgConfigShim
              pkgs.flutter
            ];
            text = ''
              # export flags required by pkg-config
              export NIX_CFLAGS_COMPILE="${pkgConfigCflags} ''${NIX_CFLAGS_COMPILE:-}"
              export NIX_CFLAGS_COMPILE_x86_64_unknown_linux_gnu="$NIX_CFLAGS_COMPILE"
              export NIX_LDFLAGS="${pkgConfigLdflags} ''${NIX_LDFLAGS:-}"
              export NIX_LDFLAGS_x86_64_unknown_linux_gnu="$NIX_LDFLAGS"

              # android dev targets (flutter run -d android)
              ${lib.concatStringsSep "\n" androidExports}

              exec flutter "$@"
            '';
          };

        commands = {
          # android emulator for local flutter testing
          android-emulator = android-emulator;
          # generators
          govendor = pkgs.writeShellApplication {
            name = "govendor";
            text = "${go-overlay.packages.${system}.govendor}/bin/govendor";
          };
          openapi =
            let
              openapi-port = "18787";
              openapi-addr = "http://127.0.0.1:${openapi-port}/api/openapi.json";
              openapi-out = "flutter/openapi/";
              openapi-cache = ".openapi-spec.cache";
              # re-applied after generation, which wipes the output dir
              analysisOptions = pkgs.writeText "openapi-analysis_options.yaml" ''
                analyzer:
                  language:
                    strict-inference: true
                    strict-raw-types: true
                    strict-casts: false
                  exclude:
                    - test/*.dart
                    - lib/**
                  errors:
                    deprecated_member_use_from_same_package: ignore
              '';
            in
            pkgs.writeShellApplication {
              name = "openapi";
              runtimeInputs = with pkgs; [
                coreutils
                curl
                diffutils
                killport
                # 26.11 froze at 7.22.0; keep the newer unstable generator
                pkgs-unstable.openapi-generator-cli
                pkgs.flutter
              ];
              text = ''
                ${setup}
                repo_root="$(pwd)"

                killport ${openapi-port} || true
                export FLIXUR_DEVELOPMENT_RUN_AS_GENERATOR=true
                export FLIXUR_PORT=${openapi-port}
                go run ./server &
                server_pid=$!
                # move the dart-tool dir back
                trap 'kill "$server_pid" >/dev/null 2>&1 || true; if [ -n "''${dart_tool_tmp:-}" ] && [ -d "$dart_tool_tmp/.dart_tool" ]; then mv "$dart_tool_tmp/.dart_tool" ${openapi-out} 2>/dev/null || true; fi' EXIT

                spec_tmp="$(mktemp)"
                for _ in $(seq 1 120); do
                  if curl -fsS "${openapi-addr}" > "$spec_tmp"; then
                    break
                  fi
                  echo "Waiting..."
                  sleep 1
                done

                if ! curl -fsS "${openapi-addr}" > "$spec_tmp"; then
                  echo "Server did not become ready on :${openapi-port}" >&2
                  echo "Check /tmp/flixur-openapi-server.log for details" >&2
                  exit 1
                fi

                if cmp -s "$spec_tmp" ${openapi-cache}; then
                  echo "OpenAPI unchanged, skipping client regeneration"
                  killport ${openapi-port} || true
                  exit 0
                fi

                export DART_POST_PROCESS_FILE="${pkgs.flutter.dart}/bin/dart format"

                # keep dart-tool dir
                dart_tool_tmp="$(mktemp -d)"
                mv ${openapi-out}/.dart_tool "$dart_tool_tmp" 2>/dev/null || true

                rm -rf ${openapi-out}

                openapi-generator-cli generate \
                  -i ${openapi-addr} \
                  -g dart-dio \
                  -o ${openapi-out} \
                  --enable-post-process-file

                cp ${analysisOptions} ${openapi-out}/analysis_options.yaml

                # restore dart-tool dir
                mv "$dart_tool_tmp/.dart_tool" ${openapi-out}
                rm -rf "$dart_tool_tmp"

                killport ${openapi-port} || true

                cd ${openapi-out}
                dart run build_runner build

                # only record the cache after everything succeeded
                cp "$spec_tmp" "$repo_root/${openapi-cache}"
              '';
            };
          proto =
            let
              proto-in = "./proto";
              proto-out = "./pluginkit/proto";

              # Convert camelCase to SCREAMING_SNAKE_CASE
              screamingSnake =
                let
                  go =
                    s: acc:
                    let
                      m = builtins.match "([a-z0-9]*)([A-Z])(.*)" s;
                    in
                    if m == null then
                      acc + s
                    else
                      go (builtins.elemAt m 2) (acc + (builtins.elemAt m 0) + "_" + (builtins.elemAt m 1));
                in
                s: lib.removePrefix "_" (lib.toUpper (go s ""));

              # Enums whose generated Go values double the enum name
              # `Feature_FEATURE_MUSIC_METADATA` => `Feature_MUSIC_METADATA`.
              enumNames = [
                "Feature"
                "Kind"
                "AlbumType"
                "TrackExplicitness"
              ];
              dedupeEnums = lib.concatMapStrings (
                enumName:
                let
                  prefix = screamingSnake enumName;
                in
                "-e \"s/${enumName}_${prefix}_/${enumName}_/g\" "
              ) enumNames;
            in
            pkgs.writeShellApplication {
              name = "proto";
              runtimeInputs = with pkgs; [
                gnused
                protobuf
                protoc-gen-go
                protoc-gen-go-grpc
              ];
              text = ''
                ${setup}

                protoc -I=${proto-in} \
                  --go_out=${proto-out} --go_opt=paths=source_relative \
                  --go-grpc_out=${proto-out} --go-grpc_opt=paths=source_relative \
                  ${proto-in}/*.proto
                # remove the omitempty flag from json that isnt "optional" (with *)
                sed -i '/\*.*omitempty/!s/,omitempty//' ${proto-out}/*.pb.go
                # dedupe enum value prefixes
                sed -i ${dedupeEnums}${proto-out}/*.pb.go

                cd pluginkit
                go generate ./...
              '';
            };
          #TODO: eventually fix this and publish a js package?
          tygo = pkgs.writeShellApplication {
            name = "tygo";
            runtimeInputs = with pkgs; [ tygo ];
            text = ''
              ${setup}
              tygo generate
            '';
          };
          generate = pkgs.writeShellApplication {
            name = "generate";
            runtimeInputs = [
              pkgConfigShim
              pkgs.clang
              pkgs.lndir
              pkgs.ent-go
              pkgs.go
              pkgs.yq
              commands.govendor
              commands.proto
              commands.tygo
              commands.openapi
              commands.flutter-wrapped
              pkgs.flutter.dart
            ];
            text = ''
              ${setup}

              go generate ./server/...

              proto
              #tygo
              openapi
              govendor

              # flutter stuff
              cd flutter

              # sync hardcoded sdk version
              sed -i 's/^FLUTTER_VERSION=.*/FLUTTER_VERSION="${pkgs.flutter.version}"/' ios/ci_scripts/ci_post_clone.sh

              flutter pub get

              # run custom dart tools
              dart tool/gen_icons.dart

              # slang maps config is derived from the (map) markers in the base locale
              maps="$(yq -c '[paths(type == "object" and length > 0) | select(.[0] | type == "string") | select(.[-1] | test("\\(map[,)]")) | join(".") | sub("\\(.*$"; "")] | unique' assets/translations/en.yaml)"
              # shellcheck disable=SC2016 # yq filter intentionally single-quoted, "$default" is for yq
              yq -yi --argjson maps "$maps" '.targets["$default"].builders.slang_build_runner.options.maps = $maps' build.yaml

              # idk bro flutter hates nix

              # dart has to be laid out like flutter's SDK for dart:ui resolution
              # during codegen: build_runner looks for pkg/sky_engine next to the
              # running dart sdk, and the dart binaries must be real files, not
              # symlinks, or that sdk path resolves away via /proc/self/exe
              # (nix'd dart binaries are symlinks). dartaotruntime matters since
              # build_runner 2.16 runs builders in an AOT child process: with a
              # symlinked runtime the child resolves to the unwrapped store
              # flutter, whose ../pkg/sky_engine does not exist, so the analyzer
              # sdk summary is built without the flutter embedder and codegen
              # emits InvalidType for dart:ui types (Color, Brightness, ...)
              mirror=".dart_tool/codegen-dart"
              flutter_sdk="${pkgs.flutter}"
              rm -rf "$mirror"
              mkdir -p "$mirror/bin/cache/pkg" "$mirror/bin/cache/dart-sdk"
              ln -sfn "$flutter_sdk/bin/cache/pkg/sky_engine" "$mirror/bin/cache/pkg/sky_engine"
              lndir -silent "$flutter_sdk/bin/cache/dart-sdk" "$mirror/bin/cache/dart-sdk"
              for bin in dart dartaotruntime; do
                rm "$mirror/bin/cache/dart-sdk/bin/$bin"
                cp -L "$flutter_sdk/bin/cache/dart-sdk/bin/$bin" "$mirror/bin/cache/dart-sdk/bin/$bin"
              done
              # the env flutter's build wrapper provides (pkg-config paths, wayland
              # headers for the native build hooks)
              export NIX_CFLAGS_COMPILE="${pkgConfigCflags}"
              export NIX_LDFLAGS="${pkgConfigLdflags}"
              # run build_runner's bin directly instead of `dart run`:
              # dart run attempts an implicit `dart pub get`, which cannot
              # resolve the flutter sdk deps under plain dart and silently
              # skips codegen (exit 0)
              build_runner_uri="$(yq -r '.packages[] | select(.name == "build_runner") | .rootUri' .dart_tool/package_config.json)"
              build_runner_bin="''${build_runner_uri#file://}/bin/build_runner.dart"
              if [ ! -f "$build_runner_bin" ]; then
                echo "build_runner not found at $build_runner_bin - did 'flutter pub get' run?" >&2
                exit 1
              fi
              # the analyzer sdk summary cache (.dart_tool/build_resolvers) is
              # keyed on dart version + pub package paths, but NOT on the sdk
              # layout: a summary created outside this mirror (e.g. a bare
              # `dart run build_runner`, no pkg/sky_engine next to the sdk)
              # lacks dart:ui and poisons codegen with InvalidType types.
              # always regenerate it under the mirror.
              rm -rf .dart_tool/build_resolvers
              # slang writes its outputs (strings.g.dart et al) via a
              # post-process builder with dynamically declared paths; when the
              # build cache is fresh (e.g. after `just clean`) those files
              # still exist on disk and the builder fails with
              # "Asset already exists". only safe to delete when the cache is
              # gone, since an incremental run no-ops instead of rewriting.
              if [ ! -f .dart_tool/build/asset_graph.json ]; then
                rm -f lib/gen/strings.g.dart lib/gen/strings_en.g.dart
              fi
              FLUTTER_ROOT="$flutter_sdk" "$mirror/bin/cache/dart-sdk/bin/dart" --packages=.dart_tool/package_config.json "$build_runner_bin" build

              # we also need to generate the JSON file for the pubspec
              yq . pubspec.lock > pubspec.lock.json
            '';
          };
          # regenerate app icons
          icons = pkgs.writeShellApplication {
            name = "icons";
            runtimeInputs = with pkgs; [
              resvg
              imagemagick
              yq
              commands.flutter-wrapped
              pkgs.flutter.dart
            ];
            text =
              let
                bg = "#21252D";
              in
              ''
                ${setup}

                # render logo.svg variants for icons_launcher
                tmp="$(mktemp -d)"
                trap 'rm -rf "$tmp"' EXIT
                out=flutter/tool/icons
                mkdir -p "$out"

                resvg --width 1024 --height 1024 logo.svg "$tmp/logo.png"
                # trim to the glyph so compositions handle their own padding
                magick "$tmp/logo.png" -trim +repage "$tmp/glyph.png"
                # white glyph for the android themed / ios tinted icons
                magick "$tmp/glyph.png" -fill white -colorize 100 "$tmp/glyph-white.png"

                # 55% for glyph diagonal fits the adaptive icon's 66% safe-zone
                magick -size 1024x1024 xc:none \( "$tmp/glyph.png" -resize 560x560 \) -gravity center -composite -depth 8 "$out/icon-foreground.png"
                magick -size 1024x1024 xc:none \( "$tmp/glyph-white.png" -resize 560x560 \) -gravity center -composite -depth 8 "$out/icon-monochrome.png"

                # 75% for full-canvas icons (web manifest, android legacy, ios, windows, etc)
                magick -size 1024x1024 xc:none \( "$tmp/glyph.png" -resize 768x768 \) -gravity center -composite -depth 8 "$out/icon.png"
                magick -size 1024x1024 xc:none \( "$tmp/glyph-white.png" -resize 768x768 \) -gravity center -composite -depth 8 "$out/icon-tinted.png"
                magick -size 1024x1024 xc:'${bg}' \( "$tmp/glyph.png" -resize 768x768 \) -gravity center -composite -depth 8 "$out/icon-bg.png"

                # macos rounded rect
                magick -size 1024x1024 xc:none -fill '${bg}' -draw "roundrectangle 100,100 923,923 185,185" \( "$tmp/glyph.png" -resize 660x660 \) -gravity center -composite -depth 8 "$out/icon-macos.png"

                # smaller icon for the linux gtk window
                magick -size 512x512 xc:none \( "$tmp/glyph.png" -resize 410x410 \) -gravity center -composite -depth 8 flutter/assets/icon.png

                # ios universal icon
                cp "$out/icon-bg.png" flutter/ios/Runner/Assets.xcassets/AppIcon.appiconset/1024.png
                # ios dark variant
                cp "$out/icon.png" flutter/ios/Runner/Assets.xcassets/AppIcon.appiconset/1024-dark.png

                cd flutter
                flutter pub get
                # run the bin directly like build_runner in `generate`
                icons_launcher_uri="$(yq -r '.packages[] | select(.name == "icons_launcher") | .rootUri' .dart_tool/package_config.json)"
                dart --packages=.dart_tool/package_config.json "''${icons_launcher_uri#file://}/bin/create.dart"
              '';
          };
          # apply dart fixes
          dart-fix = pkgs.writeShellApplication {
            name = "dart-fix";
            runtimeInputs = [
              commands.flutter-wrapped
              pkgs.flutter.dart
            ];
            text = ''
              ${setup}
              cd flutter
              flutter pub get
              dart fix --apply
            '';
          };
          # apply go fixes
          go-fix = pkgs.writeShellApplication {
            name = "go-fix";
            runtimeInputs = [
              pkgs.go
              pkgs.stdenv.cc
            ];
            text = ''
              ${setup}
              for mod in server pluginkit plugin-example; do
                cd "$mod"
                # shellcheck disable=SC2046 # arguments are packages, splitting is intended
                go fix $(go list ./... | grep -v '/ent')
                cd ..
              done
            '';
          };
          flutter-wrapped = mkFlutterWrapped { };
          flutter-android = mkFlutterWrapped { android = true; };
          test-pluginkit = pkgs.writeShellApplication {
            name = "test-pluginkit";
            runtimeInputs = [
              pkgs.go
              pkgs.stdenv.cc
            ];
            text = ''
              ${setup}
              cd pluginkit
              go test -coverprofile=coverage.out -coverpkg="$(go list ./... | grep -v '/ent' | tr '\n' ',' | sed 's/,$//')" ./...
              go tool cover -html=coverage.out # open coverage HTML
            '';
          };
          test-server = pkgs.writeShellApplication {
            name = "test-server";
            runtimeInputs = [
              pkgs.go
              pkgs.stdenv.cc
            ];
            text = ''
              ${setup}
              cd server
              go test -coverprofile=coverage.out -coverpkg="$(go list ./... | grep -v '/ent' | tr '\n' ',' | sed 's/,$//')" ./...
              go tool cover -html=coverage.out # open coverage HTML
            '';
          };
          # clean up stale flutter caches
          flutter-clean = pkgs.writeShellApplication {
            name = "flutter-clean";
            runtimeInputs = [
              commands.flutter-wrapped
              pkgs.coreutils
            ];
            text = ''
              ${setup}
              cd flutter
              flutter clean
              # the openapi client is its own package
              cd openapi
              flutter clean
            '';
          };

          # regenerate store listing text
          fastlane-gen = pkgs.writeShellApplication {
            name = "fastlane-gen";
            runtimeInputs = with pkgs; [
              coreutils
              nix
            ];
            text = ''
              tmp="$(mktemp -d)"
              trap 'rm -rf "$tmp"' EXIT

              nix build .#fastlane-metadata --no-link --out-link "$tmp/out"

              rm -rf fastlane/metadata
              mkdir -p fastlane
              cp -rL --no-preserve=mode "$tmp/out/." fastlane/
            '';
          };

          # fastlane wrapper
          fastlane = pkgs.writeShellApplication {
            name = "fastlane";
            runtimeInputs = [ pkgs.fastlane ];
            text = ''
              export FASTLANE_SKIP_UPDATE_CHECK=1
              export FASTLANE_OPT_OUT_USAGE=1
              exec fastlane "$@"
            '';
          };
        };

      in
      {
        packages = {
          inherit
            flixur-server
            flixur-flutter-linux
            flixur-flutter-web
            flixur-flutter-android
            android-emulator
            ;
          fastlane-metadata = pkgs.callPackage ./fastlane/gen.nix { };
          inherit (commands) flutter-android;
          default = flixur-server;
        };

        apps = (builtins.mapAttrs (_: drv: flake-utils.lib.mkApp { inherit drv; }) commands) // {
          default = flake-utils.lib.mkApp { drv = flixur-server; };
        };

        devShells.default = pkgs.mkShell {
          buildInputs = [
            commands.flutter-wrapped
            pkgs.flutter.dart
            commands.fastlane
          ];
        };

        formatter = treefmtEval.config.build.wrapper;
        checks.format = treefmtEval.config.build.check self;
      }
    ))
    // {
      # NixOS module for the server
      nixosModules.default = import ./nix/module.nix { flake = self; };
    };
}
