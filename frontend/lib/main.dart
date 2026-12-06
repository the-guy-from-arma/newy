import 'dart:async';
import 'dart:math' as math;
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shared.dart';
import 'roster_page.dart';
import 'vehicle_setup.dart';
import 'app_theme.dart';
import 'shift_entry.dart';
import 'settings_hub.dart';

const disclaimer =
    'GigOS is an independent driver companion for route, mileage, speed-summary, break, vehicle-cost, and earnings tracking. Not affiliated with Uber, DoorDash, Grubhub, Instacart, Amazon Flex, or any delivery platform.';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppTheme.initialize();
  runApp(const GigOSApp());
}

class GigOSApp extends StatelessWidget {
  const GigOSApp({super.key});
  @override
  Widget build(BuildContext context) => const WorkspaceApp(home: AppRoot());
}

class AppRoot extends StatefulWidget {
  const AppRoot({super.key});

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> {
  String? token;
  Map<String, dynamic>? me;
  late ApiClient api;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    api = ApiClient(null);
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    token = prefs.getString('token');
    api.token = token;
    if (token != null) {
      try {
        me = await api.request('GET', '/me') as Map<String, dynamic>;
        await syncAppearance();
      } catch (_) {
        await prefs.remove('token');
        token = null;
      }
    }
    setState(() => loading = false);
  }

  Future<void> setSession(String nextToken, Map<String, dynamic> user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', nextToken);
    setState(() {
      token = nextToken;
      api.token = nextToken;
      me = user;
    });
    await syncAppearance();
  }

  Future<void> syncAppearance() async {
    try {
      final profile =
          await api.request('GET', '/preferences') as Map<String, dynamic>;
      if ((profile['version'] as num? ?? 0) > 0) {
        await AppTheme.setMode(profile['theme_mode'] as String? ?? 'system');
      }
    } catch (_) {/* Keep the locally saved appearance while offline. */}
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    setState(() {
      token = null;
      api.token = null;
      me = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (token == null) {
      return AuthScreen(api: api, onSession: setSession);
    }
    return HomeShell(api: api, user: me!, onLogout: logout);
  }
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.api, required this.onSession});
  final ApiClient api;
  final Future<void> Function(String token, Map<String, dynamic> user)
      onSession;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool register = false;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.api.request(
        'POST',
        register ? '/auth/register' : '/auth/login',
        body: {'email': email.text.trim(), 'password': password.text},
      ) as Map<String, dynamic>;
      await widget.onSession(
          data['access_token'] as String, data['user'] as Map<String, dynamic>);
    } catch (err) {
      setState(() => error = err.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const LogoBadge(size: 50),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('GigOS',
                              style: TextStyle(
                                  color: AppPalette.ink,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1)),
                          Text('DRIVER COMPANION',
                              style: TextStyle(
                                  color: AppPalette.muted,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.4)),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      gradient: const LinearGradient(
                          colors: [Color(0xff193452), AppPalette.solid],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('YOUR ROUTE BOARD',
                            style: TextStyle(
                                color: AppPalette.gold,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.5)),
                        SizedBox(height: 8),
                        Text('Make every shift easier to follow.',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 27,
                                fontWeight: FontWeight.w800,
                                height: 1.12,
                                letterSpacing: -.7)),
                        SizedBox(height: 10),
                        Text(
                            'Track mileage, vehicle cost and recovery breaks alongside your delivery apps.',
                            style: TextStyle(
                                color: Color(0xffcbd6e2), height: 1.45)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Row(
                    children: [
                      Expanded(
                          child: WelcomeFeature(
                              icon: Icons.route_outlined, label: 'Miles')),
                      SizedBox(width: 8),
                      Expanded(
                          child: WelcomeFeature(
                              icon: Icons.coffee_outlined, label: 'Breaks')),
                      SizedBox(width: 8),
                      Expanded(
                          child: WelcomeFeature(
                              icon: Icons.directions_car_outlined,
                              label: 'Wear')),
                    ],
                  ),
                  const SizedBox(height: 22),
                  TextField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email')),
                  const SizedBox(height: 12),
                  TextField(
                      controller: password,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password')),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        backgroundColor: AppPalette.solid),
                    child: Text(busy
                        ? 'Working...'
                        : register
                            ? 'Create Account'
                            : 'Open My Route Board'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => register = !register),
                    child: Text(register
                        ? 'Already have an account? Sign in'
                        : 'New driver? Create an account'),
                  ),
                  const SizedBox(height: 20),
                  Text(disclaimer,
                      style: TextStyle(
                          color: AppPalette.muted, height: 1.4, fontSize: 12)),
                  const VersionFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WelcomeFeature extends StatelessWidget {
  const WelcomeFeature({super.key, required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
          color: AppPalette.paper,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppPalette.line)),
      child: Column(
        children: [
          Icon(icon, color: AppPalette.mint),
          const SizedBox(height: 5),
          Text(label,
              style: TextStyle(
                  color: AppPalette.ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 12)),
        ],
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell(
      {super.key,
      required this.api,
      required this.user,
      required this.onLogout});
  final ApiClient api;
  final Map<String, dynamic> user;
  final VoidCallback onLogout;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int index = 4;
  int refreshTick = 0;

  void refresh() => setState(() => refreshTick++);

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final pages = [
      DashboardPage(
          api: widget.api,
          refreshTick: refreshTick,
          onChanged: refresh,
          onOpenTab: (value) => setState(() => index = value)),
      BreaksPage(api: widget.api, refreshTick: refreshTick, onChanged: refresh),
      WeeklyPage(api: widget.api, refreshTick: refreshTick),
      SettingsHubPage(
          user: widget.user,
          api: widget.api,
          onLogout: widget.onLogout,
          onChanged: refresh),
      RosterPage(
          api: widget.api, refreshTick: refreshTick, onChanged: refresh),
    ];
    final order = [4, 0, 2, 1, 3];
    final labels = ['Schedule', 'Shifts', 'Insights', 'Rest', 'Settings'];
    final icons = [
      Icons.space_dashboard_outlined,
      Icons.route_outlined,
      Icons.insights_outlined,
      Icons.coffee_outlined,
      Icons.tune
    ];
    final selected = order.indexOf(index);
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 1050;
      return Scaffold(
        body: Row(children: [
          if (wide)
            Container(
                width: 218,
                decoration: BoxDecoration(
                    color: AppPalette.paper,
                    border: Border(right: BorderSide(color: AppPalette.line))),
                child: SafeArea(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      const Padding(
                          padding: EdgeInsets.fromLTRB(22, 30, 20, 28),
                          child: Row(children: [
                            LogoBadge(size: 40),
                            SizedBox(width: 12),
                            Text('gigOS',
                                style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -1.5))
                          ])),
                      Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 22),
                          child: Text('YOUR WORKSPACE',
                              style: TextStyle(
                                  color: AppPalette.muted,
                                  fontSize: 10,
                                  letterSpacing: 1.7,
                                  fontWeight: FontWeight.w700))),
                      const SizedBox(height: 14),
                      for (var n = 0; n < order.length; n++)
                        Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 4),
                            child: ListTile(
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                                selected: selected == n,
                                selectedTileColor: AppPalette.bluePale,
                                selectedColor:
                                    Theme.of(context).colorScheme.primary,
                                leading: Icon(icons[n]),
                                title: Text(labels[n],
                                    style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600)),
                                onTap: () => setState(() => index = order[n]))),
                      const Spacer(),
                      Padding(
                          padding: const EdgeInsets.all(20),
                          child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                  color: AppPalette.bluePale,
                                  borderRadius: BorderRadius.circular(18)),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.auto_awesome,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary),
                                    const SizedBox(height: 10),
                                    const Text('Work on your terms.',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 6),
                                    Text(
                                        'Your availability. Your goals. Your pace.',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: AppPalette.muted))
                                  ]))),
                      Padding(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                          child: Row(children: [
                            Expanded(
                                child: Text('Workspace appearance',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: AppPalette.muted))),
                            IconButton(
                                tooltip: 'Toggle dark mode',
                                onPressed: () => AppTheme.setAccountMode(
                                    widget.api,
                                    AppPalette.dark ? 'light' : 'dark'),
                                icon: Icon(AppPalette.dark
                                    ? Icons.light_mode_outlined
                                    : Icons.dark_mode_outlined))
                          ])),
                    ]))),
          Expanded(child: IndexedStack(index: index, children: pages)),
        ]),
        bottomNavigationBar: wide
            ? null
            : SafeArea(
                child: NavigationBar(
                    height: 72,
                    selectedIndex: selected,
                    onDestinationSelected: (n) =>
                        setState(() => index = order[n]),
                    destinations: [
                    for (var n = 0; n < order.length; n++)
                      NavigationDestination(
                          icon: Icon(icons[n]), label: labels[n]),
                  ])),
      );
    });
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage(
      {super.key,
      required this.api,
      required this.refreshTick,
      required this.onChanged,
      required this.onOpenTab});
  final ApiClient api;
  final int refreshTick;
  final VoidCallback onChanged;
  final ValueChanged<int> onOpenTab;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  List<dynamic> shifts = [];
  Map<String, dynamic>? activeVehicle;
  String mileageMode = 'manual';
  bool loading = true;
  bool shiftBusy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(covariant DashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      shifts = await widget.api.request('GET', '/shifts') as List<dynamic>;
      activeVehicle = await widget.api.request('GET', '/vehicles/active')
          as Map<String, dynamic>?;
      final profile = await widget.api.request('GET', '/preferences')
          as Map<String, dynamic>;
      mileageMode = profile['mileage_mode'] as String? ?? 'manual';
      error = null;
    } catch (err) {
      error = err.toString();
    }
    if (mounted) setState(() => loading = false);
  }

  Map<String, dynamic>? get activeShift {
    for (final shift in shifts) {
      if (shift['ended_at'] == null) return shift as Map<String, dynamic>;
    }
    return null;
  }

  Future<void> startShift() async {
    setState(() {
      shiftBusy = true;
      error = null;
    });
    try {
      if (activeVehicle == null) {
        final vehicle = await Navigator.of(context).push<Map<String, dynamic>>(
          MaterialPageRoute(builder: (_) => VehicleSetupPage(api: widget.api)),
        );
        if (vehicle == null) return;
        setState(() => activeVehicle = vehicle);
      }
      if (!mounted) return;
      final platform = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => PlatformPicker(),
      );
      if (platform == null) return;
      await widget.api
          .request('POST', '/shifts/start', body: {'platform': platform});
      await load();
      widget.onChanged();
    } catch (err) {
      if (mounted) {
        setState(() => error = err.toString().replaceFirst('Exception: ', ''));
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(error ?? 'Could not start shift')));
      }
    } finally {
      if (mounted) setState(() => shiftBusy = false);
    }
  }

  Future<void> endShift(Map<String, dynamic> shift) async {
    final complete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End shift completely?'),
        content: const Text(
            'Choose yes only when you are done for this shift. If you are just pausing, keep the shift open and use a break type instead.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Not yet')),
          FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Yes, final tally')),
        ],
      ),
    );
    if (complete != true || !mounted) return;
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
          builder: (_) =>
              ShiftEntryPage(api: widget.api, shift: shift, endMode: true)),
    );
    if (result != null) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final active = activeShift;
    final today = shifts
        .where(
            (shift) => isToday(DateTime.parse(shift['started_at'] as String)))
        .toList();
    final grossToday = sumField(today, 'gross_earnings');
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    final weekShifts = shifts
        .where((s) => !DateTime.parse(s['started_at'] as String)
            .toLocal()
            .isBefore(monday))
        .toList();
    final weekGross = sumField(weekShifts, 'gross_earnings');
    final weekMiles = sumField(weekShifts, 'miles');
    final todayWear = today.fold<double>(0,
        (sum, shift) => sum + parse(shift['metrics']['maintenance_reserve']));

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 106),
            children: [
              Row(
                children: [
                  const LogoBadge(),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('SHIFT CONTROL',
                            style: TextStyle(
                                color: AppPalette.muted,
                                fontSize: 11,
                                fontWeight: FontWeight.w700)),
                        Text('Your shift workspace',
                            style: TextStyle(
                                color: AppPalette.ink,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -.6)),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                      onPressed: load,
                      tooltip: 'Refresh shift',
                      icon: const Icon(Icons.refresh_rounded)),
                ],
              ),
              const SizedBox(height: 18),
              if (error != null) ...[
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
                const SizedBox(height: 10),
              ],
              RevealIn(
                child: RouteHeroCard(
                  active: active,
                  grossToday: grossToday,
                  weekMiles: weekMiles,
                  todayWear: todayWear,
                  busy: shiftBusy,
                  onShiftAction: shiftBusy
                      ? null
                      : active == null
                          ? startShift
                          : () => endShift(active),
                ),
              ),
              if (active != null) ...[
                const SizedBox(height: 12),
                if (mileageMode == 'gps')
                  RevealIn(
                      delay: const Duration(milliseconds: 70),
                      child: LiveRouteTracker(
                          api: widget.api,
                          shift: active,
                          onChanged: widget.onChanged))
                else
                  Card(
                      child: ListTile(
                          contentPadding: const EdgeInsets.all(18),
                          leading: Icon(Icons.edit_road_outlined,
                              color: Theme.of(context).colorScheme.primary),
                          title: const Text('Manual mileage',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: const Text(
                              'At the end of your shift, enter total miles or start and end odometer readings. Movement tracking is off.'))),
                const SizedBox(height: 12),
                RevealIn(
                    delay: const Duration(milliseconds: 120),
                    child: ActiveShiftCard(
                        api: widget.api,
                        shift: active,
                        vehicle: activeVehicle,
                        onChanged: widget.onChanged)),
              ] else ...[
                const SizedBox(height: 12),
                const RevealIn(
                    delay: Duration(milliseconds: 80), child: SafetyPlanCard()),
              ],
              if (activeVehicle == null) ...[
                const SizedBox(height: 12),
                SetupPromptCard(
                  onTap: () async {
                    final vehicle =
                        await Navigator.of(context).push<Map<String, dynamic>>(
                      MaterialPageRoute(
                          builder: (_) => VehicleSetupPage(api: widget.api)),
                    );
                    if (vehicle != null) {
                      setState(() => activeVehicle = vehicle);
                    }
                  },
                ),
              ],
              const SizedBox(height: 16),
              RevealIn(
                delay: const Duration(milliseconds: 130),
                child: CompanionLaunchGrid(
                  active: active,
                  vehicle: activeVehicle,
                  weekGross: weekGross,
                  weekMiles: weekMiles,
                  onOpenTab: widget.onOpenTab,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Text('Recent shifts',
                      style: Theme.of(context).textTheme.titleLarge),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () async {
                      final result = await Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => ShiftEntryPage(api: widget.api)));
                      if (result != null) widget.onChanged();
                    },
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Log trip'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (loading)
                const Center(
                    child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator())),
              ...shifts.take(10).map((shift) => ShiftTile(
                  api: widget.api,
                  shift: shift as Map<String, dynamic>,
                  onChanged: widget.onChanged)),
              const VersionFooter(),
            ],
          ),
        ),
      ),
    );
  }
}

