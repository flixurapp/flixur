# Launcher for a local Android emulator, used for `flutter run` testing.
{
  writeShellApplication,
  android-sdk,
  jdk,
}:
let
  sdkRoot = "${android-sdk}/libexec/android-sdk";
  avdName = "flixur";
  # must match nix/android-sdk.nix dev system image
  systemImage = "system-images;android-35;google_apis;x86_64";
in
writeShellApplication {
  name = "android-emulator";

  text = ''
    export ANDROID_HOME="${sdkRoot}"
    export ANDROID_SDK_ROOT="$ANDROID_HOME"
    export JAVA_HOME="${jdk.home}"
    export ANDROID_AVD_HOME="''${ANDROID_AVD_HOME:-$HOME/.android/avd}"
    for dir in "$ANDROID_HOME"/cmdline-tools/*/bin; do
      export PATH="$dir:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
    done

    if [ ! -e "$ANDROID_AVD_HOME/${avdName}.avd" ] && [ ! -e "$ANDROID_AVD_HOME/${avdName}.ini" ]; then
      echo "Creating AVD '${avdName}' (${systemImage})..."
      mkdir --parents "$ANDROID_AVD_HOME"
      # 'no' answers the custom hardware profile prompt
      echo no | avdmanager create avd --name ${avdName} --device pixel_5 --package "${systemImage}"
      # enable the physical keyboard
      sed --in-place 's/^hw\.keyboard=no$/hw.keyboard=yes/' "$ANDROID_AVD_HOME/${avdName}.avd/config.ini"
    fi

    echo "Booting emulator '${avdName}' (adb: adb devices)..."
    exec emulator -avd ${avdName} -gpu host -no-boot-anim "$@"
  '';
}
