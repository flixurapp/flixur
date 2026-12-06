# Generates store listing metadata from the nix locale files.
{
  pkgs,
  lib,
}:
let
  # load all locales
  locales = builtins.listToAttrs (
    map (file: {
      name = lib.removeSuffix ".nix" file;
      value = import ./locales/${file};
    }) (lib.filter (file: lib.hasSuffix ".nix" file) (builtins.attrNames (builtins.readDir ./locales)))
  );

  shared = import ./config.nix;
in
let
  length = builtins.stringLength;

  # validate a field against a store's character limit and return it
  check =
    label: limit: text:
    assert lib.assertMsg (lib.isString text) "fastlane: ${label} must be a string";
    assert lib.assertMsg (
      length text <= limit
    ) "fastlane: ${label} is ${toString (length text)} chars, limit is ${toString limit}";
    text;

  # `short` may be one string for all stores or separated
  shortOf =
    store: short:
    if lib.isAttrs short then short.${store} or (throw "fastlane: short.${store} missing") else short;

  localeFiles =
    locale:
    let
      l = locales.${locale};
      title = check "${locale} title" 50 l.title;
      aShort = check "${locale} android short description" 80 (shortOf "android" l.short);
      iShort = check "${locale} iOS subtitle" 30 (shortOf "ios" l.short);
      iName = check "${locale} iOS name" 30 l.title;
      full = check "${locale} full description" 4000 l.full;
      promo = l.promo or null;
      keywords = l.keywords or null;
      changelogs = l.changelogs or { };

      codes = lib.sort (a: b: a > b) (map lib.toInt (lib.attrNames changelogs));
      latestCode = lib.head codes;

      optional =
        name: limit: value:
        lib.optional (value != null) {
          path = "metadata/${locale}/${name}";
          content = check "${locale} ${name}" limit value + "\n";
        };

      url =
        name: value:
        lib.optional (value != null && value != "") {
          path = "metadata/${locale}/${name}";
          content = value + "\n";
        };
    in
    [
      # F-Droid
      {
        path = "metadata/android/${locale}/title.txt";
        content = title + "\n";
      }
      {
        path = "metadata/android/${locale}/short_description.txt";
        content = aShort + "\n";
      }
      {
        path = "metadata/android/${locale}/full_description.txt";
        content = full + "\n";
      }
    ]
    ++ lib.mapAttrsToList (code: text: {
      path = "metadata/android/${locale}/changelogs/${toString (lib.toInt code)}.txt";
      content = check "${locale} changelog ${code}" 500 text + "\n";
    }) changelogs
    # App Store
    ++ [
      {
        path = "metadata/${locale}/name.txt";
        content = iName + "\n";
      }
      {
        path = "metadata/${locale}/subtitle.txt";
        content = iShort + "\n";
      }
      {
        path = "metadata/${locale}/description.txt";
        content = full + "\n";
      }
    ]
    ++ lib.optionals (changelogs != { }) [
      {
        path = "metadata/${locale}/release_notes.txt";
        content = changelogs.${toString latestCode} + "\n";
      }
    ]
    ++ optional "promotional_text.txt" 170 promo
    ++ optional "keywords.txt" 100 keywords
    ++ url "privacy_url.txt" (shared.urls.privacy or null)
    ++ url "support_url.txt" (shared.urls.support or null)
    ++ url "marketing_url.txt" (shared.urls.marketing or null);
in
assert lib.assertMsg (locales ? "en-US") "fastlane: en-US locale is required";
pkgs.symlinkJoin {
  name = "fastlane-metadata";
  paths = map ({ path, content }: pkgs.writeTextDir path content) (
    lib.concatMap localeFiles (lib.attrNames locales)
  );
}