class RouteHeroCard extends StatelessWidget {
  const RouteHeroCard({
    super.key,
    required this.active,
    required this.grossToday,
    required this.weekMiles,
    required this.todayWear,
    required this.busy,
    required this.onShiftAction,
  });

  final Map<String, dynamic>? active;
  final double grossToday;
  final double weekMiles;
  final double todayWear;
  final bool busy;
  final VoidCallback? onShiftAction;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final running = active != null;
    final status = active?['break_status'] as Map<String, dynamic>?;
    final required = status?['break_required'] == true;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(27),
        gradient: const LinearGradient(
            colors: [Color(0xff193452), AppPalette.solid],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight),
        boxShadow: const [
          BoxShadow(
              color: Color(0x2214263d), blurRadius: 24, offset: Offset(0, 10))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedRoadBadge(active: running, warning: required),
              const SizedBox(width: 9),
              Text(running ? 'LIVE SHIFT' : 'READY FOR TODAY',
                  style: const TextStyle(
                      color: AppPalette.gold,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4)),
              const Spacer(),
              if (running)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                      color: required ? AppPalette.coral : AppPalette.mint,
                      borderRadius: BorderRadius.circular(999)),
                  child: Text(required ? 'BREAK NOW' : 'SHIFT ACTIVE',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            running
                ? '${active!['platform']} shift in progress'
                : 'Let the shift feel lighter.',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 25,
                fontWeight: FontWeight.w800,
                height: 1.15,
                letterSpacing: -.6),
          ),
          const SizedBox(height: 8),
          Text(
            running
                ? '${active!['metrics']['total_minutes']} min online - ${active!['trips']} completed deliveries'
                : 'Log your miles, earnings and rest stops in one workspace.',
            style: const TextStyle(color: Color(0xffcbd6e2), height: 1.4),
          ),
          const SizedBox(height: 16),
          RouteMotionStrip(active: running, warning: required),
          const SizedBox(height: 17),
          Row(
            children: [
              HeroValue(label: 'Today', value: money(grossToday)),
              HeroValue(
                  label: 'Week miles', value: weekMiles.toStringAsFixed(1)),
              HeroValue(label: 'Wear saved', value: money(todayWear)),
            ],
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onShiftAction,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor:
                  running ? const Color(0xffffebe8) : AppPalette.gold,
              foregroundColor: running ? AppPalette.coral : AppPalette.ink,
            ),
            icon: Icon(running ? Icons.stop_rounded : Icons.play_arrow_rounded),
            label: Text(busy
                ? 'Starting...'
                : running
                    ? 'Finish shift and tally'
                    : 'Start driving shift'),
          ),
        ],
      ),
    );
  }
}

