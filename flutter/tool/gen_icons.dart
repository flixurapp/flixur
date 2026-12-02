import "dart:io";

// Collects the iconify icon names referenced by the app into
// lib/gen/icons.g.dart.
//
// Only includes bare `Iconify("..."` icons,
// dynamic ones aren't matched and can be put in comments near code.

void main() {
  final libDir = Directory("lib");
  if (!libDir.existsSync()) {
    stderr.writeln("error: must run from the flutter/ directory");
    exit(1);
  }

  final defaultSet = _readDefaultSet();
  if (defaultSet == null) {
    stderr.writeln(
      "error: failed to read `_defaultSet` from lib/ui/icons.dart",
    );
    exit(1);
  }

  final names = _scanIcons(libDir, defaultSet).toList()..sort();
  _write(names);
}

String? _readDefaultSet() {
  final file = File("lib/ui/icons.dart");
  if (!file.existsSync()) return null;
  return RegExp('const _defaultSet = "([a-z0-9_-]+)";')
      .firstMatch(file.readAsStringSync())
      ?.group(1);
}

Set<String> _scanIcons(Directory libDir, String defaultSet) {
  final callMatcher = RegExp("\\bIconify\\(\\s*([\"'])([^\"']+?)\\1");

  final icons = <String>{};
  for (final file in libDir.listSync(recursive: true, followLinks: false)) {
    if (file is! File || !file.path.endsWith(".dart")) continue;
    if (file.path.startsWith("lib/gen/")) continue;
    for (final match in callMatcher.allMatches(file.readAsStringSync())) {
      icons.add(match.group(2)!);
    }
  }
  return icons;
}

void _write(List<String> names) {
  final content = StringBuffer()
    ..writeln("// Generated file. Do not edit.")
    ..writeln("// coverage:ignore-file")
    ..writeln("// ignore_for_file: type=lint")
    ..writeln("//")
    ..writeln("// Prewarm list of all statically-referenced iconify icons.")
    ..writeln()
    ..writeln("const kIconsToWarm = [")
    ..writeln(names.map((name) => '''  "$name",''').join("\n"))
    ..writeln("];");

  final outFile = File("lib/gen/icons.g.dart");
  final text = content.toString();
  final changed = !outFile.existsSync() || outFile.readAsStringSync() != text;
  outFile.writeAsStringSync(text);
  stdout.writeln(
    "${outFile.path}: ${changed ? "wrote" : "unchanged"} "
    "(${names.length} icons)",
  );
}
