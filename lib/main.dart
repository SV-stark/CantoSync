// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/legacy.dart';
import 'package:media_kit/media_kit.dart';
import 'package:system_theme/system_theme.dart';
import 'package:canto_sync/core/data/isar_provider.dart';
import 'package:canto_sync/core/services/app_settings_service.dart';
import 'package:canto_sync/core/services/hotkey_service.dart';
import 'package:canto_sync/core/services/tray_service.dart';
import 'package:canto_sync/core/services/update_service.dart';
import 'package:canto_sync/core/services/media_service.dart';
import 'package:canto_sync/core/services/playback_state.dart';
import 'package:canto_sync/core/services/playback_sync_service.dart';
import 'package:canto_sync/core/utils/format_duration.dart';
import 'package:canto_sync/features/library/data/library_service.dart';
import 'package:canto_sync/features/library/data/book.dart';
import 'package:canto_sync/features/library/ui/library_screen.dart';
import 'package:canto_sync/features/player/ui/player_screen.dart';
import 'package:canto_sync/features/player/ui/widgets/mini_player.dart';
import 'package:canto_sync/features/settings/ui/settings_screen.dart';
import 'package:canto_sync/features/stats/ui/stats_screen.dart';
import 'package:canto_sync/core/ui/window_buttons.dart';
import 'package:canto_sync/core/utils/logger.dart';
import 'package:canto_sync/features/stats/data/listening_stats.dart';
import 'package:canto_sync/core/data/keyboard_shortcuts.dart';
import 'package:canto_sync/core/services/keyboard_shortcuts_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';

part 'main.g.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized(
    libmpv: Platform.isWindows ? 'libmpv-2.dll' : null,
  );

  await windowManager.ensureInitialized();

  final dir = await getApplicationSupportDirectory();
  final isar = await Isar.open([
    BookSchema,
    IsarAppSettingsSchema,
    DailyListeningStatsSchema,
    AuthorStatsSchema,
    BookCompletionStatsSchema,
    ListeningSpeedPreferenceSchema,
    KeyboardShortcutSchema,
  ], directory: dir.path);

  final savedSettings = isar.isarAppSettings.getSync(kSettingsId);
  final savedWidth = savedSettings?.windowWidth;
  final savedHeight = savedSettings?.windowHeight;
  final savedSize =
      (savedWidth != null &&
          savedHeight != null &&
          savedWidth >= 900 &&
          savedHeight >= 600)
      ? Size(savedWidth, savedHeight)
      : const Size(1280, 800);
  final hasSavedPos =
      savedSettings?.windowX != null && savedSettings?.windowY != null;

  WindowOptions windowOptions = WindowOptions(
    size: savedSize,
    minimumSize: const Size(900, 600),
    center: !hasSavedPos,
    backgroundColor: Colors.transparent,
    skipTaskbar: false,
    titleBarStyle: TitleBarStyle.hidden,
    title: 'CantoSync',
  );

  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    if (hasSavedPos) {
      await windowManager.setPosition(
        Offset(savedSettings!.windowX!, savedSettings.windowY!),
      );
    }
    if (savedSettings?.windowMaximized ?? false) {
      await windowManager.maximize();
    }
    await windowManager.show();
    await windowManager.focus();
    await windowManager.setPreventClose(true);
  });

  runApp(
    ProviderScope(
      overrides: [isarProvider.overrideWithValue(isar)],
      child: const CantoSyncApp(),
    ),
  );
}

@riverpod
class NavigationIndex extends _$NavigationIndex {
  @override
  int build() => 0;

  void setIndex(int i) => state = i;
}

class CantoSyncApp extends ConsumerStatefulWidget {
  const CantoSyncApp({super.key});

  @override
  ConsumerState<CantoSyncApp> createState() => _CantoSyncAppState();
}

