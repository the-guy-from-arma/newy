import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'shared.dart';

class ShiftEntryPage extends StatefulWidget {
  const ShiftEntryPage(
      {super.key, required this.api, this.shift, this.endMode = false});
  final ApiClient api;
  final Map<String, dynamic>? shift;
  final bool endMode;
  @override
  State<ShiftEntryPage> createState() => _ShiftEntryPageState();
}

class _ShiftEntryPageState extends State<ShiftEntryPage> {
  final form = GlobalKey<FormState>();
  final gross = TextEditingController(),
      tips = TextEditingController(),
      miles = TextEditingController(),
      other = TextEditingController(),
      trips = TextEditingController(),
      notes = TextEditingController();
  final odoStart = TextEditingController(), odoEnd = TextEditingController();
  late DateTime started, ended;
  String platform = 'Uber Eats';
  bool odometer = false, busy = false;
  String? error;
  bool get closing =>
      widget.endMode ||
      widget.shift == null ||
      widget.shift?['ended_at'] != null;
  @override
  void initState() {
    super.initState();
    final s = widget.shift;
    started = s == null
        ? DateTime.now().subtract(const Duration(hours: 1))
        : DateTime.parse(s['started_at'] as String).toLocal();
    ended = s?['ended_at'] == null
        ? DateTime.now()
        : DateTime.parse(s!['ended_at'] as String).toLocal();
    platform = s?['platform'] as String? ?? 'Uber Eats';
    gross.text = '${s?['gross_earnings'] ?? 0}';
    tips.text = '${s?['tips'] ?? 0}';
    miles.text = '${s?['miles'] ?? 0}';
    other.text = '${s?['other_expenses'] ?? 0}';
    trips.text = '${s?['trips'] ?? 0}';
    notes.text = s?['notes'] as String? ?? '';
  }

