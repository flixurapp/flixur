# main store definition
{
  title = "Flixur";
  short = {
    # <80 chars
    android = "Client for the flixur self-hosted media server";
    # <30 chars
    ios = "Self-hosted music client";
  };

  # <4000 chars
  full = ''
    we is the client for the thing
  '';

  # iOS only
  # <170 chars
  promo = "Catchy promo tagline or sum..";
  # <100 chars
  keywords = "music, selfhosted, streaming, media";

  # keyed by versionCode string, must match pubspec's code on release
  changelogs = {
    "1" = "Initial release.";
  };
}
