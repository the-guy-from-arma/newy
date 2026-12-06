import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gigos/planner.dart';
import 'package:gigos/shared.dart';

class PlannerApi extends ApiClient {
  PlannerApi() : super('test');
  Map<String, dynamic> plan = {
    'version': 0,
    'timezone': 'America/New_York',
    'target_hours': 30,
    'availability': <dynamic>[],
    'blocks': <dynamic>[],
    'ideas': <dynamic>[],
  };
  Map<String, dynamic> profile = {
    'version': 0,
    'timezone': 'America/New_York',
    'target_hours': 30,
    'availability': <dynamic>[],
    'focus': 'balanced',
    'goal_title': '',
    'earnings_target': 0,
    'hourly_estimate': 25,
    'planning_notes': '',
    'mileage_mode': 'manual',
    'theme_mode': 'system'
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
    if (method == 'GET') {
      return {'plan': plan, 'completed_hours': 4, 'gemini_available': false};
    }
    if (method == 'PUT') {
      plan = {...body!, 'version': (plan['version'] as int) + 1};
      return plan;
    }
    return {
      'suggestion': {
        'blocks': <dynamic>[],
        'explanation': 'No available hours.'
      },
      'engine': 'local',
      'planned_hours': 0,
      'shortfall_hours': 30
    };
  }
}

void main() {
  for (final width in [320.0, 1200.0]) {
    testWidgets('planner and availability fit ${width.toInt()}px',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
          home:
              Scaffold(body: PlannerPage(api: PlannerApi(), refreshTick: 0))));
      await tester.pumpAndSettle();
      expect(find.text('0.0 / 30'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Availability and target'));
      await tester.pumpAndSettle();
      expect(find.text('Your work preferences'), findsOneWidget);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('idea entry persists and planner preview remains a draft',
      (tester) async {
    final api = PlannerApi();
    await tester.binding.setSurfaceSize(const Size(1000, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: PlannerPage(api: api, refreshTick: 0))));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.widgetWithText(OutlinedButton, 'Capture idea'));
    await tester.tap(find.widgetWithText(OutlinedButton, 'Capture idea'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Build my business');
    await tester.tap(find.text('Add idea').last);
    await tester.pumpAndSettle();
    expect((api.plan['ideas'] as List).single['title'], 'Build my business');
    await tester.ensureVisible(find.text('Build local plan'));
    await tester.tap(find.text('Build local plan'));
    await tester.pumpAndSettle();
    expect(find.text('Review your local draft'), findsOneWidget);
    expect(api.plan['blocks'], isEmpty);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('event entry fits a small screen and saves its title',
      (tester) async {
    final api = PlannerApi();
    await tester.binding.setSurfaceSize(const Size(320, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: PlannerPage(api: api, refreshTick: 0))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add event / work'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add event / work'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField).at(1), 'Family appointment');
    await tester.ensureVisible(find.text('Save block'));
    await tester.tap(find.text('Save block'));
    await tester.pumpAndSettle();
    expect((api.plan['blocks'] as List).single['title'], 'Family appointment');
    await tester.pump(const Duration(seconds: 2));
  });
}
