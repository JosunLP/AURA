import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../support.dart';
import 'dialogs.dart';

/// Opens a page in the browser. Replaced in tests.
final supportBrowserProvider = Provider<Future<bool> Function(Uri page)>(
  (ref) =>
      (page) => launchUrl(page, mode: LaunchMode.externalApplication),
);

/// Only found in the settings. Nothing else in the app may ask for money or lead here.
final class SupportPage extends StatelessWidget {
  const SupportPage(this.support, {super.key});

  final Support support;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.support)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l10n.supportText),
          const SizedBox(height: 24),
          switch (support) {
            final WebSupport support => _Web(support.page),
            final StoreSupport support => _Offers(support),
          },
          const SizedBox(height: 24),
          Text(switch (support) {
            WebSupport(:final page) => l10n.supportWebPayment(page.host),
            StoreSupport() => l10n.supportPlayPayment,
          }, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

final class _Web extends ConsumerWidget {
  const _Web(this.page);

  final Uri page;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: FilledButton.tonal(
      onPressed: () async {
        var opened = false;
        try {
          opened = await ref.read(supportBrowserProvider)(page);
        } on PlatformException {
          // There is no browser.
        }
        if (!opened && context.mounted) showMessage(context, AppLocalizations.of(context).supportFailed);
      },
      child: Text(AppLocalizations.of(context).supportWeb(page.host)),
    ),
  );
}

final class _Offers extends StatefulWidget {
  const _Offers(this.store);

  final StoreSupport store;

  @override
  State<_Offers> createState() => _OffersState();
}

final class _OffersState extends State<_Offers> {
  late final _offers = widget.store.offers();
  var _busy = false;

  Future<void> _give(SupportOffer offer) async {
    setState(() => _busy = true);
    final outcome = await widget.store.give(offer);
    if (!mounted) return;
    setState(() => _busy = false);
    final l10n = AppLocalizations.of(context);
    final message = switch (outcome) {
      SupportOutcome.given => l10n.supportThanks,
      SupportOutcome.pending => l10n.supportPending,
      SupportOutcome.failed => l10n.supportFailed,
      SupportOutcome.cancelled => null,
    };
    if (message != null) showMessage(context, message);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _offers,
    builder: (context, offers) => switch (offers.data) {
      null => const Center(child: CircularProgressIndicator()),
      [] => Text(AppLocalizations.of(context).supportUnavailable),
      final offers => Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final offer in offers)
            FilledButton.tonal(onPressed: _busy ? null : () => _give(offer), child: Text(offer.price)),
        ],
      ),
    },
  );
}
