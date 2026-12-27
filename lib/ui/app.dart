import 'dart:async';

import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app_shortcuts.dart';
import '../l10n/app_localizations.dart';
import '../library/opened_files.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'home_page.dart';
import 'library_page.dart';
import 'lock_gate.dart';
import 'mini_player.dart';
import 'mixes_page.dart';
import 'now_playing_page.dart';
import 'search_page.dart';
import 'theme.dart';

final class AuraApp extends ConsumerWidget {
  const AuraApp({super.key, this.locale});

  /// Stands in for the language of the device in tests.
  final Locale? locale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = ref.watch(currentSettingsProvider.select((s) => s.language));
    final (theme, accent, accentHue, contrast) = ref.watch(
      currentSettingsProvider.select((s) => (s.theme, s.accent, s.accentHue, s.highContrast)),
    );
    ThemeData themed(Brightness brightness, {required bool highContrast}) => auraTheme(
      brightness,
      accent: accent,
      accentHue: accentHue,
      amoled: theme == AppTheme.amoled,
      highContrast: highContrast,
    );
    return MaterialApp(
      title: 'AURA',
      debugShowCheckedModeBanner: false,
      locale: language == AppLanguage.system ? locale : Locale(language.name),
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: themed(Brightness.light, highContrast: contrast),
      darkTheme: themed(Brightness.dark, highContrast: contrast),
      // For devices on which high contrast is switched on for all apps.
      highContrastTheme: themed(Brightness.light, highContrast: true),
      highContrastDarkTheme: themed(Brightness.dark, highContrast: true),
      themeMode: themeModeOf(theme),
      builder: (_, child) => AppLock(child: child!),
      home: const _Shell(),
    );
  }
}

/// Four areas that keep their own navigation history, with the player always in reach.
final class _Shell extends ConsumerStatefulWidget {
  const _Shell();

  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

final class _ShellState extends ConsumerState<_Shell> {
  late final _pages = [const HomePage(), const LibraryPage(), SearchPage(focus: _searchFocus), const MixesPage()];

  late final _navigators = [for (final _ in _pages) GlobalKey<NavigatorState>()];

  static const _search = 2;

  /// Areas are only built once they are visited.
  final _visited = {0};
  int _index = 0;
  final _searchFocus = FocusNode();
  late final List<StreamSubscription<void>> _requests;

  @override
  void initState() {
    super.initState();
    _requests = [ref.read(openedFilesProvider).listen(_open), ref.read(shortcutsProvider).used.listen(_follow)];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l10n = AppLocalizations.of(context);
    ref.read(shortcutsProvider).show({
      AppShortcut.resume: l10n.continueListening,
      AppShortcut.shuffle: l10n.shuffle,
      AppShortcut.search: l10n.search,
    });
  }

  @override
  void dispose() {
    for (final requests in _requests) {
      requests.cancel();
    }
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _open(OpenedFile file) async {
    await playOpened(ref, file);
    if (mounted) openNowPlaying(context);
  }

  Future<void> _follow(AppShortcut shortcut) async {
    final player = ref.read(playbackProvider.notifier);
    switch (shortcut) {
      case AppShortcut.resume:
        if (await player.resume() && mounted) openNowPlaying(context);
      case AppShortcut.shuffle:
        await ref.read(itemsProvider.future);
        if (!mounted) return;
        final songs = ref.read(songsProvider);
        await player.playItems(songs, shuffle: ShuffleMode.smart);
        if (mounted && songs.isNotEmpty) openNowPlaying(context);
      case AppShortcut.search:
        Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
        _navigators[_search].currentState?.popUntil((route) => route.isFirst);
        _select(_search);
        // The page may not have been built before.
        WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
    }
  }

  void _select(int index) {
    if (index == _index) _navigators[index].currentState?.popUntil((route) => route.isFirst);
    setState(() {
      _index = index;
      _visited.add(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ref.listen(playbackProvider.select((state) => state.failures), (_, _) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.playbackFailed)));
    });
    final areas = [
      (Icons.home_outlined, Icons.home, l10n.home),
      (Icons.library_music_outlined, Icons.library_music, l10n.library),
      (Icons.search, Icons.search, l10n.search),
      (Icons.queue_music_outlined, Icons.queue_music, l10n.playlistsAndMixes),
    ];
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final body = IndexedStack(
      index: _index,
      children: [
        for (final (i, page) in _pages.indexed)
          if (_visited.contains(i))
            NavigatorPopHandler(
              enabled: i == _index,
              onPopWithResult: (_) => _navigators[i].currentState?.maybePop(),
              child: Navigator(
                key: _navigators[i],
                onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => page),
              ),
            )
          else
            const SizedBox.shrink(),
      ],
    );
    return Scaffold(
      body: wide
          ? Row(
              children: [
                SafeArea(
                  child: NavigationRail(
                    scrollable: true,
                    selectedIndex: _index,
                    onDestinationSelected: _select,
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      for (final (icon, selected, label) in areas)
                        NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
                    ],
                  ),
                ),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SafeArea(top: false, bottom: wide, child: const MiniPlayer()),
          if (!wide)
            NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: _select,
              destinations: [
                for (final (icon, selected, label) in areas)
                  NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: label),
              ],
            ),
        ],
      ),
    );
  }
}
