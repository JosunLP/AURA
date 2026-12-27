import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../version.dart';

/// The libraries for playback, which Flutter does not know of.
Stream<LicenseEntry> nativeLicenses() async* {
  final libraries = jsonDecode(await rootBundle.loadString('assets/licenses/libraries.json')) as List<Object?>;
  for (final library in libraries.cast<Map<String, Object?>>()) {
    final texts = [
      for (final name in (library['texts']! as List<Object?>)) await rootBundle.loadString('assets/licenses/$name.txt'),
    ];
    // Only needed to build the others.
    if (texts.isEmpty) continue;
    yield LicenseEntryWithLineBreaks(
      [library['name']! as String],
      [
        '${library['name']} ${library['version']} (${(library['platforms']! as List<Object?>).join(', ')})',
        '${library['license']}',
        '${library['url']}',
        if (library['source'] case final source?)
          'The source code is at $source and part of every release at https://github.com/JosunLP/AURA/releases.',
        '',
        ...texts,
      ].join('\n\n'),
    );
  }
}

void showLicenses(BuildContext context) =>
    showLicensePage(context: context, applicationName: 'AURA', applicationVersion: appVersion);

final class PrivacyPage extends StatefulWidget {
  const PrivacyPage({super.key});

  @override
  State<PrivacyPage> createState() => _PrivacyPageState();
}

final class _PrivacyPageState extends State<PrivacyPage> {
  late Future<String> _text;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _text = rootBundle.loadString('assets/privacy/${Localizations.localeOf(context).languageCode}.md');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context).privacyPolicy)),
      body: FutureBuilder(
        future: _text,
        builder: (context, text) => SelectionArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final part in (text.data ?? '').trim().split('\n\n'))
                if (part.startsWith('## '))
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 8),
                    child: Semantics(header: true, child: Text(part.substring(3), style: theme.titleMedium)),
                  )
                // The first one is the title of the page.
                else if (!part.startsWith('# '))
                  Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(part.replaceAll('\n', ' '))),
            ],
          ),
        ),
      ),
    );
  }
}