class _CantoSyncAppState extends ConsumerState<CantoSyncApp>
    with WindowListener {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  bool _servicesInitialized = false;
  Timer? _boundsDebounce;

  void _openLibraryCallback() {
    ref.read(navigationIndexProvider.notifier).setIndex(0);
  }

  void _openPlayerCallback() {
    ref.read(navigationIndexProvider.notifier).setIndex(1);
  }

  void _openSettingsCallback() {
    ref.read(navigationIndexProvider.notifier).setIndex(3);
  }

  void _addBookmarkCallback() {
    unawaited(_addQuickBookmark());
  }

  Future<void> _addQuickBookmark() async {
    final path = ref.read(playbackStateProvider).currentPath;
    if (path == null) return;

    final media = ref.read(mediaServiceProvider);
    final book = await ref.read(libraryServiceProvider).getBookByPath(path);
    if (book == null) return;

    var globalSeconds = media.position.inMilliseconds / 1000.0;
    final files = book.filesMetadata;
    if (media.isPlaylistOpen && files != null && files.length > 1) {
      final trackIdx = media.currentIndex.clamp(0, files.length - 1);
      for (var i = 0; i < trackIdx; i++) {
        globalSeconds += files[i].duration ?? 0;
      }
    }

    final formatted = formatDuration(
      Duration(milliseconds: (globalSeconds * 1000).round()),
    );
    await ref
        .read(libraryServiceProvider)
        .addBookmark(
          path,
          Bookmark(
            label: 'Bookmark at $formatted',
            timestampSeconds: globalSeconds,
          ),
        );

    final overlayContext = _navigatorKey.currentContext;
    if (overlayContext != null && overlayContext.mounted) {
      displayInfoBar(
        overlayContext,
        builder: (context, close) => InfoBar(
          title: const Text('Bookmark Added'),
          content: Text('Saved at $formatted'),
          severity: InfoBarSeverity.success,
          onClose: close,
        ),
      );
    }
  }

  void _registerNavigationCallbacks() {
    final callbacks = ref.read(shortcutActionCallbacksProvider);
    callbacks.register(ShortcutAction.openLibrary, _openLibraryCallback);
    callbacks.register(ShortcutAction.openPlayer, _openPlayerCallback);
    callbacks.register(ShortcutAction.openSettings, _openSettingsCallback);
    callbacks.register(ShortcutAction.addBookmark, _addBookmarkCallback);
  }

  void _unregisterNavigationCallbacks() {
    final callbacks = ref.read(shortcutActionCallbacksProvider);
    callbacks.unregister(ShortcutAction.openLibrary, _openLibraryCallback);
    callbacks.unregister(ShortcutAction.openPlayer, _openPlayerCallback);
    callbacks.unregister(ShortcutAction.openSettings, _openSettingsCallback);
    callbacks.unregister(ShortcutAction.addBookmark, _addBookmarkCallback);
  }

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _registerNavigationCallbacks();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initServices();
    });
  }

  @override
  void dispose() {
    _boundsDebounce?.cancel();
    _unregisterNavigationCallbacks();
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _initServices() async {
    if (_servicesInitialized) return;
    _servicesInitialized = true;

    // Tray first: onWindowClose() consults it to decide between hiding and
    // destroying the window.
    try {
      await ref.read(trayServiceProvider).init();
    } catch (e, stack) {
      logger.e('Error initializing tray', error: e, stackTrace: stack);
    }

    // Hotkeys
    try {
      await ref.read(hotkeyServiceProvider).init();
    } catch (e, stack) {
      logger.e('Error initializing hotkeys', error: e, stackTrace: stack);
    }

    // Playback Sync
    try {
      ref.read(playbackSyncProvider);
    } catch (e, stack) {
      logger.e('Error initializing playback sync', error: e, stackTrace: stack);
    }

    // Library Scan. The previous try/catch could never fire: an un-awaited
    // future's errors are not raised synchronously, so a failed rescan was
    // logged as an unhandled async error instead of a handled one.
    try {
      await ref.read(libraryServiceProvider).rescanLibraries();
      await ref.read(libraryServiceProvider).startWatchingLibraries();
    } catch (e, stack) {
      logger.e('Error starting library rescan', error: e, stackTrace: stack);
    }

    // Updates (does its own error handling).
    unawaited(_checkUpdates());
  }

  Future<void> _checkUpdates() async {
    try {
      final updateService = ref.read(updateServiceProvider);
      final updateInfo = await updateService.checkForUpdates();
      if (updateInfo != null && mounted) {
        logger.i('New version available: ${updateInfo.latestVersion}');
        final overlayContext = _navigatorKey.currentContext;
        if (overlayContext == null || !overlayContext.mounted) return;
        displayInfoBar(
          overlayContext,
          builder: (context, close) => InfoBar(
            title: Text('Update Available (${updateInfo.latestVersion})'),
            content: Text(
              updateInfo.releaseNotes ??
                  'A new version of CantoSync is available.',
            ),
            action: Button(
              child: const Text('Download'),
              onPressed: () async {
                final uri = Uri.parse(updateInfo.downloadUrl);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri);
                }
              },
            ),
            severity: InfoBarSeverity.info,
          ),
        );
      }
    } catch (e, stack) {
      logger.e('Update check failed', error: e, stackTrace: stack);
    }
  }

  void _scheduleSaveWindowBounds() {
    _boundsDebounce?.cancel();
    _boundsDebounce = Timer(const Duration(milliseconds: 400), () async {
      if (!mounted) return;
      final isMaximized = await windowManager.isMaximized();
      if (isMaximized) {
        ref.read(appSettingsProvider.notifier).setWindowBounds(maximized: true);
        return;
      }
      final bounds = await windowManager.getBounds();
      ref
          .read(appSettingsProvider.notifier)
          .setWindowBounds(
            width: bounds.width,
            height: bounds.height,
            x: bounds.left,
            y: bounds.top,
            maximized: false,
          );
    });
  }

  @override
  void onWindowResized() => _scheduleSaveWindowBounds();

  @override
  void onWindowMoved() => _scheduleSaveWindowBounds();

  @override
  void onWindowMaximize() => _scheduleSaveWindowBounds();

  @override
  void onWindowUnmaximize() => _scheduleSaveWindowBounds();

  @override
  void onWindowClose() async {
    if (!await windowManager.isPreventClose()) return;

    // Save progress before either closing or hiding.
    await ref.read(playbackSyncProvider).forceSave();

    // Only hide to the tray when a tray icon actually exists. Otherwise the
    // window would vanish with no way to bring it back.
    if (ref.read(trayServiceProvider).isAvailable) {
      await windowManager.hide();
    } else {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appSettingsProvider.select((s) => s.libraryPaths), (_, _) {
      unawaited(ref.read(libraryServiceProvider).startWatchingLibraries());
    });
    final settings = ref.watch(appSettingsProvider);
    final index = ref.watch(navigationIndexProvider);

    return FluentApp(
      navigatorKey: _navigatorKey,
      title: 'CantoSync',
      themeMode: settings.themeMode,
      debugShowCheckedModeBanner: false,
      theme: FluentThemeData(
        accentColor: SystemTheme.accentColor.accent.toAccentColor(),
        visualDensity: VisualDensity.standard,
      ),
      darkTheme: FluentThemeData(
        brightness: Brightness.dark,
        accentColor: SystemTheme.accentColor.accent.toAccentColor(),
        visualDensity: VisualDensity.standard,
      ),
      home: Stack(
        children: [
          NavigationView(
            titleBar: TitleBar(
              height: 32,
              title: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        'assets/logo.png',
                        width: 16,
                        height: 16,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'CantoSync',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            pane: NavigationPane(
              selected: index,
              onChanged: (i) =>
                  ref.read(navigationIndexProvider.notifier).setIndex(i),
              displayMode: PaneDisplayMode.compact,
              items: [
                PaneItem(
                  icon: const Icon(FluentIcons.library),
                  title: const Text('Library'),
                  body: const LibraryScreen(),
                ),
                PaneItem(
                  icon: const Icon(FluentIcons.music_in_collection),
                  title: const Text('Player'),
                  body: PlayerScreen(
                    onBrowseLibrary: () =>
                        ref.read(navigationIndexProvider.notifier).setIndex(0),
                  ),
                ),
                PaneItem(
                  icon: const Icon(FluentIcons.pie_double),
                  title: const Text('Statistics'),
                  body: const StatsScreen(),
                ),
              ],
              footerItems: [
                PaneItem(
                  icon: const Icon(FluentIcons.settings),
                  title: const Text('Settings'),
                  body: const SettingsScreen(),
                ),
              ],
            ),
          ),
          // Full-width drag layer covering the entire title bar except the
          // 138px window caption button area on the right.
          const Positioned(
            top: 0,
            left: 0,
            right: 138,
            height: 32,
            child: DragToMoveArea(child: SizedBox.expand()),
          ),
          const Align(
            alignment: Alignment.topRight,
            child: SizedBox(width: 138, height: 32, child: WindowButtons()),
          ),
          if (index != 1)
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                // The mini player is stacked over the NavigationView, so it
                // needs to clear the collapsed nav rail on the left and any
                // bottom inset the platform reports, otherwise it covers the
                // pane's footer and the Settings item is unclickable.
                padding: EdgeInsets.only(
                  left: kCompactNavigationPaneWidth,
                  bottom: MediaQuery.viewPaddingOf(context).bottom,
                ),
                child: MiniPlayer(
                  onTap: () =>
                      ref.read(navigationIndexProvider.notifier).setIndex(1),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
