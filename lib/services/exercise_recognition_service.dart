import 'server_config.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'dart:ui';
import '../models/exercise_block.dart';
import 'pose_detection_service.dart';

class ExerciseRecognitionService {
  final PoseDetectionService _poseService;

  String get apiUrl => ServerConfig.classifyUrl;

  String? confirmedExercise;
  double confidence = 0.0;
  bool isApiOffline = false;
  
  bool exerciseChangeDetected = false;
  List<ExerciseBlock> exerciseTimeline = [];

  // ignore: unused_field
  double? _initialKneeAngle;
  // ignore: unused_field
  double? _initialElbowAngle;
  bool _firstRepDetected = false;
  int _stableFramedCount = 0;
  String currentStatus = "Position Yourself in Frame";

  DateTime? _lastMovementTime;

  ExerciseRecognitionService(this._poseService);

  List<List<List<double>>> collectLandmarks(Size imageSize) {
    final buffer = _poseService.landmarkBuffer.toList();
    List<List<List<double>>> result = [];

    for (var poses in buffer) {
      if (poses.isEmpty) {
        result.add(List.generate(33, (_) => [0.0, 0.0, 0.0]));
        continue;
      }
      var pose = poses.first;
      List<List<double>> frameData = [];
      
      for (int i = 0; i <= 32; i++) {
        var lmType = PoseLandmarkType.values.firstWhere((e) => e.index == i, orElse: () => PoseLandmarkType.nose);
        var lm = pose.landmarks[lmType];
        if (lm != null) {
          frameData.add([lm.x / imageSize.width, lm.y / imageSize.height, lm.z / imageSize.width]); 
        } else {
          frameData.add([0.0, 0.0, 0.0]);
        }
      }
      result.add(frameData);
    }
    
    while (result.length < 90) {
      result.add(List.generate(33, (_) => [0.0, 0.0, 0.0]));
    }
    
    return result;
  }

  bool isPersonInFrame(Pose pose) {
    if (pose.landmarks.isEmpty) return false;
    final lShoulder = pose.landmarks[PoseLandmarkType.leftShoulder];
    final rShoulder = pose.landmarks[PoseLandmarkType.rightShoulder];
    final lHip = pose.landmarks[PoseLandmarkType.leftHip];
    final rHip = pose.landmarks[PoseLandmarkType.rightHip];
    final lKnee = pose.landmarks[PoseLandmarkType.leftKnee];
    final rKnee = pose.landmarks[PoseLandmarkType.rightKnee];
    final lAnkle = pose.landmarks[PoseLandmarkType.leftAnkle];
    final rAnkle = pose.landmarks[PoseLandmarkType.rightAnkle];

    bool hasShoulders = (lShoulder != null && lShoulder.likelihood > 0.35) || (rShoulder != null && rShoulder.likelihood > 0.35);
    bool hasHips = (lHip != null && lHip.likelihood > 0.35) || (rHip != null && rHip.likelihood > 0.35);
    bool hasKnees = (lKnee != null && lKnee.likelihood > 0.30) || (rKnee != null && rKnee.likelihood > 0.30);
    bool hasAnkles = (lAnkle != null && lAnkle.likelihood > 0.25) || (rAnkle != null && rAnkle.likelihood > 0.25);

    // Reliable person presence: Torso + at least Knees or Ankles
    return hasShoulders && hasHips && (hasKnees || hasAnkles);
  }

  bool _isClassifying = false;

  void resetDetection() {
    _firstRepDetected = false;
    _isClassifying = false;
    confirmedExercise = null;
    confidence = 0.0;
    _stableFramedCount = 0;
    _poseService.landmarkBuffer.clear();
    currentStatus = "Position Yourself in Frame";
  }

  /// Soft reset: clears detection buffers but KEEPS confirmedExercise intact.
  /// Used when a manually-selected exercise needs to survive stepping out of frame.
  void softReset() {
    _firstRepDetected = false;
    _isClassifying = false;
    _stableFramedCount = 0;
    _poseService.landmarkBuffer.clear();
    // confirmedExercise intentionally NOT cleared
  }

