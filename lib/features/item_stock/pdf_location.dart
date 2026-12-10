// lib/features/item_stock/pdf_location.dart
import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../access/access_provider.dart';

/// A location the Item Stock PDF can be filed under.
typedef PdfLocation = ({int id, String name});

/// The locations offered by the "Select Location" popup: every named location
/// of `GET /locations/all` (already in name order) that this user may use —
/// the web's `UserAccessService::userLocationOptions()`.
List<PdfLocation> pdfLocationOptions(Object? raw, UserAccess access) {
  final out = <PdfLocation>[];
  for (final e in (raw is List ? raw : const []).whereType<Map>()) {
    final id = asInt(e['LocationID']);
    final name = '${e['LocationName'] ?? ''}'.trim();
    if (id != null && name.isNotEmpty && access.canLocation(id)) {
      out.add((id: id, name: name));
    }
  }
  return out;
}

/// The PDF's file name (without `.pdf`): the location's name, like the server
/// names the download. Characters a file name can't hold become `_`.
String pdfFileLabel(String locationName) {
  final s = locationName.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  return s.isEmpty ? 'ItemStockReport' : s;
}

/// The web's "Select Location" popup. Returns the chosen location, or null if
/// the user cancels. [locations] must not be empty; the first is preselected.
Future<PdfLocation?> showPdfLocationDialog(
  BuildContext context,
  List<PdfLocation> locations,
) {
  assert(locations.isNotEmpty);
  return showDialog<PdfLocation>(
    context: context,
    builder: (ctx) {
      var selected = locations.first;
      return StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Select Location'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('The PDF file will be named after the location you pick.'),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                initialValue: selected.id,
                isExpanded: true,
                items: [
                  for (final l in locations)
                    DropdownMenuItem(
                      value: l.id,
                      child: Text(l.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) => setLocal(() {
                  selected = locations.firstWhere((l) => l.id == id);
                }),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, selected),
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('Download PDF'),
            ),
          ],
        ),
      );
    },
  );
}
