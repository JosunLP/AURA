import 'dart:convert';
import 'dart:io';

import 'package:aura_core/aura_core.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../library/analysis.dart';
import '../library/music_folders.dart';
import '../version.dart';
import 'about_page.dart';
import '../providers.dart';
import '../security/device_lock.dart';
import 'dialogs.dart';
import 'duplicates_page.dart';
import 'now_playing_page.dart';
import 'servers_page.dart';
import 'share.dart';
import 'theme.dart';
import 'vault_page.dart';

/// Leaves the app, unlike [browserProvider], whose window belongs to it and which it can close. Replaced in tests.
final externalBrowserProvider = Provider<Future<bool> Function(Uri page)>(
  (ref) =>
      (page) => launchUrl(page, mode: LaunchMode.externalApplication),
);

final class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(currentSettingsProvider);
    void update(AppSettings Function(AppSettings) change) => ref.read(repositoryProvider).updateSettings(change);

    Widget choice<T>(String label, T value, Map<T, String> options, ValueChanged<T> onChanged, {String? hint}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: DropdownButtonFormField<T>(
            key: ValueKey((label, value)),
            initialValue: value,
            isExpanded: true,
            decoration: InputDecoration(labelText: label, helperText: hint, helperMaxLines: 3),
            items: [
              for (final MapEntry(:key, :value) in options.entries) DropdownMenuItem(value: key, child: Text(value)),
            ],
            onChanged: (value) => onChanged(value as T),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _Header(l10n.appearance),
          choice(l10n.language, settings.language, {
            AppLanguage.system: l10n.themeSystem,
            // Everyone finds their own language, whichever one is set.
            AppLanguage.en: 'English',
            AppLanguage.de: 'Deutsch',
            AppLanguage.sv: 'Svenska',
          }, (language) => update((s) => s.copyWith(language: language))),
          choice(l10n.theme, settings.theme, {
            AppTheme.system: l10n.themeSystem,
            AppTheme.light: l10n.themeLight,
            AppTheme.dark: l10n.themeDark,
            AppTheme.amoled: l10n.themeAmoled,
          }, (theme) => update((s) => s.copyWith(theme: theme))),
          choice(l10n.accent, settings.accent, {
            AccentColor.violet: l10n.accentViolet,
            AccentColor.blue: l10n.accentBlue,
            AccentColor.green: l10n.accentGreen,
            AccentColor.orange: l10n.accentOrange,
            AccentColor.pink: l10n.accentPink,
            AccentColor.custom: l10n.accentCustom,
          }, (accent) => update((s) => s.copyWith(accent: accent))),
          if (settings.accent == AccentColor.custom)
            _HueSlider(settings.accentHue, onChanged: (hue) => update((s) => s.copyWith(accentHue: hue))),
          choice(
            l10n.playerLayout,
            settings.playerLayout,
            playerLayouts(l10n),
            (layout) => update((s) => s.copyWith(playerLayout: layout)),
          ),
          SwitchListTile(
            title: Text(l10n.coverColors),
            subtitle: Text(l10n.coverColorsHint),
            value: settings.coverColors && !settings.highContrast,
            onChanged: settings.highContrast ? null : (value) => update((s) => s.copyWith(coverColors: value)),
          ),
          SwitchListTile(
            title: Text(l10n.visualizer),
            subtitle: Text(l10n.visualizerHint),
            value: settings.visualizer,
            onChanged: (value) => update((s) => s.copyWith(visualizer: value)),
          ),
          SwitchListTile(
            title: Text(l10n.highContrast),
            value: settings.highContrast,
            onChanged: (value) => update((s) => s.copyWith(highContrast: value)),
          ),
          choice(l10n.uiMode, settings.uiMode, {
            UiMode.simple: l10n.modeSimple,
            UiMode.standard: l10n.modeStandard,
            UiMode.expert: l10n.modeExpert,
          }, (mode) => update((s) => s.copyWith(uiMode: mode))),
          _Header(l10n.playback),
          choice(l10n.replayGain, settings.replayGain, {
            ReplayGainMode.off: l10n.replayGainOff,
            ReplayGainMode.track: l10n.replayGainTrack,
            ReplayGainMode.album: l10n.replayGainAlbum,
          }, (mode) => update((s) => s.copyWith(replayGain: mode))),
          choice(
            l10n.crossfade,
            settings.crossfadeSeconds,
            {
              0: l10n.crossfadeOff,
              // A value from a backup may lie in between.
              for (final seconds in {2, 4, 6, 8, 10, 12, settings.crossfadeSeconds}.difference({0}))
                seconds: l10n.seconds(seconds),
            },
            (seconds) => update((s) => s.copyWith(crossfadeSeconds: seconds)),
            hint: l10n.crossfadeHint,
          ),
          SwitchListTile(
            title: Text(l10n.rewindAfterPause),
            subtitle: Text(l10n.rewindAfterPauseHint),
            value: settings.rewindAfterPause,
            onChanged: (value) => update((s) => s.copyWith(rewindAfterPause: value)),
          ),
          SwitchListTile(
            title: Text(l10n.videoGestures),
            subtitle: Text(l10n.videoGesturesHint),
            value: settings.videoGestures,
            onChanged: (value) => update((s) => s.copyWith(videoGestures: value)),
          ),
          SwitchListTile(
            title: Text(l10n.mono),
            subtitle: Text(l10n.monoHint),
            value: ref.watch(soundProvider.select((s) => s.mono)),
            onChanged: (value) => updateSound(ref, (s) => s.copyWith(mono: value)),
          ),
          if (settings.uiMode == UiMode.expert) ...[_Header(l10n.smartShuffle), _Weights(settings.shuffleWeights)],
          if (settings.uiMode != UiMode.simple || ref.watch(musicFoldersProvider) != null) _Header(l10n.library),
          if (ref.watch(musicFoldersProvider) case final folders?) _Folders(folders),
          if (settings.uiMode != UiMode.simple) ...[
            ListTile(
              leading: const Icon(Icons.copy_all),
              title: Text(l10n.duplicates),
              subtitle: Text(l10n.duplicatesSubtitle),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const DuplicatesPage())),
            ),
            const _Analyze(),
          ],
          _Header(l10n.network),
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: Text(l10n.servers),
            subtitle: Text(l10n.serversHint),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ServersPage())),
          ),
          _Header(l10n.privacy),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: Text(l10n.privacyText)),
          SwitchListTile(
            title: Text(l10n.privateMode),
            subtitle: Text(l10n.privateModeHint),
            value: settings.privateMode,
            onChanged: (value) => update((s) => s.copyWith(privateMode: value)),
          ),
          const _StoredData(),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: Text(l10n.clearHistory),
            onTap: () async {
              if (await confirmDeletion(context, title: l10n.clearHistory, text: l10n.clearHistoryText)) {
                await ref.read(repositoryProvider).clearHistory();
                if (context.mounted) showMessage(context, l10n.done);
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.policy_outlined),
            title: Text(l10n.privacyPolicy),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PrivacyPage())),
          ),
          _Header(l10n.security),
          const _Security(),
          _Header(l10n.backup),
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: Text(l10n.exportBackup),
            subtitle: Text(l10n.exportBackupHint),
            onTap: () => _export(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.download),
            title: Text(l10n.importBackup),
            subtitle: Text(l10n.importBackupHint),
            onTap: () => _import(context, ref),
          ),
          const Divider(),
          // Voluntary and without any effect. Nothing else in the app may ask for money.
          ListTile(
            leading: const Icon(Icons.favorite_border),
            title: Text(l10n.support),
            subtitle: Text(l10n.supportHint),
            onTap: () => _support(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(l10n.about),
            subtitle: const Text(appVersion),
            onTap: () => showLicenses(context),
          ),
        ],
      ),
    );
  }

  Future<void> _support(BuildContext context, WidgetRef ref) async {
    var opened = false;
    try {
      opened = await ref.read(externalBrowserProvider)(Uri.parse('https://ko-fi.com/JosunLP'));
    } on PlatformException {
      // There is no browser.
    }
    if (!opened && context.mounted) showMessage(context, AppLocalizations.of(context).supportFailed);
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final content = await ref.read(repositoryProvider).exportBackup();
    final file = File(p.join((await getTemporaryDirectory()).path, 'aura-backup.json'));
    await file.writeAsString(content);
    try {
      if (context.mounted) await shareFile(context, file, mimeType: 'application/json');
    } finally {
      // On Android the receiving app may still be reading; the system clears the cache there.
      if (!Platform.isAndroid) await file.delete();
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'JSON', extensions: ['json'], uniformTypeIdentifiers: ['public.json']),
      ],
    );
    if (file == null) return;
    String message;
    try {
      final missing = await ref.read(repositoryProvider).importBackup(utf8.decode(await file.readAsBytes()));
      message = missing == 0 ? l10n.done : l10n.importedWithMissing(missing);
    } on FormatException {
      message = l10n.backupInvalid;
    } on InvalidBackupException {
      message = l10n.backupInvalid;
    }
    if (context.mounted) showMessage(context, message);
  }
}

