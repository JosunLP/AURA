import 'dart:io';

import 'package:aura_core/aura_core.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../l10n/app_localizations.dart';
import '../library/folder_scanner.dart';
import '../library/local_streams.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import '../security/device_lock.dart';
import '../security/vault.dart';
import 'dialogs.dart';
import 'format.dart';
import 'lock_gate.dart';
import 'share.dart';

final _entriesProvider = FutureProvider.autoDispose<List<VaultEntry>>(
  (ref) async => (await ref.watch(vaultProvider.future)).entries(),
);

/// Files on their way out of the vault are readable for a moment.
Future<Directory> _exports() async => Directory(p.join((await getTemporaryDirectory()).path, 'vault_export'));

/// Other apps may take their time to read what they were given, so the traces go as soon as nobody needs them any more:
/// when the app starts, and when the vault is opened again.
Future<void> clearVaultExports() async {
  final folder = await _exports();
  if (await folder.exists()) await folder.delete(recursive: true);
}

Future<void> openVault(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final navigator = Navigator.of(context);
  // Without a lock on the device everybody could open the vault.
  if (!await ref.read(deviceLockProvider).isSetUp()) {
    if (context.mounted) showMessage(context, l10n.appLockUnavailable);
    return;
  }
  await clearVaultExports();
  await navigator.push(MaterialPageRoute<void>(builder: (_) => const VaultPage()));
}

final class VaultPage extends StatelessWidget {
  const VaultPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.vault)),
      body: LockGate(title: l10n.vaultLocked, after: const Duration(minutes: 1), child: const _Contents()),
    );
  }
}

final class _Contents extends ConsumerStatefulWidget {
  const _Contents();

  @override
  ConsumerState<_Contents> createState() => _ContentsState();
}

final class _ContentsState extends ConsumerState<_Contents> {
  bool _busy = false;

  /// Runs [action], and says so if it fails.
  Future<void> _run(Future<void> Function(Vault vault) action) async {
    final failed = AppLocalizations.of(context).vaultFailed;
    setState(() => _busy = true);
    try {
      await action(await ref.read(vaultProvider.future));
      ref.invalidate(_entriesProvider);
    } on Exception {
      if (mounted) showMessage(context, failed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final files = await openFiles();
    if (files.isEmpty || !mounted) return;
    await _run((vault) async {
      for (final file in files) {
        await _withTemporaryFolder((folder) async {
          // Not every file the system hands over has a path of its own.
          final copy = File(p.join(folder.path, p.basename(file.name)));
          await file.saveTo(copy.path);
          final about = describeFile(copy);
          await vault.add(
            copy.path,
            title: about.title,
            artist: about.artist,
            durationMs: about.durationMs,
            mimeType: file.mimeType ?? about.mimeType,
          );
        });
      }
    });
  }

  Future<void> _play(List<VaultEntry> entries, int index) => _run((vault) async {
    final streams = ref.read(localStreamsProvider);
    final files = [
      for (final entry in entries)
        ScannedFile(
          path: 'vault:${entry.id}',
          uri: await streams.publish((
            size: entry.size,
            mimeType: entry.mimeType,
            read: (start, end) => vault.read(entry, start, end),
          ), name: entry.name),
          title: entry.title,
          artist: entry.artist,
          durationMs: entry.durationMs,
          sizeBytes: entry.size,
          mimeType: entry.mimeType,
        ),
    ];
    final items = ref.read(guestProvider.notifier).welcome(files);
    await ref.read(playbackProvider.notifier).playItems(items, startIndex: index);
  });

  Future<void> _export(VaultEntry entry) => _run((vault) async {
    final folder = await _exports();
    await folder.create(recursive: true);
    final file = File(p.join(folder.path, p.basename(entry.name)));
    await vault.export(entry, file);
    if (mounted) await shareFile(context, file, mimeType: entry.mimeType.isEmpty ? null : entry.mimeType);
  });

  Future<void> _delete(VaultEntry entry) async {
    if (await confirmDeletion(context, title: AppLocalizations.of(context).deleteQuestion(entry.title))) {
      await _run((vault) => vault.delete(entry));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final entries = ref.watch(_entriesProvider);
    Widget message(String text) => Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    );
    return Scaffold(
      floatingActionButton: entries.hasError
          ? null
          : FloatingActionButton(onPressed: _busy ? null : _add, tooltip: l10n.vaultAdd, child: const Icon(Icons.add)),
      body: Column(
        children: [
          if (_busy || entries.isLoading) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 88),
              children: [
                if (entries.hasError) message(l10n.vaultBroken) else message(l10n.vaultExplanation),
                if (entries.value case final entries?) ...[
                  if (entries.isEmpty) message(l10n.vaultEmpty),
                  for (final (i, entry) in entries.indexed)
                    ListTile(
                      leading: const Icon(Icons.lock_outline),
                      title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        [
                          entry.artist ?? l10n.unknown,
                          formatDuration(Duration(milliseconds: entry.durationMs)),
                        ].join(' · '),
                      ),
                      trailing: PopupMenuButton<void>(
                        tooltip: l10n.more,
                        itemBuilder: (_) => [
                          PopupMenuItem(onTap: () => _export(entry), child: Text(l10n.export)),
                          PopupMenuItem(onTap: () => _delete(entry), child: Text(l10n.delete)),
                        ],
                      ),
                      onTap: _busy ? null : () => _play(entries, i),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _withTemporaryFolder(Future<void> Function(Directory folder) action) async {
  final folder = await (await getTemporaryDirectory()).createTemp('vault');
  try {
    await action(folder);
  } finally {
    await folder.delete(recursive: true);
  }
}

/// Copying needs no proof of identity: it only makes something less accessible, and shows nothing.
Future<void> copyToVault(BuildContext context, MediaItem item) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  String message;
  if (!await container.read(deviceLockProvider).isSetUp()) {
    message = l10n.appLockUnavailable;
  } else {
    final open = container.listen(vaultProvider.future, (_, _) {});
    try {
      final vault = await open.read();
      final file = item.file;
      await _withTemporaryFolder((folder) async {
        final copy = await container.read(mediaSourceProvider).copyTo(file, folder);
        await vault.add(
          copy.path,
          title: file.title,
          artist: file.artist,
          durationMs: file.durationMs,
          mimeType: file.mimeType,
        );
      });
      message = l10n.vaultCopied;
    } on Exception {
      message = l10n.vaultFailed;
    } finally {
      open.close();
    }
  }
  if (context.mounted) showMessage(context, message);
}