class RevealIn extends StatefulWidget {
  const RevealIn({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<RevealIn> createState() => _RevealInState();
}

class _RevealInState extends State<RevealIn> {
  bool visible = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer(widget.delay, () {
      if (mounted) setState(() => visible = true);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 470),
      curve: Curves.easeOutCubic,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0, .07),
        duration: const Duration(milliseconds: 470),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class AnimatedRoadBadge extends StatefulWidget {
  const AnimatedRoadBadge(
      {super.key, required this.active, required this.warning});
  final bool active;
  final bool warning;

  @override
  State<AnimatedRoadBadge> createState() => _AnimatedRoadBadgeState();
}

class _AnimatedRoadBadgeState extends State<AnimatedRoadBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1500))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final color = widget.warning ? AppPalette.coral : AppPalette.gold;
    return AnimatedBuilder(
      animation: controller,
      builder: (_, child) => Transform.scale(
        scale: .96 + controller.value * (widget.active ? .12 : .06),
        child: Container(
          width: 31,
          height: 31,
          decoration: BoxDecoration(
            color: color.withAlpha(
                38 + (controller.value * (widget.active ? 40 : 20)).round()),
            shape: BoxShape.circle,
          ),
          child: child,
        ),
      ),
      child: Icon(widget.warning ? Icons.coffee_rounded : Icons.route_rounded,
          color: color, size: 18),
    );
  }
}

class RouteMotionStrip extends StatefulWidget {
  const RouteMotionStrip(
      {super.key, required this.active, required this.warning});
  final bool active;
  final bool warning;

  @override
  State<RouteMotionStrip> createState() => _RouteMotionStripState();
}

class _RouteMotionStripState extends State<RouteMotionStrip>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  Duration get pace => Duration(milliseconds: widget.active ? 1800 : 3200);

  @override
  void initState() {
    super.initState();
    controller = AnimationController(vsync: this, duration: pace)..repeat();
  }

  @override
  void didUpdateWidget(covariant RouteMotionStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      controller.duration = pace;
      controller.repeat();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final carColor = widget.warning ? AppPalette.coral : AppPalette.gold;
    return LayoutBuilder(
      builder: (context, constraints) => Container(
        height: 44,
        decoration: BoxDecoration(
            color: const Color(0x18ffffff),
            borderRadius: BorderRadius.circular(14)),
        clipBehavior: Clip.antiAlias,
        child: AnimatedBuilder(
          animation: controller,
          builder: (_, __) {
            final travel = math.max(0.0, constraints.maxWidth - 62).toDouble();
            final progress = widget.active
                ? controller.value
                : .08 + (controller.value * .24);
            return Stack(
              children: [
                Positioned(
                  left: 12,
                  right: 12,
                  top: 27,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: List.generate(
                      7,
                      (_) => Container(
                          width: 20,
                          height: 2,
                          decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(9))),
                    ),
                  ),
                ),
                Positioned(
                  left: 10 + (travel * progress),
                  top: 7,
                  child: Container(
                    width: 40,
                    height: 27,
                    decoration: BoxDecoration(
                        color: carColor,
                        borderRadius: BorderRadius.circular(10)),
                    child: Icon(
                        widget.warning
                            ? Icons.coffee_rounded
                            : Icons.directions_car_rounded,
                        color: AppPalette.ink,
                        size: 18),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class HeroValue extends StatelessWidget {
  const HeroValue({super.key, required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 7),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
        decoration: BoxDecoration(
            color: const Color(0x14ffffff),
            borderRadius: BorderRadius.circular(15)),
        child: Column(
          children: [
            Text(value,
                style: const TextStyle(
                    color: AppPalette.gold,
                    fontSize: 18,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 3),
            Text(label,
                style: const TextStyle(color: Color(0xffbdc7d3), fontSize: 11),
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

class SafetyPlanCard extends StatelessWidget {
  const SafetyPlanCard({super.key});

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: AppPalette.purplePale,
          borderRadius: BorderRadius.circular(22)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RoundedIcon(
              icon: Icons.coffee_outlined,
              background: AppPalette.gold,
              foreground: AppPalette.ink),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your break plan',
                    style: TextStyle(
                        color: AppPalette.ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 16)),
                const SizedBox(height: 4),
                Text(
                    'A 15 minute recovery stop unlocks after 80 minutes and is required after 5 completed deliveries. Fatigue warning at 8 hours.',
                    style: TextStyle(
                        color: AppPalette.muted, height: 1.4, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CompanionLaunchGrid extends StatelessWidget {
  const CompanionLaunchGrid(
      {super.key,
      required this.active,
      required this.vehicle,
      required this.weekGross,
      required this.weekMiles,
      required this.onOpenTab});
  final Map<String, dynamic>? active;
  final Map<String, dynamic>? vehicle;
  final double weekGross;
  final double weekMiles;
  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final breakText = active == null
        ? 'View safety plan'
        : '${active!['break_status']['level']} status';
    final vehicleText = vehicle == null
        ? 'Set up your car'
        : '${vehicle!['mpg_combined']} MPG estimate';
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.55,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      children: [
        CompanionTile(
            label: 'Breaks',
            detail: breakText,
            icon: Icons.coffee_rounded,
            background: AppPalette.mintPale,
            accent: AppPalette.mint,
            onTap: () => onOpenTab(1)),
        CompanionTile(
            label: 'This Week',
            detail: '${money(weekGross)} - ${weekMiles.toStringAsFixed(0)} mi',
            icon: Icons.bar_chart_rounded,
            background: AppPalette.purplePale,
            accent: AppPalette.gold,
            onTap: () => onOpenTab(2)),
        CompanionTile(
            label: 'Vehicle',
            detail: vehicleText,
            icon: Icons.directions_car_rounded,
            background: AppPalette.bluePale,
            accent: const Color(0xff8eb6ef),
            onTap: () => onOpenTab(3)),
        CompanionTile(
            label: 'Costs',
            detail: 'Fuel and wear',
            icon: Icons.receipt_long_rounded,
            background: AppPalette.purplePale,
            accent: const Color(0xff9276bc),
            onTap: () => onOpenTab(2)),
      ],
    );
  }
}

class CompanionTile extends StatelessWidget {
  const CompanionTile(
      {super.key,
      required this.label,
      required this.detail,
      required this.icon,
      required this.background,
      required this.accent,
      required this.onTap});
  final String label;
  final String detail;
  final IconData icon;
  final Color background;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(21),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(21),
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Row(
            children: [
              RoundedIcon(
                  icon: icon, background: accent, foreground: Colors.white),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: TextStyle(
                            color: AppPalette.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 14)),
                    Text(detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(color: AppPalette.muted, fontSize: 10.5)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RoundedIcon extends StatelessWidget {
  const RoundedIcon(
      {super.key,
      required this.icon,
      required this.background,
      required this.foreground});
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Container(
      width: 43,
      height: 43,
      decoration: BoxDecoration(
          color: background, borderRadius: BorderRadius.circular(14)),
      child: Icon(icon, color: foreground, size: 23),
    );
  }
}

class LiveRouteTracker extends StatefulWidget {
  const LiveRouteTracker(
      {super.key,
      required this.api,
      required this.shift,
      required this.onChanged});
  final ApiClient api;
  final Map<String, dynamic> shift;
  final VoidCallback onChanged;

  @override
  State<LiveRouteTracker> createState() => _LiveRouteTrackerState();
}

class _LiveRouteTrackerState extends State<LiveRouteTracker> {
  StreamSubscription<html.Geoposition>? subscription;
  Timer? saveDelay;
  GeoPoint? lastPoint;
  DateTime? lastSampleAt;
  bool starting = false;
  bool saving = false;
  String? message;
  late double totalMiles;
  late double trackedMiles;
  late double averageMph;
  late double maxMph;
  double currentMph = 0;
  int speedSamples = 0;

  bool get tracking => subscription != null;

  @override
  void initState() {
    super.initState();
    syncFromShift();
  }

  @override
  void didUpdateWidget(covariant LiveRouteTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shift['id'] != widget.shift['id']) {
      stopTracking(save: false);
      syncFromShift();
    } else if (!tracking) {
      syncFromShift();
    }
  }

  void syncFromShift() {
    totalMiles = parse(widget.shift['miles']);
    trackedMiles = parse(widget.shift['tracked_miles']);
    averageMph = parse(widget.shift['average_speed_mph']);
    maxMph = parse(widget.shift['max_speed_mph']);
    speedSamples = averageMph > 0 ? 1 : 0;
  }

  @override
  void dispose() {
    saveDelay?.cancel();
    subscription?.cancel();
    super.dispose();
  }

  Future<void> startTracking() async {
    setState(() {
      starting = true;
      message = null;
    });
    try {
      final initial = await html.window.navigator.geolocation
          .getCurrentPosition(enableHighAccuracy: true);
      capturePosition(initial, recordDistance: false);
      subscription = html.window.navigator.geolocation
          .watchPosition(enableHighAccuracy: true)
          .listen(
        capturePosition,
        onError: (_) {
          if (mounted) {
            setState(() => message =
                'GPS signal paused. Check location permission and keep GigOS visible.');
          }
        },
      );
      if (mounted) {
        setState(() {
          starting = false;
          message =
              'Live GPS is recording summary mileage while GigOS is open.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          starting = false;
          message = 'Location permission is needed to record route distance.';
        });
      }
    }
  }

  Future<void> stopTracking({bool save = true}) async {
    await subscription?.cancel();
    subscription = null;
    lastPoint = null;
    lastSampleAt = null;
    saveDelay?.cancel();
    if (save) await saveSummary();
    if (mounted) {
      setState(() => message =
          'GPS stopped. Your saved route summary stays with this shift.');
    }
  }

  void capturePosition(html.Geoposition position,
      {bool recordDistance = true}) {
    if (!mounted) return;
    final coords = position.coords;
    final latitude = coords?.latitude;
    final longitude = coords?.longitude;
    if (latitude == null || longitude == null) return;
    final point = GeoPoint(latitude.toDouble(), longitude.toDouble());
    final now = DateTime.now();
    final accuracy = coords?.accuracy?.toDouble() ?? 999;
    if (recordDistance &&
        lastPoint != null &&
        lastSampleAt != null &&
        accuracy <= 100) {
      final seconds = now.difference(lastSampleAt!).inMilliseconds / 1000;
      final movedMiles = milesBetween(lastPoint!, point);
      final providedSpeed = coords?.speed;
      final calculatedMph = providedSpeed != null && providedSpeed >= 0
          ? providedSpeed.toDouble() * 2.236936
          : seconds > 0
              ? movedMiles / (seconds / 3600)
              : 0.0;
      if (calculatedMph < 3) {
        if (currentMph != 0 && mounted) setState(() => currentMph = 0);
      } else if (seconds > 0 &&
          movedMiles > .001 &&
          movedMiles < 2 &&
          calculatedMph <= 110) {
        setState(() {
          totalMiles += movedMiles;
          trackedMiles += movedMiles;
          currentMph = calculatedMph;
          averageMph = ((averageMph * speedSamples) + calculatedMph) /
              (speedSamples + 1);
          speedSamples += 1;
          maxMph = math.max(maxMph, calculatedMph);
        });
        saveDelay?.cancel();
        saveDelay = Timer(const Duration(seconds: 10), saveSummary);
      }
    }
    lastPoint = point;
    lastSampleAt = now;
  }

  Future<void> saveSummary() async {
    if (saving) return;
    saving = true;
    try {
      await widget.api.request('PATCH', '/shifts/${widget.shift['id']}', body: {
        'miles': rounded(totalMiles),
        'tracked_miles': rounded(trackedMiles),
        'average_speed_mph': rounded(averageMph),
        'max_speed_mph': rounded(maxMph),
      });
      if (mounted) widget.onChanged();
    } catch (_) {
      if (mounted) {
        setState(() => message =
            'Route summary will retry when GPS records another point.');
      }
    } finally {
      saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final estimatedWear = totalMiles * .15;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: AppPalette.bluePale, borderRadius: BorderRadius.circular(23)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              RoundedIcon(
                  icon: Icons.near_me_rounded,
                  background: const Color(0xff8eb6ef),
                  foreground: AppPalette.ink),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Route recorder',
                        style: TextStyle(
                            color: AppPalette.ink,
                            fontSize: 17,
                            fontWeight: FontWeight.w800)),
                    Text('Mileage and speed summary',
                        style:
                            TextStyle(color: AppPalette.muted, fontSize: 12)),
                  ],
                ),
              ),
              if (tracking) const PulseStatus(label: 'LIVE'),
            ],
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              TrackerValue(
                  label: 'GPS miles', value: trackedMiles.toStringAsFixed(1)),
              TrackerValue(
                  label: 'Now MPH', value: currentMph.toStringAsFixed(0)),
              TrackerValue(
                  label: 'Avg MPH', value: averageMph.toStringAsFixed(0)),
              TrackerValue(label: 'Wear', value: money(estimatedWear)),
            ],
          ),
          const SizedBox(height: 13),
          if (message != null) ...[
            Text(message!,
                style: TextStyle(
                    color: AppPalette.muted, fontSize: 12, height: 1.35)),
            const SizedBox(height: 10),
          ],
          FilledButton.icon(
            onPressed: starting
                ? null
                : tracking
                    ? () => stopTracking()
                    : startTracking,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              backgroundColor: tracking ? AppPalette.paper : AppPalette.solid,
              foregroundColor: tracking ? AppPalette.ink : Colors.white,
            ),
            icon:
                Icon(tracking ? Icons.pause_rounded : Icons.gps_fixed_rounded),
            label: Text(starting
                ? 'Connecting to GPS...'
                : tracking
                    ? 'Stop and save GPS'
                    : 'Start GPS while app is open'),
          ),
          const SizedBox(height: 9),
          Text(
              'Current web version records while this screen remains active. True background collection alongside delivery apps requires the native mobile build.',
              style: TextStyle(
                  color: AppPalette.muted, fontSize: 11, height: 1.35)),
        ],
      ),
    );
  }
}

class PulseStatus extends StatefulWidget {
  const PulseStatus({super.key, required this.label});
  final String label;

  @override
  State<PulseStatus> createState() => _PulseStatusState();
}

class _PulseStatusState extends State<PulseStatus>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return AnimatedBuilder(
      animation: controller,
      builder: (_, child) => Opacity(
        opacity: .65 + controller.value * .35,
        child:
            Transform.scale(scale: .98 + controller.value * .04, child: child),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
            color: AppPalette.mint, borderRadius: BorderRadius.circular(999)),
        child: Text(widget.label,
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 10,
                letterSpacing: .7)),
      ),
    );
  }
}