final class _Header extends StatelessWidget {
  const _Header(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    ),
  );
}

/// The whole app shows the colour while it is being chosen.
final class _HueSlider extends StatelessWidget {
  const _HueSlider(this.hue, {required this.onChanged});

  final int hue;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Stack(
      alignment: Alignment.center,
      children: [
        const SizedBox(
          height: 16,
          width: double.infinity,
          child: CustomPaint(painter: _Rainbow()),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: Colors.transparent,
            inactiveTrackColor: Colors.transparent,
            activeTickMarkColor: Colors.transparent,
            inactiveTickMarkColor: Colors.transparent,
            thumbColor: Theme.of(context).colorScheme.onSurface,
          ),
          child: Semantics(
            label: AppLocalizations.of(context).accentCustom,
            child: Slider(
              value: hue.toDouble(),
              max: 360,
              divisions: 36,
              semanticFormatterCallback: (value) => '${value.round()}°',
              onChanged: (value) => onChanged(value.round()),
            ),
          ),
        ),
      ],
    ),
  );
}

final class _Rainbow extends CustomPainter {
  const _Rainbow();

  /// How far the thumb of a slider stays away from its ends.
  static const _inset = 24.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2)));
    final step = (size.width - 2 * _inset) / 6;
    // Flutter's OpenGL renderer can draw a gradient of all the colours wrong, but not one of two. Each one reaches to
    // the end and is painted over by the next, as there would be fine lines between them otherwise.
    for (var i = 0; i < 6; i++) {
      final start = _inset + i * step;
      final colors = [accentSeed(AccentColor.custom, i * 60), accentSeed(AccentColor.custom, (i + 1) * 60)];
      canvas.drawRect(
        Rect.fromLTRB(i == 0 ? 0 : start, 0, size.width, size.height),
        Paint()..shader = LinearGradient(colors: colors).createShader(Rect.fromLTWH(start, 0, step, size.height)),
      );
    }
  }

  @override
  bool shouldRepaint(_Rainbow oldDelegate) => false;
}

