import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'shared.dart';

/// Two independent, versioned weeks. Drafts are explicit and never auto-save.
class FortnightPage extends StatefulWidget {
  const FortnightPage({super.key, required this.api, required this.firstWeek});
  final ApiClient api;
  final DateTime firstWeek;
  @override
  State<FortnightPage> createState() => _FortnightPageState();
}

class _FortnightPageState extends State<FortnightPage> {
  late DateTime first;
  final plans = <String, Map<String, dynamic>>{};
  final drafts = <String, Map<String, dynamic>>{};
  bool busy = false;
  bool changed = false;
  String? error;
  String? notice;
  String key(DateTime day) => DateFormat('yyyy-MM-dd').format(day);
  List<DateTime> get weeks => [first, first.add(const Duration(days: 7))];
  List<Map<String, dynamic>> entries(Map<String, dynamic> plan) =>
      (plan['blocks'] as List? ?? [])
          .map((b) => Map<String, dynamic>.from(b as Map))
          .toList();
  double workHours(List<Map<String, dynamic>> blocks) =>
      blocks.where((b) => b['kind'] == 'work').fold(
          0.0,
          (total, b) =>
              total +
              DateTime.parse(b['end'])
                      .difference(DateTime.parse(b['start']))
                      .inMinutes /
                  60);

