import 'package:flutter/material.dart';
import 'shared.dart';
import 'app_theme.dart';
import 'preferences_page.dart';
import 'vehicle_setup.dart';

class SettingsHubPage extends StatefulWidget {
  const SettingsHubPage(
      {super.key,
      required this.api,
      required this.user,
      required this.onLogout,
      required this.onChanged});
  final ApiClient api;
  final Map<String, dynamic> user;
  final VoidCallback onLogout, onChanged;
  @override
  State<SettingsHubPage> createState() => _SettingsHubPageState();
}

class _SettingsHubPageState extends State<SettingsHubPage> {
  Map<String, dynamic>? profile;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final p = await widget.api.request('GET', '/preferences')
          as Map<String, dynamic>;
      if (mounted) setState(() => profile = p);
    } catch (_) {}
  }

  Future<void> edit() async {
    final saved = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => PreferencesPage(api: widget.api)));
    if (saved == true) {
      await load();
      widget.onChanged();
    }
  }

  Future<void> appearance(String mode) async {
    await AppTheme.setMode(mode);
    if (profile == null) return;
    try {
      final saved = await widget.api.request('PUT', '/preferences',
          body: {...profile!, 'theme_mode': mode}) as Map<String, dynamic>;
      if (mounted) setState(() => profile = saved);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Appearance saved on this device. Reload settings to sync it: $e')));
      }
    }
  }

  Widget tile(
          IconData icon, String title, String subtitle, VoidCallback action) =>
      Card(
          child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              leading: CircleAvatar(
                  backgroundColor: AppPalette.bluePale,
                  child:
                      Icon(icon, color: Theme.of(context).colorScheme.primary)),
              title: Text(title,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(subtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: action));
  @override
  Widget build(BuildContext context) => SafeArea(
          child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 120),
              children: [
            Center(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 920),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('SETTINGS',
                              style: TextStyle(
                                  color: AppPalette.muted,
                                  letterSpacing: 2,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700)),
                          const SizedBox(height: 8),
                          Text('Built around your life.',
                              style:
                                  Theme.of(context).textTheme.headlineMedium),
                          const SizedBox(height: 8),
                          Text('${widget.user['email']}',
                              style: TextStyle(color: AppPalette.muted)),
                          const SizedBox(height: 28),
                          tile(
                              Icons.event_available_outlined,
                              'Availability & goals',
                              'Recurring days, available hours, your focus, and weekly income target',
                              edit),
                          const SizedBox(height: 14),
                          tile(
                              Icons.speed_outlined,
                              'Mileage preferences',
                              profile?['mileage_mode'] == 'gps'
                                  ? 'Optional GPS offered during shifts. You always confirm the final distance.'
                                  : 'Manual entry by default. GPS never starts automatically.',
                              edit),
                          const SizedBox(height: 14),
                          tile(Icons.directions_car_outlined, 'Your garage',
                              'Search common vehicles or add your own make, model, year, and MPG',
                              () async {
                            await Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) =>
                                        VehicleSetupPage(api: widget.api)));
                            widget.onChanged();
                          }),
                          const SizedBox(height: 22),
                          Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(22),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text('A different kind of night shift.',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleLarge),
                                        const SizedBox(height: 8),
                                        const Text(
                                            'Switch the entire workspace between light and dark, or follow your device.'),
                                        const SizedBox(height: 18),
                                        ValueListenableBuilder<ThemeMode>(
                                            valueListenable: AppTheme.mode,
                                            builder: (context, mode, _) => Wrap(
                                                    spacing: 10,
                                                    runSpacing: 10,
                                                    children: [
                                                      for (final option
                                                          in ThemeMode.values)
                                                        ChoiceChip(
                                                            label: Text(option ==
                                                                    ThemeMode
                                                                        .system
                                                                ? 'Device'
                                                                : option ==
                                                                        ThemeMode
                                                                            .light
                                                                    ? 'Light'
                                                                    : 'Dark'),
                                                            avatar: Icon(
                                                                option ==
                                                                        ThemeMode
                                                                            .dark
                                                                    ? Icons
                                                                        .dark_mode_outlined
                                                                    : option ==
                                                                            ThemeMode
                                                                                .light
                                                                        ? Icons
                                                                            .light_mode_outlined
                                                                        : Icons
                                                                            .brightness_auto_outlined,
                                                                size: 18),
                                                            selected:
                                                                mode == option,
                                                            onSelected: (_) =>
                                                                appearance(
                                                                    option
                                                                        .name))
                                                    ])),
                                      ]))),
                          const SizedBox(height: 22),
                          OutlinedButton.icon(
                              onPressed: widget.onLogout,
                              icon: const Icon(Icons.logout),
                              label: const Text('Sign out')),
                          const VersionFooter(),
                        ])))
          ]));
}
