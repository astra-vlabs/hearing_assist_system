import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../services/feedback_service.dart';

class HapticSettingsScreen extends StatelessWidget {
  const HapticSettingsScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final config = context.watch<AppConfig>();
    final feedback = context.read<FeedbackService>();

    return Scaffold(
      appBar: AppBar(title: const Text('Haptic & Vibration Settings')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          // Master switches
          SwitchListTile(
            title: const Text('Enable Feedback'),
            subtitle: const Text('Master switch for all haptic and vibration feedback'),
            value: config.feedbackEnabled,
            onChanged: config.setFeedbackEnabled,
          ),
          SwitchListTile(
            title: const Text('Vibration'),
            value: config.vibrationEnabled,
            onChanged: config.feedbackEnabled ? config.setVibrationEnabled : null,
          ),
          SwitchListTile(
            title: const Text('Haptic (system)'),
            subtitle: const Text('Subtle system haptic feedback in addition to vibration'),
            value: config.hapticFeedbackEnabled,
            onChanged: config.feedbackEnabled ? config.setHapticFeedbackEnabled : null,
          ),
          const Divider(),

          // Intensity
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Vibration Intensity', style: Theme.of(context).textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Icon(Icons.vibration, size: 18),
                Expanded(
                  child: Slider(
                    value: config.vibrationIntensity.toDouble(),
                    min: 0,
                    max: 100,
                    divisions: 10,
                    label: '${config.vibrationIntensity}%',
                    onChanged: (config.feedbackEnabled && config.vibrationEnabled)
                        ? (v) => config.setVibrationIntensity(v.toInt())
                        : null,
                  ),
                ),
                Text('${config.vibrationIntensity}%'),
              ],
            ),
          ),
          const Divider(),

          // Per-type toggles
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('Per-Sound Vibration', style: Theme.of(context).textTheme.titleMedium),
          ),
          _TypeRow(
            label: 'Emergency',
            subtitle: 'Continuous strong pulse',
            icon: Icons.emergency_rounded,
            iconColor: Colors.red[900]!,
            value: config.emergencyVibration,
            onChanged: config.setEmergencyVibration,
            enabled: config.feedbackEnabled && config.vibrationEnabled,
            onPreview: () => feedback.previewPattern('emergency'),
          ),
          _TypeRow(
            label: 'Alarm',
            subtitle: 'Triple rapid pulse',
            icon: Icons.warning_rounded,
            iconColor: Colors.red,
            value: config.alarmVibration,
            onChanged: config.setAlarmVibration,
            enabled: config.feedbackEnabled && config.vibrationEnabled,
            onPreview: () => feedback.previewPattern('alarm'),
          ),
          _TypeRow(
            label: 'Doorbell',
            subtitle: 'Double medium pulse',
            icon: Icons.doorbell_rounded,
            iconColor: Colors.amber,
            value: config.doorbellVibration,
            onChanged: config.setDoorbellVibration,
            enabled: config.feedbackEnabled && config.vibrationEnabled,
            onPreview: () => feedback.previewPattern('doorbell'),
          ),
          _TypeRow(
            label: 'Knock',
            subtitle: 'Double short pulse',
            icon: Icons.door_front_door_rounded,
            iconColor: Colors.blue,
            value: config.knockVibration,
            onChanged: config.setKnockVibration,
            enabled: config.feedbackEnabled && config.vibrationEnabled,
            onPreview: () => feedback.previewPattern('knock'),
          ),
          _TypeRow(
            label: 'Speech',
            subtitle: 'Single short pulse',
            icon: Icons.record_voice_over_rounded,
            iconColor: Colors.green,
            value: config.speechVibration,
            onChanged: config.setSpeechVibration,
            enabled: config.feedbackEnabled && config.vibrationEnabled,
            onPreview: () => feedback.previewPattern('speech'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _TypeRow extends StatelessWidget {
  const _TypeRow({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.onChanged,
    required this.enabled,
    required this.onPreview,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final Color iconColor;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: enabled ? iconColor : Colors.grey),
      title: Text(label),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.play_circle_outline, size: 20),
            tooltip: 'Preview',
            onPressed: enabled && value ? onPreview : null,
          ),
          Switch(value: value, onChanged: enabled ? onChanged : null),
        ],
      ),
    );
  }
}