class TrackerValue extends StatelessWidget {
  const TrackerValue({super.key, required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Expanded(
      child: Column(
        children: [
          Text(value,
              style: TextStyle(
                  color: AppPalette.ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 17)),
          Text(label,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppPalette.muted, fontSize: 10)),
        ],
      ),
    );
  }
}

class ActiveShiftCard extends StatefulWidget {
  const ActiveShiftCard(
      {super.key,
      required this.api,
      required this.shift,
      required this.vehicle,
      required this.onChanged});
  final ApiClient api;
  final Map<String, dynamic> shift;
  final Map<String, dynamic>? vehicle;
  final VoidCallback onChanged;

  @override
  State<ActiveShiftCard> createState() => _ActiveShiftCardState();
}

class _ActiveShiftCardState extends State<ActiveShiftCard> {
  bool get breakAllowed {
    final status = widget.shift['break_status'] as Map<String, dynamic>;
    return status['break_allowed'] == true || status['break_required'] == true;
  }

  bool get breakRequired {
    final status = widget.shift['break_status'] as Map<String, dynamic>;
    return status['break_required'] == true ||
        widget.shift['break_required'] == true;
  }

  bool get lunchAllowed {
    final status = widget.shift['break_status'] as Map<String, dynamic>;
    return status['lunch_allowed'] == true;
  }

