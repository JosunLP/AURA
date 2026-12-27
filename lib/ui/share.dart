import 'dart:io';

import 'package:file_selector/file_selector.dart' show getSaveLocation;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

/// Lets the user decide where [file] goes. On phones that is the share sheet.
Future<void> shareFile(BuildContext context, File file, {String? mimeType}) async {
  final box = context.findRenderObject() as RenderBox?;
  if (Platform.isAndroid || Platform.isIOS) {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mimeType)],
        // iPads anchor the share sheet here.
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & const Size(1, 1),
      ),
    );
  } else {
    final location = await getSaveLocation(suggestedName: p.basename(file.path));
    if (location != null) await file.copy(location.path);
  }
}
