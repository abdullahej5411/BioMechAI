import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:biomechai/models/exercise_block.dart';
import 'package:biomechai/models/rep_record.dart';
import 'package:biomechai/models/workout_session_model.dart';
import 'package:biomechai/widgets/exercise_timeline_card.dart';
import 'package:biomechai/widgets/form_score_ring.dart';
import 'package:biomechai/widgets/rep_detail_card.dart';
import 'package:biomechai/widgets/session_card.dart';
import 'package:biomechai/widgets/skeleton_painter.dart';
import 'package:biomechai/widgets/stat_chip.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

  group('Core UI Widget rendering tests', () {
    testWidgets('FormScoreRing renders integer score for green, yellow, and red bands', (tester) async {
      await tester.pumpWidget(wrap(const Row(
        children: [
          FormScoreRing(score: 92),
          FormScoreRing(score: 74),
          FormScoreRing(score: 48),
        ],
      )));

      expect(find.text('92'), findsOneWidget);
      expect(find.text('74'), findsOneWidget);
      expect(find.text('48'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNWidgets(3));
    });

    testWidgets('StatChip displays label, value, and icon cleanly', (tester) async {
      await tester.pumpWidget(wrap(const SizedBox(
        width: 160,
        child: StatChip(label: 'AVG SCORE', value: '91%', icon: Icons.verified),
      )));

      expect(find.text('AVG SCORE'), findsOneWidget);
      expect(find.text('91%'), findsOneWidget);
      expect(find.byIcon(Icons.verified), findsOneWidget);
    });

    testWidgets('RepDetailCard displays rep metrics and only shows errors when invalid', (tester) async {
      final validRep = RepRecord(
        repNumber: 1,
        exerciseName: 'Squat',
        formScore: 95,
        isValid: true,
        errorsDetected: [],
        primaryAngle: 92,
        timestamp: DateTime(2026, 11, 20),
        weightUsed: 0,
      );
      final invalidRep = RepRecord(
        repNumber: 2,
        exerciseName: 'Squat',
        formScore: 55,
        isValid: false,
        errorsDetected: ['Knee angle unsafe'],
        primaryAngle: 120,
        timestamp: DateTime(2026, 11, 20),
        weightUsed: 0,
      );

      await tester.pumpWidget(wrap(Column(
        children: [
          RepDetailCard(rep: validRep),
          RepDetailCard(rep: invalidRep),
        ],
      )));

      expect(find.text('Score: 95'), findsOneWidget);
      expect(find.text('92°'), findsOneWidget);
      expect(find.text('Score: 55'), findsOneWidget);
      expect(find.text('Knee angle unsafe'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
    });

    testWidgets('ExerciseTimelineCard formats Plank holds and rep counts correctly', (tester) async {
      final now = DateTime(2026, 11, 20, 10, 0);
      final plankBlock = ExerciseBlock(
        exerciseName: 'Plank',
        muscleGroup: 'Core',
        category: 'Isometric',
        totalReps: 45,
        validReps: 45,
        avgFormScore: 90,
        weightUsed: 0,
        startTimestamp: now,
        endTimestamp: now.add(const Duration(seconds: 45)),
      );
      final squatBlock = ExerciseBlock(
        exerciseName: 'Squat',
        muscleGroup: 'Quadriceps',
        category: 'Legs',
        totalReps: 10,
        validReps: 8,
        avgFormScore: 84,
        weightUsed: 20,
        startTimestamp: now,
        endTimestamp: now.add(const Duration(minutes: 2)),
      );

      await tester.pumpWidget(wrap(Column(
        children: [
          ExerciseTimelineCard(block: plankBlock),
          ExerciseTimelineCard(block: squatBlock),
        ],
      )));

      expect(find.text('Plank'), findsOneWidget);
      expect(find.textContaining('45s hold'), findsOneWidget);
      expect(find.text('Squat'), findsOneWidget);
      expect(find.textContaining('10 reps (8 valid)'), findsOneWidget);
      expect(find.textContaining('20.0 kg'), findsOneWidget);
    });

    testWidgets('SessionCard displays trainer feedback and handles tap', (tester) async {
      bool tapped = false;
      final dt = DateTime(2026, 11, 20, 18, 30);
      final session = SessionModel(
        sessionId: 's_1',
        userId: 'u_1',
        startTime: dt,
        endTime: dt.add(const Duration(minutes: 15)),
        totalDuration: 900,
        avgFormScore: 89,
        totalValidReps: 22,
        totalReps: 25,
        sessionDate: dt,
        dayOfWeek: 'Friday',
        exerciseCount: 2,
        exerciseNames: ['Squat', 'High Knees'],
        trainerFeedback: 'Great depth on every rep.',
      );

      await tester.pumpWidget(wrap(SessionCard(session: session, onTap: () => tapped = true)));

      expect(find.textContaining('Squat, High Knees • 22/25 reps'), findsOneWidget);
      expect(find.text('Trainer Feedback'), findsOneWidget);
      expect(find.text('Great depth on every rep.'), findsOneWidget);

      await tester.tap(find.byType(SessionCard));
      expect(tapped, isTrue);
    });

    testWidgets('SkeletonPainter renders valid and empty pose states safely', (tester) async {
      final pose = Pose(landmarks: {
        PoseLandmarkType.leftShoulder: PoseLandmark(type: PoseLandmarkType.leftShoulder, x: 100, y: 100, z: 0, likelihood: 0.9),
        PoseLandmarkType.rightShoulder: PoseLandmark(type: PoseLandmarkType.rightShoulder, x: 200, y: 100, z: 0, likelihood: 0.9),
      });
      await tester.pumpWidget(wrap(SizedBox(
        width: 300,
        height: 400,
        child: CustomPaint(
          painter: SkeletonPainter(
            poses: [pose],
            imageSize: const Size(480, 640),
            isFront: true,
            mode: SkeletonMode.valid,
          ),
        ),
      )));

      await tester.pumpWidget(wrap(SizedBox(
        width: 300,
        height: 400,
        child: CustomPaint(
          painter: SkeletonPainter(
            poses: const [],
            imageSize: const Size(480, 640),
            isFront: false,
            mode: SkeletonMode.invalid,
          ),
        ),
      )));
    });
  });
}
