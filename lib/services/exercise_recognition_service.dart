import 'server_config.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'dart:ui';
import '../models/exercise_block.dart';
import 'pose_detection_service.dart';

// ═══════════════════════════════════════════════════════════════════════════
//  ANTI-FALSE-DETECTION GATE — all tunable numbers live here
// ═══════════════════════════════════════════════════════════════════════════

/// A landmark below this likelihood is ignored for angles and motion.
const double _kMinLandmarkLikelihood = 0.5;

/// A joint needs at least this many trustworthy samples before its range of
/// motion (ROM) is allowed to count.
const int _kMinAngleSamples = 15;

/// Fraction of the lowest/highest angle samples thrown away before measuring
/// ROM, so a single glitchy frame cannot fake a big movement.
const double _kAngleTrim = 0.10;

/// Smallest shoulder-to-hip distance (pixels) that we trust as a body scale.
const double _kMinTorsoPx = 40.0;

/// Frames the athlete must be settled in frame before motion is measured.
const int _kStableFramesRequired = 30;

/// Motion is measured between "now" and this many frames ago.
const int _kMotionLagFrames = 6;

/// A limb joint (wrist/elbow/knee/ankle) must move at least this fraction of
/// the torso length (relative to the hips) in the lag window to count as motion.
const double _kLimbStep = 0.07;

/// The hip centre must move vertically at least this fraction of torso length
/// in the lag window to count as whole-body motion (squat, jump).
const double _kHipStep = 0.05;

/// Rolling window (frames) of "was there motion?" flags.
const int _kMotionWindow = 45;

/// Minimum number of flags collected before the gate may open.
const int _kMotionMinObservations = 20;

/// Gate opens when this share of the window shows motion...
const double _kMotionOpenRatio = 0.40;

/// ...and closes again only when it drops below this share (hysteresis).
const double _kMotionCloseRatio = 0.30;

/// Body counts as horizontal (push-up / plank) only if this share of frames agree.
const double _kHorizontalRatio = 0.70;
const int _kHorizontalMinFrames = 15;

/// Minimum server confidence to directly accept the AI model's answer.
const double _kApiMinConfidence = 0.35;

/// Lower confidence floor accepted when the top class leads the runner-up by >= 0.08.
const double _kApiMarginMinConfidence = 0.28;

/// Lower-body landmarks (hips/knees/ankles) are often less confident than the
/// upper body, so ANGLES (not the motion gate) accept them at this level.
const double _kMinLegLikelihood = 0.35;

/// Quick "is any joint really changing?" check used before calling the AI
/// model. Deliberately lower than the label rules so slow starts still pass.
const double _kQuickRom = 15.0;

/// After a failed classification, drop this many old frames so the next
/// attempt uses fresh movement instead of re-sending the same window.
const int _kRetrySlideFrames = 30;

/// Limb joints watched by the motion gate.
const List<PoseLandmarkType> _kTrackedLimbs = [
  PoseLandmarkType.leftWrist,
  PoseLandmarkType.rightWrist,
  PoseLandmarkType.leftElbow,
  PoseLandmarkType.rightElbow,
  PoseLandmarkType.leftKnee,
  PoseLandmarkType.rightKnee,
  PoseLandmarkType.leftAnkle,
  PoseLandmarkType.rightAnkle,
];

/// Collects angle samples for one joint and reports a trimmed min / max / ROM.
class _AngleStat {
  final List<double> _values = [];
  double low = 180;
  double high = 0;
  bool valid = false;

  void add(double? v) {
    if (v != null) _values.add(v);
  }

  void finish() {
    if (_values.length < _kMinAngleSamples) return;
    _values.sort();
    final cut = (_values.length * _kAngleTrim).floor();
    low = _values[cut];
    high = _values[_values.length - 1 - cut];
    valid = true;
  }

