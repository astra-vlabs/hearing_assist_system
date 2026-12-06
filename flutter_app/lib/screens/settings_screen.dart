import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfig>();

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          // --- Display ---
          _header(context, 'Display'),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Display Settings'),
            subtitle: const Text('Font size, dark mode, high contrast'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pushNamed(context, '/display-settings'),
          ),
          const Divider(),

          // --- Haptic & Vibration ---
          _header(context, 'Haptic & Vibration'),
          ListTile(
            leading: const Icon(Icons.vibration),
            title: const Text('Haptic Settings'),
            subtitle: const Text('Intensity, per-sound patterns, preview'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pushNamed(context, '/haptic-settings'),
          ),
          const Divider(),

          // --- Alert Types ---
          _header(context, 'Active Alert Types'),
          ..._alertTypes(context, config),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    );
  }

  List<Widget> _alertTypes(BuildContext context, AppConfig config) {
    const types = [
      ('emergency', Icons.emergency_rounded, 'Emergency alerts'),
      ('alarm', Icons.warning_rounded, 'Fire alarms, sirens'),
      ('doorbell', Icons.doorbell_rounded, 'Doorbell sounds'),
      ('knock', Icons.door_front_door_rounded, 'Door knocks, taps'),
      ('speech', Icons.record_voice_over_rounded, 'Human speech'),
      ('background_noise', Icons.volume_down_rounded, 'Background noise (low priority)'),
      ('other', Icons.notifications_rounded, 'Other sounds'),
    ];

    return types.map((t) {
      final (type, icon, subtitle) = t;
      return CheckboxListTile(
        secondary: Icon(icon),
        title: Text(type[0].toUpperCase() + type.substring(1).replaceAll('_', ' ')),
        subtitle: Text(subtitle),
        value: config.alertTypes[type] ?? true,
        onChanged: (v) {
          if (v != null) config.setAlertTypeEnabled(type, v);
        },
      );
    }).toList();
  }
}
