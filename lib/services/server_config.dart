import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import '../utils/app_theme.dart';

class ServerConfig {
  static const String _defaultHost = '10.0.2.2'; // Default host (enter IP or tunnel via in-app dialog)
  static const int _defaultPort = 8000;
  static const String _keyHost = 'backend_server_ip';
  static const String _keyPort = 'backend_server_port';

  static String _host = _defaultHost;
  static int _port = _defaultPort;
  static bool _isInitialized = false;

  static String get host => _host;
  static int get port => _port;

  static bool get isTunnel {
    final h = _host.toLowerCase();
    return h.contains('.dev') ||
        h.contains('.app') ||
        h.contains('.ngrok') ||
        h.contains('ngrok') ||
        h.contains('hf.space') ||
        h.contains('huggingface.co');
  }

  static String get cleanHost {
    var h = _host.trim();
    h = h.replaceFirst(RegExp(r'^https?:\/\/'), '');
    if (h.contains('/')) {
      h = h.split('/')[0];
    }
    if (h.contains(':')) {
      h = h.split(':')[0];
    }
    return h;
  }

  static String get baseUrl =>
      isTunnel ? 'https://$cleanHost' : 'http://$_host:$_port';

  static String get wsStreamUrl =>
      isTunnel ? 'wss://$cleanHost/ws/stream' : 'ws://$_host:$_port/ws/stream';

  static String get classifyUrl => '$baseUrl/classify';
  static String get healthUrl => '$baseUrl/health';

  static Future<void> init() async {
    if (_isInitialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedHost = prefs.getString(_keyHost);
      // Automatically migrate legacy local IP to the permanent cloud tunnel
      if (savedHost == null || savedHost == '192.168.1.192' || savedHost.trim().isEmpty) {
        _host = _defaultHost;
      } else {
        _host = savedHost;
      }
      _port = prefs.getInt(_keyPort) ?? _defaultPort;
      _isInitialized = true;
      print('[ServerConfig] Initialized with backend: $_host:$_port (baseUrl: $baseUrl)');
    } catch (e) {
      print('[ServerConfig] Error initializing SharedPreferences: $e');
      _host = _defaultHost;
      _port = _defaultPort;
    }
  }

  static Future<void> updateConfig(String newHost, [int? newPort]) async {
    _host = newHost.trim();
    if (newPort != null) _port = newPort;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyHost, _host);
      await prefs.setInt(_keyPort, _port);
      print('[ServerConfig] Updated backend to: $_host:$_port (baseUrl: $baseUrl)');
    } catch (e) {
      print('[ServerConfig] Error saving config: $e');
    }
  }

  static Future<bool> testConnection([String? testHost, int? testPort]) async {
    final h = (testHost ?? _host).trim();
    final p = testPort ?? _port;
    final cleanH = h.replaceFirst(RegExp(r'^https?:\/\/'), '').split('/')[0].split(':')[0];
    final isTun = cleanH.contains('.dev') ||
        cleanH.contains('.app') ||
        cleanH.contains('.ngrok') ||
        cleanH.contains('ngrok') ||
        cleanH.contains('hf.space');

    final testUri = Uri.parse(isTun ? 'https://$cleanH/health' : 'http://$cleanH:$p/health');

    try {
      final response = await http.get(testUri, headers: {
        'ngrok-skip-browser-warning': 'true',
      }).timeout(const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<void> showServerConfigDialog(
    BuildContext context, {
    VoidCallback? onUpdated,
  }) async {
    await init();
    final hostCtrl = TextEditingController(text: _host);
    final portCtrl = TextEditingController(text: _port.toString());
    bool isTesting = false;
    String? statusMessage;
    Color statusColor = Colors.white;

    if (!context.mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          backgroundColor: AppTheme.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.dns, color: AppTheme.blue),
              SizedBox(width: 8),
              Text('Backend Server Connection', style: TextStyle(color: Colors.white, fontSize: 18)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter the server domain (or local IPv4 address) running BioMechAI:',
                style: TextStyle(color: AppTheme.muted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: hostCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Server Domain / IP',
                  hintText: 'e.g. 10.0.2.2 or your-tunnel.ngrok-free.app',
                  prefixIcon: Icon(Icons.cloud_outlined, color: AppTheme.blue),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: portCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Port (for local IP only)',
                  hintText: '8000',
                  prefixIcon: Icon(Icons.numbers, color: AppTheme.blue),
                ),
              ),
              const SizedBox(height: 12),
              if (statusMessage != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: statusColor.withOpacity(0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(statusColor == AppTheme.green ? Icons.check_circle : Icons.error, color: statusColor, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          statusMessage!,
                          style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isTesting
                  ? null
                  : () async {
                      setState(() {
                        isTesting = true;
                        statusMessage = 'Pinging server...';
                        statusColor = AppTheme.blue;
                      });
                      final targetHost = hostCtrl.text.trim();
                      final targetPort = int.tryParse(portCtrl.text.trim()) ?? 8000;
                      final ok = await testConnection(targetHost, targetPort);
                      setState(() {
                        isTesting = false;
                        if (ok) {
                          statusMessage = 'Connected! Server is reachable.';
                          statusColor = AppTheme.green;
                        } else {
                          statusMessage = 'Failed to connect. Check tunnel or IP.';
                          statusColor = AppTheme.red;
                        }
                      });
                    },
              child: isTesting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.blue))
                  : const Text('Test Ping', style: TextStyle(color: AppTheme.blue)),
            ),
            ElevatedButton(
              onPressed: () async {
                final targetHost = hostCtrl.text.trim();
                final targetPort = int.tryParse(portCtrl.text.trim()) ?? 8000;
                if (targetHost.isNotEmpty) {
                  await updateConfig(targetHost, targetPort);
                  if (context.mounted) Navigator.pop(context);
                  onUpdated?.call();
                }
              },
              child: const Text('Save & Apply'),
            ),
          ],
        ),
      ),
    );
  }
}
