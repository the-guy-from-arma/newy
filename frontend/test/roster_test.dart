import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gigos/roster_page.dart';
import 'package:gigos/shared.dart';

class RosterApi extends ApiClient {
  RosterApi() : super('test');
  final rows = <String, Map<String, dynamic>>{};
  final actions = <String>[];
  final missed = <String, dynamic>{
    'id': 'missed',
    'day': '2026-12-01',
    'status': 'no_show',
    'version': 1,
    'no_show_at': '2026-12-01T18:00:00Z',
    'transfer_owed': 15,
    'transfer_paid_at': null,
    'note': '',
  };
  @override
  Future<dynamic> request(String method, String path,
      {Map<String, dynamic>? body}) async {
    if (method == 'POST') {
      final id = path.split('/')[2];
      final row = id == 'missed'
          ? missed
          : rows.values.firstWhere((r) => r['id'] == id);
      final action = body!['action'] as String;
      actions.add(action);
      row['version'] = (row['version'] as int) + 1;
      if (action == 'keep') {
        row['reviewed_at'] = DateTime.now().toIso8601String();
      }
      if (action == 'cancel') row['status'] = 'canceled';
      if (action == 'restore') {
        row['status'] = 'assigned';
        row['reviewed_at'] = null;
      }
      if (action == 'paid') {
        row['transfer_owed'] = 0;
        row['transfer_paid_at'] = DateTime.now().toIso8601String();
      }
      return row;
    }
    final start = DateTime.parse(Uri.parse(path).queryParameters['start']!);
    final days = List.generate(14, (i) {
      final d = start.add(Duration(days: i)),
          key = start.add(Duration(days: i)).toIso8601String().substring(0, 10);
      final shift = d.weekday < 6
          ? rows.putIfAbsent(
              key,
              () => {
                    'id': 'shift-$key',
                    'day': key,
                    'status': 'assigned',
                    'version': 1,
                    'starts_at':
                        DateTime(d.year, d.month, d.day, 11).toIso8601String(),
                    'ends_at':
                        DateTime(d.year, d.month, d.day, 14).toIso8601String(),
                    'reviewed_at': null,
                    'transfer_owed': 0,
                    'note': '',
                  })
          : null;
      return {
        'day': key,
        'shift': shift,
        'reason': shift == null ? 'Unavailable · protected day' : null
      };
    });
    return {
      'days': days,
      'ledger': [missed],
      'transfer_owed': missed['transfer_owed'],
      'accountability_account': 'My savings',
      'timezone': 'America/New_York',
      'target_hours': 30
    };
  }
}

void main() {
  for (final width in [320.0, 1200.0]) {
    testWidgets(
        'assigned day/time roster fits $width and loads without a build-draft step',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = RosterApi();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: RosterPage(api: api, refreshTick: 0))));
      await tester.pumpAndSettle();
      expect(find.text('You’re on the schedule.'), findsOneWidget);
      expect(find.text('11:00 AM – 2:00 PM'), findsNWidgets(10));
      expect(find.text('OFF'), findsNWidgets(4));
      expect(find.text('Build two-week draft'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'check, X and swipe save choices immediately and advance to the next day',
      (tester) async {
    final api = RosterApi();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: RosterPage(api: api, refreshTick: 0))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Swipe my days'));
    await tester.tap(find.text('Swipe my days'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Keep this day'));
    await tester.tap(find.byTooltip('Keep this day'));
    await tester.pumpAndSettle();
    expect(api.actions.last, 'keep');
    expect(
        api.rows.values.where((r) => r['reviewed_at'] != null), hasLength(1));
    await tester.ensureVisible(find.byTooltip('Pass this day'));
    await tester.tap(find.byTooltip('Pass this day'));
    await tester.pumpAndSettle();
    expect(api.actions.last, 'cancel');
    await tester.ensureVisible(find.byTooltip('Keep this day'));
    final card = find.byWidgetPredicate((w) =>
        w is Card &&
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('swipe-'));
    await tester.drag(card, const Offset(160, 0));
    await tester.pumpAndSettle();
    expect(api.actions, ['keep', 'cancel', 'keep']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manual payment clears owed balance and retains attendance mark',
      (tester) async {
    final api = RosterApi();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: RosterPage(api: api, refreshTick: 0))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('I transferred \$15'), 600);
    await tester.ensureVisible(find.text('I transferred \$15'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I transferred \$15'));
    await tester.pumpAndSettle();
    expect(api.actions, ['paid']);
    expect(find.text('\$15 marked transferred manually'), findsOneWidget);
    expect(api.missed['no_show_at'], isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
