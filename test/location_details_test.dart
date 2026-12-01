import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:homesaaz_mobile/core/api_client.dart';
import 'package:homesaaz_mobile/core/providers.dart';
import 'package:homesaaz_mobile/features/documents/document_format.dart';
import 'package:homesaaz_mobile/features/locations/location_form.dart';
import 'package:homesaaz_mobile/features/locations/location_repository.dart';

const _stored = <String, dynamic>{
  'LocationID': 8,
  'Locationcode': 'FBD',
  'LocationName': 'FARIDABAD',
  'LocationAddress': 'Sector 35',
  'GST': '06AAFCV0519D1ZQ',
  'Color': '#DC3545',
  'DatabaseName': 'HOMESAAZ_FBD',
  'BankName': 'AU Small Finance Bank',
  'BankHolder': 'HOME SAAZ DECORATOR',
  'BankAccNo': '1111119810088899',
  'BankIFSC': 'AUBL0002456',
  'BankBranch': 'New Delhi',
};

/// The live API's shape: `/locations/{id}` has NO bank columns,
/// `/locations/all` has everything.
class _FakeApi implements ApiClient {
  _FakeApi({this.allFails = false, this.inAll = true});
  final bool allFails;
  final bool inAll;
  Map<String, dynamic>? saved;

  @override
  Future<dynamic> getData(String path, {Map<String, dynamic>? query}) async {
    if (path == '/locations/8') {
      return {
        for (final e in _stored.entries)
          if (!e.key.startsWith('Bank')) e.key: e.value,
      };
    }
    if (path == '/locations/all') {
      if (allFails) throw ApiException('Server error');
      return [
        {'LocationID': 1, 'LocationName': 'OTHER'},
        if (inAll) Map<String, dynamic>.of(_stored),
      ];
    }
    throw StateError('unexpected GET $path');
  }

  @override
  Future<Map<String, dynamic>> postForm(String path,
      {Map<String, dynamic> fields = const {},
      String? filePath,
      String fileField = 'file'}) async {
    saved = Map.of(fields);
    return {'success': true};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LocationRepository _repo(_FakeApi api) {
  final c = ProviderContainer(
      overrides: [apiClientProvider.overrideWithValue(api)]);
  addTearDown(c.dispose);
  return c.read(locationRepositoryProvider);
}

Future<_FakeApi> _openEditForm(WidgetTester tester, _FakeApi api) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api)],
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showLocationForm(context, locationId: 8),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return api;
}

Finder _box(String label) => find.ancestor(
    of: find.text(label), matching: find.byType(TextFormField));

Future<void> _tapSave(WidgetTester tester) async {
  // Close the "keyboard" first: a focused box scrolls itself back into view.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Save Location'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Save Location'));
  await tester.pumpAndSettle();
}

void main() {
  group('repository', () {
    test('getOne adds the bank columns that /locations/{id} leaves out',
        () async {
      final m = await _repo(_FakeApi()).getOne(8);
      for (final k in kLocationExtraFields) {
        expect(m[k], _stored[k], reason: k);
      }
    });

    test('getOne refuses to hand out a half-filled location', () async {
      await expectLater(_repo(_FakeApi(allFails: true)).getOne(8),
          throwsA(isA<ApiException>()));
      await expectLater(_repo(_FakeApi(inAll: false)).getOne(8),
          throwsA(isA<ApiException>()));
    });
  });

  group('edit form', () {
    testWidgets(
        'saving after changing only the name keeps the sales database and bank '
        'details', (tester) async {
      final api = await _openEditForm(tester, _FakeApi());
      await tester.enterText(_box('Location Name *'), 'FARIDABAD NEW');
      await _tapSave(tester);

      expect(api.saved, isNotNull);
      expect(api.saved!['LocationName'], 'FARIDABAD NEW');
      for (final k in kLocationExtraFields) {
        expect(api.saved![k], _stored[k], reason: k);
      }
    });

    testWidgets('sales database and IFSC are upper-cased; a cleared box is sent '
        'empty', (tester) async {
      final api = await _openEditForm(tester, _FakeApi());
      await tester.enterText(_box('Sales Database'), 'homesaaz_ljp');
      await tester.enterText(_box('IFSC Code'), 'aubl0009999');
      await tester.enterText(_box('Bank Name'), '');
      await _tapSave(tester);

      expect(api.saved!['DatabaseName'], 'HOMESAAZ_LJP');
      expect(api.saved!['BankIFSC'], 'AUBL0009999');
      expect(api.saved!['BankName'], '');
    });

    testWidgets('values the server would reject are stopped in the form',
        (tester) async {
      final api = await _openEditForm(tester, _FakeApi());
      await tester.enterText(_box('Sales Database'), 'bad name;drop');
      await tester.enterText(_box('A/C No.'), '12#45');
      await _tapSave(tester);

      expect(api.saved, isNull);
      expect(find.text('Only letters, numbers and _'), findsOneWidget);
      expect(find.text('Only letters, numbers, spaces and -'), findsOneWidget);
    });

    testWidgets('if the current details cannot be read there is no Save button',
        (tester) async {
      final api = await _openEditForm(tester, _FakeApi(allFails: true));
      expect(find.text('Save Location'), findsNothing);
      expect(find.text('Server error'), findsOneWidget);
      expect(api.saved, isNull);
    });
  });

  test('document list hides the internal RowKey column, like the web', () {
    expect(
      docTableColumns(['DocKey', 'RowKey', 'DocDate', 'PartyName', 'Amount']),
      ['DocDate', 'PartyName', 'Amount'],
    );
    // Doc types without a RowKey keep all their columns, PrimaryKey included.
    expect(docTableColumns(['DocKey', 'DocDate', 'PrimaryKey']),
        ['DocDate', 'PrimaryKey']);
  });
}