  Future<void> completeTrip(BuildContext context,
      {required bool multiOrder}) async {
    int count = 1;
    if (multiOrder) {
      final picked = await showDialog<int>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Multi-order complete'),
          content: const Text(
              'Use this only when multiple orders were completed in one trip. This bypasses the hidden cooldown.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(2),
                child: const Text('2 orders')),
            TextButton(
                onPressed: () => Navigator.of(context).pop(3),
                child: const Text('3 orders')),
            FilledButton(
                onPressed: () => Navigator.of(context).pop(4),
                child: const Text('4+ orders')),
          ],
        ),
      );
      if (picked == null) return;
      count = picked;
    } else {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Trip completed?'),
          content: const Text(
              'Only tap the plus button after the order is fully completed. A hidden cooldown helps prevent accidental duplicate trips.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Add trip')),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    try {
      await widget.api.request('POST', '/shifts/${widget.shift['id']}/trips',
          body: {'count': count, 'multi_order': multiOrder});
      widget.onChanged();
    } catch (err) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(err.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  Future<void> startBreak(BuildContext context, String breakType) async {
    try {
      final summary = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => ShiftSummaryDialog(shift: widget.shift),
      );
      if (summary == null) return;
      await widget.api
          .request('PATCH', '/shifts/${widget.shift['id']}', body: summary);
      if (!context.mounted) return;
      final shiftForBreak = Map<String, dynamic>.from(widget.shift);
      shiftForBreak.addAll(summary);
      final result = await Navigator.of(context).push(
        MaterialPageRoute(
            builder: (_) => RestStopPage(
                api: widget.api,
                shift: shiftForBreak,
                breakType: breakType,
                summary: summary)),
      );
      if (result != null) widget.onChanged();
    } catch (err) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(err.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  Future<void> endBreak(BuildContext context, int id) async {
    try {
      await widget.api.request('PATCH', '/breaks/$id/end', body: {});
      widget.onChanged();
    } catch (err) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(err.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final breaks = widget.shift['breaks'] as List<dynamic>;
    final activeBreak = breaks
        .cast<Map<String, dynamic>?>()
        .firstWhere((item) => item?['ended_at'] == null, orElse: () => null);
    final vehicle = widget.vehicle;
    final tripCount = (widget.shift['trips_since_break'] as num?)?.toInt() ?? 0;
    final vehicleName = vehicle == null
        ? 'No vehicle selected'
        : '${vehicle['year']} ${vehicle['make']} ${vehicle['model']}';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: breakRequired ? AppPalette.coralPale : AppPalette.mintPale,
        borderRadius: BorderRadius.circular(23),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              RoundedIcon(
                icon: breakRequired
                    ? Icons.priority_high_rounded
                    : Icons.check_rounded,
                background: breakRequired ? AppPalette.coral : AppPalette.mint,
                foreground: Colors.white,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        breakRequired
                            ? 'Recovery stop required'
                            : 'Delivery counter',
                        style: TextStyle(
                            color: AppPalette.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 17)),
                    Text(vehicleName,
                        style:
                            TextStyle(color: AppPalette.muted, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TweenAnimationBuilder<double>(
                  duration: const Duration(milliseconds: 650),
                  curve: Curves.easeOutCubic,
                  tween: Tween(
                      begin: 0, end: (tripCount / 5).clamp(0, 1).toDouble()),
                  builder: (_, value, __) => ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      minHeight: 9,
                      value: value,
                      backgroundColor: const Color(0xbfffffff),
                      valueColor: AlwaysStoppedAnimation<Color>(
                          breakRequired ? AppPalette.coral : AppPalette.mint),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Text('$tripCount / 5 trips',
                  style: TextStyle(
                      color: AppPalette.ink, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 10),
          Text(widget.shift['break_status']['message'],
              style: TextStyle(
                  color: breakRequired ? AppPalette.coral : AppPalette.muted,
                  height: 1.35,
                  fontSize: 12)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: breakRequired
                    ? null
                    : () => completeTrip(context, multiOrder: false),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Trip complete'),
              ),
              OutlinedButton.icon(
                onPressed: breakRequired
                    ? null
                    : () => completeTrip(context, multiOrder: true),
                icon: const Icon(Icons.playlist_add_rounded),
                label: const Text('Stacked order'),
              ),
              OutlinedButton.icon(
                  onPressed: () => requestPwaNotifications(context),
                  icon: const Icon(Icons.notifications_outlined),
                  label: const Text('Alerts')),
            ],
          ),
          const SizedBox(height: 12),
          if (activeBreak == null)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed:
                      breakAllowed ? () => startBreak(context, 'rest') : null,
                  style: FilledButton.styleFrom(
                      backgroundColor:
                          breakRequired ? AppPalette.coral : AppPalette.ink),
                  icon: const Icon(Icons.coffee_outlined),
                  label: Text(
                      breakRequired ? 'Take required break' : 'Start break'),
                ),
                OutlinedButton.icon(
                    onPressed: lunchAllowed
                        ? () => startBreak(context, 'lunch')
                        : null,
                    icon: const Icon(Icons.lunch_dining_outlined),
                    label: const Text('Lunch')),
                OutlinedButton.icon(
                    onPressed: () => startBreak(context, 'emergency'),
                    icon: const Icon(Icons.emergency_outlined),
                    label: const Text('Emergency')),
              ],
            )
          else
            ActiveBreakButton(
                breakItem: activeBreak,
                onEnd: () => endBreak(context, activeBreak['id'] as int)),
        ],
      ),
    );
  }
}

class ActiveBreakButton extends StatefulWidget {
  const ActiveBreakButton(
      {super.key, required this.breakItem, required this.onEnd});
  final Map<String, dynamic> breakItem;
  final Future<void> Function() onEnd;

  @override
  State<ActiveBreakButton> createState() => _ActiveBreakButtonState();
}

class _ActiveBreakButtonState extends State<ActiveBreakButton> {
  Timer? ticker;
  int remainingSeconds = 0;
  bool notified = false;
  int tipIndex = 0;
  final tips = [
    'Bathroom, water, reset.',
    'Coffee only if parked safely.',
    'Check in with family.',
    'Stretch before the next run.',
    'Watch traffic and parking signs.',
  ];

  @override
  void initState() {
    super.initState();
    syncRemaining();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) => syncRemaining());
  }

  @override
  void didUpdateWidget(covariant ActiveBreakButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.breakItem['id'] != widget.breakItem['id']) {
      notified = false;
      syncRemaining();
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }

  void syncRemaining() {
    final startedAt = DateTime.parse(widget.breakItem['started_at'] as String);
    final plannedSeconds =
        (parse(widget.breakItem['planned_minutes']) * 60).round();
    final endAt = startedAt
        .add(Duration(seconds: plannedSeconds > 0 ? plannedSeconds : 900));
    final next = endAt
        .difference(DateTime.now())
        .inSeconds
        .clamp(0, 24 * 60 * 60)
        .toInt();
    if (!mounted) return;
    setState(() {
      remainingSeconds = next;
      if (remainingSeconds % 18 == 0) tipIndex = (tipIndex + 1) % tips.length;
    });
    if (next == 0 && !notified) {
      notified = true;
      showPwaNotification('GigOS break complete',
          'Your break timer is done. You can return to shift or end the active break.');
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final manual = widget.breakItem['manual_override'] == true;
    final minutes = (remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (remainingSeconds % 60).toString().padLeft(2, '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const RecoveryBeacon(size: 62),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    remainingSeconds == 0
                        ? 'Reset complete'
                        : '$minutes:$seconds',
                    style: TextStyle(
                        color: AppPalette.ink,
                        fontSize: 27,
                        fontWeight: FontWeight.w900)),
                Text(
                    remainingSeconds == 0
                        ? 'Ready when you are'
                        : 'rest break remaining',
                    style: TextStyle(color: AppPalette.muted, fontSize: 12)),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: remainingSeconds == 0 ? widget.onEnd : null,
          icon: Icon(remainingSeconds == 0
              ? Icons.timer_off_outlined
              : Icons.lock_clock_outlined),
          label: Text(remainingSeconds == 0
              ? 'Return to shift'
              : 'Timer locked until reset ends'),
        ),
        const SizedBox(height: 8),
        Text(tips[tipIndex], style: TextStyle(color: AppPalette.muted)),
        if (manual)
          Text(
              'This older recorded stop still needs a complete 15 minute rest break before more deliveries.',
              style: TextStyle(color: AppPalette.coral)),
      ],
    );
  }
}

class DrivingOSPanel extends StatefulWidget {
  const DrivingOSPanel({super.key, required this.shift, required this.vehicle});
  final Map<String, dynamic> shift;
  final Map<String, dynamic>? vehicle;

  @override
  State<DrivingOSPanel> createState() => _DrivingOSPanelState();
}

class _DrivingOSPanelState extends State<DrivingOSPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1800))
      ..repeat();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final vehicleName = widget.vehicle == null
        ? 'Gig vehicle'
        : '${widget.vehicle!['make']} ${widget.vehicle!['model']}';
    final trips = widget.shift['trips']?.toString() ?? '0';
    return Card(
      child: SizedBox(
        height: 210,
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            return Stack(
              children: [
                Positioned.fill(
                    child: CustomPaint(
                        painter:
                            DrivingScenePainter(progress: controller.value))),
                Positioned(
                  left: 18,
                  top: 16,
                  right: 18,
                  child: Row(
                    children: [
                      const LogoBadge(),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                widget.shift['platform']?.toString() ??
                                    'On shift',
                                style: const TextStyle(
                                    fontSize: 22, fontWeight: FontWeight.w900)),
                            Text(vehicleName,
                                style:
                                    const TextStyle(color: Color(0xffc7d7c9))),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                            color: const Color(0xff101418),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xff32d583))),
                        child: Text('$trips trips',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: Color(0xff32d583))),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 34,
                  child: Center(child: CarSilhouette(label: vehicleName)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class DrivingScenePainter extends CustomPainter {
  DrivingScenePainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final sky = Paint()
      ..shader =
          const LinearGradient(colors: [Color(0xff16242b), Color(0xff101418)])
              .createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sky);

    final horizon = Paint()..color = const Color(0xff20333a);
    canvas.drawPath(
      Path()
        ..moveTo(0, size.height * .54)
        ..quadraticBezierTo(
            size.width * .35, size.height * .36, size.width, size.height * .50)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close(),
      horizon,
    );

    final road = Paint()..color = const Color(0xff1b2026);
    canvas.drawPath(
      Path()
        ..moveTo(size.width * .18, size.height)
        ..lineTo(size.width * .42, size.height * .55)
        ..lineTo(size.width * .58, size.height * .55)
        ..lineTo(size.width * .82, size.height)
        ..close(),
      road,
    );

    final linePaint = Paint()
      ..color = const Color(0xfffdb022)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 7; i++) {
      final y =
          size.height * .58 + ((i * 36 + progress * 60) % (size.height * .48));
      final scale = (y - size.height * .55) / (size.height * .45);
      final x = size.width / 2;
      canvas.drawLine(Offset(x, y), Offset(x, y + 12 + scale * 22), linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant DrivingScenePainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class CarSilhouette extends StatelessWidget {
  const CarSilhouette({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return SizedBox(
      width: 190,
      height: 68,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            bottom: 8,
            child: Container(
              width: 164,
              height: 34,
              decoration: BoxDecoration(
                  color: const Color(0xff32d583),
                  borderRadius: BorderRadius.circular(18)),
            ),
          ),
          Positioned(
            top: 6,
            child: Container(
              width: 92,
              height: 34,
              decoration: BoxDecoration(
                  color: const Color(0xff1d252c),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xff32d583), width: 3)),
            ),
          ),
          const Positioned(
              left: 30,
              bottom: 0,
              child: Icon(Icons.circle, color: Color(0xff101418), size: 28)),
          const Positioned(
              right: 30,
              bottom: 0,
              child: Icon(Icons.circle, color: Color(0xff101418), size: 28)),
        ],
      ),
    );
  }
}

