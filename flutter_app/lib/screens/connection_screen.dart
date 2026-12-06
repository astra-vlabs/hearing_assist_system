import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_config.dart';
import '../services/socket_service.dart';

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({Key? key}) : super(key: key);

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _hostController;
  late TextEditingController _portController;
  bool _isConnecting = false;
  String _connectionStatus = '';

  @override
  void initState() {
    super.initState();
    final appConfig = Provider.of<AppConfig>(context, listen: false);
    _hostController = TextEditingController(text: appConfig.apiHost);
    _portController = TextEditingController(text: appConfig.apiPort.toString());
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isConnecting = true;
      _connectionStatus = 'Testing connection...';
    });

    final appConfig = Provider.of<AppConfig>(context, listen: false);
    final socketService = Provider.of<SocketService>(context, listen: false);

    // Update config with new values
    appConfig.setApiHost(_hostController.text);
    appConfig.setApiPort(int.parse(_portController.text));

    // Test connection
    final success = await socketService.connect();

    setState(() {
      _isConnecting = false;
      _connectionStatus = success
          ? 'Connected successfully!'
          : 'Connection failed: ${socketService.connectionError}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final appConfig = Provider.of<AppConfig>(context);
    final socketService = Provider.of<SocketService>(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Connection Settings'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Configure connection to the API server',
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _hostController,
                decoration: const InputDecoration(
                  labelText: 'Server IP Address',
                  hintText: 'e.g., 192.168.1.100',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.text,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter server IP address';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _portController,
                decoration: const InputDecoration(
                  labelText: 'Server Port',
                  hintText: 'e.g., 5000',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter server port';
                  }
                  if (int.tryParse(value) == null) {
                    return 'Port must be a number';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                title: const Text('Auto-connect on startup'),
                value: appConfig.autoConnect,
                onChanged: (value) {
                  appConfig.setAutoConnect(value);
                },
              ),
              const SizedBox(height: 24),
              if (_connectionStatus.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _connectionStatus.contains('success')
                        ? Colors.green.withOpacity(0.1)
                        : Colors.red.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _connectionStatus.contains('success')
                            ? Icons.check_circle
                            : Icons.error,
                        color: _connectionStatus.contains('success')
                            ? Colors.green
                            : Colors.red,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_connectionStatus),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ElevatedButton(
                    onPressed: _isConnecting
                        ? null
                        : () {
                            Navigator.pop(context);
                          },
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: _isConnecting ? null : _testConnection,
                    child: _isConnecting
                        ? const CircularProgressIndicator()
                        : const Text('Test & Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
