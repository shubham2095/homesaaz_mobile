import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:homesaaz_mobile/core/paged_response.dart';
import 'package:homesaaz_mobile/features/locations/location_list_screen.dart';
import 'package:homesaaz_mobile/features/locations/location_repository.dart';

class _FakeRepo extends LocationRepository {
  _FakeRepo(super.ref);

  @override
  Future<PagedResponse<LocationRow>> list(int page, String search) async =>
      PagedResponse(
        items: [
          LocationRow({
            'LocationID': 8,
            'Locationcode': 'FBD',
            'LocationName': 'FARIDABAD',
            'LocationAddress': 'Sector 35, Faridabad',
            'GSTDisplay': '06AAFCV0519D1ZQ',
            'DatabaseName': 'HOMESAAZDECO_LJP',
            'Color': '#DC3545',
          }),
        ],
        meta: const PageMeta(page: 1, perPage: 20, total: 1, lastPage: 1),
      );
}

Future<void> _show(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      locationRepositoryProvider.overrideWith((ref) => _FakeRepo(ref)),
    ],
    child: const MaterialApp(home: LocationListScreen()),
  ));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  for (final width in [320.0, 360.0, 411.0, 800.0]) {
    testWidgets('location table has no overflow at ${width.toInt()}px',
        (tester) async {
      await _show(tester, width);
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Edit'), findsOneWidget);
      expect(find.byTooltip('Delete'), findsOneWidget);
    });
  }

  testWidgets('search sits above the table header, rows below it (like the web)',
      (tester) async {
    await _show(tester, 360);
    final search = tester.getTopLeft(find.byType(TextField)).dy;
    final header = tester.getTopLeft(find.text('Sales Database')).dy;
    final row = tester.getTopLeft(find.text('HOMESAAZDECO_LJP')).dy;
    expect(search, lessThan(header));
    expect(header, lessThan(row));
  });
}