  @override
  void initState() {
    super.initState();
    first = widget.firstWeek;
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
      drafts.clear();
    });
    try {
      final results = await Future.wait(weeks.map((w) async {
        final result =
            await widget.api.request('GET', '/planner/weeks/${key(w)}') as Map;
        return MapEntry(
            key(w), Map<String, dynamic>.from(result['plan'] as Map));
      }));
      if (mounted) {
        setState(() {
          plans
            ..clear()
            ..addEntries(results);
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> generate() async {
    setState(() {
      busy = true;
      error = null;
      notice = null;
      drafts.clear();
    });
    try {
      final result = <String, Map<String, dynamic>>{};
      for (final w in weeks) {
        final k = key(w);
        result[k] = Map<String, dynamic>.from(await widget.api.request(
            'POST', '/planner/weeks/$k/preview',
            body: {'engine': 'local', 'plan': plans[k]!}) as Map);
      }
      if (mounted) setState(() => drafts.addAll(result));
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    var savedCount = 0;
    try {
      for (final k in drafts.keys.toList()) {
        final extra = (drafts[k]!['suggestion'] as Map)['blocks'] as List;
        if (extra.isNotEmpty) {
          final saved =
              await widget.api.request('PUT', '/planner/weeks/$k', body: {
            ...plans[k]!,
            'blocks': [...entries(plans[k]!), ...extra]
          }) as Map;
          plans[k] = Map<String, dynamic>.from(saved);
          savedCount++;
          changed = true;
        }
        drafts.remove(k);
      }
      if (mounted) {
        setState(() => notice = savedCount == 0
            ? 'No new work fits your rules. Adjust availability or shift limits to open more time.'
            : 'Your upcoming work is saved. Same rhythm, fewer Sunday-night question marks.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => error =
            '${savedCount > 0 ? '$savedCount week saved. ' : ''}$e Reload both weeks before retrying; saved work stays in place.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget dayRow(
      DateTime day, Map<String, dynamic> plan, List<Map<String, dynamic>> all) {
    final work = all
        .where((b) =>
            b['kind'] == 'work' &&
            key(DateTime.parse(b['start']).toLocal()) == key(day))
        .toList()
      ..sort((a, b) =>
          DateTime.parse(a['start']).compareTo(DateTime.parse(b['start'])));
    final groups = <List<Map<String, dynamic>>>[];
    final gap = (plan['min_shift_gap_minutes'] as num? ?? 120).toInt();
    for (final b in work) {
      if (groups.isNotEmpty &&
          DateTime.parse(b['start'])
                  .difference(DateTime.parse(groups.last.last['end']))
                  .inMinutes <
              gap) {
        groups.last.add(b);
      } else {
        groups.add([b]);
      }
    }
    final available = (plan['availability'] as List? ?? [])
        .any((a) => a['day'] == day.weekday - 1);
    return Container(
        key: ValueKey('day-${key(day)}'),
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: AppPalette.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(DateFormat('EEEE, MMM d').format(day),
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (groups.isEmpty)
            Text(
                available
                    ? 'Open day · no shift planned'
                    : 'Unavailable · protected day',
                style: TextStyle(color: AppPalette.muted)),
          for (final group in groups)
            Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                    '${DateFormat('h:mm a').format(DateTime.parse(group.first['start']).toLocal())} – ${DateFormat('h:mm a').format(DateTime.parse(group.last['end']).toLocal())} · ${workHours(group).toStringAsFixed(1)} work hours',
                    style: TextStyle(color: AppPalette.mint))),
          for (final event in all.where((b) =>
              b['kind'] == 'event' &&
              key(DateTime.parse(b['start']).toLocal()) == key(day)))
            Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                    '${DateFormat('h:mm a').format(DateTime.parse(event['start']).toLocal())} · ${event['title']}',
                    style: TextStyle(color: AppPalette.muted))),
        ]));
  }

  Widget weekCard(DateTime w) {
    final k = key(w), plan = plans[key(w)]!;
    final draft = drafts[k];
    final extra = ((draft?['suggestion'] as Map?)?['blocks'] as List? ?? [])
        .map((b) => Map<String, dynamic>.from(b as Map))
        .toList();
    final all = [...entries(plan), ...extra];
    final hours = workHours(all),
        target = (plan['target_hours'] as num? ?? 30).toDouble();
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(20),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  '${DateFormat('MMM d').format(w)} – ${DateFormat('MMM d, yyyy').format(w.add(const Duration(days: 6)))}',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                  '${draft == null ? 'Saved' : 'Draft + saved'} · ${hours.toStringAsFixed(1)} / ${target.toInt()} work hours'),
              Text(
                  '${(target - hours).clamp(0, target).toStringAsFixed(1)} hours unfilled · your shift limits come first',
                  style: TextStyle(color: AppPalette.muted)),
              const SizedBox(height: 6),
              for (var d = 0; d < 7; d++)
                dayRow(w.add(Duration(days: d)), plan, all),
            ])));
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
            title: const Text('Your next two weeks'),
            leading: BackButton(
                onPressed:
                    busy ? null : () => Navigator.pop(context, changed))),
        body: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: ListView(padding: const EdgeInsets.all(20), children: [
                  Text('Know when you work. Keep your rhythm.',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  const Text(
                      'Both weeks stay saved across visits. Build a local draft around your existing commitments, review every day, then save. Times below use your device timezone.'),
                  const SizedBox(height: 14),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    OutlinedButton(
                        onPressed: busy
                            ? null
                            : () {
                                setState(() {
                                  first =
                                      first.subtract(const Duration(days: 7));
                                  plans.clear();
                                  notice = null;
                                });
                                load();
                              },
                        child: const Text('Earlier week')),
                    OutlinedButton(
                        onPressed: busy
                            ? null
                            : () {
                                setState(() {
                                  first = first.add(const Duration(days: 7));
                                  plans.clear();
                                  notice = null;
                                });
                                load();
                              },
                        child: const Text('Later week')),
                    FilledButton.icon(
                        onPressed: busy || plans.length != 2 ? null : generate,
                        icon: const Icon(Icons.date_range),
                        label: const Text('Build two-week draft')),
                  ]),
                  if (busy)
                    const Padding(
                        padding: EdgeInsets.all(12),
                        child: LinearProgressIndicator()),
                  if (error != null)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(error!,
                                  style: TextStyle(color: AppPalette.coral)),
                              TextButton(
                                  onPressed: busy ? null : load,
                                  child: const Text('Reload both weeks'))
                            ])),
                  if (notice != null)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(notice!,
                            style: TextStyle(color: AppPalette.mint))),
                  if (drafts.isNotEmpty)
                    Card(
                        color: AppPalette.mintPale,
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                      'Draft only · nothing new is saved yet.',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  const Text(
                                      'Existing commitments stay in place. Unfilled hours are shown for each week.'),
                                  Wrap(spacing: 10, children: [
                                    FilledButton(
                                        onPressed: busy ? null : save,
                                        child: const Text(
                                            'Accept & save both weeks')),
                                    TextButton(
                                        onPressed: busy
                                            ? null
                                            : () =>
                                                setState(() => drafts.clear()),
                                        child: const Text('Discard draft'))
                                  ]),
                                ]))),
                  const SizedBox(height: 16),
                  if (plans.length == 2)
                    LayoutBuilder(builder: (context, box) {
                      if (box.maxWidth < 800) {
                        return Column(children: weeks.map(weekCard).toList());
                      }
                      return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final w in weeks) Expanded(child: weekCard(w))
                          ]);
                    }),
                ]))),
      ));
}