class FinalTallyCard extends StatelessWidget {
  const FinalTallyCard({super.key, required this.shift});
  final Map<String, dynamic> shift;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final metrics = shift['metrics'] as Map<String, dynamic>;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Final tally preview',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            ReportRow('Gross', money(shift['gross_earnings'])),
            ReportRow('Trips', shift['trips'].toString()),
            ReportRow('Total miles', parse(shift['miles']).toStringAsFixed(1)),
            ReportRow('GPS tracked miles',
                parse(shift['tracked_miles']).toStringAsFixed(1)),
            ReportRow('Average MPH',
                parse(shift['average_speed_mph']).toStringAsFixed(0)),
            ReportRow(
                'Vehicle wear reserve', money(metrics['maintenance_reserve'])),
            ReportRow('Net hourly', money(metrics['net_hourly'])),
            ReportRow('Net profit', money(metrics['net_profit'])),
          ],
        ),
      ),
    );
  }
}

class ShiftSummaryDialog extends StatefulWidget {
  const ShiftSummaryDialog({super.key, required this.shift});
  final Map<String, dynamic> shift;

  @override
  State<ShiftSummaryDialog> createState() => _ShiftSummaryDialogState();
}

class _ShiftSummaryDialogState extends State<ShiftSummaryDialog> {
  late final TextEditingController gross;
  late final TextEditingController tips;
  late final TextEditingController trips;
  late final TextEditingController miles;
  late final TextEditingController active;
  late final TextEditingController daily;

  @override
  void initState() {
    super.initState();
    gross = TextEditingController(
        text: widget.shift['gross_earnings']?.toString() ?? '0');
    tips = TextEditingController(text: widget.shift['tips']?.toString() ?? '0');
    trips =
        TextEditingController(text: widget.shift['trips']?.toString() ?? '0');
    miles =
        TextEditingController(text: widget.shift['miles']?.toString() ?? '0');
    active = TextEditingController(
        text: widget.shift['active_minutes']?.toString() ?? '0');
    daily = TextEditingController(
        text: widget.shift['daily_minutes']?.toString() ?? '0');
  }

  @override
  void dispose() {
    gross.dispose();
    tips.dispose();
    trips.dispose();
    miles.dispose();
    active.dispose();
    daily.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return AlertDialog(
      title: Text('${widget.shift['platform']} summary'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Field(
                controller: gross,
                label: 'Gross earnings so far',
                icon: Icons.attach_money),
            Field(
                controller: tips,
                label: 'Tips so far',
                icon: Icons.volunteer_activism_outlined),
            Field(
                controller: trips,
                label: 'Trips completed',
                icon: Icons.local_shipping_outlined),
            Field(
                controller: miles,
                label: 'Miles driven',
                icon: Icons.route_outlined),
            Field(
                controller: active,
                label: 'Active minutes',
                icon: Icons.timer_outlined),
            Field(
                controller: daily,
                label: 'Daily online minutes',
                icon: Icons.watch_later_outlined),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop({
            'platform': widget.shift['platform'],
            'gross_earnings': parse(gross.text),
            'tips': parse(tips.text),
            'trips': int.tryParse(trips.text) ?? 0,
            'miles': parse(miles.text),
            'active_minutes': int.tryParse(active.text) ?? 0,
            'daily_minutes': int.tryParse(daily.text) ?? 0,
          }),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

class BreaksPage extends StatefulWidget {
  const BreaksPage(
      {super.key,
      required this.api,
      required this.refreshTick,
      required this.onChanged});
  final ApiClient api;
  final int refreshTick;
  final VoidCallback onChanged;

  @override
  State<BreaksPage> createState() => _BreaksPageState();
}

class _BreaksPageState extends State<BreaksPage> {
  List<dynamic> shifts = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(covariant BreaksPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) load();
  }

  Map<String, dynamic>? get activeShift {
    for (final item in shifts) {
      if (item['ended_at'] == null) return item as Map<String, dynamic>;
    }
    return null;
  }

  Future<void> load() async {
    try {
      shifts = await widget.api.request('GET', '/shifts') as List<dynamic>;
      error = null;
    } catch (err) {
      error = err.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> beginBreak(String type) async {
    final shift = activeShift;
    if (shift == null) return;
    final summary = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => ShiftSummaryDialog(shift: shift),
    );
    if (summary == null) return;
    try {
      await widget.api
          .request('PATCH', '/shifts/${shift['id']}', body: summary);
      if (!mounted) return;
      final current = Map<String, dynamic>.from(shift)..addAll(summary);
      final result = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
            builder: (_) => RestStopPage(
                api: widget.api,
                shift: current,
                breakType: type,
                summary: summary)),
      );
      if (result == true) {
        await load();
        widget.onChanged();
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(err.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  Future<void> endBreak(int id) async {
    try {
      await widget.api.request('PATCH', '/breaks/$id/end', body: {});
      await load();
      widget.onChanged();
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(err.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final shift = activeShift;
    final status = shift?['break_status'] as Map<String, dynamic>?;
    final allowed =
        status?['break_allowed'] == true || status?['break_required'] == true;
    final required = status?['break_required'] == true;
    final activeBreak = shift == null
        ? null
        : (shift['breaks'] as List<dynamic>)
            .cast<Map<String, dynamic>?>()
            .firstWhere((item) => item?['ended_at'] == null,
                orElse: () => null);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 108),
          children: [
            Row(
              children: [
                const LogoBadge(),
                const SizedBox(width: 11),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('RESET ROUTINE',
                        style: TextStyle(
                            color: AppPalette.muted,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2)),
                    Text('Rest Breaks',
                        style: TextStyle(
                            color: AppPalette.ink,
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.6)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 17),
            const RevealIn(child: RecoveryHero()),
            const SizedBox(height: 14),
            RevealIn(
              delay: const Duration(milliseconds: 90),
              child: Container(
                padding: const EdgeInsets.all(17),
                decoration: BoxDecoration(
                    color: required ? AppPalette.coralPale : AppPalette.paper,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: AppPalette.line)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        required ? 'Break required now' : 'Your rest structure',
                        style: TextStyle(
                            color: AppPalette.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 18)),
                    const SizedBox(height: 8),
                    Text(
                      required
                          ? 'Do not record another delivery. Find a safe place to rest, park, then tap arrival to begin your 15 minute reset.'
                          : 'After 80 minutes online or 5 completed deliveries, take a rest break at a safe place you choose. GigOS times the reset once you arrive.',
                      style: TextStyle(
                          color: required ? AppPalette.coral : AppPalette.muted,
                          height: 1.45),
                    ),
                    const SizedBox(height: 14),
                    const RestSteps(),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (error != null)
              Text(error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (loading)
              const Center(
                  child: Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator())),
            if (!loading && shift == null)
              RoundedNotice(
                icon: Icons.play_circle_outline_rounded,
                title: 'Start a shift first',
                body:
                    'Your rest-break timer is available once a driving shift is running.',
                color: AppPalette.mintPale,
              ),
            if (activeBreak != null)
              RevealIn(
                delay: const Duration(milliseconds: 150),
                child: Container(
                  padding: const EdgeInsets.all(17),
                  decoration: BoxDecoration(
                      color: AppPalette.mintPale,
                      borderRadius: BorderRadius.circular(22)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Reset in progress',
                          style: TextStyle(
                              color: AppPalette.ink,
                              fontSize: 18,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 10),
                      ActiveBreakButton(
                          breakItem: activeBreak,
                          onEnd: () => endBreak(activeBreak['id'] as int)),
                    ],
                  ),
                ),
              )
            else if (shift != null) ...[
              RevealIn(
                delay: const Duration(milliseconds: 150),
                child: FilledButton.icon(
                  onPressed: allowed ? () => beginBreak('rest') : null,
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      backgroundColor:
                          required ? AppPalette.coral : AppPalette.ink),
                  icon: const Icon(Icons.directions_car_rounded),
                  label: Text(required
                      ? 'Find a safe rest stop now'
                      : 'Begin rest stop'),
                ),
              ),
              const SizedBox(height: 9),
              OutlinedButton.icon(
                  onPressed: () => beginBreak('emergency'),
                  icon: const Icon(Icons.warning_amber_rounded),
                  label: const Text('I need an emergency stop')),
              if (!allowed)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                      'Scheduled rest opens after 80 minutes online or 5 deliveries. Emergency stops are always available.',
                      style: TextStyle(
                          color: AppPalette.muted, fontSize: 12, height: 1.35)),
                ),
            ],
            const VersionFooter(),
          ],
        ),
      ),
    );
  }
}

class RecoveryHero extends StatelessWidget {
  const RecoveryHero({super.key});

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 21, horizontal: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient:
            const LinearGradient(colors: [Color(0xff193452), AppPalette.solid]),
      ),
      child: const Row(
        children: [
          RecoveryBeacon(size: 82),
          SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('BREATHE. PARK. RESET.',
                    style: TextStyle(
                        color: AppPalette.gold,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.3)),
                SizedBox(height: 8),
                Text('Take a real rest stop.',
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 19,
                        height: 1.2)),
                SizedBox(height: 6),
                Text('No assigned destination. Just find a safe familiar stop.',
                    style: TextStyle(
                        color: Color(0xffcbd6e2), fontSize: 12, height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class RecoveryBeacon extends StatefulWidget {
  const RecoveryBeacon({super.key, this.size = 118});
  final double size;

  @override
  State<RecoveryBeacon> createState() => _RecoveryBeaconState();
}

class _RecoveryBeaconState extends State<RecoveryBeacon>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1800))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return AnimatedBuilder(
      animation: controller,
      builder: (_, __) => SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Transform.scale(
              scale: .82 + controller.value * .18,
              child: Container(
                  decoration: const BoxDecoration(
                      color: Color(0x1ff6c667), shape: BoxShape.circle)),
            ),
            Transform.scale(
              scale: .77 + controller.value * .08,
              child: Container(
                  decoration: const BoxDecoration(
                      color: Color(0x35f6c667), shape: BoxShape.circle)),
            ),
            Container(
              width: widget.size * .54,
              height: widget.size * .54,
              decoration: const BoxDecoration(
                  color: AppPalette.gold, shape: BoxShape.circle),
              child: Icon(Icons.coffee_rounded,
                  color: AppPalette.ink, size: widget.size * .27),
            ),
          ],
        ),
      ),
    );
  }
}