final class _Folders extends ConsumerStatefulWidget {
  const _Folders(this.folders);

  final MusicFolders folders;

  @override
  ConsumerState<_Folders> createState() => _FoldersState();
}

final class _FoldersState extends ConsumerState<_Folders> {
  Future<void> _change(Future<void> change) async {
    await change;
    if (!mounted) return;
    setState(() {});
    await ref.read(scanProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        for (final folder in widget.folders.current)
          ListTile(
            leading: const Icon(Icons.folder_outlined),
            title: Text(folder.name),
            subtitle: folder.path == null ? Text(l10n.folderUnavailable) : null,
            trailing: IconButton(
              icon: const Icon(Icons.close),
              tooltip: l10n.folderRemove,
              onPressed: () => _change(widget.folders.remove(folder.id)),
            ),
          ),
        ListTile(
          leading: const Icon(Icons.create_new_folder_outlined),
          title: Text(l10n.folderAdd),
          subtitle: Text(l10n.folderAddHint),
          onTap: () => _change(widget.folders.add()),
        ),
      ],
    );
  }
}

final class _Analyze extends ConsumerWidget {
  const _Analyze();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final progress = ref.watch(libraryAnalyzerProvider);
    final analyzer = ref.read(libraryAnalyzerProvider.notifier);
    return ListTile(
      leading: const Icon(Icons.graphic_eq),
      title: Text(l10n.analyze),
      subtitle: Text(progress == null ? l10n.analyzeHint : l10n.analyzeProgress(progress.done, progress.total)),
      onTap: progress == null ? analyzer.start : analyzer.stop,
    );
  }
}

