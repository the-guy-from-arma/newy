import 'package:flutter/material.dart';
import 'shared.dart';
import 'app_theme.dart';

class PreferencesPage extends StatefulWidget {
  const PreferencesPage({super.key, required this.api});
  final ApiClient api;
  @override
  State<PreferencesPage> createState() => _PreferencesPageState();
}

class _PreferencesPageState extends State<PreferencesPage> {
  final form = GlobalKey<FormState>();
  Map<String, dynamic>? profile;
  final title = TextEditingController();
  final target = TextEditingController();
  final rate = TextEditingController();
  final notes = TextEditingController();
  final zone = TextEditingController();
  final accountability = TextEditingController();
  bool busy = true;
  String? error;
  final days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday'
  ];

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    for (final c in [title, target, rate, notes, zone, accountability]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.request('GET', '/preferences')
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        profile = {
          'max_shift_minutes': 240,
          'min_shift_gap_minutes': 120,
          'max_shifts_per_day': 1,
          'rush_preset': 'both',
          'humor_enabled': true,
          ...result,
        };
        title.text = result['goal_title'] as String? ?? '';
        target.text = '${result['earnings_target'] ?? 0}';
        rate.text = '${result['hourly_estimate'] ?? 25}';
        notes.text = result['planning_notes'] as String? ?? '';
        zone.text = result['timezone'] as String? ?? 'America/New_York';
        accountability.text = result['accountability_account'] as String? ??
            'My separate account';
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.request('PUT', '/preferences', body: {
        ...profile!,
        'goal_title': title.text.trim(),
        'earnings_target': double.parse(target.text),
        'hourly_estimate': double.parse(rate.text),
        'planning_notes': notes.text.trim(),
        'accountability_account': accountability.text.trim(),
        'timezone': zone.text.trim()
      });
      await AppTheme.setMode(profile!['theme_mode'] as String? ?? 'system');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget section(String title, String subtitle, List<Widget> children) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Card(
              child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 6),
                        Text(subtitle,
                            style: TextStyle(color: AppPalette.muted)),
                        const SizedBox(height: 18),
                        ...children
                      ]))));
  String? number(String? value, double min, double max) {
    final n = double.tryParse(value ?? '');
    return n == null || !n.isFinite || n < min || n > max
        ? 'Enter a number from $min to $max'
        : null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Your work preferences')),
        body: busy && profile == null
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Form(
                    key: form,
                    child:
                        ListView(padding: const EdgeInsets.all(20), children: [
                      if (error != null)
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(18),
                                child: Column(children: [
                                  Text(error!,
                                      style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error)),
                                  TextButton(
                                      onPressed: busy ? null : load,
                                      child: const Text('Reload settings'))
                                ]))),
                      if (profile != null) ...[
                        section(
                            'Availability that means something.',
                            'These are recurring rules for every week. An unchecked day is never assigned by either planner.',
                            [
                              for (var d = 0; d < 7; d++)
                                Builder(builder: (context) {
                                  final available =
                                      (profile!['availability'] as List)
                                          .cast<Map<String, dynamic>>();
                                  final matches =
                                      available.where((a) => a['day'] == d);
                                  final window =
                                      matches.isEmpty ? null : matches.first;
                                  return Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                          color: window == null
                                              ? AppPalette.cream
                                              : AppPalette.bluePale,
                                          borderRadius:
                                              BorderRadius.circular(14)),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(children: [
                                              Checkbox(
                                                  key: ValueKey('available-$d'),
                                                  value: window != null,
                                                  onChanged: busy
                                                      ? null
                                                      : (v) => setState(() {
                                                            available.removeWhere(
                                                                (a) =>
                                                                    a['day'] ==
                                                                    d);
                                                            if (v == true) {
                                                              available.add({
                                                                'day': d,
                                                                'start_hour': 9,
                                                                'end_hour': 18
                                                              });
                                                            }
                                                            profile![
                                                                    'availability'] =
                                                                available;
                                                          })),
                                              Expanded(
                                                  child: Text(days[d],
                                                      style: const TextStyle(
                                                          fontWeight: FontWeight
                                                              .w700))),
                                              Text(
                                                  window == null
                                                      ? 'Unavailable'
                                                      : 'Available',
                                                  style: TextStyle(
                                                      color: AppPalette.muted,
                                                      fontSize: 12))
                                            ]),
                                            if (window != null)
                                              Wrap(
                                                  spacing: 12,
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  children: [
                                                    const Text('From'),
                                                    DropdownButton<int>(
                                                        value:
                                                            window['start_hour']
                                                                as int,
                                                        items: List.generate(
                                                            24,
                                                            (h) => DropdownMenuItem(
                                                                value: h,
                                                                child: Text(
                                                                    '${h.toString().padLeft(2, '0')}:00'))),
                                                        onChanged: busy
                                                            ? null
                                                            : (v) =>
                                                                setState(() {
                                                                  window['start_hour'] =
                                                                      v;
                                                                  if ((window['end_hour']
                                                                          as int) <=
                                                                      v!) {
                                                                    window['end_hour'] =
                                                                        v + 1;
                                                                  }
                                                                })),
                                                    const Text('to'),
                                                    DropdownButton<int>(
                                                        value:
                                                            window['end_hour']
                                                                as int,
                                                        items: List.generate(
                                                            24 -
                                                                (window['start_hour']
                                                                    as int),
                                                            (i) {
                                                          final h = i +
                                                              (window['start_hour']
                                                                  as int) +
                                                              1;
                                                          return DropdownMenuItem(
                                                              value: h,
                                                              child: Text(
                                                                  '${h.toString().padLeft(2, '0')}:00'));
                                                        }),
                                                        onChanged: busy
                                                            ? null
                                                            : (v) => setState(
                                                                () => window[
                                                                        'end_hour'] =
                                                                    v)),
                                                  ]),
                                          ]));
                                }),
                              const SizedBox(height: 12),
                              TextFormField(
                                  controller: zone,
                                  enabled: !busy,
                                  decoration: const InputDecoration(
                                      labelText: 'Availability timezone',
                                      helperText:
                                          'IANA timezone, e.g. America/New_York'),
                                  validator: (v) => (v ?? '').trim().isEmpty
                                      ? 'Enter your timezone'
                                      : null),
                            ]),
                        section(
                            'Rush hour. Not a survival challenge.',
                            'Choose a recurring window, then replan your week. Presets are clipped to your availability. Breaks count toward the shift limit. A 30-hour target may leave a shortfall.',
                            [
                              DropdownButtonFormField<String>(
                                  initialValue:
                                      profile!['rush_preset'] as String? ??
                                          'both',
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                      labelText: 'Shift preset'),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'lunch',
                                        child: Text(
                                            'Lunch Money Heist · 11 am–2 pm')),
                                    DropdownMenuItem(
                                        value: 'dinner',
                                        child: Text('Dinner Dash · 5–9 pm')),
                                    DropdownMenuItem(
                                        value: 'both',
                                        child: Text('Lunch or dinner rush')),
                                    DropdownMenuItem(
                                        value: 'munchies',
                                        child:
                                            Text('Munchie Patrol · 8–11 pm')),
                                    DropdownMenuItem(
                                        value: 'flexible',
                                        child: Text('Any available time')),
                                  ],
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(
                                          () => profile!['rush_preset'] = v)),
                              const SizedBox(height: 16),
                              const Text(
                                  'Lunch and dinner: general DoorDash / Uber delivery guidance, not measured local demand. Munchie Patrol is experimental: snack cravings are not a forecasting model.'),
                              const SizedBox(height: 16),
                              DropdownButtonFormField<int>(
                                  isExpanded: true,
                                  initialValue:
                                      profile!['max_shift_minutes'] as int? ??
                                          240,
                                  decoration: const InputDecoration(
                                      labelText:
                                          'Maximum shift, including breaks'),
                                  items: [
                                    for (final m in [60, 120, 180, 240])
                                      DropdownMenuItem(
                                          value: m,
                                          child: Text('${m ~/ 60} hours'))
                                  ],
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(() =>
                                          profile!['max_shift_minutes'] = v)),
                              const SizedBox(height: 16),
                              DropdownButtonFormField<int>(
                                  isExpanded: true,
                                  initialValue:
                                      profile!['max_shifts_per_day'] as int? ??
                                          1,
                                  decoration: const InputDecoration(
                                      labelText: 'Shifts per day'),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 1,
                                        child: Text('One shift · default')),
                                    DropdownMenuItem(
                                        value: 2,
                                        child:
                                            Text('Up to two · with recovery'))
                                  ],
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(() =>
                                          profile!['max_shifts_per_day'] = v)),
                              const SizedBox(height: 16),
                              DropdownButtonFormField<int>(
                                  isExpanded: true,
                                  initialValue:
                                      profile!['min_shift_gap_minutes']
                                              as int? ??
                                          120,
                                  decoration: const InputDecoration(
                                      labelText: 'Recovery between shifts'),
                                  items: [
                                    for (var h = 1; h <= 12; h++)
                                      DropdownMenuItem(
                                          value: h * 60,
                                          child: Text('$h hours'))
                                  ],
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(() =>
                                          profile!['min_shift_gap_minutes'] =
                                              v)),
                              SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title:
                                      const Text('Give GigOS a sense of humor'),
                                  subtitle: const Text(
                                      'Snack breaks, yes. Main-character burnout, no.'),
                                  value: profile!['humor_enabled'] as bool? ??
                                      true,
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(
                                          () => profile!['humor_enabled'] = v)),
                            ]),
                        section(
                            'Choose what this week is for.',
                            'Your focus guides Gemini and the local planner. Availability always comes first.',
                            [
                              DropdownButtonFormField<String>(
                                  initialValue: profile!['focus'] as String? ??
                                      'balanced',
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                      labelText: 'Planning focus'),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'balanced',
                                        child: Text('Balance work and ideas')),
                                    DropdownMenuItem(
                                        value: 'earnings',
                                        child:
                                            Text('Earn toward an income goal')),
                                    DropdownMenuItem(
                                        value: 'project',
                                        child:
                                            Text('Make progress on a project')),
                                    DropdownMenuItem(
                                        value: 'hours',
                                        child:
                                            Text('Reach my work-hour target'))
                                  ],
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(
                                          () => profile!['focus'] = v)),
                              const SizedBox(height: 14),
                              TextFormField(
                                  controller: title,
                                  maxLength: 160,
                                  enabled: !busy,
                                  decoration: const InputDecoration(
                                      labelText: 'Goal name',
                                      hintText:
                                          'Build an emergency fund / launch my idea')),
                              Text(
                                  '${profile!['target_hours']} work hours per week',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              Slider(
                                  value: (profile!['target_hours'] as num)
                                      .toDouble(),
                                  min: 1,
                                  max: 60,
                                  divisions: 59,
                                  label: '${profile!['target_hours']} h',
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(() =>
                                          profile!['target_hours'] =
                                              v.round())),
                              TextFormField(
                                  controller: target,
                                  enabled: !busy,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: const InputDecoration(
                                      labelText:
                                          'Weekly gross earnings goal (USD)',
                                      prefixText: '\$ '),
                                  validator: (v) => number(v, 0, 1000000)),
                              const SizedBox(height: 14),
                              TextFormField(
                                  controller: rate,
                                  enabled: !busy,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: const InputDecoration(
                                      labelText:
                                          'Your estimated gross hourly earnings',
                                      prefixText: '\$ ',
                                      helperText:
                                          'A planning assumption, not guaranteed income.'),
                                  validator: (v) => number(v, 1, 1000)),
                              const SizedBox(height: 14),
                              TextFormField(
                                  controller: notes,
                                  enabled: !busy,
                                  maxLength: 2000,
                                  maxLines: 3,
                                  decoration: const InputDecoration(
                                      labelText: 'Saved Gemini preferences',
                                      hintText:
                                          'Keep evenings free. Prioritize my main goal.')),
                            ]),
                        section(
                            'Your accountability account.',
                            'Miss an assigned shift without canceling within two hours of its start: a \$15 mark goes on your account. You move the money yourself, then mark it transferred.',
                            [
                              TextFormField(
                                  controller: accountability,
                                  maxLength: 80,
                                  decoration: const InputDecoration(
                                      labelText: 'Separate account nickname',
                                      helperText:
                                          'A label only. GigOS never moves money.'),
                                  validator: (v) => (v ?? '').trim().isEmpty
                                      ? 'Name the account'
                                      : null),
                            ]),
                        section(
                            'Make GigOS feel like yours.',
                            'Manual mileage is the default. GPS only starts when you turn it on, and only records reliably while this PWA stays open.',
                            [
                              DropdownButtonFormField<String>(
                                  initialValue:
                                      profile!['mileage_mode'] as String? ??
                                          'manual',
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                      labelText: 'Mileage method'),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'manual',
                                        child: Text('Manual entry / odometer')),
                                    DropdownMenuItem(
                                        value: 'gps',
                                        child:
                                            Text('Offer optional GPS tracking'))
                                  ],
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(
                                          () => profile!['mileage_mode'] = v)),
                              const SizedBox(height: 16),
                              DropdownButtonFormField<String>(
                                  initialValue:
                                      profile!['theme_mode'] as String? ??
                                          'system',
                                  decoration: const InputDecoration(
                                      labelText: 'Appearance'),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'system',
                                        child: Text('Follow my device')),
                                    DropdownMenuItem(
                                        value: 'light', child: Text('Light')),
                                    DropdownMenuItem(
                                        value: 'dark', child: Text('Dark'))
                                  ],
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(
                                          () => profile!['theme_mode'] = v)),
                            ]),
                        FilledButton.icon(
                            onPressed: busy ? null : save,
                            icon: const Icon(Icons.check),
                            label:
                                Text(busy ? 'Saving…' : 'Save my preferences')),
                        const SizedBox(height: 30),
                      ]
                    ])),
              )),
      );
}
