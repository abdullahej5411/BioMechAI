// ignore_for_file: unnecessary_non_null_assertion
import '../services/voice_coaching_service.dart';
import '../services/server_config.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/workout_provider.dart';
import '../services/pose_detection_service.dart';
import '../services/exercise_recognition_service.dart';
import '../services/form_validation_service.dart';
import '../models/exercise_block.dart';
import '../models/rep_record.dart';
import '../utils/app_theme.dart';
import '../widgets/skeleton_painter.dart';
import '../widgets/form_score_ring.dart';
import '../widgets/stat_chip.dart';
import '../widgets/weight_input_sheet.dart';
import '../services/websocket_stream_service.dart';
import 'session_detail_screen.dart';

class WorkoutScreen extends StatefulWidget {
  const WorkoutScreen({Key? key}) : super(key: key);

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> {
  CameraController? _cameraController;
  final PoseDetectionService _poseService = PoseDetectionService();
  late final ExerciseRecognitionService _recognitionService;
  // ignore: unused_field
  late final FormValidationService _validationService;
  final RepCounterService _repCounter = RepCounterService();
  final WebSocketStreamService _wsService = WebSocketStreamService();

  final ValueNotifier<List<Pose>> _posesNotifier = ValueNotifier<List<Pose>>([]);
  SkeletonMode _skeletonMode = SkeletonMode.detecting;

  bool _isDetectingNewExercise = true;
  double _currentWeight = 0.0;
  String _feedback = "Perform your first rep to begin...";

  ExerciseBlock? _currentExerciseBlock;

  bool _isFrontCamera = true;
  bool _isSwitchingCamera = false;
  final VoiceCoachingService _voiceCoaching = VoiceCoachingService();

  // Smart Out-of-Frame & Intelligent Resume State
  String? _lastExerciseName;
  int _savedReps = 0;
  int _savedValidReps = 0;
  double _savedAvgScore = 100.0;
  DateTime? _outOfFrameStart;
  bool _isOutOfFramePaused = false;
  int _outOfFrameStreak = 0;
  double _lastPrimaryAngle = 180.0;
  DateTime? _lastOutOfFrameCueTime;
  // FIX: Manual selection lock — prevents auto-detection from overriding user's explicit choice
  bool _manuallySelected = false;

  // Plank-Specific Dynamic Hold Timer State
  int _plankHoldSeconds = 0;
  double _plankHoldAccSeconds = 0.0;
  double _plankAccumulatedScore = 0.0;
  double _plankAccumulatedTime = 0.0;
  DateTime? _lastPlankFrameTime;
  bool _isPlankGoodPosition = false;
  int _savedPlankHoldSeconds = 0;
  int _lastAnnouncedPlankMilestone = 0;
  String? _localFormError;

  String _formatPlankTime(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    if (m > 0) {
      return "${m}m ${s}s";
    }
    return "${s}s";
  }

  @override
  void initState() {
    super.initState();
    _recognitionService = ExerciseRecognitionService(_poseService);
    
    final auth = Provider.of<AuthProvider>(context, listen: false);
    _validationService = FormValidationService(_poseService, auth.currentUser?.heightCm ?? 175.0);

    _initCamera();
    _wsService.connect(host: ServerConfig.host, port: ServerConfig.port);
    _voiceCoaching.init();
    _wsService.telemetryNotifier.addListener(_handleVoiceCue);
    
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showWeightSheet();
    });
  }

  void _showWeightSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => WeightInputSheet(
        onSubmit: (weight) async {
          setState(() {
            _currentWeight = weight;
          });
          final provider = Provider.of<WorkoutProvider>(context, listen: false);
          if (!provider.isSessionActive) {
            provider.startSession();
            if (!_cameraController!.value.isStreamingImages) {
              final cameras = await availableCameras();
              final targetDirection = _isFrontCamera ? CameraLensDirection.front : CameraLensDirection.back;
              final camera = cameras.firstWhere((c) => c.lensDirection == targetDirection, orElse: () => cameras.first);
              _cameraController!.startImageStream((image) => _handleCameraImage(image, camera));
            }
          }
        },
      ),
    );
  }

  bool _isProcessingFrame = false;

  Future<void> _handleCameraImage(CameraImage image, CameraDescription camera) async {
    if (_isProcessingFrame) return; // Drop frame if previous ML inference is in flight
    _isProcessingFrame = true;
    try {
      final poses = await _poseService.processFrame(image, camera);
      if (poses.isNotEmpty) {
        final Size imageSize = (camera.sensorOrientation == 90 || camera.sensorOrientation == 270)
            ? Size(image.height.toDouble(), image.width.toDouble())
            : Size(image.width.toDouble(), image.height.toDouble());
            
        final bool isInFrame = _recognitionService.isPersonInFrame(poses.first);
        if (isInFrame) {
          _outOfFrameStreak = 0;
        } else {
          _outOfFrameStreak++;
          _handleOutOfFrameTracking();
        }

        final String activeEx = _recognitionService.confirmedExercise ?? (_currentExerciseBlock?.exerciseName ?? 'Detecting');
        _wsService.sendPoseLandmarks(
          poses.first, 
          imageSize, 
          exercise: activeEx,
          reps: activeEx == "Plank" ? _plankHoldSeconds : _repCounter.totalReps,
        );
        _processPoses(poses.first, imageSize, isInFrame);
        _posesNotifier.value = poses;
      } else {
        _outOfFrameStreak++;
        _handleOutOfFrameTracking();
        if (_posesNotifier.value.isNotEmpty) {
          _posesNotifier.value = const [];
        }
      }
    } finally {
      _isProcessingFrame = false;
    }
  }

  void _handleOutOfFrameTracking() {
    if (_outOfFrameStreak >= 15) { // ~0.5s of consecutive missing landmarks
      final now = DateTime.now();

      // Check for rest break timeout (>= 25 seconds)
      if (_isOutOfFramePaused && _outOfFrameStart != null) {
        if (now.difference(_outOfFrameStart!).inSeconds >= 25) {
          if (_currentExerciseBlock != null && (_savedReps > 0 || _savedPlankHoldSeconds > 0)) {
            _updateCurrentExerciseBlock();
            Provider.of<WorkoutProvider>(context, listen: false).addExerciseBlock(_currentExerciseBlock!);
          }
          _currentExerciseBlock = null;
          _lastExerciseName = null;
          _savedReps = 0;
          _savedValidReps = 0;
          _savedAvgScore = 100.0;
          _savedPlankHoldSeconds = 0;
          _plankHoldSeconds = 0;
          _plankHoldAccSeconds = 0.0;
          _lastPlankFrameTime = null;
          _isPlankGoodPosition = false;
          _isOutOfFramePaused = false;
          _recognitionService.reset();
          if (mounted) {
            setState(() {
              _isDetectingNewExercise = true;
              _skeletonMode = SkeletonMode.detecting;
              _feedback = "Rest break finished. Ready for next set...";
            });
          }
          return;
        }
      }

      if (!_isOutOfFramePaused && _recognitionService.confirmedExercise != null) {
        _isOutOfFramePaused = true;
        _outOfFrameStart = now;
        _lastExerciseName = _recognitionService.confirmedExercise;
        _savedReps = _repCounter.totalReps;
        _savedValidReps = _repCounter.validReps;
        _savedAvgScore = _repCounter.avgScore;
        _savedPlankHoldSeconds = _plankHoldSeconds;

        // FIX: If the athlete MANUALLY selected an exercise, do NOT wipe confirmedExercise.
        // Only call resetDetection (which clears confirmedExercise) for auto-detected exercises.
        if (_manuallySelected) {
          // Partial reset: clear buffers but KEEP confirmedExercise so re-entry snaps to resume
          _recognitionService.softReset();
        } else {
          // Auto-detected exercise: full reset so fresh detection runs on re-entry
          _recognitionService.resetDetection();
        }

        if (_lastOutOfFrameCueTime == null || now.difference(_lastOutOfFrameCueTime!).inSeconds >= 12) {
          _lastOutOfFrameCueTime = now;
          _voiceCoaching.processVoiceCue("Step back into frame");
        }

        if (mounted) {
          setState(() {
            // Manually locked: keep exercise label visible, skip the "Detecting..." spinner
            _isDetectingNewExercise = !_manuallySelected;
            _skeletonMode = SkeletonMode.detecting;
            _feedback = _manuallySelected
                ? "Step back — resuming ${_lastExerciseName ?? 'exercise'}..."
                : "Step back into frame to continue...";
          });
        }
      }
    }
  }

  Future<void> _initCamera() async {
    final cameras = await availableCameras();
    final targetDirection = _isFrontCamera ? CameraLensDirection.front : CameraLensDirection.back;
    final camera = cameras.firstWhere((c) => c.lensDirection == targetDirection, orElse: () => cameras.first);

    _cameraController = CameraController(
      camera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );

    await _cameraController!.initialize();
    if (!mounted) return;

    _cameraController!.startImageStream((image) => _handleCameraImage(image, camera));
  }

  Future<void> _switchCamera() async {
    if (_isSwitchingCamera || _cameraController == null) return;
    
    setState(() {
      _isSwitchingCamera = true;
    });

    if (_cameraController!.value.isStreamingImages) {
      await _cameraController!.stopImageStream();
    }
    
    await _cameraController!.dispose();
    _cameraController = null;

    setState(() {
      _isFrontCamera = !_isFrontCamera;
    });

    await _initCamera();

    setState(() {
      _isSwitchingCamera = false;
    });
  }

  void _processPoses(Pose pose, Size imageSize, bool isInFrame) {
    if (!isInFrame) return;

    if (_isDetectingNewExercise || _isOutOfFramePaused) {
      // FIX: If athlete manually selected an exercise and stepped out of frame,
      // skip the full detection pipeline and snap directly to resume the instant they re-enter.
      if (_manuallySelected && _isOutOfFramePaused && _lastExerciseName != null) {
        if (_lastExerciseName == "Plank") {
          _plankHoldSeconds = _savedPlankHoldSeconds;
          _plankHoldAccSeconds = _savedPlankHoldSeconds.toDouble();
          _lastPlankFrameTime = null;
          _isPlankGoodPosition = false;
        } else {
          _repCounter.totalReps = _savedReps;
          _repCounter.validReps = _savedValidReps;
          _repCounter.avgScore = _savedAvgScore;
        }
        _recognitionService.confirmedExercise = _lastExerciseName;
        _recognitionService.lockExercise();
        _isOutOfFramePaused = false;
        _isDetectingNewExercise = false;
        if (mounted) {
          setState(() {
            _skeletonMode = SkeletonMode.valid;
            _feedback = _lastExerciseName == "Plank"
                ? "Resuming Plank (Held ${_formatPlankTime(_plankHoldSeconds)})"
                : "Resuming ${_lastExerciseName!} (Rep $_savedReps)";
          });
        }
        _voiceCoaching.processVoiceCue("Resuming ${_lastExerciseName!}");
        return;
      }

      _recognitionService.detectFirstRep(pose, imageSize);
      
      if (_recognitionService.confirmedExercise != null) {
        final detected = _recognitionService.confirmedExercise!;

        if (_isOutOfFramePaused && _lastExerciseName != null && detected == _lastExerciseName) {
          // --- SMART RESUME: SAME EXERCISE CONTINUES ---
          if (detected == "Plank") {
            _plankHoldSeconds = _savedPlankHoldSeconds;
            _plankHoldAccSeconds = _savedPlankHoldSeconds.toDouble();
            _lastPlankFrameTime = null;
            _isPlankGoodPosition = false;
          } else {
            _repCounter.totalReps = _savedReps;
            _repCounter.validReps = _savedValidReps;
            _repCounter.avgScore = _savedAvgScore;
          }
          _isOutOfFramePaused = false;
          _isDetectingNewExercise = false;

          if (mounted) {
            setState(() {
              _skeletonMode = SkeletonMode.valid;
              _feedback = detected == "Plank"
                  ? "Resuming Plank (Held ${_formatPlankTime(_plankHoldSeconds)})"
                  : "Resuming $detected (Rep $_savedReps)";
            });
          }
          _voiceCoaching.processVoiceCue("Resuming $detected");
        } else {
          // --- NEW EXERCISE DETECTED: ARCHIVE OLD & START AT 0 ---
          if (_currentExerciseBlock != null && (_savedReps > 0 || _savedPlankHoldSeconds > 0)) {
            _updateCurrentExerciseBlock();
            Provider.of<WorkoutProvider>(context, listen: false).addExerciseBlock(_currentExerciseBlock!);
          }
          _isOutOfFramePaused = false;
          _startExercise(detected);
          _voiceCoaching.processVoiceCue("Starting $detected");
        }
      } else {
        // Still stabilizing or waiting for intentional movement
        final status = _recognitionService.currentStatus;
        if (_feedback != status && mounted) {
          setState(() {
            _feedback = status;
          });
        }
      }
    } else {
      if (_recognitionService.confirmedExercise != null) {
        final exerciseName = _recognitionService.confirmedExercise!;
        final telemetry = _wsService.currentTelemetry;

        // On-Device Kinematic Validation (Edge-Cloud Hybrid Fallback)
        final localValidation = _validationService.validate(pose, exerciseName);

        final bool isClean = telemetry != null 
            ? (!telemetry.hasWarning && telemetry.isTrackingValid) 
            : (exerciseName == "Plank" ? _isPlankGoodPosition : localValidation.isValid);
        final double currentScore = isClean ? (telemetry != null ? 95.0 : localValidation.score) : 50.0;

        // Skeleton Visual Color: Crimson Red (#F85149) on warning/invalid, Lime Green (#3FB950) on valid
        if (exerciseName == "Plank") {
          _skeletonMode = _isPlankGoodPosition ? SkeletonMode.valid : SkeletonMode.invalid;
        } else if (telemetry != null) {
          _skeletonMode = telemetry.hasWarning ? SkeletonMode.invalid : SkeletonMode.valid;
        } else {
          _skeletonMode = localValidation.isValid ? SkeletonMode.valid : SkeletonMode.invalid;
        }

        // Maintain local form error message & offline voice safety cues
        if (exerciseName == "Plank") {
          _localFormError = _isPlankGoodPosition ? null : "Form Break: Check hips & spine alignment";
        } else if (telemetry == null) {
          _localFormError = localValidation.isValid ? null : "Form Alert: ${localValidation.errors.first}";
          // Offline Edge Voice Coaching: Dispatch corrective cue
          if (!localValidation.isValid && localValidation.errors.isNotEmpty) {
            _voiceCoaching.processVoiceCue(localValidation.errors.first);
          }
        } else {
          _localFormError = null;
        }

        double? primaryAngle = _getPrimaryAngle(pose, exerciseName);
        bool repCompleted = false;

        if (primaryAngle != null) {
          _lastPrimaryAngle = primaryAngle;
        }

        if (exerciseName == "Plank") {
          // Module 4 & 5: Isometric Hold Timing Engine (Strict Posture Gating)
          // Neutral spine alignment standard: shoulder-hip-ankle between 150° and 195°
          final bool isAngleAligned = primaryAngle != null && primaryAngle >= 150.0 && primaryAngle <= 195.0;
          final bool isTelemetryClean = telemetry != null ? (!telemetry.hasWarning && telemetry.isTrackingValid) : true;
          final bool isGoodPosition = isInFrame && isAngleAligned && isTelemetryClean;

          if (isGoodPosition != _isPlankGoodPosition && mounted) {
            setState(() {
              _isPlankGoodPosition = isGoodPosition;
            });

          // Voice corrective cue on posture break
          if (!isGoodPosition && isInFrame) {
            final String plankCue = (primaryAngle != null && primaryAngle < 150.0)
                ? "Raise your hips, keep your body straight!"
                : (primaryAngle != null && primaryAngle > 195.0
                    ? "Lower your hips into a straight line!"
                    : "Raise your hips, keep your body straight!");
            _voiceCoaching.processVoiceCue(plankCue);
          }
          } else {
            _isPlankGoodPosition = isGoodPosition;
          }

          final now = DateTime.now();
          if (_lastPlankFrameTime != null) {
            final double deltaSec = now.difference(_lastPlankFrameTime!).inMilliseconds / 1000.0;
            // Guard against delta spikes (e.g. initial frame or pause)
            if (deltaSec > 0 && deltaSec < 0.5) {
              final double frameScore = isGoodPosition ? 95.0 : 50.0;
              _plankAccumulatedScore += frameScore * deltaSec;
              _plankAccumulatedTime += deltaSec;

              if (isGoodPosition) {
                _plankHoldAccSeconds += deltaSec;
                final newSec = _plankHoldAccSeconds.floor();
                if (newSec != _plankHoldSeconds) {
                  if (mounted) {
                    setState(() {
                      _plankHoldSeconds = newSec;
                    });
                  } else {
                    _plankHoldSeconds = newSec;
                  }
                  _savedPlankHoldSeconds = _plankHoldSeconds;
                  _updateCurrentExerciseBlock();

                  // Voice milestone encouragement (every 10s up to 30s, then every 15s)
                  if (_plankHoldSeconds > 0 &&
                      _plankHoldSeconds != _lastAnnouncedPlankMilestone &&
                      (_plankHoldSeconds <= 30 ? (_plankHoldSeconds % 10 == 0) : (_plankHoldSeconds % 15 == 0))) {
                    _lastAnnouncedPlankMilestone = _plankHoldSeconds;
                    _voiceCoaching.processVoiceCue("$_plankHoldSeconds seconds held");
                  }
                }
              }
            }
          }
          _lastPlankFrameTime = now;
        } else {
          // Dynamic repetitive exercises (Squat, Push-Up, Bicep Curl, Lunge, High Knees, Jumping Jack)
          if (primaryAngle != null) {
            repCompleted = _repCounter.update(primaryAngle, isClean, currentScore, exerciseName);
          }
        }

        if (repCompleted && exerciseName != "Plank") {
          // Direct On-Device TTS Rep Announcement (Milestone Priority 2)
          _voiceCoaching.processVoiceCue("Rep ${_repCounter.totalReps}");

          final rep = RepRecord(
            repNumber: _repCounter.totalReps,
            exerciseName: exerciseName,
            formScore: currentScore,
            isValid: isClean,
            errorsDetected: (telemetry != null && telemetry.hasWarning) ? [telemetry.alertCode] : [],
            primaryAngle: primaryAngle ?? _lastPrimaryAngle,
            timestamp: DateTime.now(),
            weightUsed: _currentWeight,
          );
          Provider.of<WorkoutProvider>(context, listen: false).addRep(rep);
          _updateCurrentExerciseBlock();

          // Keep saved reps synchronized in case of sudden out-of-frame
          _savedReps = _repCounter.totalReps;
          _savedValidReps = _repCounter.validReps;
          _savedAvgScore = _repCounter.avgScore;
        }

        _recognitionService.detectExerciseChange(pose);
        if (_recognitionService.exerciseChangeDetected) {
          _endCurrentExercise();
        }
      }
    }
  }

  void _startExercise(String name, {bool manuallySelected = false}) {
    // FIX: Track whether this exercise was manually chosen so out-of-frame logic can respect the lock
    _manuallySelected = manuallySelected;
    setState(() {
      _isDetectingNewExercise = false;
      _isOutOfFramePaused = false;
      _skeletonMode = SkeletonMode.valid;
      _feedback = "Active: $name";
    });
    
    _repCounter.reset();
    _lastExerciseName = name;
    _savedReps = 0;
    _savedValidReps = 0;
    _savedAvgScore = 100.0;

    // Reset Plank hold state
    _plankHoldSeconds = 0;
    _plankHoldAccSeconds = 0.0;
    _plankAccumulatedScore = 0.0;
    _plankAccumulatedTime = 0.0;
    _lastPlankFrameTime = null;
    _isPlankGoodPosition = false;
    _savedPlankHoldSeconds = 0;
    _lastAnnouncedPlankMilestone = 0;
    _localFormError = null;
    
    _currentExerciseBlock = ExerciseBlock(
      exerciseName: name,
      muscleGroup: _getMuscleGroup(name),
      category: 'Strength',
      totalReps: 0,
      validReps: 0,
      avgFormScore: 100.0,
      weightUsed: _currentWeight,
      startTimestamp: DateTime.now(),
      endTimestamp: DateTime.now(),
    );
  }

  void _showExercisePickerSheet() {
    final exercises = [
      'Squat',
      'Push-Up',
      'Jumping Jack',
      'Lunge',
      'Bicep Curl',
      'Plank',
      'High Knees',
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.65,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Select Exercise Mode',
                      style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: AppTheme.muted, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(color: AppTheme.border, height: 1),
              Expanded(
                child: ListView(
                  physics: const BouncingScrollPhysics(),
                  children: [
                    // Prominent Auto-Detect via AI at the top
                    ListTile(
                      leading: const Icon(Icons.auto_awesome, color: AppTheme.blue),
                      title: const Text('Auto-Detect via AI', style: TextStyle(color: AppTheme.blue, fontWeight: FontWeight.bold)),
                      subtitle: const Text('Identifies exercise automatically from your movement', style: TextStyle(color: AppTheme.muted, fontSize: 11)),
                      trailing: _isDetectingNewExercise ? const Icon(Icons.check_circle, color: AppTheme.blue) : null,
                      onTap: () {
                        Navigator.pop(ctx);
                        if (_currentExerciseBlock != null && (_repCounter.totalReps > 0 || _plankHoldSeconds > 0)) {
                          _updateCurrentExerciseBlock();
                          Provider.of<WorkoutProvider>(context, listen: false).addExerciseBlock(_currentExerciseBlock!);
                        }
                        _currentExerciseBlock = null;
                        _lastExerciseName = null;
                        _savedReps = 0;
                        _savedValidReps = 0;
                        _isOutOfFramePaused = false;
                        _recognitionService.reset();
                        setState(() {
                          _isDetectingNewExercise = true;
                          _manuallySelected = false; // FIX: Release manual lock on explicit auto-detect
                          _skeletonMode = SkeletonMode.detecting;
                          _feedback = "Auto-Detect: Stand in position...";
                        });
                      },
                    ),
                    const Divider(color: AppTheme.border, height: 1),
                    ...exercises.map(
                      (ex) => ListTile(
                        leading: Icon(_getExerciseIcon(ex), color: AppTheme.muted),
                        title: Text(ex, style: const TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
                        trailing: (!_isDetectingNewExercise && _recognitionService.confirmedExercise == ex)
                            ? const Icon(Icons.check, color: AppTheme.green)
                            : null,
                        onTap: () {
                          Navigator.pop(ctx);
                          // FIX: Manual selection always wins — even if tapping the same exercise
                          // (user may be re-locking after a confused auto-detect)
                          if (_currentExerciseBlock != null && (_repCounter.totalReps > 0 || _plankHoldSeconds > 0) &&
                              _recognitionService.confirmedExercise != ex) {
                            _updateCurrentExerciseBlock();
                            Provider.of<WorkoutProvider>(context, listen: false).addExerciseBlock(_currentExerciseBlock!);
                          }
                          _recognitionService.confirmedExercise = ex;
                          // Lock so detectFirstRep() never overrides this manual selection
                          _recognitionService.lockExercise();
                          _startExercise(ex, manuallySelected: true);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _getExerciseIcon(String ex) {
    switch (ex) {
      case 'Squat':
      case 'Lunge':
        return Icons.fitness_center;
      case 'Push-Up':
      case 'Plank':
        return Icons.accessibility_new;
      case 'Bicep Curl':
        return Icons.sports_gymnastics;
      default:
        return Icons.directions_run;
    }
  }

  void _updateCurrentExerciseBlock() {
    if (_currentExerciseBlock != null) {
      if (_currentExerciseBlock!.exerciseName == "Plank") {
        _currentExerciseBlock!.totalReps = _plankHoldSeconds;
        _currentExerciseBlock!.validReps = _plankHoldSeconds;
        _currentExerciseBlock!.avgFormScore = _plankAccumulatedTime > 0
            ? (_plankAccumulatedScore / _plankAccumulatedTime).clamp(50.0, 100.0)
            : (_isPlankGoodPosition ? 95.0 : 70.0);
      } else {
        _currentExerciseBlock!.totalReps = _repCounter.totalReps;
        _currentExerciseBlock!.validReps = _repCounter.validReps;
        _currentExerciseBlock!.avgFormScore = _repCounter.avgScore;
      }
      _currentExerciseBlock!.endTimestamp = DateTime.now();
    }
  }

  void _endCurrentExercise() {
    if (_currentExerciseBlock != null && (_currentExerciseBlock!.totalReps > 0 || _plankHoldSeconds > 0 || _currentExerciseBlock!.exerciseName == "Plank")) {
      _updateCurrentExerciseBlock();
      Provider.of<WorkoutProvider>(context, listen: false).addExerciseBlock(_currentExerciseBlock!);
    }
    _currentExerciseBlock = null;
    _recognitionService.reset();
    
    if (mounted) {
      setState(() {
        _isDetectingNewExercise = true;
        _skeletonMode = SkeletonMode.detecting;
        _feedback = "New exercise? Starting detection...";
      });
      _showWeightSheet();
    }
  }

  Future<void> _endSession() async {
    final provider = Provider.of<WorkoutProvider>(context, listen: false);
    final auth = Provider.of<AuthProvider>(context, listen: false);

    if (_currentExerciseBlock != null &&
        (_currentExerciseBlock!.totalReps > 0 ||
            _plankHoldSeconds > 0 ||
            _repCounter.totalReps > 0 ||
            _savedReps > 0 ||
            _savedPlankHoldSeconds > 0 ||
            _currentExerciseBlock!.exerciseName == "Plank")) {
      _updateCurrentExerciseBlock();
      provider.addExerciseBlock(_currentExerciseBlock!);
    }
    _currentExerciseBlock = null;
    _recognitionService.reset();

    try {
      if (_cameraController != null && _cameraController!.value.isStreamingImages) {
        await _cameraController!.stopImageStream();
      }
    } catch (_) {}

    final List<ExerciseBlock> completedBlocks = List<ExerciseBlock>.from(provider.exerciseTimeline);

    final completedSession = await provider.endSession(auth.currentUser!.uid);

    if (mounted) {
      if (completedSession != null) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => SessionDetailScreen(
              session: completedSession,
              initialBlocks: completedBlocks,
            ),
          ),
        );
      } else {
        Navigator.pop(context);
      }
    }
  }

  double? _getPrimaryAngle(Pose pose, String exercise) {
    if (exercise == "Squat" || exercise == "Lunge") {
      final lAngle = _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.leftHip],
        pose.landmarks[PoseLandmarkType.leftKnee],
        pose.landmarks[PoseLandmarkType.leftAnkle]
      );
      final rAngle = _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.rightHip],
        pose.landmarks[PoseLandmarkType.rightKnee],
        pose.landmarks[PoseLandmarkType.rightAnkle]
      );
      if (lAngle != null && rAngle != null) return min(lAngle, rAngle);
      return lAngle ?? rAngle;
    } else if (exercise == "Push-Up" || exercise == "Bicep Curl") {
      final lElbow = _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.leftShoulder],
        pose.landmarks[PoseLandmarkType.leftElbow],
        pose.landmarks[PoseLandmarkType.leftWrist]
      );
      final rElbow = _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.rightShoulder],
        pose.landmarks[PoseLandmarkType.rightElbow],
        pose.landmarks[PoseLandmarkType.rightWrist]
      );
      if (lElbow != null && rElbow != null) return min(lElbow, rElbow);
      return lElbow ?? rElbow;
    } else if (exercise == "Jumping Jack") {
      final lArm = _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.leftHip],
        pose.landmarks[PoseLandmarkType.leftShoulder],
        pose.landmarks[PoseLandmarkType.leftWrist]
      );
      final rArm = _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.rightHip],
        pose.landmarks[PoseLandmarkType.rightShoulder],
        pose.landmarks[PoseLandmarkType.rightWrist]
      );
      if (lArm != null && rArm != null) return max(lArm, rArm);
      return lArm ?? rArm;
    } else if (exercise == "High Knees") {
      final lHip = _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.leftShoulder],
        pose.landmarks[PoseLandmarkType.leftHip],
        pose.landmarks[PoseLandmarkType.leftKnee]
      );
      final rHip = _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.rightShoulder],
        pose.landmarks[PoseLandmarkType.rightHip],
        pose.landmarks[PoseLandmarkType.rightKnee]
      );
      if (lHip != null && rHip != null) return min(lHip, rHip);
      return lHip ?? rHip;
    } else if (exercise == "Plank") {
      final lAlign = _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.leftShoulder],
        pose.landmarks[PoseLandmarkType.leftHip],
        pose.landmarks[PoseLandmarkType.leftAnkle]
      );
      final rAlign = _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.rightShoulder],
        pose.landmarks[PoseLandmarkType.rightHip],
        pose.landmarks[PoseLandmarkType.rightAnkle]
      );
      if (lAlign != null && rAlign != null) return min(lAlign, rAlign);
      return lAlign ?? rAlign;
    }
    return null;
  }

  String _getMuscleGroup(String name) {
    switch (name) {
      case 'Squat': 
      case 'Lunge': return 'Legs';
      case 'Push-Up': return 'Chest';
      case 'Bicep Curl': return 'Arms';
      case 'Plank': return 'Core';
      case 'Jumping Jack':
      case 'High Knees': return 'Cardio';
      default: return 'Full Body';
    }
  }

  void _handleVoiceCue() {
    final cue = _wsService.telemetryNotifier.value?.voiceCue;
    if (cue != null && cue.isNotEmpty) {
      // If server sends a Rep cue, ignore if local client already announced it
      if (cue.toLowerCase().startsWith("rep ")) {
        final parts = cue.split(" ");
        if (parts.length >= 2) {
          final repNum = int.tryParse(parts[1]);
          if (repNum != null && repNum <= _repCounter.totalReps) {
            return; // Already announced on-device in <50ms!
          }
        }
      }
      _voiceCoaching.processVoiceCue(cue);
    }
  }

  @override
  void dispose() {
    _wsService.telemetryNotifier.removeListener(_handleVoiceCue);
    _posesNotifier.dispose();
    _voiceCoaching.stop();
    _cameraController?.dispose();
    _poseService.dispose();
    _wsService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<WorkoutProvider>(context);

    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return const Scaffold(backgroundColor: AppTheme.bg, body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          
          LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              var scale = size.aspectRatio * _cameraController!.value.aspectRatio;
              if (scale < 1) scale = 1 / scale;
              return Transform.scale(
                scale: scale,
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1 / _cameraController!.value.aspectRatio,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CameraPreview(_cameraController!),
                        ValueListenableBuilder<List<Pose>>(
                          valueListenable: _posesNotifier,
                          builder: (context, poses, _) {
                            return ValueListenableBuilder<TelemetryPacket?>(
                              valueListenable: _wsService.telemetryNotifier,
                              builder: (context, telemetry, _) {
                                SkeletonMode mode = _skeletonMode;
                                if (telemetry != null) {
                                  if (_recognitionService.confirmedExercise == "Plank") {
                                    mode = _isPlankGoodPosition ? SkeletonMode.valid : SkeletonMode.invalid;
                                  } else {
                                    mode = telemetry.hasWarning ? SkeletonMode.invalid : SkeletonMode.valid;
                                  }
                                }
                                return CustomPaint(
                                  painter: SkeletonPainter(
                                    poses: poses,
                                    imageSize: Size(_cameraController!.value.previewSize!.height, _cameraController!.value.previewSize!.width),
                                    isFront: _isFrontCamera,
                                    mode: mode,
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),

          Positioned(
            top: 40,
            left: 12,
            right: 12,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                IconButton(
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(),
                  icon: const Icon(Icons.close, color: Colors.white, size: 26),
                  onPressed: () => Navigator.pop(context),
                ),
                GestureDetector(
                  onTap: _showExercisePickerSheet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppTheme.bg.withOpacity(0.85),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.blue.withOpacity(0.5)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 120),
                          child: ValueListenableBuilder<TelemetryPacket?>(
                            valueListenable: _wsService.telemetryNotifier,
                            builder: (context, telemetry, _) {
                              String label;
                              Color labelColor = AppTheme.text;
                              if (telemetry != null && !telemetry.isTrackingValid) {
                                label = "Step in Frame";
                                labelColor = AppTheme.yellow;
                              } else if (_isDetectingNewExercise) {
                                label = "Detecting...";
                              } else {
                                label = _recognitionService.confirmedExercise ?? "Detecting...";
                              }
                              return Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: labelColor, fontWeight: FontWeight.bold, fontSize: 13),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(Icons.arrow_drop_down, color: AppTheme.blue, size: 16),
                      ],
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      padding: const EdgeInsets.all(4),
                      constraints: const BoxConstraints(),
                      icon: const Icon(Icons.cameraswitch, color: Colors.white, size: 22),
                      onPressed: _switchCamera,
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () => ServerConfig.showServerConfigDialog(
                        context,
                        onUpdated: () => _wsService.connect(
                          host: ServerConfig.host,
                          port: ServerConfig.port,
                        ),
                      ),
                      child: ValueListenableBuilder<StreamStatus>(
                      valueListenable: _wsService.statusNotifier,
                      builder: (context, status, child) {
                        Color dotColor;
                        String statusText;
                        switch (status) {
                          case StreamStatus.connected:
                            dotColor = AppTheme.green;
                            final lat = _wsService.currentTelemetry?.latencyMs.toStringAsFixed(1) ?? '2.8';
                            statusText = '${lat}ms';
                            break;
                          case StreamStatus.connecting:
                            dotColor = _manuallySelected ? AppTheme.blue : AppTheme.yellow;
                            statusText = _manuallySelected ? 'Local' : 'Wait';
                            break;
                          case StreamStatus.reconnecting:
                            dotColor = _manuallySelected ? AppTheme.blue : AppTheme.yellow;
                            statusText = _manuallySelected ? 'Local' : 'Recon';
                            break;
                          case StreamStatus.disconnected:
                            dotColor = _manuallySelected ? AppTheme.blue : AppTheme.muted;
                            statusText = _manuallySelected ? 'Local' : 'Offline';
                            break;
                        }
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(width: 7, height: 7, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
                              const SizedBox(width: 4),
                              Text(statusText, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        );
                      },
                    ),
                    ),
                    const SizedBox(width: 6),
                    FormScoreRing(score: _repCounter.avgScore, size: 40),
                  ],
                ),
              ],
            ),
          ),


          // Day 2 Guard Alert Banner (Step Back / Valgus / Safe Alignment)
          Positioned(
            top: 96,
            left: 16,
            right: 16,
            child: ValueListenableBuilder<TelemetryPacket?>(
              valueListenable: _wsService.telemetryNotifier,
              builder: (context, telemetry, child) {
                if (telemetry == null) {
                  return ValueListenableBuilder<StreamStatus>(
                    valueListenable: _wsService.statusNotifier,
                    builder: (context, status, child) {
                      // In manual mode or while performing active exercise, suppress offline warning banner
                      if (_manuallySelected || !_isDetectingNewExercise) {
                        return const SizedBox.shrink();
                      }
                      if (status == StreamStatus.reconnecting || status == StreamStatus.disconnected) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppTheme.yellow.withOpacity(0.9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.info_outline, color: Colors.white, size: 18),
                              SizedBox(width: 8),
                              Text('Cloud Offline — Using Local AI Detection', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                            ],
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  );
                }

                final bool isWarning = telemetry.hasWarning;
                final bool isStepBack = telemetry.alertCode == 'FEET_OUT_OF_FRAME';
                final Color bannerBg = isStepBack 
                    ? Colors.amber.shade800.withOpacity(0.95)
                    : (isWarning ? AppTheme.red.withOpacity(0.92) : AppTheme.green.withOpacity(0.9));
                final IconData bannerIcon = isStepBack 
                    ? Icons.warning_amber_rounded 
                    : (isWarning ? Icons.error_outline : Icons.check_circle_outline);

                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: bannerBg,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(bannerIcon, color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          telemetry.alertMessage,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

          Positioned(
            top: 150,
            right: 16,
            child: Row(
              children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: AppTheme.red, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    '${(provider.elapsedSeconds ~/ 60).toString().padLeft(2, '0')}:${(provider.elapsedSeconds % 60).toString().padLeft(2, '0')}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),

          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              top: false,
              child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppTheme.bg.withOpacity(0.95),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder<StreamStatus>(
                    valueListenable: _wsService.statusNotifier,
                    builder: (context, status, _) {
                      return ValueListenableBuilder<TelemetryPacket?>(
                        valueListenable: _wsService.telemetryNotifier,
                        builder: (context, telemetry, child) {
                          final currentEx = _recognitionService.confirmedExercise ?? (_currentExerciseBlock?.exerciseName ?? '');
                          final bool isPlank = currentEx.toLowerCase().contains('plank');
                          final bool isSquatFamily = currentEx.toLowerCase().contains('squat') || currentEx.toLowerCase().contains('lunge');

                          final displayReps = (isSquatFamily && (telemetry?.repCount ?? 0) > 0)
                              ? telemetry!.repCount
                              : _repCounter.totalReps;

                          final displayStage = isSquatFamily 
                              ? (telemetry?.stage ?? 'TOP') 
                              : (_repCounter.totalReps > 0 ? 'ACTIVE' : 'READY');

                          final bool isAngleValid = telemetry != null &&
                              telemetry.isTrackingValid &&
                              telemetry.kneeFlexion != null &&
                              telemetry.kneeFlexion! >= 35.0;

                          final angleText = (isSquatFamily && isAngleValid)
                              ? "${telemetry!.kneeFlexion!.toStringAsFixed(0)}\u00B0"
                              : "${_lastPrimaryAngle.toStringAsFixed(0)}\u00B0";

                          final angleLabel = isPlank
                              ? 'Spine Alignment'
                              : (isSquatFamily
                                  ? 'Knee Angle'
                                  : (currentEx == 'Push-Up' || currentEx == 'Bicep Curl' ? 'Elbow Angle' : 'Joint Angle'));

                          final bool isDisconnected = status == StreamStatus.reconnecting ||
                              status == StreamStatus.disconnected;
                          
                          // When user is in manual mode or has confirmed/active exercise, backend disconnection is NOT an exercise warning
                          final bool shouldShowReconnectWarning = isDisconnected && _isDetectingNewExercise && !_manuallySelected;
                          final bool isWarning = shouldShowReconnectWarning || 
                              (_isOutOfFramePaused) || 
                              (isPlank ? !_isPlankGoodPosition : (telemetry?.hasWarning ?? (_localFormError != null)));
                          
                          String feedbackMsg;
                          if (shouldShowReconnectWarning) {
                            feedbackMsg = "Auto-Detect: Move naturally (or select exercise above)";
                          } else if (_isOutOfFramePaused || _isDetectingNewExercise) {
                            feedbackMsg = _feedback;
                          } else if (isPlank) {
                            feedbackMsg = _isPlankGoodPosition
                                ? "Good plank alignment • timer running (${_formatPlankTime(_plankHoldSeconds)})"
                                : (telemetry?.alertMessage ?? (_localFormError ?? "Form Break: Check hips & spine alignment"));
                          } else {
                            feedbackMsg = telemetry?.alertMessage ?? (_localFormError ?? _feedback);
                          }
                                  
                          final Color feedbackBg = isWarning ? AppTheme.red.withOpacity(0.2) : AppTheme.green.withOpacity(0.2);
                          final Color feedbackTextColor = isWarning ? AppTheme.red : AppTheme.green;

                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  if (isPlank) ...[
                                    Expanded(
                                      child: StatChip(
                                        label: 'Hold Time',
                                        value: _formatPlankTime(_plankHoldSeconds),
                                        icon: Icons.timer,
                                        color: _isPlankGoodPosition ? AppTheme.blue : AppTheme.yellow,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: StatChip(
                                        label: 'Status',
                                        value: _isPlankGoodPosition ? 'HOLDING' : 'PAUSED',
                                        icon: _isPlankGoodPosition ? Icons.timer_outlined : Icons.pause_circle_outline,
                                        color: _isPlankGoodPosition ? AppTheme.green : AppTheme.yellow,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: StatChip(
                                        label: angleLabel,
                                        value: angleText,
                                        icon: Icons.straighten,
                                        color: AppTheme.purple,
                                      ),
                                    ),
                                  ] else ...[
                                    Expanded(
                                      child: StatChip(
                                        label: 'Reps (Live)',
                                        value: '$displayReps',
                                        icon: Icons.check_circle,
                                        color: AppTheme.green,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: StatChip(
                                        label: 'Stage',
                                        value: displayStage,
                                        icon: Icons.timeline,
                                        color: AppTheme.blue,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: StatChip(
                                        label: angleLabel,
                                        value: angleText,
                                        icon: Icons.straighten,
                                        color: AppTheme.purple,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 16),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: feedbackBg,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  feedbackMsg,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: feedbackTextColor,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: provider.isUploading ? null : _endSession,
                      style: ElevatedButton.styleFrom(backgroundColor: AppTheme.red),
                      child: provider.isUploading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : const Text('End Session', style: TextStyle(color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ],
      ),
    );
  }
}