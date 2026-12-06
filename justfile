# Clean up stale dirs.
clean:
    nix run .#flutter-clean

# Run repo-wide code generators.
generate:
    nix run .#generate

# Regenerate app icons.
icons:
    nix run .#icons

# Run repo-wide test suite.
test:
    nix run .#test-server

# Launch the Android emulator. Run `android` for the app.
android-emulator:
    nix run .#android-emulator

# Run the flutter app on the Android emulator in debug mode.
# Start the emulator first with `android-emulator`.
android:
    cd flutter && nix run .#flutter-android -- run -d emulator