class RestSteps extends StatelessWidget {
  const RestSteps({super.key});

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return const Row(
      children: [
        Expanded(child: RestStep(number: '1', label: 'Find safe stop')),
        SizedBox(width: 7),
        Expanded(child: RestStep(number: '2', label: 'Park & arrive')),
        SizedBox(width: 7),
        Expanded(child: RestStep(number: '3', label: 'Reset 15 min')),
      ],
    );
  }
}

class RestStep extends StatelessWidget {
  const RestStep({super.key, required this.number, required this.label});
  final String number;
  final String label;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(
          color: AppPalette.cream, borderRadius: BorderRadius.circular(15)),
      child: Column(
        children: [
          Text(number,
              style: TextStyle(
                  color: AppPalette.mint,
                  fontSize: 18,
                  fontWeight: FontWeight.w900)),
          Text(label,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: AppPalette.muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class RestStopPage extends StatefulWidget {
  const RestStopPage(
      {super.key,
      required this.api,
      required this.shift,
      required this.breakType,
      required this.summary});
  final ApiClient api;
  final Map<String, dynamic> shift;
  final String breakType;
  final Map<String, dynamic> summary;

  @override
  State<RestStopPage> createState() => _RestStopPageState();
}

class _RestStopPageState extends State<RestStopPage> {
  bool saving = false;

  Future<void> confirmArrival() async {
    setState(() => saving = true);
    try {
      await widget.api
          .request('POST', '/shifts/${widget.shift['id']}/breaks/start', body: {
        'break_type': widget.breakType,
        'arrival_confirmed': true,
        'notes':
            'Driver confirmed they arrived and safely parked before starting the rest break.',
        'tally_gross_earnings': widget.summary['gross_earnings'],
        'tally_tips': widget.summary['tips'],
        'tally_trips': widget.summary['trips'],
        'tally_miles': widget.summary['miles'],
        'tally_active_minutes': widget.summary['active_minutes'],
        'tally_daily_minutes': widget.summary['daily_minutes'],
      });
      showPwaNotification(
          'Reset started', 'Your 15 minute rest break is running.');
      if (!mounted) return;
      await showDialog<void>(
          context: context, builder: (_) => const ResetStartedDialog());
      if (mounted) Navigator.of(context).pop(true);
    } catch (err) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(err.toString().replaceFirst('Exception: ', ''))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Scaffold(
      appBar: AppBar(title: const Text('Rest stop')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: const LinearGradient(
                  colors: [Color(0xff193452), AppPalette.solid]),
            ),
            child: const Column(
              children: [
                RecoveryBeacon(),
                SizedBox(height: 12),
                Text('Find a safe place to rest',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        height: 1.18)),
                SizedBox(height: 8),
                Text(
                    'Park somewhere safe and legal, then return here to begin your required reset timer.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xffcbd6e2), height: 1.4)),
              ],
            ),
          ),
          const SizedBox(height: 15),
          const RestSteps(),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
                color: AppPalette.purplePale,
                borderRadius: BorderRadius.circular(19)),
            child: Text(
                'Only tap arrival after you are safely parked. GigOS will then lock in a 15 minute recovery timer before you continue.',
                style: TextStyle(
                    color: AppPalette.ink,
                    height: 1.4,
                    fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: saving ? null : confirmArrival,
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(58),
                backgroundColor: AppPalette.mint),
            icon: const Icon(Icons.check_circle_outline_rounded),
            label: Text(saving
                ? 'Starting your reset...'
                : "I've arrived and safely parked"),
          ),
          const VersionFooter(),
        ],
      ),
    );
  }
}

class ResetStartedDialog extends StatelessWidget {
  const ResetStartedDialog({super.key});

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return AlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const RecoveryBeacon(size: 106),
          const SizedBox(height: 10),
          Text('Reset started',
              style: TextStyle(
                  color: AppPalette.ink,
                  fontSize: 23,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
              'You are parked. Take 15 minutes for water, stretching, and a real pause.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppPalette.muted, height: 1.4)),
        ],
      ),
      actions: [
        FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Return to timer')),
      ],
    );
  }
}

class GeoPoint {
  GeoPoint(this.lat, this.lon);
  final double lat;
  final double lon;
}

class WeeklyPage extends StatefulWidget {
  const WeeklyPage({super.key, required this.api, required this.refreshTick});
  final ApiClient api;
  final int refreshTick;

  @override
  State<WeeklyPage> createState() => _WeeklyPageState();
}

