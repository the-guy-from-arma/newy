import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gigos/fortnight.dart';
import 'package:gigos/shared.dart';

class FortnightApi extends ApiClient {
  FortnightApi() : super('test');
  final weeks = <String, Map<String, dynamic>>{};
  bool failSecondSave = false;
  @override
  Future<dynamic> request(String method, String path,
      {Map<String, dynamic>? body}) async {
    final k = path.split('/')[3];
    final plan = weeks.putIfAbsent(
        k,
        () => {
              'version': 0,
              'target_hours': 30,
              'timezone': 'America/New_York',
              'availability': [
                {'day': 0, 'start_hour': 11, 'end_hour': 14}
              ],
              'blocks': <dynamic>[],
              'ideas': <dynamic>[],
            });
    if (method == 'GET') return {'plan': plan};
    if (method == 'PUT') {
      if (failSecondSave && k == '2030-01-14') {
        throw Exception('This week changed. Reload before saving.');
      }
      weeks[k] = {...body!, 'version': (plan['version'] as int) + 1};
      return weeks[k];
    }
    return {
      'engine': 'local',
      'planned_hours': 1.33,
      'shortfall_hours': 28.67,
      'suggestion': {
        'explanation': 'Draft',
        'blocks': [
          if ((plan['blocks'] as List).isEmpty)
            {
              'id': 'shift-$k',
              'title': 'Lunch work',
              'kind': 'work',
              'start': '${k}T11:00:00',
              'end': '${k}T12:20:00',
              'locked': false,
            }
        ]
      }
    };
  }
}

void main() {
  for (final width in [320.0, 1200.0]) {
    testWidgets(
        'two weeks show 14 dates, review and persist independently at $width',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = FortnightApi();
      Widget page() => MaterialApp(
          home: FortnightPage(api: api, firstWeek: DateTime(2030, 1, 7)));
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      for (var d = 7; d <= 20; d++) {
        expect(
            find.byKey(ValueKey('day-2030-01-${d.toString().padLeft(2, '0')}')),
            findsOneWidget);
      }
      expect(find.text('Unavailable · protected day'), findsNWidgets(12));
      await tester.tap(find.text('Build two-week draft'));
      await tester.pumpAndSettle();
      expect(
          api.weeks.values.every((p) => (p['blocks'] as List).isEmpty), isTrue);
      expect(
          find.text('Draft only · nothing new is saved yet.'), findsOneWidget);
      await tester.ensureVisible(find.text('Accept & save both weeks'));
      await tester.tap(find.text('Accept & save both weeks'));
      await tester.pumpAndSettle();
      expect(api.weeks.keys, containsAll(['2030-01-07', '2030-01-14']));
      expect(api.weeks.values.every((p) => (p['blocks'] as List).length == 1),
          isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.text('Saved · 1.3 / 30 work hours'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'second-week conflict preserves the first saved week and reports partial save',
      (tester) async {
    final api = FortnightApi()..failSecondSave = true;
    await tester.pumpWidget(MaterialApp(
        home: FortnightPage(api: api, firstWeek: DateTime(2030, 1, 7))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Build two-week draft'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Accept & save both weeks'));
    await tester.tap(find.text('Accept & save both weeks'));
    await tester.pumpAndSettle();
    expect((api.weeks['2030-01-07']!['blocks'] as List), hasLength(1));
    expect((api.weeks['2030-01-14']!['blocks'] as List), isEmpty);
    expect(find.textContaining('1 week saved.'), findsOneWidget);
    await tester.ensureVisible(find.text('Reload both weeks'));
    await tester.tap(find.text('Reload both weeks'));
    await tester.pumpAndSettle();
    expect(find.text('Saved · 1.3 / 30 work hours'), findsOneWidget);
    expect(find.text('Saved · 0.0 / 30 work hours'), findsOneWidget);
  });
}