  double get rom => valid ? high - low : 0;
}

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

  // ── Motion gate state ────────────────────────────────────────────────────
  final List<bool> _motionFlags = [];
  bool _motionGateOpen = false;

  /// Incremented on every reset/lock so a late API reply from an older
  /// session can never overwrite the current state.
  int _detectionEpoch = 0;

  ExerciseRecognitionService(this._poseService);

  List<List<List<double>>> collectLandmarks(Size imageSize) {
    final buffer = _poseService.landmarkBuffer.toList();
    List<List<List<double>>> result = [];

    for (var poses in buffer) {
      if (poses.isEmpty) {
        result.add(List.generate(33, (_) => [0.0, 0.0, 0.0, 0.0]));
        continue;
      }
      var pose = poses.first;
      List<List<double>> frameData = [];

      for (int i = 0; i <= 32; i++) {
        var lmType = PoseLandmarkType.values.firstWhere((e) => e.index == i, orElse: () => PoseLandmarkType.nose);
        var lm = pose.landmarks[lmType];
        if (lm != null) {
          frameData.add([lm.x / imageSize.width, lm.y / imageSize.height, lm.z / imageSize.width, lm.likelihood]);
        } else {
          frameData.add([0.0, 0.0, 0.0, 0.0]);
        }
      }
      result.add(frameData);
    }

    while (result.length < 90) {
      result.add(List.generate(33, (_) => [0.0, 0.0, 0.0, 0.0]));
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
    _detectionEpoch++;
    _firstRepDetected = false;
    _isClassifying = false;
    confirmedExercise = null;
    confidence = 0.0;
    _stableFramedCount = 0;
    _poseService.landmarkBuffer.clear();
    _resetMotionGate();
    currentStatus = "Position Yourself in Frame";
  }

  /// Soft reset: clears detection buffers but KEEPS confirmedExercise intact.
  /// Used when a manually-selected exercise needs to survive stepping out of frame.
  void softReset() {
    _detectionEpoch++;
    _firstRepDetected = false;
    _isClassifying = false;
    _stableFramedCount = 0;
    _poseService.landmarkBuffer.clear();
    _resetMotionGate();
    // confirmedExercise intentionally NOT cleared
  }

  /// Lock: marks detection as already complete so detectFirstRep() is silenced.
  /// Used when the user manually picks an exercise from the dropdown.
  void lockExercise() {
    _detectionEpoch++; // any in-flight API reply is now stale and will be ignored
    _firstRepDetected = true;
    _isClassifying = false;
    _resetMotionGate();
  }

  void detectFirstRep(Pose pose, Size imageSize) {
    if (_firstRepDetected) return;

    final bool inFrame = isPersonInFrame(pose);

    // GATE bookkeeping runs on every frame (even while an API request is in
    // flight) so the gate state is always fresh when the reply arrives.
    if (!inFrame) {
      _resetMotionGate();
    } else if (_stableFramedCount >= _kStableFramesRequired) {
      _updateMotionGate();
    }

    if (_isClassifying) return;

    // Athlete Presence Guard: Reject empty room or phantom noise
    if (!inFrame) {
      _stableFramedCount = 0;
      currentStatus = "Step into frame...";
      return;
    }

    _stableFramedCount++;
    _updateMovementTime(pose);

    // 1. Stabilization Guard: wait for athlete to settle in frame (~1.0s / 30 frames)
    if (_stableFramedCount < _kStableFramesRequired) {
      currentStatus = "Positioning... Stand Ready";
      return;
    }

    // Check if athlete is actively moving. This no longer depends on the local
    // rules already naming the exercise (that blocked squats, lunges and high
    // knees from ever reaching the AI model). Standing still still = not moving.
    bool isMoving = _isAthleteMoving();

    if (!isMoving) {
      currentStatus = "Ready — Start Exercise";
      // Flush stale stationary frames so buffer captures real movement trajectory
      if (_poseService.landmarkBuffer.length > 20) {
        _poseService.landmarkBuffer.removeFirst();
      }
      return;
    }

    // 2. Primary Deep Learning Classification: 2.5-second golden window (75 frames at 30 FPS)
    if (_poseService.landmarkBuffer.length >= 75) {
      currentStatus = "Classifying via Fine-Tuned AI...";
      _isClassifying = true;
      _triggerClassification("Custom Exercise", imageSize);
    }
  }

  // ═════════════════════════════════════════════════════════════════════════
  //  GATE HELPERS
  // ═════════════════════════════════════════════════════════════════════════

  void _resetMotionGate() {
    _motionFlags.clear();
    _motionGateOpen = false;
  }

  /// Returns the landmark only if ML Kit is confident about it.
  PoseLandmark? _reliable(Pose pose, PoseLandmarkType type, [double minLikelihood = _kMinLandmarkLikelihood]) {
    final lm = pose.landmarks[type];
    if (lm == null || lm.likelihood < minLikelihood) return null;
    return lm;
  }

  /// Average of whichever of the two landmarks are reliable → [x, y], or null.
  List<double>? _mid(Pose pose, PoseLandmarkType a, PoseLandmarkType b) {
    final pts = [_reliable(pose, a), _reliable(pose, b)].whereType<PoseLandmark>().toList();
    if (pts.isEmpty) return null;
    final x = pts.map((p) => p.x).reduce((s, v) => s + v) / pts.length;
    final y = pts.map((p) => p.y).reduce((s, v) => s + v) / pts.length;
    return [x, y];
  }

  /// Joint angle that is only computed from three trustworthy landmarks.
  double? _safeAngle(Pose pose, PoseLandmarkType a, PoseLandmarkType b, PoseLandmarkType c,
      {double minLikelihood = _kMinLandmarkLikelihood}) {
    final la = _reliable(pose, a, minLikelihood);
    final lb = _reliable(pose, b, minLikelihood);
    final lc = _reliable(pose, c, minLikelihood);
    if (la == null || lb == null || lc == null) return null;
    return _poseService.jointAngle(la, lb, lc);
  }

  /// [midHipX, midHipY, torsoLength] or null when the torso isn't reliably visible.
  List<double>? _bodyFrame(Pose pose) {
    final s = _mid(pose, PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder);
    final h = _mid(pose, PoseLandmarkType.leftHip, PoseLandmarkType.rightHip);
    if (s == null || h == null) return null;
    final dx = h[0] - s[0];
    final dy = h[1] - s[1];
    final torso = sqrt(dx * dx + dy * dy);
    if (torso < _kMinTorsoPx) return null;
    return [h[0], h[1], torso];
  }

  /// Did the body move purposefully between two frames?
  /// Everything is measured relative to torso length (scale-independent) and
  /// limbs are measured relative to the hips, so slow sway, breathing, camera
  /// distance and small landmark jitter do not count.
  bool _frameShowsMotion(Pose prev, Pose cur) {
    final pb = _bodyFrame(prev);
    final cb = _bodyFrame(cur);
    if (pb == null || cb == null) return false;
    final torso = cb[2];

    // Whole body going up/down (squat, jump)
    if ((cb[1] - pb[1]).abs() / torso > _kHipStep) return true;

    // Any reliably tracked limb joint moving relative to the hips
    for (final type in _kTrackedLimbs) {
      final p = _reliable(prev, type);
      final c = _reliable(cur, type);
      if (p == null || c == null) continue;
      final dx = (c.x - cb[0]) - (p.x - pb[0]);
      final dy = (c.y - cb[1]) - (p.y - pb[1]);
      if (sqrt(dx * dx + dy * dy) / torso > _kLimbStep) return true;
    }
    return false;
  }

  /// Adds this frame's motion flag and opens/closes the gate (with hysteresis).
  void _updateMotionGate() {
    final frames = _poseService.landmarkBuffer.toList();
    if (frames.length <= _kMotionLagFrames) return;

    final curPoses = frames.last;
    final prevPoses = frames[frames.length - 1 - _kMotionLagFrames];

    bool active = false;
    if (curPoses.isNotEmpty && prevPoses.isNotEmpty) {
      active = _frameShowsMotion(prevPoses.first, curPoses.first);
    }

    _motionFlags.add(active);
    if (_motionFlags.length > _kMotionWindow) _motionFlags.removeAt(0);

    if (_motionFlags.length < _kMotionMinObservations) {
      _motionGateOpen = false;
      return;
    }

    final ratio = _motionFlags.where((f) => f).length / _motionFlags.length;
    if (_motionGateOpen) {
      if (ratio < _kMotionCloseRatio) _motionGateOpen = false;
    } else if (ratio >= _kMotionOpenRatio) {
      _motionGateOpen = true;
    }
  }

  /// True if most frames in the buffer show the body lying flat (push-up / plank).
  bool _isSustainedHorizontal(List<List<Pose>> frames) {
    int evaluable = 0;
    int horizontal = 0;

    for (final poses in frames) {
      if (poses.isEmpty) continue;
      final pose = poses.first;
      final s = _mid(pose, PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder);
      final h = _mid(pose, PoseLandmarkType.leftHip, PoseLandmarkType.rightHip);
      final a = _mid(pose, PoseLandmarkType.leftAnkle, PoseLandmarkType.rightAnkle);
      if (s == null || h == null || a == null) continue;

      evaluable++;
      final torsoHorizontal = (h[1] - s[1]).abs() < (h[0] - s[0]).abs() * 1.2;
      final bodyHorizontal = (a[1] - s[1]).abs() < (a[0] - s[0]).abs() * 1.2;
      if (torsoHorizontal && bodyHorizontal) horizontal++;
    }

    return evaluable >= _kHorizontalMinFrames && horizontal / evaluable >= _kHorizontalRatio;
  }

  /// Single question every classifier path asks before trusting a result.
  bool _hasIntentionalMotion() {
    if (_motionGateOpen) return true;
    return _isSustainedHorizontal(_poseService.landmarkBuffer.toList());
  }

  /// Should we start collecting frames for the AI model?
  /// Lying flat (push-up / plank), OR the motion gate is open AND at least one
  /// joint angle is genuinely changing. Two independent signals must agree.
  bool _isAthleteMoving() {
    final frames = _poseService.landmarkBuffer.toList();
    if (_isSustainedHorizontal(frames)) return true;
    return _motionGateOpen && _hasJointMotion(frames);
  }

  /// True if any major joint angle changes by more than _kQuickRom degrees.
  bool _hasJointMotion(List<List<Pose>> frames) {
    final stats = List.generate(8, (_) => _AngleStat());

    for (final poses in frames) {
      if (poses.isEmpty) continue;
      final p = poses.first;
      stats[0].add(_safeAngle(p, PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee, PoseLandmarkType.leftAnkle, minLikelihood: _kMinLegLikelihood));
      stats[1].add(_safeAngle(p, PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle, minLikelihood: _kMinLegLikelihood));
      stats[2].add(_safeAngle(p, PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow, PoseLandmarkType.leftWrist));
      stats[3].add(_safeAngle(p, PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow, PoseLandmarkType.rightWrist));
      stats[4].add(_safeAngle(p, PoseLandmarkType.leftShoulder, PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee, minLikelihood: _kMinLegLikelihood));
      stats[5].add(_safeAngle(p, PoseLandmarkType.rightShoulder, PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee, minLikelihood: _kMinLegLikelihood));
      stats[6].add(_safeAngle(p, PoseLandmarkType.leftHip, PoseLandmarkType.leftShoulder, PoseLandmarkType.leftWrist));
      stats[7].add(_safeAngle(p, PoseLandmarkType.rightHip, PoseLandmarkType.rightShoulder, PoseLandmarkType.rightWrist));
    }

    for (final s in stats) {
      s.finish();
      if (s.rom > _kQuickRom) return true;
    }
    return false;
  }

  /// After a failed classification, slide the buffer forward so the next
  /// attempt sees fresh movement instead of instantly re-sending the same
  /// window (which would hammer the server).
  void _slideBufferAfterMiss() {
    for (int i = 0; i < _kRetrySlideFrames && _poseService.landmarkBuffer.length > 20; i++) {
      _poseService.landmarkBuffer.removeFirst();
    }
  }

  // ═════════════════════════════════════════════════════════════════════════
  //  LOCAL KINEMATIC CLASSIFIER (same rules as before, now gated)
  // ═════════════════════════════════════════════════════════════════════════

  double _pearsonCorr(List<double> a, List<double> b) {
    final int n = min(a.length, b.length);
    if (n < 15) return 0.0;
    double meanA = 0.0, meanB = 0.0;
    for (int i = 0; i < n; i++) {
      meanA += a[i];
      meanB += b[i];
    }
    meanA /= n;
    meanB /= n;
    double cov = 0.0, varA = 0.0, varB = 0.0;
    for (int i = 0; i < n; i++) {
      final da = a[i] - meanA;
      final db = b[i] - meanB;
      cov += da * db;
      varA += da * da;
      varB += db * db;
    }
    if (varA < 1e-8 || varB < 1e-8) return 0.0;
    return cov / sqrt(varA * varB);
  }

  double _percentile(List<double> vals, double q) {
    if (vals.isEmpty) return -1.0;
    final sorted = List<double>.from(vals)..sort();
    final idx = ((sorted.length - 1) * q).clamp(0.0, (sorted.length - 1).toDouble()).round();
    return sorted[idx];
  }

  String _runLocalHeuristics() {
    final frames = _poseService.landmarkBuffer.toList();
    if (frames.isEmpty) return "Unknown";

    int validAthleteFrames = 0;
    for (var poses in frames) {
      if (poses.isNotEmpty && isPersonInFrame(poses.first)) {
        validAthleteFrames++;
      }
    }
    if (validAthleteFrames < 20) return "Unknown";

    final leftKnee = _AngleStat();
    final rightKnee = _AngleStat();
    final leftElbow = _AngleStat();
    final rightElbow = _AngleStat();
    final leftHip = _AngleStat();
    final rightHip = _AngleStat();
    final leftArmRaise = _AngleStat();
    final rightArmRaise = _AngleStat();

    final List<double> liftL = [];
    final List<double> liftR = [];
    int wristsUpFrames = 0;
    int nonEmptyFrames = 0;

    for (var poses in frames) {
      if (poses.isEmpty) continue;
      nonEmptyFrames++;
      final pose = poses.first;

      leftKnee.add(_safeAngle(pose, PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee, PoseLandmarkType.leftAnkle, minLikelihood: _kMinLegLikelihood));
      rightKnee.add(_safeAngle(pose, PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle, minLikelihood: _kMinLegLikelihood));
      leftElbow.add(_safeAngle(pose, PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow, PoseLandmarkType.leftWrist));
      rightElbow.add(_safeAngle(pose, PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow, PoseLandmarkType.rightWrist));
      leftHip.add(_safeAngle(pose, PoseLandmarkType.leftShoulder, PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee, minLikelihood: _kMinLegLikelihood));
      rightHip.add(_safeAngle(pose, PoseLandmarkType.rightShoulder, PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee, minLikelihood: _kMinLegLikelihood));
      leftArmRaise.add(_safeAngle(pose, PoseLandmarkType.leftHip, PoseLandmarkType.leftShoulder, PoseLandmarkType.leftWrist));
      rightArmRaise.add(_safeAngle(pose, PoseLandmarkType.rightHip, PoseLandmarkType.rightShoulder, PoseLandmarkType.rightWrist));

      final ls = _reliable(pose, PoseLandmarkType.leftShoulder);
      final rs = _reliable(pose, PoseLandmarkType.rightShoulder);
      final lh = _reliable(pose, PoseLandmarkType.leftHip, _kMinLegLikelihood);
      final rh = _reliable(pose, PoseLandmarkType.rightHip, _kMinLegLikelihood);
      final lk = _reliable(pose, PoseLandmarkType.leftKnee, _kMinLegLikelihood);
      final rk = _reliable(pose, PoseLandmarkType.rightKnee, _kMinLegLikelihood);
      final lw = _reliable(pose, PoseLandmarkType.leftWrist);
      final rw = _reliable(pose, PoseLandmarkType.rightWrist);

      if ((lw != null && ls != null && lw.y < ls.y) || (rw != null && rs != null && rw.y < rs.y)) {
        wristsUpFrames++;
      }

      if (ls != null && rs != null && lh != null && rh != null && lk != null && rk != null) {
        final double torsoY = (((lh.y + rh.y) / 2.0) - ((ls.y + rs.y) / 2.0)).abs() + 1e-6;
        liftL.add((lh.y - lk.y) / torsoY);
        liftR.add((rh.y - rk.y) / torsoY);
      }
    }

    for (final s in [leftKnee, rightKnee, leftElbow, rightElbow, leftHip, rightHip, leftArmRaise, rightArmRaise]) {
      s.finish();
    }

    final bool isHorizontal = _isSustainedHorizontal(frames);

    final double leftKneeRom = leftKnee.rom;
    final double rightKneeRom = rightKnee.rom;
    final double leftElbowRom = leftElbow.rom;
    final double rightElbowRom = rightElbow.rom;
    final double leftHipRom = leftHip.rom;
    final double rightHipRom = rightHip.rom;
    final double leftArmRaiseRom = leftArmRaise.rom;
    final double rightArmRaiseRom = rightArmRaise.rom;

    // Intentional motion guard: joint ROM alone is NOT enough any more.
    // A standing person must also pass the sustained-motion gate; only a
    // sustained horizontal body (push-up / plank) may skip it.
    bool romMoving = (leftKneeRom > 25 || rightKneeRom > 25 || leftElbowRom > 25 || rightElbowRom > 25 || leftArmRaiseRom > 20 || rightArmRaiseRom > 20 || leftHipRom > 20 || rightHipRom > 20);
    bool isMoving = isHorizontal || (_motionGateOpen && romMoving);
    if (!isMoving) return "Unknown";

    // 1. Horizontal Body: Push-Up or Plank
    if (isHorizontal) {
      if (leftElbowRom > 30 || rightElbowRom > 30) return "Push-Up";
      return "Plank";
    }

    // 2. Jumping Jack: True overhead arm elevation (prevents low squat-balance swings from hijacking)
    final double wristsUpRatio = nonEmptyFrames > 0 ? wristsUpFrames / nonEmptyFrames : 0.0;
    if (wristsUpRatio >= 0.08 && ((leftArmRaise.high > 82 && leftArmRaiseRom > 25) || (rightArmRaise.high > 82 && rightArmRaiseRom > 25))) {
      return "Jumping Jack";
    }

    // 3. Alternating High Knees: Opposite-phase knee lifts above resting stance before Squat/Bicep Curl
    final double kneeCorr = _pearsonCorr(liftL, liftR);
    final double peakMinLift = min(_percentile(liftL, 0.95), _percentile(liftR, 0.95));
    if (kneeCorr < -0.15 && peakMinLift > -0.25 && leftHip.low < 115 && rightHip.low < 115 && (leftHipRom > 20 || rightHipRom > 20)) {
      return "High Knees";
    }

    // 4. Squat / Lunge: Deep knee & hip flexion checked before Bicep Curl so arm balance doesn't hijack squats
    if ((leftKneeRom > 38 || rightKneeRom > 38) && (leftKnee.low < 130 || rightKnee.low < 130) && (leftHip.low < 135 || rightHip.low < 135)) {
      final bool bothKneesVisible = leftKnee.valid && rightKnee.valid;
      if (bothKneesVisible && (leftKnee.low - rightKnee.low).abs() >= 30) {
        return "Lunge";
      }
      return "Squat";
    }

    // 5. Bicep Curl: Significant elbow flexion with upright posture
    if (leftElbowRom > 30 || rightElbowRom > 30) {
      return "Bicep Curl";
    }

    // 6. Fallback High Knees (when one leg is partially occluded)
    if ((leftHip.low < 115 && leftHipRom > 20) || (rightHip.low < 115 && rightHipRom > 20)) {
      return "High Knees";
    }

    return "Unknown";
  }

  void _triggerClassification(String heuristicFallback, Size imageSize) async {
    final landmarks = collectLandmarks(imageSize);
    await sendToAPI(landmarks, heuristicFallback, imageSize);
  }

  Future<void> sendToAPI(List<List<List<double>>> landmarks, String heuristicFallback, [Size? imageSize]) async {
    final int epoch = _detectionEpoch;
    try {
      final Map<String, dynamic> payload = {
        'landmarks': landmarks,
        'fps': 30,
      };
      if (imageSize != null && imageSize.width >= 64 && imageSize.height >= 64) {
        payload['width'] = imageSize.width.toInt();
        payload['height'] = imageSize.height.toInt();
      }
      final response = await http.post(
        Uri.parse(apiUrl),
        headers: {
          'Content-Type': 'application/json',
          'ngrok-skip-browser-warning': 'true',
        },
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 5));

      // Stale reply: a reset / manual exercise lock happened while waiting.
      if (epoch != _detectionEpoch) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        double score = (data['confidence'] ?? 0).toDouble();
        String exercise = data['exercise'] ?? '';

        double margin = 0.0;
        final probs = data['probabilities'];
        if (probs is Map && probs.length >= 2) {
          final sortedProbs = probs.values.map((v) => (v as num).toDouble()).toList()
            ..sort((a, b) => b.compareTo(a));
          margin = sortedProbs[0] - sortedProbs[1];
        }

        final bool validLabel = exercise != "Unknown" &&
            exercise != "Waiting for Athlete..." &&
            exercise != "Waiting for Movement..." &&
            exercise != "Get into Position..." &&
            exercise != "out_of_frame";
        final bool confidentEnough = score >= _kApiMinConfidence ||
            (score >= _kApiMarginMinConfidence && margin >= 0.08);

        // The AI model has no "standing still" class, so it will always name
        // *some* exercise. Only trust it if the athlete is really moving.
        if (confidentEnough && validLabel && _hasIntentionalMotion()) {
          confirmedExercise = exercise;
          confidence = score;
          isApiOffline = false;
          _firstRepDetected = true;
          currentStatus = "Active: $exercise";
        } else {
          // If confidence is low, fall back to local kinematics verification
          // (itself gated: returns "Unknown" when the person is not moving)
          final localGuess = _runLocalHeuristics();
          if (localGuess != "Unknown") {
            confirmedExercise = localGuess;
            confidence = 0.85;
            isApiOffline = false;
            _firstRepDetected = true;
            currentStatus = "Active: $localGuess";
          } else {
            currentStatus = "Ready — Continue Movement";
            _slideBufferAfterMiss();
          }
        }
      } else {
        // HTTP error from server: fall back to local kinematics
        _fallbackToLocalHeuristics();
      }
    } catch (e) {
      if (epoch != _detectionEpoch) return;
      // Server offline/unreachable: emergency offline shield
      _fallbackToLocalHeuristics(isOffline: true);
    } finally {
      // Only release the flag if no reset started a newer session meanwhile.
      if (epoch == _detectionEpoch) _isClassifying = false;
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
      _slideBufferAfterMiss();
    }
  }

  void pingAPI() {
    try {
      http.get(Uri.parse(apiUrl.replaceAll('/classify', '/health')), headers: {'ngrok-skip-browser-warning': 'true'}).timeout(const Duration(seconds: 5)).catchError((_) => http.Response('', 500));
    } catch (e) {
      // Silent fire-and-forget health ping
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
