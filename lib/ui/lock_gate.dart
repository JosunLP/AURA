import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../security/device_lock.dart';

/// Leads to MainActivity.kt and SceneDelegate.swift.
const _privacy = MethodChannel('app.aura/privacy');

final _hiddenPreviewProvider = Provider<void>((ref) {
  ref.listen(currentSettingsProvider.select((s) => s.appLock), fireImmediately: true, (_, protect) {
    _privacy.invokeMethod<void>('protect', protect).ignore(); // Only phones have a preview to hide.
  });
});

/// Hides the app until its owner has identified themselves, if they want that. Music goes on meanwhile.
final class AppLock extends ConsumerWidget {
  const AppLock({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final locked = settings.value?.appLock ?? false;
    ref.watch(_hiddenPreviewProvider);
    // Nothing may be seen before it is known whether it may be seen.
    if (settings.isLoading && !settings.hasValue) return const ColoredBox(color: Colors.black);
    return LockGate(
      enabled: locked,
      after: Duration(minutes: settings.value?.appLockMinutes ?? 0),
      child: child,
    );
  }
}

/// Keeps [child], but shows it only to the owner of the device: at the beginning, and again when the app has been in
/// the background for longer than [after].
final class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, this.enabled = true, this.after = Duration.zero, this.title, required this.child});

  final String? title;
  final bool enabled;
  final Duration after;
  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

final class _LockGateState extends ConsumerState<LockGate> with WidgetsBindingObserver {
  late bool _locked = widget.enabled;
  bool _asking = false;
  DateTime? _hiddenAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final now = ref.read(clockProvider)();
    switch (state) {
      // The question itself may hide the app as well.
      case AppLifecycleState.hidden when !_asking:
        _hiddenAt ??= now;
      case AppLifecycleState.resumed:
        final hiddenAt = _hiddenAt;
        _hiddenAt = null;
        // A clock that was set back must not keep the app open.
        final away = hiddenAt == null ? null : now.difference(hiddenAt);
        if (widget.enabled && !_locked && away != null && (away >= widget.after || away.isNegative)) {
          setState(() => _locked = true);
        }
        if (_locked) _unlock();
      default:
    }
  }

  Future<void> _unlock() async {
    if (_asking || !mounted) return;
    _asking = true;
    try {
      final unlocked = await ref.read(deviceLockProvider).unlock(AppLocalizations.of(context).unlockReason);
      if (unlocked && mounted) setState(() => _locked = false);
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locked = _locked && widget.enabled;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Everything stays as it was, but can be neither seen, read out nor touched.
        Visibility(
          visible: !locked,
          maintainState: true,
          child: ExcludeFocus(excluding: locked, child: widget.child),
        ),
        if (locked)
          Material(
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    children: [
                      const ExcludeSemantics(child: Icon(Icons.lock_outline, size: 64)),
                      const SizedBox(height: 16),
                      Text(
                        widget.title ?? l10n.locked,
                        style: Theme.of(context).textTheme.titleLarge,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      FilledButton(onPressed: _unlock, child: Text(l10n.unlock)),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
