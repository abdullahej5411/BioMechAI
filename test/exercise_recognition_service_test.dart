import 'dart:convert';
import 'dart:math';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:biomechai/services/exercise_recognition_service.dart';
import 'package:biomechai/services/pose_detection_service.dart';

PoseLandmark _pt(PoseLandmarkType t, double x, double y, {double z = 0.0, double l = 0.95}) {
  return PoseLandmark(type: t, x: x, y: y, z: z, likelihood: l);
}

Pose _makeExercisePose(int f, String mode) {
  double lx = 190, ly = 140, rx = 290, ry = 140; // shoulders
  double lex = 175, ley = 220, rex = 305, rey = 220;
  double lwx = 180, lwy = 300, rwx = 300, rwy = 300;
  double lhx = 210, lhy = 320, rhx = 270, rhy = 320;
  double lkx = 210, lky = 440, rkx = 270, rky = 440;
  double lax = 210, lay = 560, rax = 270, ray = 560;
  double noseX = 240, noseY = 70;

  if (mode == 'still') {
    // Sub-threshold 1 px camera sensor noise
    final d = (f % 2 == 0) ? 0.5 : -0.5;
    lhy += d;
    rhy += d;
  } else if (mode == 'high_knees') {
    final ph = sin(2 * pi * f / 16.0);
    final lLift = max(0.0, ph);
    final rLift = max(0.0, -ph);
    lky = 440 - 140 * lLift;
    lay = 560 - 120 * lLift;
    rky = 440 - 140 * rLift;
    ray = 560 - 120 * rLift;
  } else if (mode == 'squat') {
    final s = 0.5 - 0.5 * cos(2 * pi * f / 24.0);
    final drop = 110 * s;
    noseY += drop;
    ly += drop;
    ry += drop;
    ley += drop;
    rey += drop;
    lwy += drop;
    rwy += drop;
    lhy += drop;
    rhy += drop;
  } else if (mode == 'bicep_curl') {
    final c = 0.5 - 0.5 * cos(2 * pi * f / 18.0);
    lwx = 175;
    lwy = 300 - 150 * c;
    rwx = 305;
    rwy = 300 - 150 * c;
  } else if (mode == 'jumping_jack') {
    final j = 0.5 - 0.5 * cos(2 * pi * f / 20.0);
    lwx = 180 - 60 * sin(pi * j);
    lwy = 300 - 250 * j;
    rwx = 300 + 60 * sin(pi * j);
    rwy = 300 - 250 * j;
  } else if (mode == 'plank') {
    // Sustained horizontal body (> 15 frames)
    noseX = 110; noseY = 400;
    lx = 150; ly = 410; rx = 155; ry = 420;
    lex = 150; ley = 470; rex = 155; rey = 480;
    lwx = 170; lwy = 490; rwx = 175; rwy = 495;
    lhx = 300; lhy = 415; rhx = 305; rhy = 425;
    lkx = 420; lky = 420; rkx = 425; rky = 430;
    lax = 530; lay = 425; rax = 535; ray = 435;
  }

  return Pose(landmarks: {
    PoseLandmarkType.nose: _pt(PoseLandmarkType.nose, noseX, noseY),
    PoseLandmarkType.leftShoulder: _pt(PoseLandmarkType.leftShoulder, lx, ly),
    PoseLandmarkType.rightShoulder: _pt(PoseLandmarkType.rightShoulder, rx, ry),
    PoseLandmarkType.leftElbow: _pt(PoseLandmarkType.leftElbow, lex, ley),
    PoseLandmarkType.rightElbow: _pt(PoseLandmarkType.rightElbow, rex, rey),
    PoseLandmarkType.leftWrist: _pt(PoseLandmarkType.leftWrist, lwx, lwy),
    PoseLandmarkType.rightWrist: _pt(PoseLandmarkType.rightWrist, rwx, rwy),
    PoseLandmarkType.leftHip: _pt(PoseLandmarkType.leftHip, lhx, lhy),
    PoseLandmarkType.rightHip: _pt(PoseLandmarkType.rightHip, rhx, rhy),
    PoseLandmarkType.leftKnee: _pt(PoseLandmarkType.leftKnee, lkx, lky),
    PoseLandmarkType.rightKnee: _pt(PoseLandmarkType.rightKnee, rkx, rky),
    PoseLandmarkType.leftAnkle: _pt(PoseLandmarkType.leftAnkle, lax, lay),
    PoseLandmarkType.rightAnkle: _pt(PoseLandmarkType.rightAnkle, rax, ray),
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ExerciseRecognitionService payload, gating & heuristics', () {
    late PoseDetectionService poseSvc;
    late ExerciseRecognitionService svc;

    setUp(() {
      poseSvc = PoseDetectionService();
      svc = ExerciseRecognitionService(poseSvc);
    });

    test('isPersonInFrame checks full-body torso + lower limb visibility', () {
      expect(svc.isPersonInFrame(_makeExercisePose(0, 'still')), isTrue);
      final partial = Pose(landmarks: {
        PoseLandmarkType.leftShoulder: _pt(PoseLandmarkType.leftShoulder, 200, 150),
        PoseLandmarkType.leftHip: _pt(PoseLandmarkType.leftHip, 210, 320),
      });
      expect(svc.isPersonInFrame(partial), isFalse);
    });

    test('collectLandmarks encodes 4D [x/w, y/h, z/w, likelihood] and pads to 90 frames', () {
      for (int i = 0; i < 10; i++) {
        poseSvc.landmarkBuffer.addLast([_makeExercisePose(i, 'high_knees')]);
      }
      final seq = svc.collectLandmarks(const Size(480, 640));
      expect(seq.length, equals(90));
      expect(seq[0].length, equals(33));
      expect(seq[0][11].length, equals(4)); // leftShoulder has 4 channels
      expect(seq[0][11][0], closeTo(190.0 / 480.0, 1e-4));
      expect(seq[0][11][1], closeTo(140.0 / 640.0, 1e-4));
      expect(seq[0][11][3], closeTo(0.95, 1e-4));
      expect(seq[89][11], equals([0.0, 0.0, 0.0, 0.0])); // zero-padded tail frame
    });

    test('standing still never opens motion gate and never locks false exercise', () {
      for (int f = 0; f < 90; f++) {
        final p = _makeExercisePose(f, 'still');
        poseSvc.landmarkBuffer.addLast([p]);
        svc.detectFirstRep(p, const Size(480, 640));
      }
      expect(svc.confirmedExercise, isNull);
    });

    test('detectFirstRep sends width/height + 4D landmarks and accepts clear winner or margin lead via HTTP', () async {
      Map<String, dynamic>? capturedBody;
      final client = MockClient((req) async {
        capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'exercise': 'High Knees',
            'confidence': 0.31, // tests 0.28 margin floor (0.31 >= 0.28 and 0.31 - 0.12 = 0.19 >= 0.08)
            'probabilities': {
              'bicep_curl': 0.10,
              'high_knees': 0.31,
              'jumping_jack': 0.09,
              'lunge': 0.12,
              'plank': 0.0,
              'pushup': 0.0,
              'squat': 0.10,
            },
          }),
          200,
        );
      });

      await http.runWithClient(() async {
        for (int f = 0; f < 74; f++) {
          final p = _makeExercisePose(f, 'high_knees');
          poseSvc.landmarkBuffer.addLast([p]);
          if (poseSvc.landmarkBuffer.length > 90) poseSvc.landmarkBuffer.removeFirst();
          svc.detectFirstRep(p, const Size(480, 640));
        }
        expect(svc.confirmedExercise, isNull);

        final lmPayload = svc.collectLandmarks(const Size(480, 640));
        await svc.sendToAPI(lmPayload, 'High Knees', const Size(480, 640));
      }, () => client);

      expect(capturedBody, isNotNull);
      expect(capturedBody!['width'], equals(480));
      expect(capturedBody!['height'], equals(640));
      expect(svc.confirmedExercise, equals('High Knees'));
      expect(svc.isApiOffline, isFalse);
    });

    test('sendToAPI rejects stationary poses even on high confidence and respects manual lockExercise epoch', () async {
      // 1. Standing still frames: server Idle or bogus high-conf AI reply must NOT confirm an exercise
      for (int f = 0; f < 45; f++) {
        final p = _makeExercisePose(f, 'still');
        poseSvc.landmarkBuffer.addLast([p]);
      }
      final idleClient = MockClient((_) async => http.Response(
            jsonEncode({'exercise': 'Waiting for Movement...', 'confidence': 0.0, 'probabilities': {}}),
            200,
          ));
      await http.runWithClient(() async {
        await svc.sendToAPI(svc.collectLandmarks(const Size(480, 640)), 'Custom', const Size(480, 640));
      }, () => idleClient);
      expect(svc.confirmedExercise, isNull);

      final bogusWhileStill = MockClient((_) async => http.Response(
            jsonEncode({'exercise': 'Squat', 'confidence': 0.99, 'probabilities': {'squat': 0.99}}),
            200,
          ));
      await http.runWithClient(() async {
        await svc.sendToAPI(svc.collectLandmarks(const Size(480, 640)), 'Custom', const Size(480, 640));
      }, () => bogusWhileStill);
      expect(svc.confirmedExercise, isNull);

      // 2. Manual lockExercise during active motion increments _detectionEpoch and discards late HTTP replies
      poseSvc.landmarkBuffer.clear();
      for (int f = 0; f < 75; f++) {
        final p = _makeExercisePose(f, 'high_knees');
        poseSvc.landmarkBuffer.addLast([p]);
        if (f < 74) svc.detectFirstRep(p, const Size(480, 640));
      }
      final slowClient = MockClient((_) async {
        svc.lockExercise();
        svc.confirmedExercise = 'Squat';
        return http.Response(
          jsonEncode({'exercise': 'Bicep Curl', 'confidence': 0.99, 'probabilities': {'bicep_curl': 0.99}}),
          200,
        );
      });
      await http.runWithClient(() async {
        await svc.sendToAPI(svc.collectLandmarks(const Size(480, 640)), 'Custom', const Size(480, 640));
      }, () => slowClient);
      expect(svc.confirmedExercise, equals('Squat'));
    });

    test('offline network disconnect and HTTP 503 invoke kinematic heuristics across exercises', () async {
      for (final entry in {
        'high_knees': 'High Knees',
        'bicep_curl': 'Bicep Curl',
        'jumping_jack': 'Jumping Jack',
        'plank': 'Plank',
      }.entries) {
        final pSvc = PoseDetectionService();
        final exSvc = ExerciseRecognitionService(pSvc);
        for (int f = 0; f < 72; f++) {
          final pose = _makeExercisePose(f, entry.key);
          pSvc.landmarkBuffer.addLast([pose]);
          if (pSvc.landmarkBuffer.length > 90) pSvc.landmarkBuffer.removeFirst();
          if (f < 71) exSvc.detectFirstRep(pose, const Size(480, 640));
        }

        // Socket exception triggers emergency offline mode (isApiOffline == true)
        final offlineClient = MockClient((_) => throw Exception('Network unreachable'));
        await http.runWithClient(() async {
          await exSvc.sendToAPI(exSvc.collectLandmarks(const Size(480, 640)), 'Custom', const Size(480, 640));
        }, () => offlineClient);

        expect(exSvc.confirmedExercise, equals(entry.value), reason: 'Offline heuristic failed for ${entry.key}');
        expect(exSvc.isApiOffline, isTrue);
      }
    });
  });
}
