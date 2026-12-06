import 'dart:async';
import 'package:flutter/material.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../config/app_config.dart';
import '../models/audio_event.dart';

class SocketService extends ChangeNotifier {
  final AppConfig _config;

  io.Socket? _socket;
  bool _isConnected = false;
  bool _isConnecting = false;
  String _connectionError = '';
  final List<AudioEvent> _recentEvents = [];
  static const int _maxEvents = 100;

  final _eventController = StreamController<AudioEvent>.broadcast();
  Stream<AudioEvent> get audioEventStream => _eventController.stream;

  bool get isConnected => _isConnected;
  bool get isConnecting => _isConnecting;
  String get connectionError => _connectionError;
  List<AudioEvent> get recentEvents => List.unmodifiable(_recentEvents);

  SocketService(this._config) {
    if (_config.autoConnect) {
      connect();
    }
  }

  Future<bool> connect() async {
    if (_isConnected) return true;
    if (_isConnecting) return false;

    _isConnecting = true;
    _connectionError = '';
    notifyListeners();

    await disconnect();

    final uri = 'http://${_config.apiHost}:${_config.apiPort}';
    debugPrint('Connecting to $uri');

    _socket = io.io(uri, {
      'transports': ['websocket'],
      'autoConnect': true,
      'reconnection': true,
      'reconnectionAttempts': double.infinity,
      'reconnectionDelay': 1000,
      'reconnectionDelayMax': 30000, // exponential backoff caps at 30 s
      'randomizationFactor': 0.5,
    });

    final completer = Completer<bool>();

    _socket!.onConnect((_) {
      debugPrint('WebSocket connected');
      _isConnected = true;
      _isConnecting = false;
      _connectionError = '';
      _socket!.emit('client_ready', {'client_id': _config.deviceId});
      notifyListeners();
      if (!completer.isCompleted) completer.complete(true);
    });

    _socket!.onDisconnect((_) {
      debugPrint('WebSocket disconnected');
      _isConnected = false;
      notifyListeners();
    });

    _socket!.onConnectError((error) {
      debugPrint('WebSocket connect error: $error');
      _connectionError = error.toString();
      _isConnected = false;
      _isConnecting = false;
      notifyListeners();
      if (!completer.isCompleted) completer.complete(false);
    });

    _socket!.onError((error) {
      debugPrint('WebSocket error: $error');
      _connectionError = error.toString();
      notifyListeners();
    });

    _socket!.on('audio_event', (data) {
      try {
        final event = AudioEvent.fromJson(Map<String, dynamic>.from(data as Map));
        _addEvent(event);
      } catch (e) {
        debugPrint('Error parsing audio_event: $e');
      }
    });

    // Timeout after 8 seconds
    Future.delayed(const Duration(seconds: 8), () {
      if (!completer.isCompleted) {
        _isConnecting = false;
        notifyListeners();
        completer.complete(false);
      }
    });

    return completer.future;
  }

  Future<void> disconnect() async {
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _isConnected = false;
    notifyListeners();
  }

  void _addEvent(AudioEvent event) {
    _recentEvents.add(event);
    if (_recentEvents.length > _maxEvents) {
      _recentEvents.removeAt(0);
    }
    _eventController.add(event);
    notifyListeners();
  }

  @override
  void dispose() {
    disconnect();
    _eventController.close();
    super.dispose();
  }
}
