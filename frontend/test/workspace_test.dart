import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gigos/app_theme.dart';
import 'package:gigos/planner.dart';
import 'package:gigos/preferences_page.dart';
import 'package:gigos/shared.dart';
import 'package:gigos/shift_entry.dart';

class WorkspaceApi extends ApiClient {
  WorkspaceApi() : super('test');
  Map<String, dynamic>? lastShift;
  Map<String, dynamic> profile = {
    'version': 0,
    'timezone': 'America/New_York',
    'target_hours': 30,
    'focus': 'earnings',
    'goal_title': 'Build my emergency fund',
    'earnings_target': 750,
    'hourly_estimate': 25,
    'planning_notes': 'Protect my weekends',
    'mileage_mode': 'manual',
    'theme_mode': 'system',
    'availability': [
      for (var d = 0; d < 5; d++) {'day': d, 'start_hour': 9, 'end_hour': 18}
    ]
  };
  @override
  Future<dynamic> request(String method, String path,
      {Map<String, dynamic>? body}) async {
    if (path == '/preferences') {
      if (method == 'PUT') {
        profile = {...body!, 'version': (profile['version'] as int) + 1};
      }
      return profile;
    }
    if (path == '/shifts') {
      lastShift = body;
      return {'id': 1, ...body!};
    }
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    return {
      'plan': {
        ...profile,
        'version': 0,
        'blocks': [
          for (var d = 0; d < 5; d++)
            {
              'id': 'work-$d',
              'title': d == 0 ? 'Lunch shift · Downtown' : 'Gig earnings block',
              'kind': 'work',
              'locked': false,
              'notes': '',
              'start': monday
                  .add(Duration(days: d, hours: 11))
                  .toUtc()
                  .toIso8601String(),
              'end': monday
                  .add(Duration(days: d, hours: 12))
                  .toUtc()
                  .toIso8601String()
            },
          {
            'id': 'personal',
            'title': 'Dinner with friends',
            'kind': 'event',
            'locked': true,
            'notes': '',
            'start': monday
                .add(const Duration(days: 2, hours: 18))
                .toUtc()
                .toIso8601String(),
            'end': monday
                .add(const Duration(days: 2, hours: 19))
                .toUtc()
                .toIso8601String()
          },
        ],
        'ideas': [
          {
            'id': 'idea',
            'title': 'Launch the weekend project',
            'minutes': 90,
            'priority': 'high'
          }
        ]
      },
      'completed_hours': 12,
      'earned': 325,
      'shift_count': 3,
      'profile': profile,
      'availability_conflicts': [],
      'gemini_available': false
    };
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
        'overview renders in ${mode.name} with earnings and protected availability',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      AppTheme.mode.value = mode;
      final dir = Platform.environment['GIGOS_PREVIEW_DIR'];
      if (dir != null) {
        await tester.runAsync(() async {
          for (final entry in {
            'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
            'MaterialIcons':
                '../../flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'
          }.entries) {
            final font = File(entry.value);
            if (await font.exists()) {
              final loader = FontLoader(entry.key)
                ..addFont(Future.value(
                    ByteData.sublistView(await font.readAsBytes())));
              await loader.load();
            }
          }
        });
      }
      final key = GlobalKey();
      await tester.pumpWidget(WorkspaceApp(
          home: RepaintBoundary(
              key: key,
              child: Scaffold(
                  body: PlannerPage(api: WorkspaceApi(), refreshTick: 0)))));
      await tester.pumpAndSettle();
      expect(find.text('Build my emergency fund'), findsOneWidget);
      expect(find.text('\$325'), findsOneWidget);
      expect(find.text('5 / 7'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(Theme.of(tester.element(find.byType(PlannerPage))).brightness,
          mode == ThemeMode.dark ? Brightness.dark : Brightness.light);
      if (dir != null) {
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$dir/gigos-${mode.name}-preview.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());
      AppTheme.mode.value = ThemeMode.system;
      AppPalette.dark = false;
    });
  }

  testWidgets('Saturday stays unavailable when recurring preferences are saved',
      (tester) async {
    final api = WorkspaceApi();
    await tester.binding.setSurfaceSize(const Size(390, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: PreferencesPage(api: api)));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<Checkbox>(find.byKey(const ValueKey('available-5')))
            .value,
        isFalse);
    await tester.tap(find.byKey(const ValueKey('available-0')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Lunch or dinner rush'), 250,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Lunch or dinner rush'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lunch or dinner rush'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dinner Dash · 5–9 pm').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Save my preferences'), 350,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save my preferences'));
    await tester.pumpAndSettle();
    final days = (api.profile['availability'] as List).map((a) => a['day']);
    expect(days.contains(5), isFalse);
    expect(days.contains(0), isFalse);
    expect(api.profile['version'], 1);
    expect(api.profile['max_shift_minutes'], 240);
    expect(api.profile['max_shifts_per_day'], 1);
    expect(api.profile['rush_preset'], 'dinner');
  });

  testWidgets(
      'completed shift saves explicit times, earnings, and odometer mileage',
      (tester) async {
    final api = WorkspaceApi();
    await tester.binding.setSurfaceSize(const Size(390, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: ShiftEntryPage(api: api)));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(
            TextFormField, 'Total gross earnings (including tips)'),
        '125');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Tips included in that total'),
        '25');
    await tester.ensureVisible(find.text('Use odometer readings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Starting odometer'), '50000');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Ending odometer'), '50042.5');
    await tester.ensureVisible(find.text('Save shift'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save shift'));
    await tester.pumpAndSettle();
    expect(api.lastShift!['miles'], 42.5);
    expect(api.lastShift!['gross_earnings'], 125);
    expect(api.lastShift!['tips'], 25);
    expect(
        DateTime.parse(api.lastShift!['ended_at'] as String)
            .isAfter(DateTime.parse(api.lastShift!['started_at'] as String)),
        isTrue);
    expect(tester.takeException(), isNull);
  });
}
