import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import '../utils/app_theme.dart';

class ServerConfig {
  static const String _defaultHost = '192.168.1.192';
  static const int _defaultPort = 8000;
  static const String _keyHost = 'backend_server_ip';
  static const String _keyPort = 'backend_server_port';

  static String _host = _defaultHost;
  static int _port = _defaultPort;
  static bool _isInitialized = false;

  static String get host => _host;
  static int get port => _port;
  static String get baseUrl => 'http://$_host:$_port';
  static String get wsStreamUrl => 'ws://$_host:$_port/ws/stream';
  static String get classifyUrl => 'http://$_host:$_port/classify';
  static String get healthUrl => 'http://$_host:$_port/health';

  static Future<void> init() async {
    if (_isInitialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _host = prefs.getString(_keyHost) ?? _defaultHost;
      _port = prefs.getInt(_keyPort) ?? _defaultPort;
      _isInitialized = true;
      print('[ServerConfig] Initialized with backend: $_host:$_port');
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
      print('[ServerConfig] Updated backend to: $_host:$_port');
    } catch (e) {
      print('[ServerConfig] Error saving config: $e');
    }
  }

  static Future<bool> testConnection([String? testHost, int? testPort]) async {
    final h = testHost ?? _host;
    final p = testPort ?? _port;
    final uri = Uri.parse('http://$h:$p/health');
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 4));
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
              Text('Backend Server IP', style: TextStyle(color: Colors.white, fontSize: 18)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter the IP address of your laptop/PC running the BioMechAI server:',
                style: TextStyle(color: AppTheme.muted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: hostCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Server IPv4 Address',
                  hintText: 'e.g. 192.168.1.191',
                  prefixIcon: Icon(Icons.wifi, color: AppTheme.blue),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: portCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Port',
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
                          statusMessage = 'Failed to connect. Check Wi-Fi & IP.';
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
