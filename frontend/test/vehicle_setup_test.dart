import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gigos/shared.dart';
import 'package:gigos/vehicle_setup.dart';

class VehicleApi extends ApiClient {
  VehicleApi() : super('test');
  Map<String, dynamic>? saved;
  @override
  Future<dynamic> request(String method, String path,
      {Map<String, dynamic>? body}) async {
    if (method == 'POST') {
      saved = body;
      return {...body!, 'id': 12};
    }
    if (path == '/vehicles') return <dynamic>[];
    return <dynamic>[
      {
        'id': 1,
        'year': 2024,
        'make': 'Toyota',
        'model': 'Prius',
        'mpg_city': '57',
        'mpg_highway': '56',
        'mpg_combined': '57',
        'fuel_type': 'gasoline'
      },
      {
        'id': 2,
        'year': 2024,
        'make': 'Ford',
        'model': 'Escape',
        'mpg_city': '27',
        'mpg_highway': '34',
        'mpg_combined': '30',
        'fuel_type': 'gasoline'
      },
    ];
  }
}

void main() {
  testWidgets('search autofills vehicle and editing switches to custom data',
      (tester) async {
    final api = VehicleApi();
    await tester.binding.setSurfaceSize(const Size(390, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: VehicleSetupPage(api: api)));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Search vehicle catalog'), 'prius');
    await tester.pumpAndSettle();
    expect(find.text('2024 Toyota Prius'), findsOneWidget);
    expect(find.text('2024 Ford Escape'), findsNothing);
    await tester.tap(find.text('2024 Toyota Prius'));
    await tester.pumpAndSettle();
    expect(find.text('Catalog details filled in · Edit any field to customize'),
        findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Model / trim'), 'Prius Custom');
    await tester.scrollUntilVisible(find.text('Save & use this vehicle'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Save & use this vehicle'));
    await tester.pumpAndSettle();
    expect(api.saved!['model'], 'Prius Custom');
    expect(api.saved!.containsKey('catalog_id'), isFalse);
    expect(api.saved!['mpg_combined'], 57);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom vehicle entry supports makes absent from the index',
      (tester) async {
    final api = VehicleApi();
    await tester.binding.setSurfaceSize(const Size(320, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: VehicleSetupPage(api: api)));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Make'), 'Custom Brand');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Model / trim'), 'My Model');
    await tester.enterText(find.widgetWithText(TextFormField, 'Year'), '2016');
    await tester
        .ensureVisible(find.widgetWithText(TextFormField, 'Combined MPG'));
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Combined MPG'), '25');
    await tester.ensureVisible(find.text('Save & use this vehicle'));
    await tester.tap(find.text('Save & use this vehicle'));
    await tester.pumpAndSettle();
    expect(api.saved!['make'], 'Custom Brand');
    expect(api.saved!['year'], 2016);
    expect(api.saved!['mpg_city'], 25);
    expect(api.saved!['mpg_highway'], 25);
    expect(tester.takeException(), isNull);
  });
}
