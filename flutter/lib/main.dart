import "dart:io";

import "package:flixur/api.dart";
import "package:flixur/hive/hive_adapters.dart";
import "package:flixur/router.dart";
import "package:flixur/server.dart";
import "package:flixur/settings.dart";
import "package:flixur/storage.dart";
import "package:flixur/titlebar.dart";
import "package:flixur/ui/icons.dart";
import "package:flixur/ui/main_nav/common.dart";
import "package:flixur/ui/main_nav/top.dart";
import "package:flixur/ui/scrollbar.dart";
import "package:flixur/utils.dart";
import "package:flutter_single_instance/flutter_single_instance.dart";
import "package:flutter_web_plugins/url_strategy.dart";
import "package:fuse_dart/fuse_dart.dart";
import "package:material_ui/material_ui.dart";
import "package:window_manager/window_manager.dart";

void main() async {
  // enable path URLs
  usePathUrlStrategy();
  // ensure flutter bindings are initialized
  WidgetsFlutterBinding.ensureInitialized();

  // enable single instance in debug mode
  FlutterSingleInstance.debugMode = false;
  // if another instance is already running, focus it and exit
  if (!await FlutterSingleInstance().isFirstInstance()) {
    final err = await FlutterSingleInstance().focus();
    if (err != null) {
      stderr.writeln("failed to focus running instance: $err");
    }
    exit(0);
  }

  // configure fuse
  Fuse.config
    ..ignoreDiacritics = true
    ..ignoreLocation = true;

  // ! A LOT OF THIS HAS TO BE INITIALIZED IN ORDER SO LOOK BEFORE REORDERING

  try {
    // setup translations
    await LocaleSettings.useDeviceLocale();

    // get package info
    await AppInfo.init();

    // init hive and open boxes
    await Storage.init();
    await initIconify();
    registerHiveAdapters();

    // init API client
    Api.init();

    // init server state manager
    await ServerState.init();

    // init settings manager
    await Settings.init();

    // init title bar
    await TitlebarManager.init();

    // surface all startup errors
    // ignore: avoid_catches_without_on_clauses
  } catch (e) {
    await fatalError("Failed to initialize: $e");
  }

  runApp(TranslationProvider(child: const MainApp()));
}

class const MainApp({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      theme: AppTheme.dark.theme,
      routerConfig: router,
      // new things should go in WindowFrame, trying to keep this slim
      builder: (context, page) =>
          WindowFrame(page: page ?? const Text("Uhm~ 4-oh-4...")),
    );
  }
}

/// Window titlebar / buttons wrapping the entire app.
class const WindowFrame({required final Widget page, super.key})
    extends StatefulWidget {
  @override
  State<WindowFrame> createState() => _WindowFrameState();
}

/// Wrapper to add a stateful overlay to the root of the app.
class _WindowFrameState extends State<WindowFrame> {
  OverlayEntry? _entry;

  OverlayEntry get _overlayEntry {
    var entry = _entry;
    if (entry == null || !entry.mounted) {
      entry = _entry = OverlayEntry(builder: (context) => _content);
    }
    return entry;
  }

  Widget get _content => Column(
    crossAxisAlignment: .stretch,
    children: [
      // titlebar
      const MainNavTop(),
      // page
      Expanded(child: widget.page),
    ],
  );

  @override
  void didUpdateWidget(WindowFrame old) {
    super.didUpdateWidget(old);
    final entry = _entry;
    if (widget.page != old.page && entry != null && entry.mounted) {
      entry.markNeedsBuild();
    }
  }

  @override
  void dispose() {
    final entry = _entry;
    if (entry != null && entry.mounted) {
      entry
        ..remove()
        ..dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // unfocus any input fields when clicked outside
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      behavior: .opaque,
      child: GatedWidget(
        gate: TitlebarManager.isSupported,
        wrapper: (child) => ListenableBuilder(
          listenable: Listenable.merge([
            TitlebarManager.isMaximizedNotifier,
            TitlebarManager.enabledNotifier,
          ]),
          builder: (context, child) => DragToResizeArea(
            // only enable resize edges for the custom titlebar
            // while the window isnt maximized
            enableResizeEdges:
                TitlebarManager.shouldEnable && !TitlebarManager.isMaximized
                ? null
                : const [],
            child: child!,
          ),
          child: child,
        ),
        child: PageTitleScope(
          // main app title slot
          slot: MainNavWrapper.titleSlot,
          child: ScrollConfiguration(
            behavior: const AppScrollBehavior(),
            child: Scaffold(body: Overlay(initialEntries: [_overlayEntry])),
          ),
        ),
      ),
    );
  }
}
