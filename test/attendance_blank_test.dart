import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:homesaaz_mobile/core/api_client.dart';
import 'package:homesaaz_mobile/core/providers.dart';
import 'package:homesaaz_mobile/features/access/access_provider.dart';
import 'package:homesaaz_mobile/features/attendance/attendance_screen.dart';

const _blank = 'Select a filter and click "Apply Filter" to view attendance.';

class _FakeApi implements ApiClient {
  /// The query of every `GET /attendance` the screen made.
  final requests = <Map<String, dynamic>>[];

  @override
  Future<dynamic> getData(String path, {Map<String, dynamic>? query}) async {
    if (path == '/attendance/locations') return [];
    throw StateError('unexpected GET $path');
  }

  @override
  Future<Map<String, dynamic>> getRaw(String path,
      {Map<String, dynamic>? query,
      bool logoutOn401 = true,
      Duration? receiveTimeout}) async {
    expect(path, '/attendance');
    requests.add({...?query});
    return {
      'success': true,
      'page': 1,
      'perPage': 20,
      'totalPages': 1,
      'recordsFiltered': 1,
      'summary': {'total': 40, 'presentToday': 31, 'absentToday': 9, 'late': 4},
      'data': [
        {'SrNo': 1, 'EmployeeCode': 'E01', 'EmployeeName': 'ASHA VERMA', 'Today': 1},
      ],
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<_FakeApi> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _FakeApi();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(api),
      userAccessProvider.overrideWith(
          (ref) async => const UserAccess(isAdmin: true, modules: {})),
    ],
    child: const MaterialApp(home: AttendanceScreen()),
  ));
  await _settle(tester);
  return api;
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await _settle(tester);
}

void main() {
  testWidgets('opens blank: no request, zero cards, the web\'s message',
      (tester) async {
    final api = await _open(tester);
    expect(api.requests, isEmpty);
    expect(find.text(_blank), findsOneWidget);
    expect(find.text('0'), findsNWidgets(4)); // the four summary cards
    expect(find.text('ASHA VERMA'), findsNothing);
  });

  testWidgets('Apply Filter loads the data; applying again re-reads',
      (tester) async {
    final api = await _open(tester);
    await _tap(tester, 'Apply Filter');

    expect(api.requests.single['today'], 'present');
    expect(find.text('ASHA VERMA'), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
    expect(find.text(_blank), findsNothing);

    await _tap(tester, 'Apply Filter');
    expect(api.requests.length, 2);
  });

  testWidgets('Reset goes back to blank without asking the server',
      (tester) async {
    final api = await _open(tester);
    await _tap(tester, 'Apply Filter');
    await _tap(tester, 'Reset');

    expect(api.requests.length, 1);
    expect(find.text(_blank), findsOneWidget);
    expect(find.text('ASHA VERMA'), findsNothing);
    expect(find.text('0'), findsNWidgets(4));
  });

  testWidgets('tapping a summary card loads that status', (tester) async {
    final api = await _open(tester);
    await _tap(tester, 'ABSENT TODAY');
    expect(api.requests.single['today'], 'absent');
    expect(find.text('ASHA VERMA'), findsOneWidget);
  });

  testWidgets('typing a search loads, and the keyboard stays open',
      (tester) async {
    final api = await _open(tester);
    await tester.enterText(find.byType(TextField), 'asha');
    await _settle(tester);

    expect(api.requests.single['search'], 'asha');
    final box = tester.state<EditableTextState>(find.byType(EditableText));
    expect(box.widget.focusNode.hasFocus, isTrue,
        reason: 'the list rebuild must not drop the keyboard');
    expect(box.textEditingValue.text, 'asha');
  });

  testWidgets('emptying the search box on the blank screen stays blank',
      (tester) async {
    final api = await _open(tester);
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pump(const Duration(milliseconds: 100)); // before the debounce
    await tester.enterText(find.byType(TextField), '');
    await _settle(tester);

    expect(api.requests, isEmpty);
    expect(find.text(_blank), findsOneWidget);
  });
}
