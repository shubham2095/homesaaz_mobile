import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:homesaaz_mobile/core/api_client.dart';
import 'package:homesaaz_mobile/core/auth_store.dart';
import 'package:homesaaz_mobile/core/providers.dart';
import 'package:homesaaz_mobile/features/access/access_provider.dart';
import 'package:homesaaz_mobile/features/item_stock/item_stock_screen.dart';
import 'package:homesaaz_mobile/features/item_stock/pdf_location.dart';

/// `GET /locations/all`, in the name order the server returns.
const _allLocations = <Map<String, dynamic>>[
  {'LocationID': 1, 'LocationName': '37 AVENUE'},
  {'LocationID': 8, 'LocationName': 'HOME SAAZ ( FBD )'},
  {'LocationID': 26, 'LocationName': 'HOMESAAZ DECORATORS'},
  {'LocationID': 99, 'LocationName': '   '}, // unnamed: never offered
  {'LocationID': 14, 'LocationName': 'HOMESAAZ (KRN )'},
];

const _admin = UserAccess(isAdmin: true, modules: {});

class _FakeStore implements AuthStore {
  @override
  Future<String?> readToken() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApi implements ApiClient {
  _FakeApi({this.locationsFail = false});
  final bool locationsFail;
  final pdfQueries = <Map<String, dynamic>>[];

  @override
  Future<dynamic> getData(String path, {Map<String, dynamic>? query}) async {
    if (path == '/itemstock/location-mapping') return [];
    if (path == '/locations/all') {
      if (locationsFail) throw ApiException('Server error');
      return _allLocations;
    }
    throw StateError('unexpected GET $path');
  }

  @override
  Future<Map<String, dynamic>> postRaw(String path, {Object? body}) async {
    if (path == '/itemstock/search') {
      return {
        'success': true,
        'data': {
          'ItemCode': 'KA8760',
          'CompanyName': 'KASA BELLA',
          'ItemName': 'BEDSHEET',
          'StkQty': 3,
          'branchWiseStock': <String, dynamic>{},
        },
      };
    }
    throw StateError('unexpected POST $path');
  }

  @override
  Future<List<int>> getBytes(String path,
      {Map<String, dynamic>? query,
      Duration receiveTimeout = const Duration(seconds: 150)}) async {
    pdfQueries.add({'path': path, ...?query});
    // Stop here: saving and opening the file needs real platform channels.
    throw ApiException('stop');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _settle(WidgetTester tester) async {
  // The screen has an endless animation somewhere, so pumpAndSettle never ends.
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<_FakeApi> _openScreen(WidgetTester tester,
    {UserAccess access = _admin, bool locationsFail = false}) async {
  tester.view.physicalSize = const Size(420, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _FakeApi(locationsFail: locationsFail);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStoreProvider.overrideWithValue(_FakeStore()),
      apiClientProvider.overrideWithValue(api),
      userAccessProvider.overrideWith((ref) async => access),
    ],
    child: const MaterialApp(home: ItemStockScreen()),
  ));
  await _settle(tester);
  await tester.enterText(find.byType(TextField), 'KA8760');
  await tester.tap(find.text('Search'));
  await _settle(tester);
  return api;
}

void main() {
  group('pdfLocationOptions', () {
    test('keeps named locations in server order and drops unnamed ones', () {
      final o = pdfLocationOptions(_allLocations, _admin);
      expect([for (final l in o) l.name], [
        '37 AVENUE',
        'HOME SAAZ ( FBD )',
        'HOMESAAZ DECORATORS',
        'HOMESAAZ (KRN )',
      ]);
      expect(o[1].id, 8);
    });

    test('a restricted user is offered only their locations', () {
      const user = UserAccess(isAdmin: false, modules: {}, locationIds: {8, 14});
      expect([for (final l in pdfLocationOptions(_allLocations, user)) l.id],
          [8, 14]);
    });

    test('numeric strings from SQL Server are fine; junk gives an empty list',
        () {
      expect(
          pdfLocationOptions([
            {'LocationID': '8', 'LocationName': 'FBD'}
          ], _admin).single.id,
          8);
      expect(pdfLocationOptions(null, _admin), isEmpty);
      expect(pdfLocationOptions({'data': 1}, _admin), isEmpty);
    });
  });

  group('pdfFileLabel', () {
    test('is the location name as is', () {
      expect(pdfFileLabel('HOME SAAZ ( FBD )'), 'HOME SAAZ ( FBD )');
      expect(pdfFileLabel('  LIVE n STYLE '), 'LIVE n STYLE');
    });
    test('characters a file name cannot hold become _', () {
      expect(pdfFileLabel('A/B:C*D?'), 'A_B_C_D_');
      expect(pdfFileLabel('   '), 'ItemStockReport');
    });
  });

  group('popup', () {
    Future<PdfLocation?> openDialog(WidgetTester tester, void Function(Future<PdfLocation?>) hold) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => hold(showPdfLocationDialog(
                context, pdfLocationOptions(_allLocations, _admin))),
            child: const Text('open'),
          ),
        ),
      ));
      return Future.value(null);
    }

    testWidgets('same wording as the web; first location preselected',
        (tester) async {
      late Future<PdfLocation?> result;
      await openDialog(tester, (f) => result = f);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Select Location'), findsOneWidget);
      expect(find.text('The PDF file will be named after the location you pick.'),
          findsOneWidget);
      expect(find.text('37 AVENUE'), findsOneWidget); // the preselected one

      await tester.tap(find.text('Download PDF'));
      await tester.pumpAndSettle();
      expect((await result)?.name, '37 AVENUE');
    });

    testWidgets('choosing another location returns that one', (tester) async {
      late Future<PdfLocation?> result;
      await openDialog(tester, (f) => result = f);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('HOME SAAZ ( FBD )').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download PDF'));
      await tester.pumpAndSettle();

      final picked = await result;
      expect(picked?.id, 8);
      expect(picked?.name, 'HOME SAAZ ( FBD )');
    });

    testWidgets('Cancel returns null', (tester) async {
      late Future<PdfLocation?> result;
      await openDialog(tester, (f) => result = f);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await result, isNull);
    });
  });

  group('Item Stock Report: PDF button', () {
    testWidgets('asks for a location, then requests the PDF with its id',
        (tester) async {
      final api = await _openScreen(tester);
      await tester.tap(find.text('PDF'));
      await _settle(tester);

      expect(find.text('Select Location'), findsOneWidget);
      expect(api.pdfQueries, isEmpty, reason: 'nothing is downloaded before a pick');

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await _settle(tester);
      await tester.tap(find.text('HOME SAAZ ( FBD )').last);
      await _settle(tester);
      await tester.tap(find.text('Download PDF'));
      await _settle(tester);

      expect(api.pdfQueries, [
        {'path': '/itemstock/download-pdf', 'itemCode': 'KA8760', 'locationId': 8},
      ]);
    });

    testWidgets('Cancel downloads nothing', (tester) async {
      final api = await _openScreen(tester);
      await tester.tap(find.text('PDF'));
      await _settle(tester);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);

      expect(api.pdfQueries, isEmpty);
      expect(find.text('Select Location'), findsNothing);
    });

    testWidgets('a restricted user only sees their own locations',
        (tester) async {
      await _openScreen(tester,
          access: const UserAccess(
              isAdmin: false, modules: {}, locationIds: {14}));
      await tester.tap(find.text('PDF'));
      await _settle(tester);

      expect(find.text('HOMESAAZ (KRN )'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await _settle(tester);
      expect(find.text('37 AVENUE'), findsNothing);
      expect(find.text('HOME SAAZ ( FBD )'), findsNothing);
    });

    testWidgets('if the locations cannot be loaded the PDF is still requested '
        '(the server names it)', (tester) async {
      final api = await _openScreen(tester, locationsFail: true);
      await tester.tap(find.text('PDF'));
      await _settle(tester);

      expect(find.text('Select Location'), findsNothing);
      expect(api.pdfQueries, [
        {'path': '/itemstock/download-pdf', 'itemCode': 'KA8760'},
      ]);
    });
  });
}
