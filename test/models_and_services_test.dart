import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:biomechai/models/exercise_block.dart';
import 'package:biomechai/models/form_result_model.dart';
import 'package:biomechai/models/notification_model.dart';
import 'package:biomechai/models/recognition_result_model.dart';
import 'package:biomechai/models/recommendation.dart';
import 'package:biomechai/models/rep_record.dart';
import 'package:biomechai/models/trainer_client.dart';
import 'package:biomechai/models/trainer_feedback.dart';
import 'package:biomechai/models/user_model.dart';
import 'package:biomechai/models/workout_session_model.dart';
import 'package:biomechai/services/server_config.dart';
import 'package:biomechai/services/websocket_stream_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Data Models serialization & safe parsing', () {
    test('UserModel parses numeric/string fields and round-trips through Firestore map', () {
      final now = DateTime(2026, 11, 20, 10, 30);
      final user = UserModel.fromMap({
        'email': 'athlete@example.com',
        'name': 'Test Athlete',
        'heightCm': '176.5',
        'weightKg': 72,
        'age': '23',
        'bmi': 23.1,
        'fitnessGoal': 'Strength',
        'role': 'user',
        'createdAt': Timestamp.fromDate(now),
        'streakCount': 5,
        'trainerId': 'coach_1',
        'trainerName': 'Coach A',
      }, 'uid_123');

      expect(user.uid, equals('uid_123'));
      expect(user.heightCm, closeTo(176.5, 1e-4));
      expect(user.weightKg, equals(72.0));
      expect(user.age, equals(23));
      expect(user.toMap()['email'], equals('athlete@example.com'));
      expect(user.toMap()['trainerId'], equals('coach_1'));
    });

    test('SessionModel, ExerciseBlock, RepRecord round-trip cleanly', () {
      final t1 = DateTime(2026, 11, 20, 9, 0);
      final t2 = DateTime(2026, 11, 20, 9, 12);
      final session = SessionModel(
        sessionId: 'sess_1',
        userId: 'uid_1',
        startTime: t1,
        endTime: t2,
        totalDuration: 720,
        avgFormScore: 91.5,
        totalValidReps: 18,
        totalReps: 20,
        sessionDate: t1,
        dayOfWeek: 'Friday',
        exerciseCount: 2,
        exerciseNames: ['Squat', 'High Knees'],
        trainerFeedback: 'Strong knee alignment.',
      );
      final sBack = SessionModel.fromMap(session.toMap(), 'sess_1');
      expect(sBack.totalReps, equals(20));
      expect(sBack.exerciseNames, equals(['Squat', 'High Knees']));
      expect(sBack.trainerFeedback, equals('Strong knee alignment.'));

      final block = ExerciseBlock(
        id: 'blk_1',
        exerciseName: 'Squat',
        muscleGroup: 'Quadriceps',
        category: 'Lower Body',
        totalReps: 10,
        validReps: 9,
        avgFormScore: 93.0,
        weightUsed: 20.0,
        startTimestamp: t1,
        endTimestamp: t2,
      );
      final bBack = ExerciseBlock.fromMap(block.toMap(), 'blk_1');
      expect(bBack.validReps, equals(9));
      expect(bBack.weightUsed, equals(20.0));

      final rep = RepRecord(
        id: 'rep_1',
        repNumber: 1,
        exerciseName: 'Squat',
        formScore: 94.0,
        isValid: true,
        errorsDetected: [],
        primaryAngle: 91.2,
        timestamp: t1,
        weightUsed: 20.0,
      );
      final rBack = RepRecord.fromMap(rep.toMap(), 'rep_1');
      expect(rBack.isValid, isTrue);
      expect(rBack.primaryAngle, closeTo(91.2, 1e-4));
    });

    test('NotificationModel, TrainerClient, TrainerFeedback, Recommendation, FormResult & RecognitionResult serialize accurately', () {
      final ts = DateTime(2026, 11, 20, 14, 0);
      final notif = NotificationModel(
        id: 'n1',
        userId: 'u1',
        title: 'Coach Note',
        message: 'Check squat depth',
        timestamp: ts,
        isRead: false,
      );
      final nBack = NotificationModel.fromMap(notif.toMap(), 'n1');
      expect(nBack.title, equals('Coach Note'));
      expect(nBack.isRead, isFalse);

      final link = TrainerClient(id: 'tc1', trainerId: 'tr1', clientId: 'u1', linkedAt: ts);
      expect(TrainerClient.fromMap(link.toMap(), 'tc1').trainerId, equals('tr1'));

      final fb = TrainerFeedback(
        id: 'fb1',
        trainerId: 'tr1',
        clientId: 'u1',
        sessionId: 's1',
        feedbackText: 'Good pacing',
        videoTimestamp: 45,
        createdAt: ts,
      );
      expect(TrainerFeedback.fromMap(fb.toMap(), 'fb1').videoTimestamp, equals(45));

      final rec = Recommendation(
        userId: 'u1',
        exercises: ['Squat', 'Plank'],
        basedOn: 'Knee control',
        generatedAt: ts,
        approvedByTrainer: true,
      );
      expect(Recommendation.fromMap(rec.toMap(), 'u1').approvedByTrainer, isTrue);

      final unknown = RecognitionResult.unknown();
      expect(unknown.exerciseName, equals('Unknown'));
      expect(unknown.confidence, equals(0.0));

      final fr = FormResult(
        valid: false,
        score: 62.5,
        errors: [FormError(type: 'valgus', message: 'Knee cave', severity: 2)],
        feedback: 'Push knees out',
        primaryAngle: 158.0,
      );
      expect(fr.errors.single.severity, equals(2));
    });
  });

  group('ServerConfig & WebSocket TelemetryPacket', () {
    test('TelemetryPacket.fromJson parses full telemetry and null flexion safely', () {
      final pkt = TelemetryPacket.fromJson({
        'frame_idx': 12,
        'latency_ms': 4.2,
        'stage': 'BOTTOM',
        'knee_flexion': 93.4,
        'fppa': 159.8,
        'is_tracking_valid': true,
        'reps': 5,
        'form_alert': {'has_warning': true, 'code': 'WARN_KNEE_VALGUS', 'message': 'Knee inward'},
        'posec3d': {'display_name': 'Squat', 'confidence': 0.94},
        'voice_cue': 'Push your knees outward!',
      });
      expect(pkt.frameIdx, equals(12));
      expect(pkt.kneeFlexion, closeTo(93.4, 1e-4));
      expect(pkt.fppaValgus, closeTo(159.8, 1e-4));
      expect(pkt.repCount, equals(5));
      expect(pkt.hasWarning, isTrue);
      expect(pkt.alertCode, equals('WARN_KNEE_VALGUS'));
      expect(pkt.posec3dClass, equals('Squat'));
      expect(pkt.voiceCue, equals('Push your knees outward!'));

      final nullFlex = TelemetryPacket.fromJson({'frame_idx': 1, 'knee_flexion': null, 'voice_cue': {'text': 'repp 2'}});
      expect(nullFlex.kneeFlexion, isNull);
      expect(nullFlex.voiceCue, equals('repp 2'));
    });

    test('ServerConfig formats local LAN vs cloud tunnel URLs and verifies health via HTTP', () async {
      SharedPreferences.setMockInitialValues({'backend_server_ip': '192.168.1.192', 'backend_server_port': 8000});
      await ServerConfig.init();
      expect(ServerConfig.host, equals('10.0.2.2')); // migrates legacy IP safely
      expect(ServerConfig.baseUrl, equals('http://10.0.2.2:8000'));

      await ServerConfig.updateConfig('example-tunnel.ngrok-free.dev', 8000);
      expect(ServerConfig.isTunnel, isTrue);
      expect(ServerConfig.classifyUrl, equals('https://example-tunnel.ngrok-free.dev/classify'));
      expect(ServerConfig.wsStreamUrl, equals('wss://example-tunnel.ngrok-free.dev/ws/stream'));

      final ok = await http.runWithClient(
        () => ServerConfig.testConnection('127.0.0.1', 8000),
        () => MockClient((_) async => http.Response(jsonEncode({'status': 'healthy'}), 200)),
      );
      expect(ok, isTrue);

      final fail = await http.runWithClient(
        () => ServerConfig.testConnection('127.0.0.1', 8000),
        () => MockClient((_) async => http.Response('down', 500)),
      );
      expect(fail, isFalse);

      final ws = WebSocketStreamService();
      expect(ws.streamUrl, contains('/ws/stream'));
      ws.dispose();
    });
  });
}
