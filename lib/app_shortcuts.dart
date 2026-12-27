import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quick_actions/quick_actions.dart';

/// What holding the icon of the app offers. The names are those of the icons, too.
enum AppShortcut { resume, shuffle, search }

/// [used] tells which one was chosen, [show] offers them under the given names.
typedef AppShortcuts = ({Stream<AppShortcut> used, void Function(Map<AppShortcut, String> titles) show});

/// Replaced where the system has shortcuts.
final shortcutsProvider = Provider<AppShortcuts>((ref) => (used: const Stream.empty(), show: (_) {}));

AppShortcuts systemShortcuts([QuickActions actions = const QuickActions()]) {
  final used = StreamController<AppShortcut>();
  // Android reports the shortcut the app was started with twice.
  String? startedWith;
  var starting = true;
  actions
      .initialize((type) {
        if (starting && type == startedWith) return;
        startedWith = type;
        final shortcut = AppShortcut.values.asNameMap()[type];
        if (shortcut != null) used.add(shortcut);
      })
      .whenComplete(() => starting = false);
  return (
    used: used.stream,
    show: (titles) => actions.setShortcutItems([
      for (final MapEntry(key: shortcut, value: title) in titles.entries)
        ShortcutItem(type: shortcut.name, localizedTitle: title, icon: 'shortcut_${shortcut.name}'),
    ]),
  );
}
