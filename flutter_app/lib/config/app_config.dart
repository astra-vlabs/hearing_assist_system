import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class AppConfig extends ChangeNotifier {
  // Passed by start.bat (flutter run --dart-define=...) so the app it opens
  // talks to the API server it just started. Empty / 0 when not launched by it.
  static const String launcherApiHost = String.fromEnvironment('SB_API_HOST');
  static const int launcherApiPort = int.fromEnvironment('SB_API_PORT');

  // API
  String _apiHost = '192.168.1.100';
  int _apiPort = 5000;
  bool _autoConnect = true;

  // Device
  late String _deviceId;

  // Feedback — master switches
  bool _feedbackEnabled = true;
  bool _vibrationEnabled = true;
  int _vibrationIntensity = 70; // 0–100
  bool _hapticFeedbackEnabled = true;

  // Per-type vibration enables
  bool _alarmVibration = true;
  bool _emergencyVibration = true;
  bool _doorbellVibration = true;
  bool _knockVibration = true;
  bool _speechVibration = false;
  bool _backgroundNoiseVibration = false;

  // Visual
  bool _isDarkMode = false;
  double _textSize = 18.0;
  bool _highContrast = false;

  // Alert type enable/disable
  Map<String, bool> _alertTypes = {
    'alarm': true,
    'emergency': true,
    'doorbell': true,
    'knock': true,
    'speech': true,
    'background_noise': false,
    'other': true,
  };

  // Getters — API
  String get apiHost => _apiHost;
  int get apiPort => _apiPort;
  bool get autoConnect => _autoConnect;
  String get deviceId => _deviceId;

  // Getters — feedback
  bool get feedbackEnabled => _feedbackEnabled;
  bool get vibrationEnabled => _vibrationEnabled;
  int get vibrationIntensity => _vibrationIntensity;
  bool get hapticFeedbackEnabled => _hapticFeedbackEnabled;
  bool get alarmVibration => _alarmVibration;
  bool get emergencyVibration => _emergencyVibration;
  bool get doorbellVibration => _doorbellVibration;
  bool get knockVibration => _knockVibration;
  bool get speechVibration => _speechVibration;
  bool get backgroundNoiseVibration => _backgroundNoiseVibration;

  // Getters — visual
  bool get isDarkMode => _isDarkMode;
  double get textSize => _textSize;
  bool get highContrast => _highContrast;

  // Getters — alert types
  Map<String, bool> get alertTypes => Map.unmodifiable(_alertTypes);

  // ------------------------------------------------------------------
  // Load / save
  // ------------------------------------------------------------------

  Future<void> loadSettings() async {
    final p = await SharedPreferences.getInstance();

    _apiHost = p.getString('apiHost') ?? _apiHost;
    _apiPort = p.getInt('apiPort') ?? _apiPort;
    // The launcher knows where the API is listening, so it wins over saved values.
    if (launcherApiHost.isNotEmpty) _apiHost = launcherApiHost;
    if (launcherApiPort > 0) _apiPort = launcherApiPort;
    _autoConnect = p.getBool('autoConnect') ?? _autoConnect;

    _deviceId = p.getString('deviceId') ?? const Uuid().v4();
    await p.setString('deviceId', _deviceId);

    _feedbackEnabled = p.getBool('feedbackEnabled') ?? _feedbackEnabled;
    _vibrationEnabled = p.getBool('vibrationEnabled') ?? _vibrationEnabled;
    _vibrationIntensity = p.getInt('vibrationIntensity') ?? _vibrationIntensity;
    _hapticFeedbackEnabled = p.getBool('hapticFeedbackEnabled') ?? _hapticFeedbackEnabled;

    _alarmVibration = p.getBool('alarmVibration') ?? _alarmVibration;
    _emergencyVibration = p.getBool('emergencyVibration') ?? _emergencyVibration;
    _doorbellVibration = p.getBool('doorbellVibration') ?? _doorbellVibration;
    _knockVibration = p.getBool('knockVibration') ?? _knockVibration;
    _speechVibration = p.getBool('speechVibration') ?? _speechVibration;
    _backgroundNoiseVibration = p.getBool('backgroundNoiseVibration') ?? _backgroundNoiseVibration;

    _isDarkMode = p.getBool('isDarkMode') ?? _isDarkMode;
    _textSize = p.getDouble('textSize') ?? _textSize;
    _highContrast = p.getBool('highContrast') ?? _highContrast;

    for (final key in _alertTypes.keys) {
      _alertTypes[key] = p.getBool('alert_$key') ?? _alertTypes[key]!;
    }

    notifyListeners();
  }

  Future<void> saveSettings() async {
    final p = await SharedPreferences.getInstance();

    await p.setString('apiHost', _apiHost);
    await p.setInt('apiPort', _apiPort);
    await p.setBool('autoConnect', _autoConnect);
    await p.setString('deviceId', _deviceId);

    await p.setBool('feedbackEnabled', _feedbackEnabled);
    await p.setBool('vibrationEnabled', _vibrationEnabled);
    await p.setInt('vibrationIntensity', _vibrationIntensity);
    await p.setBool('hapticFeedbackEnabled', _hapticFeedbackEnabled);

    await p.setBool('alarmVibration', _alarmVibration);
    await p.setBool('emergencyVibration', _emergencyVibration);
    await p.setBool('doorbellVibration', _doorbellVibration);
    await p.setBool('knockVibration', _knockVibration);
    await p.setBool('speechVibration', _speechVibration);
    await p.setBool('backgroundNoiseVibration', _backgroundNoiseVibration);

    await p.setBool('isDarkMode', _isDarkMode);
    await p.setDouble('textSize', _textSize);
    await p.setBool('highContrast', _highContrast);

    for (final key in _alertTypes.keys) {
      await p.setBool('alert_$key', _alertTypes[key]!);
    }
  }

  // ------------------------------------------------------------------
  // Setters
  // ------------------------------------------------------------------

  void setApiHost(String v) { _apiHost = v; saveSettings(); notifyListeners(); }
  void setApiPort(int v) { _apiPort = v; saveSettings(); notifyListeners(); }
  void setAutoConnect(bool v) { _autoConnect = v; saveSettings(); notifyListeners(); }

  void setFeedbackEnabled(bool v) { _feedbackEnabled = v; saveSettings(); notifyListeners(); }
  void setVibrationEnabled(bool v) { _vibrationEnabled = v; saveSettings(); notifyListeners(); }
  void setVibrationIntensity(int v) { _vibrationIntensity = v.clamp(0, 100); saveSettings(); notifyListeners(); }
  void setHapticFeedbackEnabled(bool v) { _hapticFeedbackEnabled = v; saveSettings(); notifyListeners(); }

  void setAlarmVibration(bool v) { _alarmVibration = v; saveSettings(); notifyListeners(); }
  void setEmergencyVibration(bool v) { _emergencyVibration = v; saveSettings(); notifyListeners(); }
  void setDoorbellVibration(bool v) { _doorbellVibration = v; saveSettings(); notifyListeners(); }
  void setKnockVibration(bool v) { _knockVibration = v; saveSettings(); notifyListeners(); }
  void setSpeechVibration(bool v) { _speechVibration = v; saveSettings(); notifyListeners(); }
  void setBackgroundNoiseVibration(bool v) { _backgroundNoiseVibration = v; saveSettings(); notifyListeners(); }

  void setIsDarkMode(bool v) { _isDarkMode = v; saveSettings(); notifyListeners(); }
  void setTextSize(double v) { _textSize = v.clamp(12.0, 32.0); saveSettings(); notifyListeners(); }
  void setHighContrast(bool v) { _highContrast = v; saveSettings(); notifyListeners(); }

  void setAlertTypeEnabled(String type, bool enabled) {
    if (_alertTypes.containsKey(type)) {
      _alertTypes[type] = enabled;
      saveSettings();
      notifyListeners();
    }
  }

  bool vibrationEnabledForType(String type) {
    if (!_feedbackEnabled || !_vibrationEnabled) return false;
    switch (type) {
      case 'alarm': return _alarmVibration;
      case 'emergency': return _emergencyVibration;
      case 'doorbell': return _doorbellVibration;
      case 'knock': return _knockVibration;
      case 'speech': return _speechVibration;
      case 'background_noise': return _backgroundNoiseVibration;
      default: return true;
    }
  }
}
