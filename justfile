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

# Regenerate store-listing text files from fastlane/locales/*.nix.
fastlane-gen:
    nix run .#fastlane-gen

# Used to push store listing metadata to App Store Connect.
# Defaults to `upload` when no lane is given.
fastlane *args:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -n "{{ args }}" ]; then
        set -- {{ args }}
    else
        set -- upload
    fi
    if [ -n "${ASC_KEY_ID:-}" ]; then
        exec nix run .#fastlane -- "$@"
    elif command -v op >/dev/null 2>&1 && [ -f .env ]; then
        exec op run --env-file=.env -- nix run .#fastlane -- "$@"
    else
        echo "error: no ASC credentials" >&2
        exit 1
    fi