  /// Lock: marks detection as already complete so detectFirstRep() is silenced.
  /// Used when the user manually picks an exercise from the dropdown.
  void lockExercise() {
    _firstRepDetected = true;
    _isClassifying = false;
  }

  void detectFirstRep(Pose pose, Size imageSize) {
    if (_firstRepDetected || _isClassifying) return;

    // Athlete Presence Guard: Reject empty room or phantom noise
    if (!isPersonInFrame(pose)) {
      _stableFramedCount = 0;
      currentStatus = "Step into frame...";
      return;
    }

    _stableFramedCount++;
    _updateMovementTime(pose);

    // 1. Stabilization Guard: wait for athlete to settle in frame (~1.0s / 30 frames)
    // FIX: Increased from 18 to 30 frames to prevent premature/wrong classification on re-entry
    if (_stableFramedCount < 30) {
      currentStatus = "Positioning... Stand Ready";
      return;
    }

    // Check if athlete is actively moving
    String localCheck = _runLocalHeuristics();
    bool isMoving = (localCheck != "Unknown");

    if (!isMoving && _poseService.landmarkBuffer.length < 40) {
      currentStatus = "Ready — Start Exercise";
      return;
    }

    // 2. Primary Deep Learning Classification: Query Fine-Tuned PoseC3D Model
    if (_poseService.landmarkBuffer.length >= 38) {
      currentStatus = "Classifying via Fine-Tuned AI...";
      _isClassifying = true;
      _triggerClassification("Custom Exercise", imageSize);
    }
  }