class _WeeklyPageState extends State<WeeklyPage> {
  Map<String, dynamic>? report;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(covariant WeeklyPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) load();
  }

  Future<void> load() async {
    report = await widget.api.request('GET', '/reports/weekly')
        as Map<String, dynamic>;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    final data = report;
    return Scaffold(
      body: SafeArea(
        child: data == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 108),
                children: [
                  Row(
                    children: [
                      const LogoBadge(),
                      const SizedBox(width: 11),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('PROGRESS',
                              style: TextStyle(
                                  color: AppPalette.muted,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.2)),
                          Text('My Week',
                              style: TextStyle(
                                  color: AppPalette.ink,
                                  fontSize: 23,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -.6)),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(25),
                      gradient: const LinearGradient(
                          colors: [Color(0xff193452), AppPalette.solid],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('TAKE-HOME PICTURE',
                            style: TextStyle(
                                color: AppPalette.gold,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.4)),
                        const SizedBox(height: 8),
                        Text(money(data['net_profit']),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 35,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1)),
                        const Text(
                            'estimated net after fuel, tax set-aside and vehicle wear',
                            style: TextStyle(
                                color: Color(0xffcbd6e2), fontSize: 12)),
                        const SizedBox(height: 17),
                        Row(
                          children: [
                            HeroValue(
                                label: 'Gross',
                                value: money(data['gross_earnings'])),
                            HeroValue(
                                label: 'Trips',
                                value: data['trips'].toString()),
                            HeroValue(
                                label: 'Net / hr',
                                value: money(data['net_hourly'])),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      MetricCard(
                          label: 'Miles',
                          value: parse(data['miles']).toStringAsFixed(1),
                          icon: Icons.route_outlined),
                      MetricCard(
                          label: 'GPS Tracked',
                          value:
                              parse(data['tracked_miles']).toStringAsFixed(1),
                          icon: Icons.gps_fixed_outlined),
                      MetricCard(
                          label: 'Avg MPH',
                          value: parse(data['average_speed_mph'])
                              .toStringAsFixed(0),
                          icon: Icons.speed_rounded),
                      MetricCard(
                          label: 'Gas Used',
                          value:
                              '${parse(data['gas_used_gallons']).toStringAsFixed(1)} gal',
                          icon: Icons.local_gas_station_outlined),
                      MetricCard(
                          label: 'Tax Set Aside',
                          value: money(data['tax_set_aside']),
                          icon: Icons.account_balance_outlined),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ReportRow('Shifts', data['shifts'].toString()),
                  ReportRow('Online hours',
                      (data['online_minutes'] / 60).toStringAsFixed(1)),
                  ReportRow('Active hours',
                      (data['active_minutes'] / 60).toStringAsFixed(1)),
                  ReportRow('Daily hours',
                      (data['daily_minutes'] / 60).toStringAsFixed(1)),
                  ReportRow('Trips', data['trips'].toString()),
                  ReportRow('Maximum MPH recorded',
                      parse(data['max_speed_mph']).toStringAsFixed(0)),
                  ReportRow('Gas used',
                      '${parse(data['gas_used_gallons']).toStringAsFixed(2)} gal'),
                  ReportRow('Vehicle wear reserve',
                      money(data['maintenance_reserve'])),
                  ReportRow('Net profit', money(data['net_profit'])),
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    onPressed: () => downloadCsv(context),
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Export CSV'),
                  ),
                  const VersionFooter(),
                ],
              ),
      ),
    );
  }

  Future<void> downloadCsv(BuildContext context) async {
    final response = await http.get(Uri.parse('$apiBaseUrl/export/csv'),
        headers: widget.api.headers);
    if (response.statusCode >= 400) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('CSV export failed')));
      }
      return;
    }
    final blob = html.Blob([response.body], 'text/csv');
    final url = html.Url.createObjectUrlFromBlob(blob);
    html.AnchorElement(href: url)
      ..download = 'gigos-shifts.csv'
      ..click();
    html.Url.revokeObjectUrl(url);
  }
}

class SetupPromptCard extends StatelessWidget {
  const SetupPromptCard({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Material(
      color: AppPalette.mintPale,
      borderRadius: BorderRadius.circular(22),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        leading: RoundedIcon(
            icon: Icons.directions_car_rounded,
            background: AppPalette.mint,
            foreground: Colors.white),
        title: const Text('Set up your vehicle',
            style: TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text('Add MPG once to calculate fuel and wear.',
            style: TextStyle(color: AppPalette.muted)),
        trailing: Icon(Icons.chevron_right, color: AppPalette.ink),
        onTap: onTap,
      ),
    );
  }
}

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & location')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          RoundedNotice(
            icon: Icons.location_on_outlined,
            title: 'GPS summary only',
            body:
                'When you start route recording, GigOS saves traveled miles and MPH summaries for your shift. It does not save raw position history or a breadcrumb trail of your route.',
            color: AppPalette.bluePale,
          ),
          const SizedBox(height: 12),
          RoundedNotice(
            icon: Icons.phone_iphone_rounded,
            title: 'Current web limit',
            body:
                'This PWA records GPS reliably only while it remains active. Recording in the background beside Uber or DoorDash requires a native mobile version and location permission.',
            color: AppPalette.purplePale,
          ),
          const SizedBox(height: 12),
          RoundedNotice(
            icon: Icons.lock_outline_rounded,
            title: 'Independent companion',
            body:
                '$disclaimer\n\nNo scraping, platform passwords, or third-party gig-platform API access.',
            color: AppPalette.mintPale,
          ),
        ],
      ),
    );
  }
}

class RoundedNotice extends StatelessWidget {
  const RoundedNotice(
      {super.key,
      required this.icon,
      required this.title,
      required this.body,
      required this.color});
  final IconData icon;
  final String title;
  final String body;
  final Color color;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Container(
      padding: const EdgeInsets.all(17),
      decoration:
          BoxDecoration(color: color, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppPalette.ink),
          const SizedBox(height: 9),
          Text(title,
              style: TextStyle(
                  color: AppPalette.ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 17)),
          const SizedBox(height: 5),
          Text(body, style: TextStyle(color: AppPalette.muted, height: 1.43)),
        ],
      ),
    );
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard(
      {super.key,
      required this.label,
      required this.value,
      required this.icon});
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return SizedBox(
      width: MediaQuery.of(context).size.width >= 520
          ? 160
          : (MediaQuery.of(context).size.width - 44) / 2,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Center(child: Icon(icon, color: AppPalette.mint)),
              const SizedBox(height: 12),
              Text(value,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text(label,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppPalette.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

class ShiftTile extends StatelessWidget {
  const ShiftTile(
      {super.key,
      required this.api,
      required this.shift,
      required this.onChanged});
  final ApiClient api;
  final Map<String, dynamic> shift;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: RoundedIcon(
            icon: Icons.route_outlined,
            background: AppPalette.mintPale,
            foreground: AppPalette.mint),
        title: Text('${shift['platform']} - ${money(shift['gross_earnings'])}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
            '${DateFormat.MMMd().add_jm().format(DateTime.parse(shift['started_at'] as String).toLocal())} - ${shift['metrics']['total_minutes']} min'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          final result = await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ShiftEntryPage(api: api, shift: shift)));
          if (result != null) onChanged();
        },
      ),
    );
  }
}

class Field extends StatelessWidget {
  const Field(
      {super.key,
      required this.controller,
      required this.label,
      required this.icon});
  final TextEditingController controller;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      ),
    );
  }
}

class DurationEntry extends StatelessWidget {
  const DurationEntry(
      {super.key,
      required this.label,
      required this.hours,
      required this.minutes});
  final String label;
  final TextEditingController hours;
  final TextEditingController minutes;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
              flex: 2,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          const SizedBox(width: 10),
          Expanded(
              child: TextField(
                  controller: hours,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Hr'))),
          const SizedBox(width: 8),
          Expanded(
              child: TextField(
                  controller: minutes,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Min'))),
        ],
      ),
    );
  }
}

class ReportRow extends StatelessWidget {
  const ReportRow(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      trailing:
          Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
    );
  }
}

class PlatformPicker extends StatelessWidget {
  PlatformPicker({super.key});
  final platforms = [
    'Uber Eats',
    'DoorDash',
    'Grubhub',
    'Instacart',
    'Amazon Flex',
    'Other'
  ];

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Rebuild semantic palette colors when appearance changes.
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Choose platform')),
          ...platforms.map((platform) => ListTile(
              title: Text(platform),
              onTap: () => Navigator.of(context).pop(platform))),
        ],
      ),
    );
  }
}

bool isToday(DateTime date) {
  final now = DateTime.now();
  final local = date.toLocal();
  return local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
}

double parse(dynamic value) => double.tryParse(value.toString()) ?? 0;

double sumField(List<dynamic> items, String field) =>
    items.fold(0, (sum, item) => sum + parse(item[field]));

double rounded(double value) => double.parse(value.toStringAsFixed(2));

double milesBetween(GeoPoint first, GeoPoint second) {
  const earthRadiusMiles = 3958.8;
  final latDistance = (second.lat - first.lat) * math.pi / 180;
  final lonDistance = (second.lon - first.lon) * math.pi / 180;
  final a = math.sin(latDistance / 2) * math.sin(latDistance / 2) +
      math.cos(first.lat * math.pi / 180) *
          math.cos(second.lat * math.pi / 180) *
          math.sin(lonDistance / 2) *
          math.sin(lonDistance / 2);
  final bounded = a.clamp(0.0, 1.0).toDouble();
  return earthRadiusMiles *
      2 *
      math.atan2(math.sqrt(bounded), math.sqrt(1 - bounded));
}

String money(dynamic value) =>
    NumberFormat.simpleCurrency().format(parse(value));

Future<void> requestPwaNotifications(BuildContext context) async {
  if (!html.Notification.supported) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Notifications are not supported in this browser.')));
    return;
  }
  final permission = await html.Notification.requestPermission();
  if (!context.mounted) return;
  final message = permission == 'granted'
      ? 'GigOS break alerts enabled.'
      : 'Notifications were not enabled.';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

void showPwaNotification(String title, String body) {
  if (!html.Notification.supported ||
      html.Notification.permission != 'granted') {
    return;
  }
  html.Notification('$title: $body');
}

int durationMinutes(
    TextEditingController hours, TextEditingController minutes) {
  final hr = int.tryParse(hours.text) ?? 0;
  final min = int.tryParse(minutes.text) ?? 0;
  return hr * 60 + min;
}

String splitHours(dynamic minutes) =>
    ((int.tryParse(minutes?.toString() ?? '0') ?? 0) ~/ 60).toString();

String splitMinutes(dynamic minutes) =>
    ((int.tryParse(minutes?.toString() ?? '0') ?? 0) % 60).toString();