  @override
  void dispose() {
    for (final c in [
      gross,
      tips,
      miles,
      other,
      trips,
      notes,
      odoStart,
      odoEnd
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? nonnegative(String? text) {
    final v = double.tryParse(text ?? '');
    return v == null || !v.isFinite || v < 0
        ? 'Enter a valid number of 0 or more'
        : null;
  }

  Future<void> chooseTime(bool start) async {
    final value = start ? started : ended;
    final day = await showDatePicker(
        context: context,
        initialDate: value,
        firstDate: DateTime(2000),
        lastDate: DateTime.now().add(const Duration(days: 1)));
    if (day == null || !mounted) return;
    final time = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(value));
    if (time != null && mounted) {
      setState(() {
        final date =
            DateTime(day.year, day.month, day.day, time.hour, time.minute);
        if (start) {
          started = date;
        } else {
          ended = date;
        }
      });
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (double.parse(tips.text) > double.parse(gross.text)) {
      setState(() => error =
          'Tips must be included in, and cannot exceed, your gross total.');
      return;
    }
    if (closing &&
        (ended.isAfter(DateTime.now().add(const Duration(minutes: 1))) ||
            !ended.isAfter(started))) {
      setState(() =>
          error = 'Choose an end time after the start, no later than now.');
      return;
    }
    if (odometer && double.parse(odoEnd.text) < double.parse(odoStart.text)) {
      setState(() =>
          error = 'Ending odometer must be at least the starting reading.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final body = <String, dynamic>{
        'platform': platform,
        'started_at': started.toUtc().toIso8601String(),
        if (closing) 'ended_at': ended.toUtc().toIso8601String(),
        'gross_earnings': double.parse(gross.text),
        'tips': double.parse(tips.text),
        'trips': int.parse(trips.text),
        'miles': odometer
            ? double.parse(odoEnd.text) - double.parse(odoStart.text)
            : double.parse(miles.text),
        'other_expenses': double.parse(other.text),
        'notes': notes.text
      };
      final path = widget.shift == null
          ? '/shifts'
          : widget.endMode
              ? '/shifts/${widget.shift!['id']}/end'
              : '/shifts/${widget.shift!['id']}';
      await widget.api
          .request(widget.shift == null ? 'POST' : 'PATCH', path, body: body);
      if (mounted) Navigator.pop(context, body);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget number(TextEditingController c, String label,
          {String? helper}) =>
      Padding(
          padding: const EdgeInsets.only(top: 14),
          child: TextFormField(
              controller: c,
              enabled: !busy,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              validator: nonnegative,
              decoration:
                  InputDecoration(labelText: label, helperText: helper)));
  Widget section(String label, List<Widget> items) => Card(
      child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.titleLarge),
                ...items
              ])));
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(widget.endMode
                ? 'Finish your shift'
                : widget.shift == null
                    ? 'Log a completed shift'
                    : 'Update shift')),
        body: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Form(
                    key: form,
                    child:
                        ListView(padding: const EdgeInsets.all(20), children: [
                      if (error != null)
                        Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Text(error!,
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error))),
                      Text('Your shift. Your final numbers.',
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 8),
                      Text(
                          'Confirm when you worked, what you earned, and how far you drove. GPS is never required.',
                          style: TextStyle(color: AppPalette.muted)),
                      const SizedBox(height: 22),
                      section('01  ·  Shift details', [
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                            initialValue: platform,
                            isExpanded: true,
                            decoration:
                                const InputDecoration(labelText: 'Platform'),
                            items: [
                              'Uber Eats',
                              'DoorDash',
                              'Grubhub',
                              'Instacart',
                              'Amazon Flex',
                              'Other'
                            ]
                                .map((p) =>
                                    DropdownMenuItem(value: p, child: Text(p)))
                                .toList(),
                            onChanged: busy
                                ? null
                                : (v) => setState(() => platform = v!)),
                        const SizedBox(height: 12),
                        ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.login),
                            title: const Text('Shift started'),
                            subtitle: Text(DateFormat('EEE, MMM d · h:mm a')
                                .format(started)),
                            trailing: const Icon(Icons.edit_outlined),
                            onTap: busy ? null : () => chooseTime(true)),
                        if (closing)
                          ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.logout),
                              title: const Text('Shift ended'),
                              subtitle: Text(DateFormat('EEE, MMM d · h:mm a')
                                  .format(ended)),
                              trailing: const Icon(Icons.edit_outlined),
                              onTap: busy ? null : () => chooseTime(false)),
                      ]),
                      const SizedBox(height: 18),
                      section('02  ·  Earnings', [
                        number(gross, 'Total gross earnings (including tips)',
                            helper:
                                'Enter the final total from your delivery app. Tips below are part of this total.'),
                        number(tips, 'Tips included in that total'),
                        number(other, 'Other expenses'),
                        Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: TextFormField(
                                controller: trips,
                                enabled: !busy,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                    labelText: 'Deliveries completed'),
                                validator: (v) {
                                  final n = int.tryParse(v ?? '');
                                  return n == null || n < 0
                                      ? 'Enter a whole number of 0 or more'
                                      : null;
                                })),
                      ]),
                      const SizedBox(height: 18),
                      section('03  ·  Confirm your mileage', [
                        const SizedBox(height: 12),
                        SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Use odometer readings'),
                            subtitle: const Text(
                                'Subtract the start reading from the end reading.'),
                            value: odometer,
                            onChanged: busy
                                ? null
                                : (v) => setState(() => odometer = v)),
                        if (odometer) ...[
                          number(odoStart, 'Starting odometer'),
                          number(odoEnd, 'Ending odometer')
                        ] else
                          number(miles, 'Total shift miles',
                              helper:
                                  'Type your shift distance, or review the optional GPS estimate.'),
                        if ((double.tryParse(
                                    '${widget.shift?['tracked_miles'] ?? 0}') ??
                                0) >
                            0)
                          Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: Text(
                                  'Optional GPS estimate: ${widget.shift!['tracked_miles']} miles. Your confirmed total above is used for fuel and cost calculations.')),
                      ]),
                      const SizedBox(height: 18),
                      TextFormField(
                          controller: notes,
                          enabled: !busy,
                          maxLines: 3,
                          decoration:
                              const InputDecoration(labelText: 'Shift notes')),
                      const SizedBox(height: 22),
                      FilledButton.icon(
                          onPressed: busy ? null : save,
                          icon: const Icon(Icons.check_circle_outline),
                          label: Text(busy
                              ? 'Saving…'
                              : widget.endMode
                                  ? 'Finish & save earnings'
                                  : 'Save shift')),
                      const SizedBox(height: 30),
                    ])))),
      );
}
