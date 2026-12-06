import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'shared.dart';
import 'preferences_page.dart';
import 'planner.dart';

class RosterPage extends StatefulWidget {
  const RosterPage(
      {super.key,
      required this.api,
      required this.refreshTick,
      this.onChanged});
  final ApiClient api;
  final int refreshTick;
  final VoidCallback? onChanged;
  @override
  State<RosterPage> createState() => _RosterPageState();
}

class _RosterPageState extends State<RosterPage> {
  late DateTime first;
  Map<String, dynamic>? roster;
  Timer? poll;
  bool busy = false;
  bool reviewing = false;
  double drag = 0;
  String? error;
  bool get funny => roster?['humor_enabled'] != false;
  String dateKey(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
  List<Map<String, dynamic>> get days => (roster?['days'] as List? ?? [])
      .map((d) => Map<String, dynamic>.from(d as Map))
      .toList();
  List<Map<String, dynamic>> get reviewable => days
      .where((d) => d['shift'] != null)
      .map((d) => Map<String, dynamic>.from(d['shift'] as Map))
      .where((s) =>
          s['status'] == 'assigned' &&
          s['reviewed_at'] == null &&
          DateTime.parse(s['starts_at']).isAfter(DateTime.now()))
      .toList();
  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    first = now.weekday >= DateTime.saturday
        ? monday.add(const Duration(days: 7))
        : monday;
    load();
    poll = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!busy) load(quiet: true);
    });
  }

  @override
  void didUpdateWidget(covariant RosterPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshTick != oldWidget.refreshTick) load();
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  Future<void> load({bool quiet = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      if (!quiet) error = null;
    });
    try {
      final result = await widget.api
          .request('GET', '/roster?start=${dateKey(first)}') as Map;
      if (mounted) setState(() => roster = Map<String, dynamic>.from(result));
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> act(Map<String, dynamic> shift, String action,
      {String note = ''}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.request('POST', '/roster/${shift['id']}/action',
          body: {'action': action, 'version': shift['version'], 'note': note});
      final updated = await widget.api
          .request('GET', '/roster?start=${dateKey(first)}') as Map;
      if (mounted) {
        setState(() {
          roster = Map<String, dynamic>.from(updated);
          drag = 0;
        });
      }
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          drag = 0;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> settings() async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => PreferencesPage(api: widget.api)));
    if (mounted) {
      await load();
      widget.onChanged?.call();
    }
  }

  Future<void> correct(Map<String, dynamic> shift) async {
    var reason = '';
    final note = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Correct attendance'),
                content: TextField(
                    onChanged: (value) => reason = value,
                    maxLength: 500,
                    decoration: const InputDecoration(
                        labelText: 'Why should this mark be excused?')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Back')),
                  FilledButton(
                      onPressed: () {
                        if (reason.trim().length >= 3) {
                          Navigator.pop(context, reason.trim());
                        }
                      },
                      child: const Text('Save correction'))
                ]));
    if (note != null && mounted) await act(shift, 'excuse', note: note);
  }

  String timeRange(Map s) => s['start_label'] != null
      ? '${s['start_label']} – ${s['end_label']}'
      : '${DateFormat('h:mm a').format(DateTime.parse(s['starts_at']).toLocal())} – ${DateFormat('h:mm a').format(DateTime.parse(s['ends_at']).toLocal())}';
  String status(Map s) => switch (s['status']) {
        'attended' => 'Showed up',
        'canceled' => 'Canceled',
        'no_show' => 'NO CALL · NO SHOW',
        'excused' => 'Excused · mark retained',
        _ => s['reviewed_at'] == null ? 'ASSIGNED' : 'CONFIRMED',
      };

  Widget dayTile(Map<String, dynamic> day) {
    final date = DateTime.parse(day['day']);
    final s = day['shift'] as Map?;
    final missed = s?['status'] == 'no_show';
    final start = s == null ? null : DateTime.parse(s['starts_at']);
    final now = DateTime.now();
    final canCheck = s?['status'] == 'assigned' &&
        !now.isBefore(start!.subtract(const Duration(hours: 1))) &&
        now.isBefore(start.add(const Duration(hours: 2)));
    return Card(
        color: missed ? AppPalette.coralPale : AppPalette.paper,
        child: Padding(
            padding: const EdgeInsets.all(18),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(DateFormat('EEEE').format(date).toUpperCase(),
                  style: TextStyle(
                      color: AppPalette.muted,
                      letterSpacing: 1.3,
                      fontWeight: FontWeight.w800,
                      fontSize: 11)),
              const SizedBox(height: 4),
              Text(DateFormat('MMM d').format(date),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              Text(s == null ? 'OFF' : timeRange(s),
                  style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: s == null ? AppPalette.muted : AppPalette.ink)),
              const SizedBox(height: 8),
              Text(
                  s == null
                      ? day['reason'] as String? ?? 'No shift issued'
                      : status(s),
                  style: TextStyle(
                      color: missed ? AppPalette.coral : AppPalette.mint,
                      fontSize: 12,
                      fontWeight: FontWeight.w700)),
              if (s != null && s['status'] == 'assigned') ...[
                const SizedBox(height: 8),
                const Text(
                    '15-minute recovery after each 80 minutes. Included in your shift.',
                    style: TextStyle(fontSize: 11)),
                Wrap(spacing: 4, children: [
                  if (canCheck)
                    FilledButton(
                        onPressed: busy
                            ? null
                            : () =>
                                act(Map<String, dynamic>.from(s), 'check_in'),
                        child: const Text('Check in')),
                  TextButton(
                      onPressed: busy
                          ? null
                          : () => act(Map<String, dynamic>.from(s), 'cancel'),
                      child: const Text('Cancel shift')),
                ]),
              ],
              if (s?['status'] == 'canceled' && start!.isAfter(now))
                TextButton(
                    onPressed: busy
                        ? null
                        : () => act(Map<String, dynamic>.from(s!), 'restore'),
                    child: const Text('Put me back on')),
              if (missed)
                Text(
                    (s!['transfer_owed'] as num) > 0
                        ? '\$15 transfer owed'
                        : '\$15 transferred manually',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
            ])));
  }

  Widget reviewDeck() {
    final queue = reviewable;
    if (queue.isEmpty) {
      return Card(
          child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(children: [
                Text(funny
                    ? 'You and the roster are a match. No awkward first date required.'
                    : 'All assigned days have been reviewed.'),
                TextButton(
                    onPressed: () => setState(() => reviewing = false),
                    child: const Text('Back to my schedule')),
              ])));
    }
    final shift = queue.first;
    final day = DateTime.parse(shift['day']);
    return Column(children: [
      Text(
          '${queue.length} days to review · swipe right to keep, left to cancel',
          textAlign: TextAlign.center),
      const SizedBox(height: 10),
      GestureDetector(
        onHorizontalDragUpdate:
            busy ? null : (details) => setState(() => drag += details.delta.dx),
        onHorizontalDragEnd: busy
            ? null
            : (_) {
                if (drag.abs() > 60) {
                  act(shift, drag > 0 ? 'keep' : 'cancel');
                } else {
                  setState(() => drag = 0);
                }
              },
        child: Transform.translate(
            offset: Offset(drag.clamp(-100, 100), 0),
            child: Transform.rotate(
                angle: drag / 1500,
                child: Card(
                  key: ValueKey('swipe-${shift['id']}'),
                  color:
                      drag < -30 ? AppPalette.coralPale : AppPalette.mintPale,
                  child: Container(
                      width: 480,
                      padding: const EdgeInsets.all(24),
                      child: Column(children: [
                        const Text('YOUR MANAGER HAS ENTERED THE CHAT',
                            style: TextStyle(fontSize: 10, letterSpacing: 1)),
                        const SizedBox(height: 16),
                        Text(DateFormat('EEEE, MMM d').format(day),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall),
                        const SizedBox(height: 12),
                        Text(timeRange(shift),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 24, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 12),
                        Text(
                            funny
                                ? 'A shift. A plan. A reason to put pants on.'
                                : 'Your assigned shift for this day.',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 18),
                        Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton.filledTonal(
                                  tooltip: 'Pass this day',
                                  onPressed:
                                      busy ? null : () => act(shift, 'cancel'),
                                  icon: const Icon(Icons.close, size: 32)),
                              const SizedBox(width: 30),
                              IconButton.filled(
                                  tooltip: 'Keep this day',
                                  onPressed:
                                      busy ? null : () => act(shift, 'keep'),
                                  icon: const Icon(Icons.check, size: 32)),
                            ]),
                        const SizedBox(height: 10),
                        const Text(
                            'Choices save immediately. Passing cancels this day before the deadline.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11)),
                      ])),
                ))),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final ledger = (roster?['ledger'] as List? ?? [])
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList()
      ..sort((a, b) => (b['day'] as String).compareTo(a['day'] as String));
    return SafeArea(
        child: RefreshIndicator(
            onRefresh: load,
            child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 100),
                children: [
                  Center(
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1240),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(children: [
                                  Expanded(
                                      child: Text('You’re on the schedule.',
                                          style: Theme.of(context)
                                              .textTheme
                                              .headlineMedium)),
                                  IconButton(
                                      tooltip: 'Availability and goals',
                                      onPressed: busy ? null : settings,
                                      icon: const Icon(Icons.tune))
                                ]),
                                const SizedBox(height: 8),
                                Text(funny
                                    ? 'One assigned shift per available day. Your manager is a dashboard, and yes, it brought a clipboard.'
                                    : 'One assigned shift per available day, within your saved limits.'),
                                const SizedBox(height: 16),
                                Card(
                                    color: AppPalette.solid,
                                    child: Padding(
                                        padding: const EdgeInsets.all(20),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text('THE DEAL',
                                                  style: TextStyle(
                                                      color: Colors.white70,
                                                      letterSpacing: 1.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 11)),
                                              const SizedBox(height: 8),
                                              const Text(
                                                  'No call. No show. Two hours. \$15.',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 22,
                                                      fontWeight:
                                                          FontWeight.w800)),
                                              const SizedBox(height: 8),
                                              Text(
                                                  'Check in here or start a tracked shift. Cancel before the two-hour deadline if plans change. Otherwise, transfer \$15 to ${roster?['accountability_account'] ?? 'your separate account'} yourself, then mark it done.',
                                                  style: const TextStyle(
                                                      color: Colors.white70)),
                                              const SizedBox(height: 10),
                                              Text(
                                                  '\$${roster?['transfer_owed'] ?? 0} awaiting your manual transfer · GigOS never moves money',
                                                  style: const TextStyle(
                                                      color: Color(0xffb7f2d5),
                                                      fontWeight:
                                                          FontWeight.w700)),
                                            ]))),
                                const SizedBox(height: 12),
                                Wrap(spacing: 10, runSpacing: 8, children: [
                                  FilledButton.icon(
                                      onPressed: busy
                                          ? null
                                          : () => setState(() {
                                                reviewing = !reviewing;
                                                drag = 0;
                                              }),
                                      icon: const Icon(Icons.swipe),
                                      label: Text(reviewing
                                          ? 'Show roster'
                                          : 'Swipe my days')),
                                  OutlinedButton.icon(
                                      onPressed: busy
                                          ? null
                                          : () async {
                                              await Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                      builder: (_) => Scaffold(
                                                          appBar: AppBar(
                                                              title: const Text(
                                                                  'Events & planning tools')),
                                                          body: PlannerPage(
                                                              api: widget.api,
                                                              refreshTick: widget
                                                                  .refreshTick))));
                                              if (mounted) await load();
                                            },
                                      icon: const Icon(Icons.event_note),
                                      label: const Text('Events & ideas')),
                                  TextButton(
                                      onPressed: busy ? null : () => load(),
                                      child: const Text('Refresh roster')),
                                ]),
                                if (busy)
                                  const Padding(
                                      padding: EdgeInsets.all(10),
                                      child: LinearProgressIndicator()),
                                if (error != null)
                                  Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Text(error!,
                                          style: TextStyle(
                                              color: AppPalette.coral))),
                                const SizedBox(height: 16),
                                if (reviewing && roster != null) reviewDeck(),
                                if (!reviewing) ...[
                                  Row(children: [
                                    IconButton(
                                        tooltip: 'Previous week',
                                        onPressed: busy
                                            ? null
                                            : () {
                                                setState(() => first = first
                                                    .subtract(const Duration(
                                                        days: 7)));
                                                load();
                                              },
                                        icon: const Icon(Icons.chevron_left)),
                                    Expanded(
                                        child: Text(
                                            '${DateFormat('MMM d').format(first)} – ${DateFormat('MMM d, yyyy').format(first.add(const Duration(days: 13)))}',
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700))),
                                    IconButton(
                                        tooltip: 'Next week',
                                        onPressed: busy
                                            ? null
                                            : () {
                                                setState(() => first =
                                                    first.add(const Duration(
                                                        days: 7)));
                                                load();
                                              },
                                        icon: const Icon(Icons.chevron_right))
                                  ]),
                                  Text(
                                      'Times in ${roster?['timezone'] ?? 'your account timezone'}. New shifts are issued only for future starts. Your hour target is a guide; this roster assigns every available day that fits.',
                                      style: TextStyle(
                                          color: AppPalette.muted,
                                          fontSize: 11)),
                                  const SizedBox(height: 12),
                                  LayoutBuilder(builder: (context, box) {
                                    final columns = box.maxWidth >= 1050
                                        ? 4
                                        : box.maxWidth >= 650
                                            ? 3
                                            : box.maxWidth >= 420
                                                ? 2
                                                : 1;
                                    final width =
                                        (box.maxWidth - 12 * (columns - 1)) /
                                            columns;
                                    return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          for (var weekIndex = 0;
                                              weekIndex < 2;
                                              weekIndex++) ...[
                                            Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 14),
                                                child: Text(
                                                    'Week of ${DateFormat('MMMM d').format(first.add(Duration(days: weekIndex * 7)))}',
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .titleLarge)),
                                            Wrap(
                                                spacing: 12,
                                                runSpacing: 12,
                                                children: [
                                                  for (final day in days
                                                      .skip(weekIndex * 7)
                                                      .take(7))
                                                    SizedBox(
                                                        width: width,
                                                        child: dayTile(day)),
                                                ]),
                                          ],
                                        ]);
                                  }),
                                ],
                                const SizedBox(height: 24),
                                Text('Your attendance account',
                                    style:
                                        Theme.of(context).textTheme.titleLarge),
                                const SizedBox(height: 8),
                                if (ledger.isEmpty)
                                  Text(funny
                                      ? 'Clean record. The clipboard approves.'
                                      : 'No attendance marks.'),
                                for (final mark in ledger)
                                  Card(
                                      child: Padding(
                                          padding: const EdgeInsets.all(16),
                                          child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                    '${DateFormat('EEE, MMM d').format(DateTime.parse(mark['day']))} · ${status(mark)}',
                                                    style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w700)),
                                                Text((mark['transfer_owed']
                                                            as num) >
                                                        0
                                                    ? '\$15 owed → ${roster?['accountability_account']}'
                                                    : mark['transfer_paid_at'] !=
                                                            null
                                                        ? '\$15 marked transferred manually'
                                                        : 'Excused / corrected · no transfer owed'),
                                                if ((mark['note'] as String? ??
                                                        '')
                                                    .isNotEmpty)
                                                  Text(mark['note'] as String),
                                                Wrap(spacing: 10, children: [
                                                  if ((mark['transfer_owed']
                                                          as num) >
                                                      0)
                                                    FilledButton(
                                                        onPressed: busy
                                                            ? null
                                                            : () => act(
                                                                mark, 'paid'),
                                                        child: const Text(
                                                            'I transferred \$15')),
                                                  if (mark['status'] ==
                                                      'no_show')
                                                    TextButton(
                                                        onPressed: busy
                                                            ? null
                                                            : () =>
                                                                correct(mark),
                                                        child: const Text(
                                                            'Correct attendance')),
                                                ]),
                                              ]))),
                                const SizedBox(height: 18),
                                const VersionFooter(),
                              ]))),
                ])));
  }
}
