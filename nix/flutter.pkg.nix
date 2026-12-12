{
  flutter,
  lib,
  pkgConfigShim,

  targetFlutterPlatform ? "linux",
}:
flutter.buildFlutterApplication {
  pname = "flixur-flutter";
  version = "0.0.0+1";
  inherit targetFlutterPlatform;
  src = ../flutter;
  pubspecLock = lib.importJSON ../flutter/pubspec.lock.json;
  # hashes for git-sourced pub dependencies (see pubspec.lock.json)
  gitHashes.adaptive_palette = "sha256-j9sVrgw8/UvW7oIJ/lNuzPCZjoiTVWovvI7Rq26RYG8=";
  nativeBuildInputs = [ pkgConfigShim ];
}
