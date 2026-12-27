import 'dart:convert';
import 'dart:io';

import 'package:aura/l10n/app_localizations.dart';
import 'package:aura/ui/about_page.dart';
import 'package:aura/version.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yaml/yaml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the app knows its version, and the changelog explains it', () {
    final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
    expect((pubspec['version'] as String).split('+').first, appVersion);
    expect(File('CHANGELOG.md').readAsStringSync(), contains('\n## $appVersion\n'));
  });

  test('every library for playback comes with its licence', () async {
    final entries = await nativeLicenses().toList();
    expect({for (final entry in entries) ...entry.packages}, containsAll(['mpv', 'ffmpeg', 'dav1d', 'uchardet']));
    for (final entry in entries) {
      expect(entry.paragraphs.length, greaterThan(5), reason: '${entry.packages}');
    }
    // Whoever gets a library under the LGPL must get its source code as well.
    final libraries = (jsonDecode(File('assets/licenses/libraries.json').readAsStringSync()) as List<Object?>)
        .cast<Map<String, Object?>>();
    for (final library in libraries.where((library) => (library['license']! as String).startsWith('LGPL'))) {
      expect(library['source'], isNotNull, reason: '${library['name']}');
    }
  });

  test('the libraries listed are the ones the packages bring along', () {
    final config = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map<String, Object?>;
    String read(String package, String file) {
      final entry = (config['packages']! as List<Object?>).cast<Map<String, Object?>>().singleWhere(
        (entry) => entry['name'] == package,
      );
      return File('${Uri.parse(entry['rootUri']! as String).toFilePath()}/$file').readAsStringSync();
    }

    final android = Directory.fromUri(
      Uri.parse(
        (config['packages']! as List<Object?>).cast<Map<String, Object?>>().singleWhere(
              (entry) => entry['name'] == 'media_kit_libs_android_video',
            )['rootUri']!
            as String,
      ),
    );
    final gradle = Directory('${android.path}/android')
        .listSync()
        .whereType<File>()
        .singleWhere((file) => file.path.contains('build.gradle'));
    expect(gradle.readAsStringSync(), contains('libmpv-android-video-build/releases/download/v1.1.7/default-'));
    expect(read('media_kit_libs_ios_video', 'ios/Makefile'), contains('MPV_XCFRAMEWORKS_VERSION=v0.6.0'));
  });

  test('store texts are complete and not too long', () {
    const limits = {
      'title.txt': 30,
      'short_description.txt': 80,
      'full_description.txt': 4000,
      'changelogs/default.txt': 500,
    };
    for (final locale in ['en-US', 'de-DE', 'sv-SE']) {
      for (final MapEntry(key: file, value: limit) in limits.entries) {
        final text = File('fastlane/metadata/android/$locale/$file').readAsStringSync().trim();
        expect(text.length, inInclusiveRange(1, limit), reason: '$locale/$file');
      }
    }
    const appStore = {
      'name.txt': 30,
      'subtitle.txt': 30,
      'keywords.txt': 100,
      'description.txt': 4000,
      'release_notes.txt': 4000,
    };
    for (final locale in ['en-US', 'de-DE', 'sv']) {
      for (final MapEntry(key: file, value: limit) in appStore.entries) {
        final text = File('fastlane/metadata/ios/$locale/$file').readAsStringSync().trim();
        expect(text.length, inInclusiveRange(1, limit), reason: '$locale/$file');
      }
    }
  });

  for (final (locale, title, heading) in [
    ('en', 'Privacy policy', 'Connections'),
    ('de', 'Datenschutzerklärung', 'Verbindungen'),
    ('sv', 'Integritetspolicy', 'Anslutningar'),
  ]) {
    testWidgets('the privacy policy can be read within the app ($locale)', (tester) async {
      tester.view.physicalSize = const Size(1200, 6000);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(locale),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PrivacyPage(),
          ),
        );
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      expect(find.text(title), findsOneWidget);
      expect(find.text(heading), findsOneWidget);
      expect(find.textContaining('#'), findsNothing);
    });
  }
}
