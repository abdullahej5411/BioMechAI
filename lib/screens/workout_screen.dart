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
import '../services/video_recording_service.dart';
import '../models/exercise_block.dart';
import '../models/rep_record.dart';
import '../utils/app_theme.dart';
import '../widgets/skeleton_painter.dart';
import '../widgets/form_score_ring.dart';
import '../widgets/stat_chip.dart';
import '../widgets/weight_input_sheet.dart';
import '../services/websocket_stream_service.dart';

class WorkoutScreen extends StatefulWidget {
  const WorkoutScreen({Key? key}) : super(key: key);

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> {
  CameraController? _cameraController;
  final PoseDetectionService _poseService = PoseDetectionService();
  late final ExerciseRecognitionService _recognitionService;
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
            
        _wsService.sendPoseLandmarks(poses.first, imageSize);
        _processPoses(poses.first, imageSize);
        _posesNotifier.value = poses;
      } else {
        if (_posesNotifier.value.isNotEmpty) {
          _posesNotifier.value = const [];
        }
      }
    } finally {
      _isProcessingFrame = false;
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

  void _processPoses(Pose pose, Size imageSize) {
    if (_isDetectingNewExercise) {
      _recognitionService.detectFirstRep(pose, imageSize);
      if (_recognitionService.confirmedExercise != null) {
        _startExercise(_recognitionService.confirmedExercise!);
      }
    } else {
      if (_recognitionService.confirmedExercise != null) {
        // Strict single source of truth: synchronize with backend telemetry
        final telemetry = _wsService.currentTelemetry;
        final bool isClean = telemetry != null ? (!telemetry.hasWarning && telemetry.isTrackingValid) : true;
        final double currentScore = isClean ? 95.0 : 50.0;

        if (telemetry != null) {
          _skeletonMode = telemetry.hasWarning ? SkeletonMode.invalid : SkeletonMode.valid;
        }

        double primaryAngle = _getPrimaryAngle(pose, _recognitionService.confirmedExercise!);
        bool repCompleted = _repCounter.update(primaryAngle, isClean, currentScore, _recognitionService.confirmedExercise!);

        if (_recognitionService.confirmedExercise == "Plank" && _currentExerciseBlock != null) {
           int secondsHeld = DateTime.now().difference(_currentExerciseBlock!.startTimestamp).inSeconds;
           if (secondsHeld > _repCounter.totalReps) {
              _repCounter.totalReps = secondsHeld;
              if (isClean) _repCounter.validReps = secondsHeld;
              _repCounter.avgScore = ((_repCounter.avgScore * (secondsHeld - 1)) + currentScore) / max(1, secondsHeld);
              _updateCurrentExerciseBlock();
           }
        }

        if (repCompleted) {
          final rep = RepRecord(
            repNumber: _repCounter.totalReps,
            exerciseName: _recognitionService.confirmedExercise!,
            formScore: currentScore,
            isValid: isClean,
            errorsDetected: (telemetry != null && telemetry.hasWarning) ? [telemetry.alertCode] : [],
            primaryAngle: primaryAngle,
            timestamp: DateTime.now(),
            weightUsed: _currentWeight,
          );
          Provider.of<WorkoutProvider>(context, listen: false).addRep(rep);
          _updateCurrentExerciseBlock();
        }

        _recognitionService.detectExerciseChange(pose);
        if (_recognitionService.exerciseChangeDetected) {
          _endCurrentExercise();
        }
      }
    }
  }

  void _startExercise(String name) {
    setState(() {
      _isDetectingNewExercise = false;
      _skeletonMode = SkeletonMode.valid;
      // Retired legacy feedback
    });
    
    _repCounter.reset();
    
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Select Exercise (or Auto-Detect)',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            const Divider(color: AppTheme.border, height: 1),
            ...exercises.map(
              (ex) => ListTile(
                title: Text(ex, style: const TextStyle(color: AppTheme.text, fontWeight: FontWeight.w600)),
                trailing: _recognitionService.confirmedExercise == ex
                    ? const Icon(Icons.check, color: AppTheme.blue)
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  _recognitionService.confirmedExercise = ex;
                  _startExercise(ex);
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.auto_awesome, color: AppTheme.blue),
              title: const Text('Auto-Detect via AI', style: TextStyle(color: AppTheme.blue, fontWeight: FontWeight.bold)),
              onTap: () {
                Navigator.pop(ctx);
                _endCurrentExercise();
              },
            ),
          ],
        ),
      ),
    );
  }

  void _updateCurrentExerciseBlock() {
    if (_currentExerciseBlock != null) {
      _currentExerciseBlock!.totalReps = _repCounter.totalReps;
      _currentExerciseBlock!.validReps = _repCounter.validReps;
      _currentExerciseBlock!.avgFormScore = _repCounter.avgScore;
      _currentExerciseBlock!.endTimestamp = DateTime.now();
    }
  }

  void _endCurrentExercise() {
    if (_currentExerciseBlock != null && (_currentExerciseBlock!.totalReps > 0 || _currentExerciseBlock!.exerciseName == "Plank")) {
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
    _endCurrentExercise();
    final provider = Provider.of<WorkoutProvider>(context, listen: false);
    final auth = Provider.of<AuthProvider>(context, listen: false);
    await provider.endSession(auth.currentUser!.uid);
    
    if (mounted) {
      Navigator.pop(context);
    }
  }

  double _getPrimaryAngle(Pose pose, String exercise) {
    if (exercise == "Squat" || exercise == "Lunge" || exercise == "High Knees") {
      return _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.leftHip],
        pose.landmarks[PoseLandmarkType.leftKnee],
        pose.landmarks[PoseLandmarkType.leftAnkle]
      ) ?? 180.0;
    } else if (exercise == "Push-Up" || exercise == "Bicep Curl") {
      return _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.leftShoulder],
        pose.landmarks[PoseLandmarkType.leftElbow],
        pose.landmarks[PoseLandmarkType.leftWrist]
      ) ?? 180.0;
    } else if (exercise == "Jumping Jack") {
      return _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.leftHip],
        pose.landmarks[PoseLandmarkType.leftShoulder],
        pose.landmarks[PoseLandmarkType.leftWrist]
      ) ?? 180.0;
    } else if (exercise == "Plank") {
      return _poseService.jointAngle(
        pose.landmarks[PoseLandmarkType.leftShoulder],
        pose.landmarks[PoseLandmarkType.leftHip],
        pose.landmarks[PoseLandmarkType.leftAnkle]
      ) ?? 180.0;
    }
    return 180.0;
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

  @override
  void _handleVoiceCue() {
    final cue = _wsService.telemetryNotifier.value?.voiceCue;
    if (cue != null && cue.isNotEmpty) {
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
                                  mode = telemetry.hasWarning ? SkeletonMode.invalid : SkeletonMode.valid;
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
                          constraints: const BoxConstraints(maxWidth: 110),
                          child: Text(
                            _isDetectingNewExercise ? "Detecting..." : "${_recognitionService.confirmedExercise}",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppTheme.text, fontWeight: FontWeight.bold, fontSize: 13),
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
                            dotColor = Colors.amber;
                            statusText = 'Wait';
                            break;
                          case StreamStatus.reconnecting:
                            dotColor = AppTheme.red;
                            statusText = 'Recon';
                            break;
                          case StreamStatus.disconnected:
                            dotColor = AppTheme.red;
                            statusText = 'Offline';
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
                      if (status == StreamStatus.reconnecting || status == StreamStatus.disconnected) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppTheme.red.withOpacity(0.9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.wifi_off, color: Colors.white, size: 18),
                              SizedBox(width: 8),
                              Text('Reconnecting to Backend Server...', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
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
                          final displayReps = telemetry?.repCount ?? _repCounter.validReps;
                          final displayStage = telemetry?.stage ?? 'TOP';
                          final bool isAngleValid = telemetry != null &&
                              telemetry.isTrackingValid &&
                              telemetry.kneeFlexion != null &&
                              telemetry.kneeFlexion! >= 35.0;
                          final kneeAngle = isAngleValid ? '${telemetry.kneeFlexion!.toStringAsFixed(0)}°' : '--';

                          final bool isDisconnected = status == StreamStatus.reconnecting ||
                              status == StreamStatus.disconnected;
                          final bool isWarning = isDisconnected || (telemetry?.hasWarning ?? false);
                          final String feedbackMsg = isDisconnected
                              ? "Reconnecting to Backend Server..."
                              : (telemetry?.alertMessage ?? "Form: Normal (Neutral)");
                          final Color feedbackBg = isWarning ? AppTheme.red.withOpacity(0.2) : AppTheme.green.withOpacity(0.2);
                          final Color feedbackTextColor = isWarning ? AppTheme.red : AppTheme.green;

                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: StatChip(label: 'Reps (Live)', value: '$displayReps', icon: Icons.check_circle, color: AppTheme.green)),
                                  const SizedBox(width: 8),
                                  Expanded(child: StatChip(label: 'Stage', value: displayStage, icon: Icons.timeline, color: AppTheme.blue)),
                                  const SizedBox(width: 8),
                                  Expanded(child: StatChip(label: 'Knee Angle', value: kneeAngle, icon: Icons.straighten, color: AppTheme.purple)),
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
        ],
      ),
    );
  }
}