final class _Security extends ConsumerWidget {
  const _Security();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(currentSettingsProvider);
    final repository = ref.read(repositoryProvider);
    Future<void> setLock(bool on) async {
      final lock = ref.read(deviceLockProvider);
      if (on && !await lock.isSetUp()) {
        if (context.mounted) showMessage(context, l10n.appLockUnavailable);
      } else if (await lock.unlock(l10n.unlockReason)) {
        await repository.updateSettings((s) => s.copyWith(appLock: on));
      }
    }

    String after(int minutes) => minutes == 0 ? l10n.immediately : l10n.minutes(minutes);
    return Column(
      children: [
        SwitchListTile(
          title: Text(l10n.appLock),
          subtitle: Text(l10n.appLockHint),
          value: settings.appLock,
          onChanged: setLock,
        ),
        if (settings.appLock)
          ListTile(
            title: Text(l10n.appLockAfter),
            subtitle: Text(after(settings.appLockMinutes)),
            onTap: () async {
              final minutes = await showDialog<int>(
                context: context,
                builder: (context) => SimpleDialog(
                  title: Text(l10n.appLockAfter),
                  children: [
                    for (final minutes in const [0, 1, 5, 15])
                      SimpleDialogOption(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                        onPressed: () => Navigator.pop(context, minutes),
                        child: Text(after(minutes)),
                      ),
                  ],
                ),
              );
              if (minutes != null) await repository.updateSettings((s) => s.copyWith(appLockMinutes: minutes));
            },
          ),
        ListTile(
          leading: const Icon(Icons.enhanced_encryption_outlined),
          title: Text(l10n.vault),
          subtitle: Text(l10n.vaultHint),
          onTap: () => openVault(context, ref),
        ),
      ],
    );
  }
}

final class _StoredData extends ConsumerWidget {
  const _StoredData();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final library = ref.watch(libraryProvider);
    final played = library.items.where((item) => library.statsOf(item.id).lastPlayedAtMs != null).length;
    return ListTile(
      leading: const Icon(Icons.storage),
      title: Text(l10n.storedData),
      subtitle: Text(l10n.historySummary(library.items.length, played)),
    );
  }
}

final class _Weights extends ConsumerWidget {
  const _Weights(this.weights);

  final ShuffleWeights weights;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    Widget slider(String label, double value, ShuffleWeights Function(double) change) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: MergeSemantics(
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Expanded(
              child: Slider(
                value: value,
                divisions: 10,
                semanticFormatterCallback: (value) => '${(value * 100).round()} %',
                onChanged: (value) =>
                    ref.read(repositoryProvider).updateSettings((s) => s.copyWith(shuffleWeights: change(value))),
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      children: [
        slider(l10n.weightRecent, weights.avoidRecent, (v) => weights.copyWith(avoidRecent: v)),
        slider(l10n.weightFrequent, weights.avoidFrequent, (v) => weights.copyWith(avoidFrequent: v)),
        slider(l10n.weightSkipped, weights.avoidSkipped, (v) => weights.copyWith(avoidSkipped: v)),
        slider(l10n.weightFavorites, weights.preferFavorites, (v) => weights.copyWith(preferFavorites: v)),
      ],
    );
  }
}
