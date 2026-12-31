import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:aura_core/aura_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_shortcuts.dart';
import 'library/local_streams.dart';
import 'library/media_source.dart';
import 'library/music_folders.dart';
import 'library/opened_files.dart';
import 'network/remote_library.dart';
import 'network/servers.dart';
import 'playback/audio_output.dart';
import 'playback/crossfade_engine.dart';
import 'playback/mpv_engine.dart';
import 'playback/playback_controller.dart';
import 'playback/system_integration.dart';
import 'providers.dart';
import 'support.dart';
import 'ui/about_page.dart';
import 'ui/app.dart';
import 'ui/vault_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  LicenseRegistry.addLicense(nativeLicenses);
  final isMobile = Platform.isAndroid || Platform.isIOS;
  final support = await getApplicationSupportDirectory();
  await support.create(recursive: true);

  final folders = Platform.isIOS ? SystemMusicFolders() : null;
  // What was played last may be in one of them.
  await folders?.refresh();

  final container = ProviderContainer(
    overrides: [
      repositoryProvider.overrideWithValue(
        LibraryRepository(NativeDatabase.createInBackground(File(p.join(support.path, 'library.sqlite')))),
      ),
      mediaSourceProvider.overrideWithValue(WithStreams(await _mediaSource(folders))),
      musicFoldersProvider.overrideWithValue(folders),
      if (isMobile) supportProvider.overrideWith((ref) => findSupport()),
      if (Platform.isAndroid) openedFilesProvider.overrideWithValue(androidOpenedFiles()),
      if (Platform.isIOS)
        openedFilesProvider.overrideWithValue(iosOpenedFiles(await getApplicationDocumentsDirectory())),
      if (isMobile) shortcutsProvider.overrideWithValue(systemShortcuts()),
      engineProvider.overrideWithValue(CrossfadeEngine(MpvEngine.new)),
      if (isMobile) outputProvider.overrideWith((ref) => systemOutputs()),
      if (isMobile) audioFocusProvider.overrideWithValue(() async => (await AudioSession.instance).setActive(true)),
    ],
  );
  // Playback has to survive the app being closed from the background at any time.
  AppLifecycleListener(
    onHide: () => container.read(playbackProvider.notifier).saveProgress(),
    onResume: () {
      container.read(localStreamsProvider).reviveIfNeeded();
      container.read(syncProvider.notifier).syncIfDue();
      container.read(remoteLibraryProvider.notifier).refreshIfDue();
    },
  );
  if (isMobile) unawaited(connectToSystem(container, channelName: 'AURA', cache: await getTemporaryDirectory()));
  unawaited(clearVaultExports());
  // The keys of this device and the other only match once the files are known.
  unawaited(container.read(syncProvider.notifier).syncIfDue());
  unawaited(container.read(remoteLibraryProvider.notifier).refreshIfDue());
  runApp(UncontrolledProviderScope(container: container, child: const AuraApp()));
}

Future<MediaSource> _mediaSource(MusicFolders? folders) async {
  if (Platform.isAndroid) return const MediaStoreSource();
  if (Platform.isIOS) return FolderSource(await getApplicationDocumentsDirectory(), canImport: true, folders: folders);
  // Desktop is for development.
  final folder = Platform.environment['AURA_MUSIC_DIR'] ?? p.join(Platform.environment['HOME'] ?? '.', 'Music');
  return FolderSource(Directory(folder), canImport: false);
}
