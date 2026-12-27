import 'package:aura/app_shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quick_actions/quick_actions.dart';

/// Behaves like Android, which delivers the shortcut the app was started with twice.
final class _Android implements QuickActions {
  late QuickActionHandler tap;

  @override
  Future<void> initialize(QuickActionHandler handler) async {
    tap = handler;
    await null;
    handler('shuffle');
    await null;
    handler('shuffle');
  }

  @override
  Future<void> setShortcutItems(List<ShortcutItem> items) async {}
  @override
  Future<void> clearShortcutItems() async {}
}

void main() {
  test('the shortcut at the start counts once, later ones every time', () async {
    final system = _Android();
    final used = <AppShortcut>[];
    systemShortcuts(system).used.listen(used.add);
    await pumpEventQueue();
    expect(used, [AppShortcut.shuffle]);
    system
      ..tap('shuffle')
      ..tap('unknown')
      ..tap('shuffle');
    await pumpEventQueue();
    expect(used, List.filled(3, AppShortcut.shuffle));
  });
}
