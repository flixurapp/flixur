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
  nativeBuildInputs = [ pkgConfigShim ];
}
