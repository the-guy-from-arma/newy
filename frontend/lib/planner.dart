import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'shared.dart';

class PlannerPage extends StatefulWidget {
  const PlannerPage({super.key, required this.api, required this.refreshTick});
  final ApiClient api;
  final int refreshTick;

  @override
  State<PlannerPage> createState() => _PlannerPageState();
}

class _PlannerPageState extends State<PlannerPage> {
  late DateTime week;
  Map<String, dynamic>? plan;
  Map<String, dynamic>? preview;
  bool busy = false;
  bool gemini = false;
  double completed = 0;
  String? error;
  int selectedDay = 0;
  final preferences = TextEditingController();

  String get weekKey => DateFormat('yyyy-MM-dd').format(week);
  List<Map<String, dynamic>> get blocks => (plan?['blocks'] as List? ?? [])
      .map((b) => Map<String, dynamic>.from(b as Map))
      .toList();
  List<Map<String, dynamic>> get ideas => (plan?['ideas'] as List? ?? [])
      .map((b) => Map<String, dynamic>.from(b as Map))
      .toList();
  double hours(Iterable<Map<String, dynamic>> entries) =>
      entries.where((b) => b['kind'] == 'work').fold<double>(
          0,
          (sum, b) =>
              sum +
              DateTime.parse(b['end'] as String)
                      .difference(DateTime.parse(b['start'] as String))
                      .inMinutes /
                  60);
  String id() => DateTime.now().microsecondsSinceEpoch.toString();

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    week = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    selectedDay = now.weekday - 1;
    load();
  }

  @override
  void didUpdateWidget(covariant PlannerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) load();
  }

  @override
  void dispose() {
    preferences.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
      preview = null;
    });
    try {
      final result = await widget.api.request('GET', '/planner/weeks/$weekKey')
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        plan = Map<String, dynamic>.from(result['plan'] as Map);
        completed = (result['completed_hours'] as num).toDouble();
        gemini = result['gemini_available'] == true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          plan = null;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save(Map<String, dynamic> candidate) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final saved = await widget.api.request('PUT', '/planner/weeks/$weekKey',
          body: candidate) as Map<String, dynamic>;
      if (mounted) {
        setState(() {
          plan = saved;
          preview = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> generate(String engine, {bool rebuild = false}) async {
    setState(() {
      busy = true;
      error = null;
      preview = null;
    });
    try {
      final base = rebuild
          ? blocks
              .where((b) =>
                  b['kind'] == 'event' ||
                  b['locked'] == true ||
                  DateTime.parse(b['start'] as String).isBefore(DateTime.now()))
              .toList()
          : blocks;
      final result = await widget.api
          .request('POST', '/planner/weeks/$weekKey/preview', body: {
        'plan': {...plan!, 'blocks': base},
        'engine': engine,
        'instructions': preferences.text,
      }) as Map<String, dynamic>;
      if (mounted) setState(() => preview = {...result, 'base_blocks': base});
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editBlock([Map<String, dynamic>? existing]) async {
    final title =
        TextEditingController(text: existing?['title'] as String? ?? '');
    final notes =
        TextEditingController(text: existing?['notes'] as String? ?? '');
    var day = existing == null
        ? selectedDay
        : DateTime.parse(existing['start'] as String).toLocal().weekday - 1;
    var start = existing == null
        ? const TimeOfDay(hour: 9, minute: 0)
        : TimeOfDay.fromDateTime(
            DateTime.parse(existing['start'] as String).toLocal());
    var end = existing == null
        ? const TimeOfDay(hour: 10, minute: 0)
        : TimeOfDay.fromDateTime(
            DateTime.parse(existing['end'] as String).toLocal());
    var kind = existing?['kind'] as String? ?? 'event';
    var locked = existing?['locked'] == true;
    String? validation;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, redraw) => AlertDialog(
                title: Text(existing == null
                    ? 'Add to your week'
                    : 'Edit calendar block'),
                content: SizedBox(
                    width: 430,
                    child: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      TextField(
                          controller: title,
                          maxLength: 160,
                          decoration:
                              const InputDecoration(labelText: 'Title')),
                      DropdownButtonFormField<int>(
                      isExpanded: true,
                          initialValue: day,
                          decoration: const InputDecoration(labelText: 'Day'),
                          items: List.generate(
                              7,
                              (d) => DropdownMenuItem(
                                  value: d,
                                  child: Text(DateFormat('EEE, MMM d')
                                      .format(week.add(Duration(days: d)))))),
                          onChanged: (d) => redraw(() => day = d!)),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                      isExpanded: true,
                          initialValue: kind,
                          decoration: const InputDecoration(labelText: 'Type'),
                          items: const [
                            DropdownMenuItem(
                                value: 'event',
                                child: Text('Personal event / commitment')),
                            DropdownMenuItem(
                                value: 'work', child: Text('Work block')),
                            DropdownMenuItem(
                                value: 'break', child: Text('Recovery break'))
                          ],
                          onChanged: (v) => redraw(() => kind = v!)),
                      Row(children: [
                        Expanded(
                            child: TextButton(
                                onPressed: () async {
                                  final value = await showTimePicker(
                                      context: context, initialTime: start);
                                  if (value != null) {
                                    redraw(() => start = value);
                                  }
                                },
                                child: Text('Start ${start.format(context)}'))),
                        Expanded(
                            child: TextButton(
                                onPressed: () async {
                                  final value = await showTimePicker(
                                      context: context, initialTime: end);
                                  if (value != null) redraw(() => end = value);
                                },
                                child: Text('End ${end.format(context)}'))),
                      ]),
                      TextField(
                          controller: notes,
                          maxLength: 2000,
                          decoration: const InputDecoration(labelText: 'Notes'),
                          maxLines: 2),
                      SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Lock this commitment'),
                          subtitle:
                              const Text('Unlock before editing or deleting.'),
                          value: locked,
                          onChanged: (v) => redraw(() => locked = v)),
                      if (validation != null)
                        Text(validation!,
                            style: const TextStyle(color: AppPalette.coral)),
                    ]))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () {
                        if (title.text.trim().isEmpty ||
                            end.hour * 60 + end.minute <=
                                start.hour * 60 + start.minute) {
                          redraw(() => validation =
                              'Enter a title and an end time after the start.');
                          return;
                        }
                        final date = week.add(Duration(days: day));
                        Navigator.pop(context, <String, dynamic>{
                          'id': existing?['id'] ?? id(),
                          'title': title.text.trim(),
                          'notes': notes.text,
                          'kind': kind,
                          'locked': locked,
                          'start': DateTime(date.year, date.month, date.day,
                                  start.hour, start.minute)
                              .toUtc()
                              .toIso8601String(),
                          'end': DateTime(date.year, date.month, date.day,
                                  end.hour, end.minute)
                              .toUtc()
                              .toIso8601String()
                        });
                      },
                      child: const Text('Save block')),
                ],
              )),
    );
    // Controllers are left alive until the closing dialog animation finishes.
    Future<void>.delayed(const Duration(seconds: 1), () {
      title.dispose();
      notes.dispose();
    });
    if (result != null && mounted) {
      await save({
        ...plan!,
        'blocks': [...blocks.where((b) => b['id'] != result['id']), result]
      });
    }
  }

  Future<void> addIdea() async {
    final title = TextEditingController();
    var minutes = 60;
    var priority = 'normal';
    final result = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, redraw) => AlertDialog(
                  title: const Text('Capture an idea'),
                  content: SizedBox(
                      width: 400,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        TextField(
                            controller: title,
                            maxLength: 160,
                            decoration: const InputDecoration(
                                labelText: 'What do you want to work on?')),
                        DropdownButtonFormField<int>(
                            initialValue: minutes,
                            items: [30, 60, 90, 120, 180]
                                .map((m) => DropdownMenuItem(
                                    value: m, child: Text('$m minutes')))
                                .toList(),
                            onChanged: (v) => redraw(() => minutes = v!)),
                        DropdownButtonFormField<String>(
                            initialValue: priority,
                            items: ['high', 'normal', 'low']
                                .map((p) => DropdownMenuItem(
                                    value: p, child: Text('$p priority')))
                                .toList(),
                            onChanged: (v) => redraw(() => priority = v!)),
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () {
                          if (title.text.trim().isNotEmpty) {
                            Navigator.pop(context, <String, dynamic>{
                              'id': id(),
                              'title': title.text.trim(),
                              'minutes': minutes,
                              'priority': priority
                            });
                          }
                        },
                        child: const Text('Add idea'))
                  ],
                )));
    Future<void>.delayed(const Duration(seconds: 1), title.dispose);
    if (result != null && mounted) {
      await save({
        ...plan!,
        'ideas': [...ideas, result]
      });
    }
  }

  Future<void> settings() async {
    var target = (plan!['target_hours'] as num).toInt();
    final available = (plan!['availability'] as List)
        .map((a) => Map<String, dynamic>.from(a as Map))
        .toList();
    final result = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, redraw) => AlertDialog(
                  title: const Text('Your working week'),
                  content: SizedBox(
                      width: 500,
                      child: SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('$target work hours',
                            style: Theme.of(context).textTheme.titleLarge),
                        Slider(
                            value: target.toDouble(),
                            min: 1,
                            max: 60,
                            divisions: 59,
                            label: '$target h',
                            onChanged: (v) => redraw(() => target = v.round())),
                        const Text(
                            'Choose available days and hours. Events block out time within these windows.'),
                        for (var d = 0; d < 7; d++)
                          Builder(builder: (context) {
                            final matches =
                                available.where((a) => a['day'] == d);
                            final window =
                                matches.isEmpty ? null : matches.first;
                            return Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 4,
                                children: [
                                  Checkbox(
                                      value: window != null,
                                      onChanged: (v) => redraw(() {
                                            available.removeWhere(
                                                (a) => a['day'] == d);
                                            if (v == true) {
                                              available.add({
                                                'day': d,
                                                'start_hour': 9,
                                                'end_hour': 18
                                              });
                                            }
                                          })),
                                  Text(DateFormat('EEE')
                                      .format(week.add(Duration(days: d)))),
                                  if (window != null) ...[
                                    const SizedBox(width: 12),
                                    DropdownButton<int>(
                                        value: window['start_hour'] as int,
                                        items: List.generate(
                                            24,
                                            (h) => DropdownMenuItem(
                                                value: h,
                                                child: Text(
                                                    '${h.toString().padLeft(2, '0')}:00'))),
                                        onChanged: (v) => redraw(() {
                                              window['start_hour'] = v;
                                              if ((window['end_hour'] as int) <=
                                                  v!) {
                                                window['end_hour'] = v + 1;
                                              }
                                            })),
                                    const Text(' – '),
                                    DropdownButton<int>(
                                        value: window['end_hour'] as int,
                                        items: List.generate(
                                            24 - (window['start_hour'] as int),
                                            (i) {
                                          final h = i +
                                              (window['start_hour'] as int) +
                                              1;
                                          return DropdownMenuItem(
                                              value: h,
                                              child: Text(
                                                  '${h.toString().padLeft(2, '0')}:00'));
                                        }),
                                        onChanged: (v) => redraw(
                                            () => window['end_hour'] = v)),
                                  ],
                                ]);
                          }),
                        const SizedBox(height: 12),
                        Text(
                            'Calendar zone: ${plan!['timezone']}. Times display in your device timezone.'),
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () => Navigator.pop(
                                context, <String, dynamic>{
                              ...plan!,
                              'target_hours': target,
                              'availability': available
                            }),
                        child: const Text('Save settings'))
                  ],
                )));
    if (result != null && mounted) await save(result);
  }

  Widget panel(Widget child, {Color? color}) => Card(
      color: color,
      child: Padding(padding: const EdgeInsets.all(20), child: child));

  Widget blockTile(Map<String, dynamic> b, {bool draft = false}) {
    final start = DateTime.parse(b['start'] as String).toLocal();
    final end = DateTime.parse(b['end'] as String).toLocal();
    final kind = b['kind'];
    final color = kind == 'work'
        ? AppPalette.mint
        : kind == 'break'
            ? AppPalette.muted
            : AppPalette.coral;
    final locked = b['locked'] == true;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: .12),
          child: Icon(
              kind == 'work'
                  ? Icons.work_outline
                  : kind == 'break'
                      ? Icons.coffee_outlined
                      : Icons.event_outlined,
              color: color)),
      title: Text(b['title'] as String,
          style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
          '${DateFormat('EEE h:mm a').format(start)} – ${DateFormat('h:mm a').format(end)}${draft ? ' · Draft' : ''}${(b['notes'] as String? ?? '').isNotEmpty ? '\n${b['notes']}' : ''}'),
      onTap: busy || draft || locked ? null : () => editBlock(b),
      trailing: draft
          ? null
          : PopupMenuButton<String>(
              enabled: !busy,
              onSelected: (value) async {
                if (value == 'edit') {
                  await editBlock(b);
                  return;
                }
                if (value == 'lock') {
                  await save({
                    ...plan!,
                    'blocks': blocks
                        .map((entry) => entry['id'] == b['id']
                            ? {...entry, 'locked': !locked}
                            : entry)
                        .toList()
                  });
                  return;
                }
                await save({
                  ...plan!,
                  'blocks':
                      blocks.where((entry) => entry['id'] != b['id']).toList()
                });
              },
              itemBuilder: (_) => [
                if (!locked)
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(
                    value: 'lock', child: Text(locked ? 'Unlock' : 'Lock')),
                if (!locked)
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
              icon: Icon(locked ? Icons.lock_outline : Icons.more_horiz),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = blocks
      ..sort((a, b) => DateTime.parse(a['start'] as String).compareTo(DateTime.parse(b['start'] as String)));
    final dayEntries = entries
        .where((b) =>
            DateTime.parse(b['start'] as String).toLocal().weekday - 1 ==
            selectedDay)
        .toList();
    final planned = hours(entries);
    final target = (plan?['target_hours'] as num? ?? 30).toDouble();
    final draftBlocks =
        ((preview?['suggestion'] as Map?)?['blocks'] as List? ?? [])
            .map((b) => Map<String, dynamic>.from(b as Map))
            .toList();
    return SafeArea(
        child: RefreshIndicator(
            onRefresh: load,
            child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
                children: [
                  Center(
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1120),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(children: [
                                  const LogoBadge(),
                                  const SizedBox(width: 12),
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text('Your week, with purpose.',
                                            style: Theme.of(context)
                                                .textTheme
                                                .headlineSmall
                                                ?.copyWith(
                                                    fontWeight:
                                                        FontWeight.w800)),
                                        const Text(
                                            'GIGOS / WORK & LIFE PLANNER',
                                            style: TextStyle(
                                                fontSize: 10,
                                                letterSpacing: 1.5,
                                                color: AppPalette.muted))
                                      ])),
                                  IconButton(
                                      onPressed: busy || plan == null
                                          ? null
                                          : settings,
                                      tooltip: 'Availability and target',
                                      icon: const Icon(Icons.tune))
                                ]),
                                const SizedBox(height: 24),
                                Row(children: [
                                  IconButton(
                                      onPressed: busy
                                          ? null
                                          : () {
                                              setState(() => week =
                                                  week.subtract(
                                                      const Duration(days: 7)));
                                              load();
                                            },
                                      icon: const Icon(Icons.chevron_left)),
                                  Expanded(
                                      child: Text(
                                          '${DateFormat('MMM d').format(week)} – ${DateFormat('MMM d, yyyy').format(week.add(const Duration(days: 6)))}',
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium)),
                                  IconButton(
                                      onPressed: busy
                                          ? null
                                          : () {
                                              setState(() => week = week.add(
                                                  const Duration(days: 7)));
                                              load();
                                            },
                                      icon: const Icon(Icons.chevron_right))
                                ]),
                                if (busy) const LinearProgressIndicator(),
                                if (error != null)
                                  Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 12),
                                      child: panel(Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(error!,
                                                style: const TextStyle(
                                                    color: AppPalette.coral)),
                                            TextButton(
                                                onPressed: busy ? null : load,
                                                child:
                                                    const Text('Reload week'))
                                          ]))),
                                if (plan != null) ...[
                                  const SizedBox(height: 16),
                                  panel(
                                      Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                                'MAKE ROOM FOR YOUR GOALS',
                                                style: TextStyle(
                                                    color: AppPalette.gold,
                                                    letterSpacing: 1.5,
                                                    fontSize: 11,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            const SizedBox(height: 12),
                                            Text(
                                                '${planned.toStringAsFixed(1)} / ${target.toStringAsFixed(0)} hours planned',
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 27,
                                                    fontWeight:
                                                        FontWeight.w800)),
                                            const SizedBox(height: 12),
                                            LinearProgressIndicator(
                                                value: (planned / target)
                                                    .clamp(0.0, 1.0),
                                                color: AppPalette.gold,
                                                backgroundColor: Colors.white24,
                                                minHeight: 7,
                                                borderRadius:
                                                    BorderRadius.circular(8)),
                                            const SizedBox(height: 12),
                                            Text(
                                                '${completed.toStringAsFixed(1)} hours logged in finished shifts · Breaks excluded from planned hours',
                                                style: const TextStyle(
                                                    color: Colors.white70)),
                                          ]),
                                      color: AppPalette.navy),
                                  const SizedBox(height: 18),
                                  Wrap(spacing: 10, runSpacing: 10, children: [
                                    FilledButton.icon(
                                        onPressed:
                                            busy ? null : () => editBlock(),
                                        icon: const Icon(Icons.add),
                                        label: const Text('Add event / work')),
                                    OutlinedButton.icon(
                                        onPressed: busy ? null : addIdea,
                                        icon:
                                            const Icon(Icons.lightbulb_outline),
                                        label: const Text('Capture idea'))
                                  ]),
                                  const SizedBox(height: 18),
                                  panel(Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(children: [
                                          const Icon(Icons.auto_awesome,
                                              color: AppPalette.mint),
                                          const SizedBox(width: 10),
                                          Expanded(
                                              child: Text(
                                                  'Plan the rest of your week',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleLarge))
                                        ]),
                                        const SizedBox(height: 8),
                                        const Text(
                                            'Your events stay in place. Work and ideas fill your available hours, with recovery breaks between blocks.'),
                                        const SizedBox(height: 12),
                                        TextField(
                                            controller: preferences,
                                            enabled: !busy,
                                            maxLength: 2000,
                                            decoration: const InputDecoration(
                                                labelText: 'Gemini preferences',
                                                hintText:
                                                    'Prefer afternoons; focus on my highest priority ideas'),
                                            maxLines: 2),
                                        Wrap(
                                            spacing: 10,
                                            runSpacing: 8,
                                            children: [
                                              FilledButton.icon(
                                                  onPressed: busy || !gemini
                                                      ? null
                                                      : () =>
                                                          generate('gemini'),
                                                  icon: const Icon(
                                                      Icons.auto_awesome),
                                                  label:
                                                      const Text('Ask Gemini')),
                                              OutlinedButton(
                                                  onPressed: busy
                                                      ? null
                                                      : () => generate('local'),
                                                  child: const Text(
                                                      'Build local plan'))
                                            ]),
                                        TextButton.icon(
                                            onPressed: busy
                                                ? null
                                                : () => generate(
                                                    gemini ? 'gemini' : 'local',
                                                    rebuild: true),
                                            icon: const Icon(Icons.refresh),
                                            label: const Text(
                                                'Replan future unlocked work')),
                                        const Text(
                                            'Replanning replaces future unlocked work and breaks only when you accept the draft. Locked blocks and personal events stay in place.',
                                            style: TextStyle(
                                                color: AppPalette.muted,
                                                fontSize: 12)),
                                        if (!gemini)
                                          const Padding(
                                              padding: EdgeInsets.only(top: 8),
                                              child: Text(
                                                  'Gemini is not connected yet. The local planner is ready to use.',
                                                  style: TextStyle(
                                                      color:
                                                          AppPalette.muted))),
                                      ])),
                                  if (preview != null) ...[
                                    const SizedBox(height: 18),
                                    panel(
                                        Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                  'Review your ${preview!['engine']} draft',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleLarge),
                                              Text(
                                                  '${preview!['planned_hours']} hours planned · ${preview!['shortfall_hours']} hours still unfilled'),
                                              const SizedBox(height: 8),
                                              Text((preview!['suggestion']
                                                      as Map)['explanation']
                                                  as String),
                                              for (final b in draftBlocks)
                                                blockTile(b, draft: true),
                                              const SizedBox(height: 12),
                                              Wrap(spacing: 10, children: [
                                                FilledButton(
                                                    onPressed: busy ||
                                                            draftBlocks.isEmpty
                                                        ? null
                                                        : () => save({
                                                              ...plan!,
                                                              'blocks': [
                                                                ...preview![
                                                                        'base_blocks']
                                                                    as List,
                                                                ...draftBlocks
                                                              ]
                                                            }),
                                                    child: const Text(
                                                        'Accept & save draft')),
                                                TextButton(
                                                    onPressed: busy
                                                        ? null
                                                        : () => setState(() =>
                                                            preview = null),
                                                    child:
                                                        const Text('Discard'))
                                              ]),
                                            ]),
                                        color: AppPalette.mintPale),
                                  ],
                                  const SizedBox(height: 24),
                                  Text('Weekly calendar',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge),
                                  const SizedBox(height: 12),
                                  SizedBox(
                                      height: 74,
                                      child: Row(
                                          children: List.generate(
                                              7,
                                              (d) => Expanded(
                                                  child: Padding(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                              horizontal: 2),
                                                      child: Material(
                                                          color: selectedDay == d
                                                              ? AppPalette.navy
                                                              : AppPalette
                                                                  .paper,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(14),
                                                          child: InkWell(
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          14),
                                                              onTap: () =>
                                                                  setState(() =>
                                                                      selectedDay =
                                                                          d),
                                                              child: Column(
                                                                  mainAxisAlignment:
                                                                      MainAxisAlignment
                                                                          .center,
                                                                  children: [
                                                                    Text(
                                                                        DateFormat('E').format(week.add(Duration(
                                                                            days:
                                                                                d))),
                                                                        style: TextStyle(
                                                                            fontSize:
                                                                                10,
                                                                            color: selectedDay == d
                                                                                ? Colors.white70
                                                                                : AppPalette.muted)),
                                                                    Text(
                                                                        '${week.add(Duration(days: d)).day}',
                                                                        style: TextStyle(
                                                                            fontSize:
                                                                                20,
                                                                            fontWeight: FontWeight
                                                                                .bold,
                                                                            color: selectedDay == d
                                                                                ? Colors.white
                                                                                : AppPalette.navy))
                                                                  ])))))))),
                                  const SizedBox(height: 12),
                                  panel(Column(children: [
                                    if (dayEntries.isEmpty)
                                      const Padding(
                                          padding: EdgeInsets.all(24),
                                          child: Text(
                                              'A little breathing room. Add a commitment or build your work plan.')),
                                    for (final b in dayEntries) blockTile(b)
                                  ])),
                                  const SizedBox(height: 24),
                                  Row(children: [
                                    Expanded(
                                        child: Text('Idea inbox',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleLarge)),
                                    TextButton(
                                        onPressed: busy ? null : addIdea,
                                        child: const Text('+ Add idea'))
                                  ]),
                                  const Text(
                                      'Ideas count toward work hours when the planner schedules them. Remove an idea once you have scheduled enough time for it.',
                                      style:
                                          TextStyle(color: AppPalette.muted)),
                                  const SizedBox(height: 12),
                                  panel(Column(children: [
                                    if (ideas.isEmpty)
                                      const Padding(
                                          padding: EdgeInsets.all(20),
                                          child: Text(
                                              'Capture a project, errand, or business idea to make time for it.')),
                                    for (final idea in ideas)
                                      ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          leading: const Icon(
                                              Icons.lightbulb_outline,
                                              color: AppPalette.mint),
                                          title: Text(idea['title'] as String),
                                          subtitle: Text(
                                              '${idea['minutes']} min · ${idea['priority']} priority'),
                                          trailing: IconButton(
                                              tooltip: 'Remove idea',
                                              onPressed: busy
                                                  ? null
                                                  : () => save({
                                                        ...plan!,
                                                        'ideas': ideas
                                                            .where((i) =>
                                                                i['id'] !=
                                                                idea['id'])
                                                            .toList()
                                                      }),
                                              icon: const Icon(Icons.close))),
                                  ])),
                                  const VersionFooter(),
                                ],
                              ]))),
                ])));
  }
}
