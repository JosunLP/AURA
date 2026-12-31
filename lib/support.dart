import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Voluntary payments. Nothing in the app may ever depend on them, which is why it does not even remember them.
sealed class Support {}

/// A page in the browser, for all versions outside the big stores.
final class WebSupport implements Support {
  const WebSupport(this.page);

  final Uri page;
}

/// One of the amounts to choose from. [price] is written the way the store wants it, with the currency.
typedef SupportOffer = ({String id, String price});

enum SupportOutcome { given, pending, cancelled, failed }

/// The store the app comes from, which demands to be the only way to pay.
abstract interface class StoreSupport implements Support {
  /// The amounts, smallest first. Empty if the store has none or cannot be reached.
  Future<List<SupportOffer>> offers();

  Future<SupportOutcome> give(SupportOffer offer);
}

/// Null where nobody knows of a way. Asked anew each time, as a car may have started the app without the activity that
/// answers.
final supportProvider = FutureProvider.autoDispose<Support?>((ref) => null);

const _channel = MethodChannel('app.aura/support');

/// Which way there is was decided when the app was built, see docs/release.md. If in doubt there is none: the version
/// for Google Play must never show a page in the browser.
Future<Support?> findSupport() async {
  // Only published on GitHub.
  if (Platform.isIOS) return WebSupport(Uri.parse('https://ko-fi.com/JosunLP'));
  try {
    return switch (await _channel.invokeMethod<String>('way')) {
      null => null,
      'play' => const PlaySupport(),
      final page => WebSupport(Uri.parse(page)),
    };
  } on MissingPluginException {
    return null;
  }
}

final class PlaySupport implements StoreSupport {
  const PlaySupport();

  @override
  Future<List<SupportOffer>> offers() async {
    try {
      final rows = await _channel.invokeListMethod<Map<Object?, Object?>>('offers');
      return [for (final row in rows ?? const []) (id: row['id']! as String, price: row['price']! as String)];
    } on PlatformException {
      return [];
    }
  }

  /// If the system closed the window in between, nobody knows how it ended, and there is nothing to say.
  @override
  Future<SupportOutcome> give(SupportOffer offer) async =>
      SupportOutcome.values.asNameMap()[await _channel.invokeMethod<String>('give', offer.id)] ??
      SupportOutcome.cancelled;
}
