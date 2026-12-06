import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vibration/vibration.dart';
import '../config/app_config.dart';
import '../models/audio_event.dart';

class FeedbackService {
  final AppConfig _config;

  FeedbackService(this._config);

  Future<void> provideFeedback(AudioEvent event) async {
    if (!_config.feedbackEnabled) return;
    if (!(_config.alertTypes[event.type] ?? true)) return;
    if (!_config.vibrationEnabledForType(event.type)) {
      // Still allow haptic-only feedback
      await _hapticForType(event.type);
      return;
    }
    await _triggerForType(event.type);
  }

  /// Bypass enabled-checks — used for haptic pattern preview buttons.
  Future<void> previewPattern(String type) async {
    await _triggerForType(type, forceVibrate: true);
  }

  Future<void> _triggerForType(String type, {bool forceVibrate = false}) async {
    switch (type) {
      case 'emergency':
        await _vibrate(_emergencyPattern(), repeat: 0);
        await _haptic(HapticFeedback.heavyImpact);
        await Future.delayed(const Duration(milliseconds: 200));
        await _haptic(HapticFeedback.heavyImpact);
      case 'alarm':
        await _vibrate(_alarmPattern(), repeat: 0); // repeats until dismissed
        await _haptic(HapticFeedback.heavyImpact);
        await Future.delayed(const Duration(milliseconds: 200));
        await _haptic(HapticFeedback.heavyImpact);
      case 'doorbell':
        await _vibrate(_doorbellPattern());
        await _haptic(HapticFeedback.mediumImpact);
      case 'knock':
        await _vibrate(_knockPattern());
        await _haptic(HapticFeedback.mediumImpact);
      case 'speech':
        if (forceVibrate || _config.speechVibration) {
          await _vibrate(_speechPattern());
        }
        await _haptic(HapticFeedback.lightImpact);
      case 'background_noise':
        break; // visual only
      default:
        await _vibrate([0, 150]);
        await _haptic(HapticFeedback.selectionClick);
    }
  }

  Future<void> _hapticForType(String type) async {
    if (!_config.hapticFeedbackEnabled) return;
    switch (type) {
      case 'emergency':
      case 'alarm':
        await HapticFeedback.heavyImpact();
      case 'doorbell':
      case 'knock':
        await HapticFeedback.mediumImpact();
      case 'speech':
        await HapticFeedback.lightImpact();
      default:
        await HapticFeedback.selectionClick();
    }
  }

  Future<void> cancelVibration() async {
    if (await Vibration.hasVibrator() ?? false) {
      await Vibration.cancel();
    }
  }

  // ------------------------------------------------------------------
  // Patterns (ms: wait, vibrate, wait, vibrate, …)
  // ------------------------------------------------------------------

  List<int> _emergencyPattern() {
    final i = _i;
    return [0, 300 * i ~/ 100, 100, 300 * i ~/ 100, 100, 500 * i ~/ 100];
  }

  List<int> _alarmPattern() {
    final i = _i;
    return [0, 200 * i ~/ 100, 100, 200 * i ~/ 100, 100, 200 * i ~/ 100];
  }

  List<int> _doorbellPattern() {
    final i = _i;
    return [0, 200 * i ~/ 100, 300, 200 * i ~/ 100];
  }

  List<int> _knockPattern() {
    final i = _i;
    return [0, 150 * i ~/ 100, 200, 150 * i ~/ 100];
  }

  List<int> _speechPattern() {
    return [0, 80 * _i ~/ 100];
  }

  int get _i => _config.vibrationIntensity.clamp(1, 100);

  Future<void> _vibrate(List<int> pattern, {int? repeat}) async {
    if (pattern.isEmpty) return;
    final hasVibrator = await Vibration.hasVibrator() ?? false;
    if (!hasVibrator) return;

    final hasAmp = await Vibration.hasAmplitudeControl() ?? false;
    if (hasAmp) {
      final amps = List<int>.generate(pattern.length, (i) => i.isEven ? 0 : 255);
      await Vibration.vibrate(pattern: pattern, intensities: amps, repeat: repeat ?? -1);
    } else {
      await Vibration.vibrate(pattern: pattern, repeat: repeat ?? -1);
    }
  }

  Future<void> _haptic(Future<void> Function() fn) async {
    if (_config.hapticFeedbackEnabled) await fn();
  }

  // ------------------------------------------------------------------
  // UI helpers
  // ------------------------------------------------------------------

  Color getColorForEvent(AudioEvent event) {
    switch (event.type) {
      case 'emergency': return Colors.red[900]!;
      case 'alarm': return event.urgency == 'high' ? Colors.red : Colors.orange;
      case 'doorbell': return Colors.amber[700]!;
      case 'knock': return Colors.blue;
      case 'speech': return Colors.green[700]!;
      case 'background_noise': return Colors.grey;
      default: return Colors.purple;
    }
  }

  IconData getIconForEvent(AudioEvent event) {
    switch (event.type) {
      case 'emergency': return Icons.emergency_rounded;
      case 'alarm': return Icons.warning_rounded;
      case 'doorbell': return Icons.doorbell_rounded;
      case 'knock': return Icons.door_front_door_rounded;
      case 'speech': return Icons.record_voice_over_rounded;
      case 'background_noise': return Icons.volume_down_rounded;
      default: return Icons.notifications_rounded;
    }
  }
}
