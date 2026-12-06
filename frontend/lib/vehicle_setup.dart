import 'package:flutter/material.dart';
import 'shared.dart';

class VehicleSetupPage extends StatefulWidget {
  const VehicleSetupPage({super.key, required this.api});
  final ApiClient api;

  @override
  State<VehicleSetupPage> createState() => _VehicleSetupPageState();
}

class _VehicleSetupPageState extends State<VehicleSetupPage> {
  final form = GlobalKey<FormState>();
  final make = TextEditingController();
  final model = TextEditingController();
  final year = TextEditingController();
  final nickname = TextEditingController();
  final city = TextEditingController();
  final highway = TextEditingController();
  final combined = TextEditingController();
  final fuelPrice = TextEditingController(text: '3.50');
  List<Map<String, dynamic>> catalog = [];
  List<Map<String, dynamic>> vehicles = [];
  int? catalogId;
  String fuelType = 'gasoline';
  bool loading = true;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    for (final c in [
      make,
      model,
      year,
      nickname,
      city,
      highway,
      combined,
      fuelPrice
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    try {
      final results = await Future.wait([
        widget.api.request('GET', '/vehicles/catalog'),
        widget.api.request('GET', '/vehicles')
      ]);
      if (!mounted) return;
      setState(() {
        catalog = (results[0] as List)
            .map((c) => Map<String, dynamic>.from(c as Map))
            .toList();
        vehicles = (results[1] as List)
            .map((c) => Map<String, dynamic>.from(c as Map))
            .toList();
      });
    } catch (e) {
      if (mounted) {
        setState(() => error =
            'Could not load saved vehicles or suggestions. You can still enter a custom vehicle. $e');
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String label(Map<String, dynamic> car) =>
      '${car['year']} ${car['make']} ${car['model']}';

  void select(Map<String, dynamic> car) {
    setState(() {
      catalogId = car['id'] as int;
      make.text = car['make'] as String;
      model.text = car['model'] as String;
      year.text = car['year'].toString();
      city.text = car['mpg_city'].toString();
      highway.text = car['mpg_highway'].toString();
      combined.text = car['mpg_combined'].toString();
      fuelType = car['fuel_type'] as String? ?? 'gasoline';
    });
  }

  void changed(String _) => setState(() => catalogId = null);

  String? positive(String? value,
      {bool optional = false, double maximum = 999.9}) {
    if (optional && (value ?? '').trim().isEmpty) return null;
    final number = double.tryParse(value ?? '');
    return number == null || !number.isFinite || number <= 0 || number > maximum
        ? 'Enter a number above 0, up to $maximum'
        : null;
  }

  Future<void> saveVehicle() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final mpg = double.parse(combined.text);
      final vehicle = await widget.api.request('POST', '/vehicles', body: {
        if (catalogId != null) 'catalog_id': catalogId,
        'year': int.parse(year.text),
        'make': make.text.trim(),
        'model': model.text.trim(),
        'nickname': nickname.text.trim().isEmpty ? null : nickname.text.trim(),
        'mpg_city': double.tryParse(city.text) ?? mpg,
        'mpg_highway': double.tryParse(highway.text) ?? mpg,
        'mpg_combined': mpg,
        'fuel_type': fuelType,
        'fuel_price_per_gallon': double.parse(fuelPrice.text),
        'is_active': true,
      }) as Map<String, dynamic>;
      if (mounted) Navigator.of(context).pop(vehicle);
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> setVehicleActive(Map<String, dynamic> vehicle) async {
    setState(() => saving = true);
    try {
      final active =
          await widget.api.request('PATCH', '/vehicles/${vehicle['id']}/active')
              as Map<String, dynamic>;
      if (mounted) Navigator.of(context).pop(active);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget field(TextEditingController c, String name,
          {bool numeric = false,
          int? maxLength,
          String? Function(String?)? validator}) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextFormField(
            controller: c,
            enabled: !saving,
            onChanged: changed,
            maxLength: maxLength,
            keyboardType: numeric
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.text,
            validator: validator,
            decoration: InputDecoration(labelText: name)),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('My vehicle')),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Form(
                    key: form,
                    child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                        children: [
                          if (error != null)
                            Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(error!,
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error))),
                          const Text('Find your vehicle or enter your own',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 24)),
                          const SizedBox(height: 8),
                          const Text(
                              'Search the common-vehicle index to autofill details, or type any make, model, and year below. Catalog MPG is a starting estimate; edit it to match your vehicle.'),
                          const SizedBox(height: 18),
                          Autocomplete<Map<String, dynamic>>(
                            displayStringForOption: label,
                            optionsBuilder: (entry) {
                              final words = entry.text
                                  .toLowerCase()
                                  .trim()
                                  .split(RegExp(r'\s+'));
                              return catalog
                                  .where((car) => words.every((word) =>
                                      label(car).toLowerCase().contains(word)))
                                  .take(30);
                            },
                            onSelected: select,
                            fieldViewBuilder:
                                (context, controller, focus, submit) =>
                                    TextField(
                              controller: controller,
                              focusNode: focus,
                              enabled: !saving,
                              decoration: const InputDecoration(
                                  labelText: 'Search vehicle catalog',
                                  hintText: 'Try Toyota Prius or 2024 Ford',
                                  prefixIcon: Icon(Icons.search)),
                            ),
                            optionsViewBuilder:
                                (context, onSelected, options) => Align(
                                    alignment: Alignment.topLeft,
                                    child: Material(
                                      elevation: 4,
                                      borderRadius: BorderRadius.circular(16),
                                      child: SizedBox(
                                          width: (MediaQuery.sizeOf(context)
                                                      .width -
                                                  32)
                                              .clamp(0.0, 688.0),
                                          height: 240,
                                          child: ListView(
                                              padding: const EdgeInsets.all(8),
                                              children: [
                                                for (final car in options)
                                                  ListTile(
                                                    title: Text(label(car)),
                                                    subtitle: Text(
                                                        '${car['mpg_combined']} MPG combined'),
                                                    onTap: () =>
                                                        onSelected(car),
                                                  )
                                              ])),
                                    )),
                          ),
                          const SizedBox(height: 12),
                          Text(
                              catalogId == null
                                  ? 'Custom vehicle details'
                                  : 'Catalog details filled in · Edit any field to customize',
                              style: const TextStyle(
                                  color: AppPalette.mint,
                                  fontWeight: FontWeight.w700)),
                          field(make, 'Make',
                              maxLength: 80,
                              validator: (v) => (v ?? '').trim().isEmpty
                                  ? 'Enter a make'
                                  : null),
                          field(model, 'Model / trim',
                              maxLength: 120,
                              validator: (v) => (v ?? '').trim().isEmpty
                                  ? 'Enter a model'
                                  : null),
                          field(year, 'Year', numeric: true, validator: (v) {
                            final y = int.tryParse(v ?? '');
                            return y == null || y < 1980 || y > 2035
                                ? 'Enter a year from 1980 to 2035'
                                : null;
                          }),
                          field(nickname, 'Nickname (optional)', maxLength: 80),
                          field(combined, 'Combined MPG',
                              numeric: true, validator: positive),
                          field(city, 'City MPG (optional)',
                              numeric: true,
                              validator: (v) => positive(v, optional: true)),
                          field(highway, 'Highway MPG (optional)',
                              numeric: true,
                              validator: (v) => positive(v, optional: true)),
                          const SizedBox(height: 4),
                          const Text(
                              'If city or highway MPG is blank, your combined MPG is used. Fuel estimates use combined MPG.',
                              style: TextStyle(
                                  color: AppPalette.muted, fontSize: 12)),
                          field(fuelPrice, 'Fuel price per gallon',
                              numeric: true,
                              validator: (v) => positive(v, maximum: 9999.99)),
                          const SizedBox(height: 18),
                          FilledButton.icon(
                              onPressed: saving ? null : saveVehicle,
                              icon: const Icon(Icons.directions_car),
                              label: Text(saving
                                  ? 'Saving…'
                                  : 'Save & use this vehicle')),
                          const SizedBox(height: 24),
                          Text('Your saved vehicles',
                              style: Theme.of(context).textTheme.titleLarge),
                          if (vehicles.isEmpty)
                            const Padding(
                                padding: EdgeInsets.only(top: 8),
                                child: Text(
                                    'Your vehicles will appear here after you save them.')),
                          for (final car in vehicles)
                            Card(
                                margin: const EdgeInsets.only(top: 10),
                                child: ListTile(
                                  title: Text(label(car)),
                                  subtitle: Text(
                                      '${car['mpg_combined']} MPG · ${car['fuel_price_per_gallon']}/gal'),
                                  trailing: car['is_active'] == true
                                      ? const Text('Active')
                                      : TextButton(
                                          onPressed: saving
                                              ? null
                                              : () => setVehicleActive(car),
                                          child: const Text('Use')),
                                )),
                        ])),
              )),
      );
}
