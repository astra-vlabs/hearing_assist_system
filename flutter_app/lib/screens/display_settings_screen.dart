import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';

class DisplaySettingsScreen extends StatelessWidget {
  const DisplaySettingsScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfig>();

    return Scaffold(
      appBar: AppBar(title: const Text('Display Settings')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SwitchListTile(
            title: const Text('Dark Mode'),
            subtitle: const Text('Use dark theme throughout the app'),
            value: config.isDarkMode,
            onChanged: config.setIsDarkMode,
          ),
          SwitchListTile(
            title: const Text('High Contrast'),
            subtitle: const Text('Increase text and icon contrast'),
            value: config.highContrast,
            onChanged: config.setHighContrast,
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Text Size', style: Theme.of(context).textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text('A', style: TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                    value: config.textSize,
                    min: 12,
                    max: 32,
                    divisions: 10,
                    label: '${config.textSize.toInt()} pt',
                    onChanged: config.setTextSize,
                  ),
                ),
                const Text('A', style: TextStyle(fontSize: 24)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            child: Text(
              'Sample transcription text at this size.',
              style: TextStyle(fontSize: config.textSize),
            ),
          ),
        ],
      ),
    );
  }
}