  String _runLocalHeuristics() {
    if (_poseService.landmarkBuffer.isEmpty) return "Unknown";

    int validAthleteFrames = 0;
    for (var poses in _poseService.landmarkBuffer) {
      if (poses.isNotEmpty && isPersonInFrame(poses.first)) {
        validAthleteFrames++;
      }
    }
    if (validAthleteFrames < 20) return "Unknown";
    
    double minLeftKnee = 180, maxLeftKnee = 0;
    double minRightKnee = 180, maxRightKnee = 0;
    double minLeftElbow = 180, maxLeftElbow = 0;
    double minRightElbow = 180, maxRightElbow = 0;
    double minLeftHip = 180, maxLeftHip = 0;
    double minRightHip = 180, maxRightHip = 0;
    bool isHorizontal = false;
    
    double minLeftArmRaise = 180, maxLeftArmRaise = 0;
    double minRightArmRaise = 180, maxRightArmRaise = 0;

    for (var poses in _poseService.landmarkBuffer) {
      if (poses.isEmpty) continue;
      var pose = poses.first;
      
      double? lk = _poseService.jointAngle(pose.landmarks[PoseLandmarkType.leftHip], pose.landmarks[PoseLandmarkType.leftKnee], pose.landmarks[PoseLandmarkType.leftAnkle]);
      if (lk != null) { minLeftKnee = min(minLeftKnee, lk); maxLeftKnee = max(maxLeftKnee, lk); }
      
      double? rk = _poseService.jointAngle(pose.landmarks[PoseLandmarkType.rightHip], pose.landmarks[PoseLandmarkType.rightKnee], pose.landmarks[PoseLandmarkType.rightAnkle]);
      if (rk != null) { minRightKnee = min(minRightKnee, rk); maxRightKnee = max(maxRightKnee, rk); }
      
      double? le = _poseService.jointAngle(pose.landmarks[PoseLandmarkType.leftShoulder], pose.landmarks[PoseLandmarkType.leftElbow], pose.landmarks[PoseLandmarkType.leftWrist]);
      if (le != null) { minLeftElbow = min(minLeftElbow, le); maxLeftElbow = max(maxLeftElbow, le); }
      
      double? re = _poseService.jointAngle(pose.landmarks[PoseLandmarkType.rightShoulder], pose.landmarks[PoseLandmarkType.rightElbow], pose.landmarks[PoseLandmarkType.rightWrist]);
      if (re != null) { minRightElbow = min(minRightElbow, re); maxRightElbow = max(maxRightElbow, re); }

      double? lh = _poseService.jointAngle(pose.landmarks[PoseLandmarkType.leftShoulder], pose.landmarks[PoseLandmarkType.leftHip], pose.landmarks[PoseLandmarkType.leftKnee]);
      if (lh != null) { minLeftHip = min(minLeftHip, lh); maxLeftHip = max(maxLeftHip, lh); }
      
      double? rh = _poseService.jointAngle(pose.landmarks[PoseLandmarkType.rightShoulder], pose.landmarks[PoseLandmarkType.rightHip], pose.landmarks[PoseLandmarkType.rightKnee]);
      if (rh != null) { minRightHip = min(minRightHip, rh); maxRightHip = max(maxRightHip, rh); }

      double? lArmRaise = _poseService.jointAngle(pose.landmarks[PoseLandmarkType.leftHip], pose.landmarks[PoseLandmarkType.leftShoulder], pose.landmarks[PoseLandmarkType.leftWrist]);
      if (lArmRaise != null) { minLeftArmRaise = min(minLeftArmRaise, lArmRaise); maxLeftArmRaise = max(maxLeftArmRaise, lArmRaise); }
      
      double? rArmRaise = _poseService.jointAngle(pose.landmarks[PoseLandmarkType.rightHip], pose.landmarks[PoseLandmarkType.rightShoulder], pose.landmarks[PoseLandmarkType.rightWrist]);
      if (rArmRaise != null) { minRightArmRaise = min(minRightArmRaise, rArmRaise); maxRightArmRaise = max(maxRightArmRaise, rArmRaise); }

      var lShoulder = pose.landmarks[PoseLandmarkType.leftShoulder];
      var rShoulder = pose.landmarks[PoseLandmarkType.rightShoulder];
      var lHip = pose.landmarks[PoseLandmarkType.leftHip];
      var rHip = pose.landmarks[PoseLandmarkType.rightHip];
      var lAnkle = pose.landmarks[PoseLandmarkType.leftAnkle];
      var rAnkle = pose.landmarks[PoseLandmarkType.rightAnkle];

      if (lShoulder != null && rShoulder != null && lHip != null && rHip != null && lAnkle != null && rAnkle != null) {
          double midShoulderX = (lShoulder.x + rShoulder.x) / 2;
          double midShoulderY = (lShoulder.y + rShoulder.y) / 2;
          double midHipX = (lHip.x + rHip.x) / 2;
          double midHipY = (lHip.y + rHip.y) / 2;
          double midAnkleX = (lAnkle.x + rAnkle.x) / 2;
          double midAnkleY = (lAnkle.y + rAnkle.y) / 2;

          bool torsoHorizontal = (midHipY - midShoulderY).abs() < (midHipX - midShoulderX).abs() * 1.2;
          bool bodyHorizontal = (midAnkleY - midShoulderY).abs() < (midAnkleX - midShoulderX).abs() * 1.2;
          
          if (torsoHorizontal && bodyHorizontal) {
             isHorizontal = true;
          }
      }
    }

    double leftKneeRom = maxLeftKnee - minLeftKnee;
    double rightKneeRom = maxRightKnee - minRightKnee;
    double leftElbowRom = maxLeftElbow - minLeftElbow;
    double rightElbowRom = maxRightElbow - minRightElbow;
    double leftArmRaiseRom = maxLeftArmRaise - minLeftArmRaise;
    double rightArmRaiseRom = maxRightArmRaise - minRightArmRaise;

    // Intentional motion guard: Require real movement before classifying
    bool isMoving = (leftKneeRom > 25 || rightKneeRom > 25 || leftElbowRom > 25 || rightElbowRom > 25 || leftArmRaiseRom > 20 || rightArmRaiseRom > 20 || isHorizontal);
    if (!isMoving) return "Unknown";

    // 1. Horizontal Body: Push-Up or Plank
    if (isHorizontal) {
      if (leftElbowRom > 30 || rightElbowRom > 30) return "Push-Up";
      return "Plank";
    }

    // 2. Jumping Jack: Arms raised overhead
    if ((maxLeftArmRaise > 65 && leftArmRaiseRom > 20) || (maxRightArmRaise > 65 && rightArmRaiseRom > 20)) {
      return "Jumping Jack";
    }

    // 3. Bicep Curl: Significant elbow flexion with upright posture
    if (leftElbowRom > 30 || rightElbowRom > 30) {
      return "Bicep Curl";
    }

    // 4. Squat: Genuine deep knee flexion (ROM > 35 deg and depth < 130 deg)
    if ((leftKneeRom > 35 || rightKneeRom > 35) && (minLeftKnee < 130 || minRightKnee < 130)) {
      if ((minLeftKnee - minRightKnee).abs() < 30) {
        return "Squat";
      } else {
        return "Lunge";
      }
    }

    // 5. High Knees: Hip flexion bringing knee high
    if (minLeftHip < 115 || minRightHip < 115) {
      return "High Knees";
    }

    return "Unknown";
  }

