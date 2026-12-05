# Shared Android SDK composition for the whole flake.
#
# Two variants are composed from the same base options, so the (heavy)
# deployed SDK components (platforms, build-tools, NDK, ...) deduplicate in
# the nix store - only the emulator-specific components differ:
# - build: components required by the app's gradle build; consumed by the
#   release APK derivation (nix/flutter-android.pkg.nix). The gradle
#   dependency cache is pinned via a fixed-output hash there, so do NOT
#   change the build options casually.
# - dev: build + emulator + system image for local `flutter run` testing.
{
  androidenv,
}:
let
  # Android SDK components required by the app and its plugins:
  # - platforms 35+36: the app uses flutter.compileSdkVersion (36) and the
  #   jni/jni_flutter plugins pin compileSdk 35
  # - build-tools 35+36: AGP default
  # - NDK 28.2.13676358: flutter.ndkVersion (jni native build + lib stripping)
  # - cmake 3.22.1: jni plugin externalNativeBuild
  composeOptions = {
    platformVersions = [
      "35"
      "36"
    ];
    buildToolsVersions = [
      "35.0.0"
      "36.0.0"
    ];
    includeNDK = true;
    ndkVersion = "28.2.13676358";
    includeCmake = true;
    cmakeVersions = [ "3.22.1" ];
  };

  compose =
    extra:
    ((androidenv.override { licenseAccepted = true; }).composeAndroidPackages (composeOptions // extra))
    .androidsdk;
in
{
  build = compose { };

  dev = compose {
    includeEmulator = true;
    # newest emulator in nixpkgs-unstable's androidenv repo.json (only the
    # 37.x line is still listed upstream)
    emulatorVersion = "37.3.9";
    includeSystemImages = true;
    # google_apis: has Play services APIs, no Play Store lockdown (unlike
    # google_apis_playstore), x86_64: KVM-accelerated on the host.
    # NOTE: androidenv deploys one image per requested platform, so this also
    # pulls an (unused) API-36 image; the API-35 one is what the AVD uses.
    systemImageTypes = [ "google_apis" ];
    abiVersions = [ "x86_64" ];
  };
}
