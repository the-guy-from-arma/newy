import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'shared.dart';
import 'app_theme.dart';
import 'preferences_page.dart';
import 'shift_entry.dart';
import 'fortnight.dart';

class PlannerPage extends StatefulWidget {
  const PlannerPage(
      {super.key,
      required this.api,
      required this.refreshTick,
      this.onChanged});
  final ApiClient api;
  final int refreshTick;
  final VoidCallback? onChanged;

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
  double earned = 0;
  int shiftCount = 0;
  List<dynamic> conflicts = [];
  Map<String, dynamic> profile = {};
  bool showAllDraft = false;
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
    if (now.weekday == DateTime.sunday) {
      week = week.add(const Duration(days: 7));
      selectedDay = 0;
    }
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
        earned = (result['earned'] as num? ?? 0).toDouble();
        shiftCount = (result['shift_count'] as num? ?? 0).toInt();
        conflicts = result['availability_conflicts'] as List? ?? [];
        profile = Map<String, dynamic>.from(result['profile'] as Map? ?? {});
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

  Future<void> openFortnight() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: now.weekday - 1));
    final firstWeek = now.weekday >= DateTime.saturday
        ? monday.add(const Duration(days: 7))
        : monday;
    await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) =>
                FortnightPage(api: widget.api, firstWeek: firstWeek)));
    if (mounted) {
      await load();
      widget.onChanged?.call();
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
                            style: TextStyle(color: AppPalette.coral)),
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
    final saved = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => PreferencesPage(api: widget.api)));
    if (saved == true) {
      await load();
      widget.onChanged?.call();
    }
  }

  Future<void> logEarnings() async {
    final saved = await Navigator.push<Map<String, dynamic>>(context,
        MaterialPageRoute(builder: (_) => ShiftEntryPage(api: widget.api)));
    if (saved != null) {
      await load();
      widget.onChanged?.call();
    }
  }

  Widget panel(Widget child, {Color? color}) => Card(
      color: color,
      child: Padding(padding: const EdgeInsets.all(22), child: child));
  String money(num value) =>
      NumberFormat.simpleCurrency(decimalDigits: 0).format(value);
  Color get accent => Theme.of(context).colorScheme.primary;
  List<int> get availableDays => (plan?['availability'] as List? ?? [])
      .map((w) => (w['day'] as num).toInt())
      .toSet()
      .toList()
    ..sort();
  String get focusLabel =>
      {
        'balanced': 'Work + life balance',
        'earnings': 'Income comes first',
        'project': 'Make the idea happen',
        'hours': 'Build a steady routine'
      }[plan?['focus']] ??
      'Work + life balance';

  Widget stat(IconData icon, String label, String value, String detail,
          Color color) =>
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 19, color: color)),
          const Spacer(),
          Icon(Icons.north_east, size: 16, color: AppPalette.muted)
        ]),
        const SizedBox(height: 18),
        Text(value,
            style: TextStyle(
                fontSize: 29,
                fontWeight: FontWeight.w800,
                letterSpacing: -1,
                color: AppPalette.ink)),
        const SizedBox(height: 4),
        Text(label,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        const SizedBox(height: 5),
        Text(detail, style: TextStyle(color: AppPalette.muted, fontSize: 11)),
      ]));

  Widget blockTile(Map<String, dynamic> b, {bool draft = false}) {
    final start = DateTime.parse(b['start'] as String).toLocal(),
        end = DateTime.parse(b['end'] as String).toLocal();
    final kind = b['kind'];
    final locked = b['locked'] == true;
    final color = kind == 'work'
        ? accent
        : kind == 'event'
            ? AppPalette.coral
            : AppPalette.mint;
    return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
            color: AppPalette.cream,
            borderRadius: BorderRadius.circular(16),
            border: Border(left: BorderSide(color: color, width: 3))),
        child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              leading: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(DateFormat('h:mm').format(start),
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 14)),
                    Text(DateFormat('a').format(start),
                        style: TextStyle(color: AppPalette.muted, fontSize: 10))
                  ]),
              title: Text(b['title'] as String,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 14)),
              subtitle: Text(
                  '${draft ? DateFormat('EEE · ').format(start) : ''}${DateFormat('h:mm a').format(start)} – ${DateFormat('h:mm a').format(end)} · ${kind == 'work' ? 'Work' : kind == 'event' ? 'Personal' : 'Recovery'}${(b['notes'] as String? ?? '').isNotEmpty ? '\n${b['notes']}' : ''}',
                  style: TextStyle(color: AppPalette.muted, fontSize: 12)),
              onTap: busy || draft || locked ? null : () => editBlock(b),
              trailing: draft
                  ? Icon(Icons.auto_awesome, size: 16, color: color)
                  : PopupMenuButton<String>(
                      enabled: !busy,
                      icon: Icon(locked ? Icons.lock_outline : Icons.more_horiz,
                          size: 20),
                      itemBuilder: (_) => [
                            if (!locked)
                              const PopupMenuItem(
                                  value: 'edit', child: Text('Edit')),
                            PopupMenuItem(
                                value: 'lock',
                                child: Text(locked ? 'Unlock' : 'Lock')),
                            if (!locked)
                              const PopupMenuItem(
                                  value: 'delete', child: Text('Delete'))
                          ],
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
                          'blocks': blocks
                              .where((entry) => entry['id'] != b['id'])
                              .toList()
                        });
                      }),
            )));
  }

  Widget hero(double planned, double target) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(
                colors: [Color(0xff142445), Color(0xff273e79)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight)),
        child: LayoutBuilder(
            builder: (context, size) => Stack(children: [
                  if (size.maxWidth > 740)
                    Positioned(
                        right: -28,
                        top: -65,
                        child: Container(
                            width: 300,
                            height: 300,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: Colors.white.withValues(alpha: .08),
                                    width: 45)))),
                  Padding(
                      padding: const EdgeInsets.all(28),
                      child: Row(children: [
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 11, vertical: 6),
                                  decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: .1),
                                      borderRadius: BorderRadius.circular(20)),
                                  child: const Text('YOUR TIME. YOUR TERMS.',
                                      style: TextStyle(
                                          color: Color(0xffb9caff),
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.5))),
                              const SizedBox(height: 18),
                              Text(
                                  (plan?['goal_title'] as String? ?? '').isEmpty
                                      ? 'A little structure.\nA lot more freedom.'
                                      : plan!['goal_title'] as String,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: size.maxWidth > 700 ? 35 : 28,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -1,
                                      height: 1.15)),
                              const SizedBox(height: 14),
                              Text(
                                  '${(plan?["max_shift_minutes"] as num? ?? 240) / 60}h shift ceiling · ${plan?["max_shifts_per_day"] ?? 1} shift(s)/day. Change rush presets in Settings.',
                                  style: TextStyle(
                                      color: Color(0xffbdc9e1), fontSize: 13)),
                              const SizedBox(height: 22),
                              Wrap(spacing: 12, runSpacing: 10, children: [
                                FilledButton.icon(
                                    onPressed: busy
                                        ? null
                                        : () => generate(
                                            gemini ? 'gemini' : 'local',
                                            rebuild: true),
                                    style: FilledButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xffb7f2d5),
                                        foregroundColor:
                                            const Color(0xff14342a)),
                                    icon: const Icon(Icons.auto_awesome,
                                        size: 18),
                                    label: const Text('Plan my week')),
                                OutlinedButton.icon(
                                    onPressed: busy ? null : logEarnings,
                                    style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: const BorderSide(
                                            color: Colors.white30)),
                                    icon: const Icon(Icons.add, size: 18),
                                    label: const Text('Log earnings')),
                                TextButton(
                                    onPressed: busy ? null : settings,
                                    child: const Text('Rush presets & limits',
                                        style: TextStyle(color: Colors.white)))
                              ]),
                            ])),
                        if (size.maxWidth > 740) ...[
                          const SizedBox(width: 26),
                          Container(
                              width: 205,
                              padding: const EdgeInsets.all(22),
                              decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: .08),
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(color: Colors.white12)),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.verified_user_outlined,
                                        color: Color(0xffb7f2d5), size: 28),
                                    const SizedBox(height: 18),
                                    const Text('Protected time',
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 8),
                                    Text(
                                        '${7 - availableDays.length} unavailable days\nkept off your work plan.',
                                        style: const TextStyle(
                                            color: Color(0xffbdc9e1),
                                            fontSize: 12,
                                            height: 1.5)),
                                    const SizedBox(height: 16),
                                    Text('$focusLabel →',
                                        style: const TextStyle(
                                            color: Color(0xffb7f2d5),
                                            fontSize: 11))
                                  ]))
                        ],
                      ])),
                ])),
      );

  Widget calendar(List<Map<String, dynamic>> entries) {
    final dayEntries = entries
        .where((b) =>
            DateTime.parse(b['start'] as String).toLocal().weekday - 1 ==
            selectedDay)
        .toList();
    final available = availableDays.contains(selectedDay);
    return panel(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text("This week's rhythm",
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('Work blocks, personal plans, and room to breathe.',
              style: TextStyle(color: AppPalette.muted, fontSize: 12))
        ])),
        IconButton(
            onPressed: busy ? null : () => editBlock(),
            tooltip: 'Add event or work',
            icon: const Icon(Icons.add_circle_outline))
      ]),
      const SizedBox(height: 22),
      Row(
          children: List.generate(7, (d) {
        final selected = selectedDay == d;
        final allowed = availableDays.contains(d);
        final date = week.add(Duration(days: d));
        final count = entries
            .where((b) =>
                DateTime.parse(b['start'] as String).toLocal().weekday - 1 == d)
            .length;
        return Expanded(
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Material(
                    color: selected ? AppPalette.accent : AppPalette.cream,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() => selectedDay = d),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Column(children: [
                              Text(DateFormat('E').format(date).substring(0, 1),
                                  style: TextStyle(
                                      color: selected
                                          ? Colors.white70
                                          : AppPalette.muted,
                                      fontSize: 11)),
                              const SizedBox(height: 7),
                              Text('${date.day}',
                                  style: TextStyle(
                                      color: selected
                                          ? Colors.white
                                          : AppPalette.ink,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800)),
                              const SizedBox(height: 8),
                              Icon(
                                  !allowed
                                      ? Icons.lock_outline
                                      : count > 0
                                          ? Icons.circle
                                          : Icons.remove,
                                  size: 8,
                                  color: selected
                                      ? Colors.white
                                      : !allowed
                                          ? AppPalette.muted
                                          : accent)
                            ]))))));
      })),
      const SizedBox(height: 24),
      Row(children: [
        Expanded(
            child: Text(
                DateFormat('EEEE, MMM d')
                    .format(week.add(Duration(days: selectedDay))),
                style: const TextStyle(fontWeight: FontWeight.w800))),
        Text(available ? 'Available' : 'Protected day',
            style: TextStyle(
                color: available ? AppPalette.mint : AppPalette.muted,
                fontSize: 11))
      ]),
      const SizedBox(height: 16),
      if (dayEntries.isEmpty)
        Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 34),
            decoration: BoxDecoration(
                color: AppPalette.cream,
                borderRadius: BorderRadius.circular(18)),
            child: Column(children: [
              Icon(
                  available ? Icons.event_note_outlined : Icons.shield_outlined,
                  color: AppPalette.muted,
                  size: 32),
              const SizedBox(height: 12),
              Text(
                  available
                      ? 'Your day is a blank canvas.'
                      : 'This day is protected.',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                  available
                      ? 'Add an event, or let the planner find your flow.'
                      : 'The planner will never assign work here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppPalette.muted, fontSize: 12))
            ])),
      for (final b in dayEntries) blockTile(b),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final item in [
          ('Work', accent),
          ('Personal', AppPalette.coral),
          ('Recovery', AppPalette.mint)
        ])
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.circle, size: 7, color: item.$2),
            const SizedBox(width: 5),
            Text(item.$1,
                style: TextStyle(color: AppPalette.muted, fontSize: 10))
          ])
      ]),
    ]));
  }

  Widget assistant() =>
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                  color: AppPalette.purplePale,
                  borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.auto_awesome, color: accent, size: 19)),
          const SizedBox(width: 10),
          Expanded(
              child: Text('Your planning partner',
                  style: Theme.of(context).textTheme.titleMedium))
        ]),
        const SizedBox(height: 14),
        Text(focusLabel,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        const SizedBox(height: 8),
        Text(
            'Your saved availability and goal guide every suggestion. You review the plan before anything is saved.',
            style: TextStyle(color: AppPalette.muted, fontSize: 12)),
        const SizedBox(height: 16),
        TextField(
            controller: preferences,
            enabled: !busy,
            maxLength: 2000,
            maxLines: 2,
            decoration: const InputDecoration(
                labelText: 'Anything else this week?',
                hintText: 'Keep Tuesday afternoon free…')),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
              onPressed: busy || !gemini ? null : () => generate('gemini'),
              icon: const Icon(Icons.auto_awesome, size: 16),
              label: const Text('Ask Gemini')),
          OutlinedButton(
              onPressed: busy ? null : () => generate('local'),
              child: const Text('Build local plan'))
        ]),
        const SizedBox(height: 10),
        Text(
            gemini
                ? 'Gemini connected · Suggestions checked against your rules'
                : 'Local planner ready · Gemini not connected',
            style: TextStyle(color: AppPalette.muted, fontSize: 10)),
        TextButton.icon(
            onPressed: busy
                ? null
                : () => generate(gemini ? 'gemini' : 'local', rebuild: true),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Replan future unlocked work')),
      ]));

  Widget inbox() =>
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text('The idea shelf',
                  style: Theme.of(context).textTheme.titleLarge)),
          IconButton(
              onPressed: busy ? null : addIdea,
              tooltip: 'Capture idea',
              icon: const Icon(Icons.add))
        ]),
        Text('Turn “one day” into time on your calendar.',
            style: TextStyle(color: AppPalette.muted, fontSize: 12)),
        const SizedBox(height: 16),
        if (ideas.isEmpty)
          Container(
              padding: const EdgeInsets.all(18),
              width: double.infinity,
              decoration: BoxDecoration(
                  color: AppPalette.cream,
                  borderRadius: BorderRadius.circular(15)),
              child: Column(children: [
                Icon(Icons.lightbulb_outline, color: accent),
                const SizedBox(height: 8),
                const Text('Something on your mind?',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                TextButton(
                    onPressed: busy ? null : addIdea,
                    child: const Text('Capture idea'))
              ])),
        for (final idea in ideas)
          ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.lightbulb_outline, color: accent),
              title: Text(idea['title'] as String,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700)),
              subtitle: Text(
                  '${idea['minutes']} min · ${idea['priority']} priority',
                  style: const TextStyle(fontSize: 11)),
              trailing: IconButton(
                  tooltip: 'Remove idea',
                  icon: const Icon(Icons.close, size: 17),
                  onPressed: busy
                      ? null
                      : () => save({
                            ...plan!,
                            'ideas': ideas
                                .where((i) => i['id'] != idea['id'])
                                .toList()
                          }))),
        if (ideas.isNotEmpty)
          Text('Remove an idea when enough time has been scheduled for it.',
              style: TextStyle(color: AppPalette.muted, fontSize: 10)),
      ]));

  @override
  Widget build(BuildContext context) {
    final entries = blocks
      ..sort((a, b) => DateTime.parse(a['start'] as String)
          .compareTo(DateTime.parse(b['start'] as String)));
    final planned = hours(entries),
        target = (plan?['target_hours'] as num? ?? 30).toDouble();
    final earningsTarget = (plan?['earnings_target'] as num? ?? 0).toDouble();
    final draftBlocks =
        ((preview?['suggestion'] as Map?)?['blocks'] as List? ?? [])
            .map((b) => Map<String, dynamic>.from(b as Map))
            .toList();
    return SafeArea(
        child: RefreshIndicator(
            onRefresh: load,
            child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 28, 22, 100),
                children: [
                  Center(
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1260),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(children: [
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text('YOUR WEEK, REIMAGINED',
                                            style: TextStyle(
                                                color: AppPalette.muted,
                                                fontSize: 10,
                                                letterSpacing: 1.8,
                                                fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 7),
                                        Text('Make work fit your life.',
                                            style: Theme.of(context)
                                                .textTheme
                                                .headlineMedium)
                                      ])),
                                  IconButton(
                                      tooltip: 'Toggle dark mode',
                                      onPressed: () => AppTheme.setAccountMode(
                                          widget.api,
                                          AppPalette.dark ? 'light' : 'dark'),
                                      icon: Icon(AppPalette.dark
                                          ? Icons.light_mode_outlined
                                          : Icons.dark_mode_outlined)),
                                  IconButton(
                                      tooltip: 'Availability and target',
                                      onPressed: busy ? null : settings,
                                      icon: const Icon(Icons.tune))
                                ]),
                                const SizedBox(height: 22),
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
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13))),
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
                                          vertical: 14),
                                      child: panel(Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(error!,
                                                style: TextStyle(
                                                    color: AppPalette.coral)),
                                            TextButton(
                                                onPressed: busy ? null : load,
                                                child:
                                                    const Text('Reload week'))
                                          ]))),
                                if (plan != null) ...[
                                  const SizedBox(height: 16),
                                  hero(planned, target),
                                  const SizedBox(height: 16),
                                  panel(Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('Plan ahead. Keep your rhythm.',
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleLarge),
                                      const SizedBox(height: 6),
                                      const Text(
                                          'See every workday across the next two weeks. Build once, review, and save a schedule you can count on.'),
                                      const SizedBox(height: 12),
                                      FilledButton.icon(
                                          onPressed:
                                              busy ? null : openFortnight,
                                          icon:
                                              const Icon(Icons.calendar_month),
                                          label: const Text(
                                              'View next two weeks')),
                                    ],
                                  )),
                                  const SizedBox(height: 22),
                                  LayoutBuilder(builder: (context, box) {
                                    final columns = box.maxWidth > 900
                                        ? 4
                                        : box.maxWidth > 470
                                            ? 2
                                            : 1;
                                    final width = columns == 1
                                        ? 225.0
                                        : (box.maxWidth - 14 * (columns - 1)) /
                                            columns;
                                    final cards = <Widget>[
                                      SizedBox(
                                          width: width,
                                          child: stat(
                                              Icons.schedule,
                                              'Hours planned',
                                              '${planned.toStringAsFixed(1)} / ${target.toInt()}',
                                              '${completed.toStringAsFixed(1)} hours actually logged',
                                              accent)),
                                      SizedBox(
                                          width: width,
                                          child: stat(
                                              Icons
                                                  .account_balance_wallet_outlined,
                                              'Logged earnings',
                                              money(earned),
                                              '$shiftCount completed shifts · gross, tips included',
                                              AppPalette.mint)),
                                      SizedBox(
                                          width: width,
                                          child: stat(
                                              Icons.flag_outlined,
                                              'Weekly income goal',
                                              earningsTarget > 0
                                                  ? money(earningsTarget)
                                                  : 'Set a goal',
                                              earningsTarget > 0
                                                  ? '${(earned / earningsTarget * 100).clamp(0, 999).toStringAsFixed(0)}% of your goal earned'
                                                  : 'Add an income target in settings',
                                              const Color(0xffb286dc))),
                                      SizedBox(
                                          width: width,
                                          child: stat(
                                              Icons.event_available_outlined,
                                              'Available days',
                                              '${availableDays.length} / 7',
                                              'Unavailable days are never assigned',
                                              const Color(0xffd79545)))
                                    ];
                                    if (columns == 1) {
                                      return SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          child: Row(children: [
                                            for (final card in cards)
                                              Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          right: 14),
                                                  child: card)
                                          ]));
                                    }
                                    return Wrap(
                                        spacing: 14,
                                        runSpacing: 14,
                                        children: cards);
                                  }),
                                  const SizedBox(height: 20),
                                  Wrap(spacing: 10, runSpacing: 10, children: [
                                    FilledButton.icon(
                                        onPressed:
                                            busy ? null : () => editBlock(),
                                        icon: const Icon(Icons.add, size: 17),
                                        label: const Text('Add event / work')),
                                    OutlinedButton.icon(
                                        onPressed: busy ? null : addIdea,
                                        icon: const Icon(
                                            Icons.lightbulb_outline,
                                            size: 17),
                                        label: const Text('Capture idea'))
                                  ]),
                                  if (conflicts.isNotEmpty)
                                    Padding(
                                        padding: const EdgeInsets.only(top: 18),
                                        child: panel(
                                            Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                      '${conflicts.length} work blocks conflict with your current availability.',
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w700)),
                                                  const SizedBox(height: 6),
                                                  const Text(
                                                      'Replan unlocked work or edit these blocks. Locked commitments must be moved or unlocked by you.')
                                                ]),
                                            color: AppPalette.coralPale)),
                                  if (preview != null)
                                    Padding(
                                        padding: const EdgeInsets.only(top: 20),
                                        child: panel(
                                            Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                      'Review your ${preview!['engine']} draft',
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .titleLarge),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                      '${preview!['planned_hours']} hours planned · ${preview!['shortfall_hours']} hours still unfilled',
                                                      style: TextStyle(
                                                          color: AppPalette
                                                              .muted)),
                                                  const SizedBox(height: 10),
                                                  if (preview![
                                                          'fallback_reason'] !=
                                                      null)
                                                    Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .only(
                                                                bottom: 10),
                                                        child: Text(
                                                            preview![
                                                                    'fallback_reason']
                                                                as String,
                                                            style: TextStyle(
                                                                color: AppPalette
                                                                    .coral))),
                                                  Text((preview!['suggestion']
                                                          as Map)['explanation']
                                                      as String),
                                                  const SizedBox(height: 16),
                                                  for (final b in (showAllDraft
                                                      ? draftBlocks
                                                      : draftBlocks.take(6)))
                                                    blockTile(b, draft: true),
                                                  if (draftBlocks.length > 6)
                                                    TextButton(
                                                        onPressed: () => setState(
                                                            () => showAllDraft =
                                                                !showAllDraft),
                                                        child: Text(showAllDraft
                                                            ? 'Show fewer blocks'
                                                            : 'Show all ${draftBlocks.length} draft blocks')),
                                                  const SizedBox(height: 12),
                                                  Wrap(
                                                      spacing: 10,
                                                      runSpacing: 8,
                                                      children: [
                                                        FilledButton(
                                                            onPressed: busy ||
                                                                    draftBlocks
                                                                        .isEmpty
                                                                ? null
                                                                : () => save({
                                                                      ...plan!,
                                                                      'blocks':
                                                                          [
                                                                        ...preview!['base_blocks']
                                                                            as List,
                                                                        ...draftBlocks
                                                                      ]
                                                                    }),
                                                            child: const Text(
                                                                'Accept & save draft')),
                                                        TextButton(
                                                            onPressed: busy
                                                                ? null
                                                                : () => setState(
                                                                    () => preview =
                                                                        null),
                                                            child: const Text(
                                                                'Discard'))
                                                      ])
                                                ]),
                                            color: AppPalette.mintPale)),
                                  const SizedBox(height: 24),
                                  LayoutBuilder(builder: (context, box) {
                                    if (box.maxWidth < 900) {
                                      return Column(children: [
                                        calendar(entries),
                                        const SizedBox(height: 20),
                                        assistant(),
                                        const SizedBox(height: 20),
                                        inbox()
                                      ]);
                                    }
                                    return Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                              flex: 6,
                                              child: calendar(entries)),
                                          const SizedBox(width: 20),
                                          Expanded(
                                              flex: 4,
                                              child: Column(children: [
                                                assistant(),
                                                const SizedBox(height: 20),
                                                inbox()
                                              ]))
                                        ]);
                                  }),
                                  const SizedBox(height: 16),
                                  Text(
                                      'Your schedule is yours to approve. Income targets are planning goals, not earnings guarantees.',
                                      style: TextStyle(
                                          color: AppPalette.muted,
                                          fontSize: 11)),
                                  const VersionFooter(),
                                ],
                              ])))
                ])));
  }
}