  void _triggerClassification(String heuristicFallback, Size imageSize) async {
    final landmarks = collectLandmarks(imageSize);
    await sendToAPI(landmarks, heuristicFallback);
  }

  Future<void> sendToAPI(List<List<List<double>>> landmarks, String heuristicFallback) async {
    try {
      final response = await http.post(
        Uri.parse(apiUrl),
        headers: {
          'Content-Type': 'application/json',
          'ngrok-skip-browser-warning': 'true',
        },
        body: jsonEncode({
          'landmarks': landmarks,
          'fps': 30
        }),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        double score = (data['confidence'] ?? 0).toDouble();
        String exercise = data['exercise'] ?? '';

        if (score >= 0.50 && exercise != "Unknown" && exercise != "Waiting for Athlete..." && exercise != "out_of_frame") {
          confirmedExercise = exercise;
          confidence = score;
          isApiOffline = false;
          _firstRepDetected = true;
          currentStatus = "Active: $exercise";
        } else {
          // If confidence is low, fall back to local kinematics verification
          final localGuess = _runLocalHeuristics();
          if (localGuess != "Unknown") {
            confirmedExercise = localGuess;
            confidence = 0.85;
            isApiOffline = false;
            _firstRepDetected = true;
            currentStatus = "Active: $localGuess";
          } else {
            currentStatus = "Ready — Continue Movement";
          }
        }
      } else {
        // HTTP error from server: fall back to local kinematics
        _fallbackToLocalHeuristics();
      }
    } catch (e) {
      // Server offline/unreachable: emergency offline shield
      _fallbackToLocalHeuristics(isOffline: true);
    } finally {
      _isClassifying = false;
    }
  }

  void _fallbackToLocalHeuristics({bool isOffline = false}) {
    final localGuess = _runLocalHeuristics();
    if (localGuess != "Unknown") {
      confirmedExercise = localGuess;
      confidence = 0.85;
      isApiOffline = isOffline;
      _firstRepDetected = true;
      currentStatus = isOffline ? "Active: $localGuess (Offline)" : "Active: $localGuess";
    } else {
      currentStatus = "Ready — Start Exercise";
    }
  }

  void pingAPI() {
    try {
      http.get(Uri.parse(apiUrl.replaceAll('/classify', '/health')), headers: {'ngrok-skip-browser-warning': 'true'}).timeout(const Duration(seconds: 5)).catchError((_) => http.Response('', 500));
    } catch (e) {
    }
  }

  void detectExerciseChange(Pose pose) {
    _updateMovementTime(pose);

    if (_lastMovementTime != null) {
      final diff = DateTime.now().difference(_lastMovementTime!).inSeconds;
      if (diff >= 25) {
        exerciseChangeDetected = true;
        resetDetection();
        currentStatus = "Rest Finished — Ready for Next Set";
        _lastMovementTime = DateTime.now(); 
      }
    }
  }

  void _updateMovementTime(Pose pose) {
    var nose = pose.landmarks[PoseLandmarkType.nose];
    if (nose != null) {
       _lastMovementTime = DateTime.now();
    }
  }

  void reset() {
    pingAPI(); 
    exerciseTimeline.clear();
    resetDetection();
    exerciseChangeDetected = false;
    _lastMovementTime = null;
  }
}