import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../models/audio_event.dart';
import '../services/database_service.dart';
import '../services/feedback_service.dart';
import '../services/socket_service.dart';
import '../widgets/alert_indicator.dart';
import '../widgets/event_feed.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Retrieved once in _init() — nullable so dispose() is safe before init runs
  AppConfig? _config;
  SocketService? _socket;
  FeedbackService? _feedback;
  DatabaseService? _db;

  StreamSubscription<AudioEvent>? _eventSub;
  int? _activeConversationId;
  bool _wasConnected = false;
  AudioEvent? _activeAlert;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  void _init() {
    _config = context.read<AppConfig>();
    _socket = context.read<SocketService>();
    _feedback = context.read<FeedbackService>();
    _db = context.read<DatabaseService>();

    _socket!.addListener(_onConnectionChanged);
    _eventSub = _socket!.audioEventStream.listen(_handleEvent);

    if (_socket!.isConnected) {
      // Socket connected before our listener was registered — handle it now
      _wasConnected = true;
      _startConversation();
    } else if (!_socket!.isConnecting) {
      _socket!.connect();
    }
  }

  void _onConnectionChanged() {
    final socket = _socket;
    if (socket == null) return;

    if (socket.isConnected && !_wasConnected) {
      _wasConnected = true;
      _startConversation();
    } else if (!socket.isConnected && _wasConnected) {
      _wasConnected = false;
      _endConversation();
    }
  }

  Future<void> _startConversation() async {
    final now = DateTime.now();
    final title =
        'Session ${now.day}/${now.month} ${now.hour}:${now.minute.toString().padLeft(2, '0')}';
    final id = await _db?.createConversation(title);
    // -1 is the web no-op sentinel — don't treat it as a real DB row id
    _activeConversationId = (id != null && id >= 0) ? id : null;
  }

  void _endConversation() {
    if (_activeConversationId != null) {
      _db?.endConversation(_activeConversationId!);
      _activeConversationId = null;
    }
  }

  void _handleEvent(AudioEvent event) {
    final config = _config;
    if (config == null) return;
    if (!(config.alertTypes[event.type] ?? true)) return;

    _feedback?.provideFeedback(event);

    if (_activeConversationId != null) {
      _db?.saveEvent(_activeConversationId!, event);
    }

    if (event.urgency == 'high' && mounted) {
      setState(() => _activeAlert = event);
    }
  }

  void _dismissAlert() {
    _feedback?.cancelVibration();
    setState(() => _activeAlert = null);
  }

  void _reconnect() => _socket?.connect();

  @override
  void dispose() {
    _socket?.removeListener(_onConnectionChanged);
    _eventSub?.cancel();
    _endConversation();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final socket = context.watch<SocketService>();
    final config = context.watch<AppConfig>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('SoundBridge AI'),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Conversation History',
            onPressed: () => Navigator.pushNamed(context, '/history'),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () => Navigator.pushNamed(context, '/settings'),
          ),
        ],
      ),
      body: Column(
        children: [
          _ConnectionBar(
            socket: socket,
            config: config,
            onReconnect: _reconnect,
          ),
          if (_activeAlert != null)
            AlertIndicator(event: _activeAlert!, onDismiss: _dismissAlert),
          Expanded(
            child: EventFeed(
              events: socket.recentEvents,
              textSize: config.textSize,
              highContrast: config.highContrast,
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.pushNamed(context, '/connection'),
        tooltip: 'Connection Settings',
        child: const Icon(Icons.wifi_find),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _ConnectionBar extends StatelessWidget {
  const _ConnectionBar({
    required this.socket,
    required this.config,
    required this.onReconnect,
  });

  final SocketService socket;
  final AppConfig config;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    final connected = socket.isConnected;
    final connecting = socket.isConnecting;

    return Container(
      color: connected ? Colors.green[700] : Colors.red[700],
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 14),
      child: Row(
        children: [
          Icon(connected ? Icons.wifi : Icons.wifi_off, color: Colors.white, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              connected
                  ? 'Connected — ${config.apiHost}:${config.apiPort}'
                  : connecting
                      ? 'Connecting…'
                      : socket.connectionError.isNotEmpty
                          ? 'Error: ${socket.connectionError}'
                          : 'Disconnected',
              style: const TextStyle(color: Colors.white, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (!connected && !connecting)
            TextButton(
              onPressed: onReconnect, // VoidCallback — no return type mismatch
              child: const Text('Reconnect', style: TextStyle(color: Colors.white)),
            ),
        ],
      ),
    );
  }
}
