import 'server_config.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'dart:ui';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

enum StreamStatus {
  disconnected,
  connecting,
  connected,
  reconnecting,
}

class TelemetryPacket {
  final int frameIdx;
  final double latencyMs;
  final String stage;
  final double? kneeFlexion;
  final double? fppaValgus;
  final bool isTrackingValid;
  final int repCount;
  final Map<String, dynamic>? repEvent;
  final String posec3dClass;
  final double posec3dConfidence;
  final bool hasWarning;
  final String alertCode;
  final String alertMessage;
  final String? voiceCue;

  TelemetryPacket({
    required this.frameIdx,
    required this.latencyMs,
    required this.stage,
    this.kneeFlexion,
    this.fppaValgus,
    required this.isTrackingValid,
    required this.repCount,
    this.repEvent,
    required this.posec3dClass,
    required this.posec3dConfidence,
    required this.hasWarning,
    required this.alertCode,
    required this.alertMessage,
    this.voiceCue,
  });

  factory TelemetryPacket.fromJson(Map<String, dynamic> json) {
    final alert = (json['form_alert'] ?? json['alert']) as Map<String, dynamic>? ?? {};
    final posec3d = json['posec3d'] as Map<String, dynamic>? ?? {};
    final rawFlex = json['knee_flexion'];
    final rawFppa = json['fppa'] ?? json['fppa_valgus'];
    final bool isValid = json['is_tracking_valid'] ?? (!alert.containsKey('has_warning') || !alert['has_warning']);
    return TelemetryPacket(
      frameIdx: json['frame_idx'] ?? 0,
      latencyMs: (json['latency_ms'] ?? 0.0).toDouble(),
      stage: json['stage'] ?? 'TOP',
      kneeFlexion: rawFlex != null ? (rawFlex as num).toDouble() : null,
      fppaValgus: rawFppa != null ? (rawFppa as num).toDouble() : null,
      isTrackingValid: isValid,
      repCount: json['reps'] ?? json['rep_count'] ?? 0,
      repEvent: json['rep_event'] as Map<String, dynamic>?,
      posec3dClass: posec3d['display_name'] ?? json['posec3d_class'] ?? 'Buffering...',
      posec3dConfidence: (posec3d['confidence'] ?? json['posec3d_confidence'] ?? 0.0).toDouble(),
      hasWarning: alert['has_warning'] ?? false,
      alertCode: alert['code'] ?? 'NORMAL_NEUTRAL',
      alertMessage: alert['message'] ?? 'Form: Normal (Neutral)',
      voiceCue: json['voice_cue'] != null ? (json['voice_cue'] is String ? json['voice_cue'] : json['voice_cue']['text']) : null,
    );
  }
}

class WebSocketStreamService {
  WebSocket? _socket;
  String _host = ServerConfig.host;
  int _port = ServerConfig.port;
  bool _shouldReconnect = false;
  int _frameIdx = 0;

  final ValueNotifier<StreamStatus> statusNotifier =
      ValueNotifier<StreamStatus>(StreamStatus.disconnected);
  final ValueNotifier<TelemetryPacket?> telemetryNotifier =
      ValueNotifier<TelemetryPacket?>(null);

  StreamStatus get status => statusNotifier.value;
  TelemetryPacket? get currentTelemetry => telemetryNotifier.value;

  String get streamUrl {
    final cleanH = _host.replaceFirst(RegExp(r'^https?:\/\/'), '').split('/')[0].split(':')[0];
    final isTun = cleanH.contains('.dev') ||
        cleanH.contains('.app') ||
        cleanH.contains('.ngrok') ||
        cleanH.contains('ngrok') ||
        cleanH.contains('hf.space');
    if (isTun) {
      return 'wss://$cleanH/ws/stream';
    }
    return 'ws://$_host:$_port/ws/stream';
  }

  Future<bool> connect({String? host, int? port}) async {
    _host = (host != null && host.isNotEmpty) ? host : ServerConfig.host;
    _port = (port != null && port > 0) ? port : ServerConfig.port;

    _shouldReconnect = true;
    statusNotifier.value = StreamStatus.connecting;

    try {
      final wsUrl = streamUrl;
      debugPrint('[WebSocketStreamService] Connecting to ' + wsUrl + '...');
      _socket = await WebSocket.connect(wsUrl).timeout(
        const Duration(seconds: 4),
      );

      statusNotifier.value = StreamStatus.connected;
      debugPrint('[WebSocketStreamService] Connected successfully to ' + wsUrl);

      _socket!.listen(
        (data) {
          try {
            if (data is String) {
              final Map<String, dynamic> json = jsonDecode(data);
              final packet = TelemetryPacket.fromJson(json);
              telemetryNotifier.value = packet;
            }
          } catch (e) {
            debugPrint('[WebSocketStreamService] JSON parse error: ' + e.toString());
          }
        },
        onError: (error) {
          debugPrint('[WebSocketStreamService] Socket error: ' + error.toString());
          _handleDisconnect();
        },
        onDone: () {
          debugPrint('[WebSocketStreamService] Socket closed by server.');
          _handleDisconnect();
        },
      );

      return true;
    } catch (e) {
      debugPrint('[WebSocketStreamService] Connection failed: ' + e.toString());
      _handleDisconnect();
      return false;
    }
  }

  void _handleDisconnect() {
    _socket = null;
    telemetryNotifier.value = null; // Do not freeze stale data per Rule 4
    if (_shouldReconnect) {
      statusNotifier.value = StreamStatus.reconnecting;
      Future.delayed(const Duration(seconds: 2), () {
        if (_shouldReconnect && statusNotifier.value != StreamStatus.connected) {
          connect();
        }
      });
    } else {
      statusNotifier.value = StreamStatus.disconnected;
    }
  }

  void sendPoseLandmarks(Pose pose, Size imageSize, {String? exercise, int? reps}) {
    if (_socket == null || status != StreamStatus.connected) return;

    final List<List<double>> points = [];
    for (int i = 0; i <= 32; i++) {
      final type = PoseLandmarkType.values.firstWhere(
        (e) => e.index == i,
        orElse: () => PoseLandmarkType.nose,
      );
      final lm = pose.landmarks[type];
      if (lm != null) {
        points.add([
          lm.x / imageSize.width,
          lm.y / imageSize.height,
          lm.z / imageSize.width,
          lm.likelihood,
        ]);
      } else {
        points.add([0.0, 0.0, 0.0, 0.0]);
      }
    }

    final payload = jsonEncode({
      'frame_idx': _frameIdx++,
      'landmarks': points,
      'width': imageSize.width.toInt(),
      'height': imageSize.height.toInt(),
      'exercise': exercise ?? 'Detecting',
      'client_reps': reps ?? 0,
    });

    try {
      _socket!.add(payload);
    } catch (e) {
      debugPrint('[WebSocketStreamService] Send error: ' + e.toString());
    }
  }

  void disconnect() {
    _shouldReconnect = false;
    _socket?.close();
    _socket = null;
    statusNotifier.value = StreamStatus.disconnected;
    telemetryNotifier.value = null;
    _frameIdx = 0;
  }

  void dispose() {
    disconnect();
    statusNotifier.dispose();
    telemetryNotifier.dispose();
  }
}
