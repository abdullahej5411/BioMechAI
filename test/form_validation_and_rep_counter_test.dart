import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:biomechai/services/form_validation_service.dart';
import 'package:biomechai/services/pose_detection_service.dart';

PoseLandmark _lm(PoseLandmarkType type, double x, double y, {double z = 0.0, double likelihood = 0.95}) {
  return PoseLandmark(type: type, x: x, y: y, z: z, likelihood: likelihood);
}

Pose _uprightPose({double likelihood = 0.95}) {
  return Pose(landmarks: {
    PoseLandmarkType.nose: _lm(PoseLandmarkType.nose, 240, 90, likelihood: likelihood),
    PoseLandmarkType.leftShoulder: _lm(PoseLandmarkType.leftShoulder, 200, 180, likelihood: likelihood),
    PoseLandmarkType.rightShoulder: _lm(PoseLandmarkType.rightShoulder, 280, 180, likelihood: likelihood),
    PoseLandmarkType.leftElbow: _lm(PoseLandmarkType.leftElbow, 190, 260, likelihood: likelihood),
    PoseLandmarkType.rightElbow: _lm(PoseLandmarkType.rightElbow, 290, 260, likelihood: likelihood),
    PoseLandmarkType.leftWrist: _lm(PoseLandmarkType.leftWrist, 190, 340, likelihood: likelihood),
    PoseLandmarkType.rightWrist: _lm(PoseLandmarkType.rightWrist, 290, 340, likelihood: likelihood),
    PoseLandmarkType.leftHip: _lm(PoseLandmarkType.leftHip, 210, 340, likelihood: likelihood),
    PoseLandmarkType.rightHip: _lm(PoseLandmarkType.rightHip, 270, 340, likelihood: likelihood),
    PoseLandmarkType.leftKnee: _lm(PoseLandmarkType.leftKnee, 210, 460, likelihood: likelihood),
    PoseLandmarkType.rightKnee: _lm(PoseLandmarkType.rightKnee, 270, 460, likelihood: likelihood),
    PoseLandmarkType.leftAnkle: _lm(PoseLandmarkType.leftAnkle, 210, 580, likelihood: likelihood),
    PoseLandmarkType.rightAnkle: _lm(PoseLandmarkType.rightAnkle, 270, 580, likelihood: likelihood),
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PoseDetectionService.jointAngle', () {
    final poseSvc = PoseDetectionService();

    test('computes 180 deg straight line and 90 deg perpendicular angle accurately', () {
      final a = _lm(PoseLandmarkType.leftHip, 0, 0);
      final b = _lm(PoseLandmarkType.leftKnee, 0, 100);
      final cStraight = _lm(PoseLandmarkType.leftAnkle, 0, 200);
      final cRight = _lm(PoseLandmarkType.leftAnkle, 100, 100);

      expect(poseSvc.jointAngle(a, b, cStraight), closeTo(180.0, 0.01));
      expect(poseSvc.jointAngle(a, b, cRight), closeTo(90.0, 0.01));
      expect(poseSvc.jointAngle(null, b, cRight), isNull);
    });
  });

  group('FormValidationService across all 7 exercises', () {
    late PoseDetectionService poseSvc;
    late FormValidationService validator;

    setUp(() {
      poseSvc = PoseDetectionService();
      validator = FormValidationService(poseSvc, 175.0);
    });

    test('Squat detects safe form, unsafe deep flexion (< 45 deg), and uneven shoulders', () {
      final good = validator.validate(_uprightPose(), 'Squat');
      expect(good.isValid, isTrue);
      expect(good.errors, isEmpty);

      final unsafePose = Pose(landmarks: {
        ..._uprightPose().landmarks,
        PoseLandmarkType.leftHip: _lm(PoseLandmarkType.leftHip, 210, 340),
        PoseLandmarkType.leftKnee: _lm(PoseLandmarkType.leftKnee, 210, 460),
        PoseLandmarkType.leftAnkle: _lm(PoseLandmarkType.leftAnkle, 225, 345), // acute ~7 deg fold
      });
      final unsafe = validator.validate(unsafePose, 'Squat');
      expect(unsafe.isValid, isFalse);
      expect(unsafe.errors, contains('Knee angle unsafe'));

      final uneven = Pose(landmarks: {
        ..._uprightPose().landmarks,
        PoseLandmarkType.leftShoulder: _lm(PoseLandmarkType.leftShoulder, 200, 100),
        PoseLandmarkType.rightShoulder: _lm(PoseLandmarkType.rightShoulder, 280, 350),
      });
      final symResult = validator.validate(uneven, 'Squat');
      expect(symResult.errors, contains('Shoulders uneven'));
    });

    test('Lunge checks knee overextension (< 50 deg) and torso uprightness (< 130 deg)', () {
      final ok = validator.validate(_uprightPose(), 'Lunge');
      expect(ok.isValid, isTrue);

      final badBack = Pose(landmarks: {
        ..._uprightPose().landmarks,
        PoseLandmarkType.leftShoulder: _lm(PoseLandmarkType.leftShoulder, 340, 330),
        PoseLandmarkType.leftHip: _lm(PoseLandmarkType.leftHip, 210, 340),
        PoseLandmarkType.leftKnee: _lm(PoseLandmarkType.leftKnee, 210, 460),
      });
      final res = validator.validate(badBack, 'Lunge');
      expect(res.errors, contains('Keep torso upright'));
    });

    test('High Knees detects lifted knees vs low knees (> 130 deg hip angle)', () {
      final lowKnee = validator.validate(_uprightPose(), 'High Knees');
      expect(lowKnee.errors, contains('Lift knees higher'));

      final highKneePose = Pose(landmarks: {
        ..._uprightPose().landmarks,
        PoseLandmarkType.leftKnee: _lm(PoseLandmarkType.leftKnee, 330, 330), // raised up near hip height
      });
      final highKnee = validator.validate(highKneePose, 'High Knees');
      expect(highKnee.errors, isNot(contains('Lift knees higher')));
      expect(highKnee.isValid, isTrue);
    });

    test('Push-Up and Plank detect hip alignment sag as high-severity error', () {
      final plankStraight = Pose(landmarks: {
        ..._uprightPose().landmarks,
        PoseLandmarkType.leftShoulder: _lm(PoseLandmarkType.leftShoulder, 100, 400),
        PoseLandmarkType.leftHip: _lm(PoseLandmarkType.leftHip, 300, 400),
        PoseLandmarkType.leftAnkle: _lm(PoseLandmarkType.leftAnkle, 500, 400),
      });
      expect(validator.validate(plankStraight, 'Push-Up').isValid, isTrue);
      expect(validator.validate(plankStraight, 'Plank').isValid, isTrue);

      final sagPose = Pose(landmarks: {
        ...plankStraight.landmarks,
        PoseLandmarkType.leftHip: _lm(PoseLandmarkType.leftHip, 300, 520), // angle collapses < 140 deg
      });
      final pushRes = validator.validate(sagPose, 'Push-Up');
      expect(pushRes.isValid, isFalse);
      expect(pushRes.errors, contains('Keep body straight'));

      final plankRes = validator.validate(sagPose, 'Plank');
      expect(plankRes.isValid, isFalse);
      expect(plankRes.errors, contains("Don't let hips sag"));
    });

    test('Bicep Curl and Jumping Jack detect torso swing and asymmetric wrists', () {
      final curlSwing = Pose(landmarks: {
        ..._uprightPose().landmarks,
        PoseLandmarkType.leftShoulder: _lm(PoseLandmarkType.leftShoulder, 340, 200), // leaning back
        PoseLandmarkType.leftHip: _lm(PoseLandmarkType.leftHip, 210, 340),
        PoseLandmarkType.leftAnkle: _lm(PoseLandmarkType.leftAnkle, 210, 580),
      });
      expect(validator.validate(curlSwing, 'Bicep Curl').errors, contains("Don't swing back"));

      final jackUneven = Pose(landmarks: {
        ..._uprightPose().landmarks,
        PoseLandmarkType.leftWrist: _lm(PoseLandmarkType.leftWrist, 190, 50),
        PoseLandmarkType.rightWrist: _lm(PoseLandmarkType.rightWrist, 290, 450),
      });
      expect(validator.validate(jackUneven, 'Jumping Jack').errors, contains('Move arms together'));
    });
  });

  group('RepCounterService 4-stage state machine', () {
    late RepCounterService counter;

    setUp(() {
      counter = RepCounterService();
    });

    void performCycle({
      required String exercise,
      required double peakAngle,
      required double topAngle,
      bool isValid = true,
      double score = 90.0,
      int cycleFrames = 14,
    }) {
      for (int i = 0; i < cycleFrames ~/ 2; i++) {
        final a = topAngle - (topAngle - peakAngle) * (i / (cycleFrames / 2));
        counter.update(a, isValid, score, exercise);
      }
      counter.update(peakAngle, isValid, score, exercise);
      counter.update(peakAngle, isValid, score, exercise);
      for (int i = 1; i <= cycleFrames ~/ 2 + 2; i++) {
        final a = peakAngle + (topAngle - peakAngle) * (i / (cycleFrames / 2));
        counter.update(a.clamp(peakAngle, topAngle), isValid, score, exercise);
      }
    }

    test('counts valid vs invalid reps and updates rolling average score accurately', () {
      performCycle(exercise: 'Squat', peakAngle: 95, topAngle: 170, isValid: true, score: 90);
      performCycle(exercise: 'Squat', peakAngle: 92, topAngle: 170, isValid: true, score: 100);
      performCycle(exercise: 'Squat', peakAngle: 94, topAngle: 170, isValid: false, score: 60);

      expect(counter.totalReps, equals(3));
      expect(counter.validReps, equals(2));
      expect(counter.avgScore, closeTo((90 + 100 + 60) / 3, 0.01));
    });

    test('rejects shallow reps and single-frame angular velocity spikes (> 48 deg)', () {
      performCycle(exercise: 'Squat', peakAngle: 132, topAngle: 170);
      expect(counter.totalReps, equals(0));

      // Velocity spike filter: single frame dropping 165 -> 70 (95 deg delta) is ignored
      counter.update(165, true, 90, 'Squat');
      counter.update(70, true, 90, 'Squat');
      counter.update(165, true, 90, 'Squat');
      expect(counter.totalReps, equals(0));
    });

    test('handles exercise-specific thresholds for Push-Up, Bicep Curl, Lunge, High Knees, Jumping Jack, and Plank', () {
      for (final ex in ['Push-Up', 'Bicep Curl', 'Lunge', 'High Knees']) {
        final c = RepCounterService();
        for (int i = 0; i < 6; i++) {
          c.update(160.0 - i * 12.0, true, 95, ex);
        }
        c.update(90.0, true, 95, ex);
        c.update(90.0, true, 95, ex);
        for (int i = 0; i < 8; i++) {
          c.update(100.0 + i * 10.0, true, 95, ex);
        }
        expect(c.totalReps, equals(1), reason: '$ex should count 1 clean cycle');
      }

      // Jumping Jack opens arms > 80 deg then returns < 50 deg
      final jj = RepCounterService();
      for (int i = 0; i < 6; i++) {
        jj.update(20.0 + i * 22.0, true, 90, 'Jumping Jack');
      }
      for (int i = 0; i < 8; i++) {
        jj.update(140.0 - i * 16.0, true, 90, 'Jumping Jack');
      }
      expect(jj.totalReps, equals(1));

      // Plank isometric hold never increments repetition counts
      final plank = RepCounterService();
      expect(plank.update(175.0, true, 95.0, 'Plank'), isFalse);
      expect(plank.totalReps, equals(0));

      counter.totalReps = 5;
      counter.reset();
      expect(counter.totalReps, equals(0));
      expect(counter.validReps, equals(0));
      expect(counter.avgScore, equals(0.0));
    });
  });
}
