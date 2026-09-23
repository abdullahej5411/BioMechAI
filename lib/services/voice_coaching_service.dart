import 'dart:async';
import 'package:flutter_tts/flutter_tts.dart';

enum VoiceCuePriority {
  safety(1),
  milestone(2),
  recovery(3);

  final int level;
  const VoiceCuePriority(this.level);
}

class VoiceCoachingService {
  static final VoiceCoachingService _instance = VoiceCoachingService._internal();
  factory VoiceCoachingService() => _instance;
  VoiceCoachingService._internal();

  final FlutterTts _tts = FlutterTts();
  bool _isInitialized = false;
  bool _isSpeaking = false;
  VoiceCuePriority? _currentPriority;
  Timer? _watchdogTimer;

  // Client-side debounce safety net
  String? _lastSpokenCue;
  DateTime? _lastSpokenTime;
  final Duration _safetyCooldown = const Duration(milliseconds: 3500);
  final Duration _generalCooldown = const Duration(milliseconds: 1200);

  Future<void> init() async {
    if (_isInitialized) return;
    try {
      await _tts.setLanguage("en-US");
      await _tts.setSpeechRate(0.52); // Natural coaching cadence
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);

      _tts.setStartHandler(() {
        _isSpeaking = true;
      });

      _tts.setCompletionHandler(() {
        _onSpeechComplete();
      });

      _tts.setErrorHandler((msg) {
        _onSpeechComplete();
      });

      _isInitialized = true;
    } catch (e) {
      _isInitialized = false;
    }
  }

  void _onSpeechComplete() {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _isSpeaking = false;
    _currentPriority = null;
  }

  VoiceCuePriority _classifyPriority(String cue) {
    final lower = cue.toLowerCase();
    if (lower.contains("push your knees") ||
        lower.contains("step back") ||
        lower.contains("warn") ||
        lower.contains("tighten your core") ||
        lower.contains("lift your hips") ||
        lower.contains("tuck your elbows") ||
        lower.contains("pin your elbows") ||
        lower.contains("keep your back straight") ||
        lower.contains("stand tall") ||
        lower.contains("lower your hips") ||
        lower.contains("drive your knees") ||
        lower.contains("torso upright")) {
      return VoiceCuePriority.safety;
    } else if (lower.startsWith("rep") || lower.startsWith("starting") || lower.startsWith("resuming")) {
      return VoiceCuePriority.milestone;
    } else {
      return VoiceCuePriority.recovery;
    }
  }

  Future<void> speak(String text) async => processVoiceCue(text);

  Future<void> processVoiceCue(String? cueText) async {
    if (cueText == null || cueText.trim().isEmpty) return;
    if (!_isInitialized) await init();

    final now = DateTime.now();
    final priority = _classifyPriority(cueText);

    // Client-side debounce safety net
    if (_lastSpokenCue == cueText && _lastSpokenTime != null) {
      final cooldown = (priority == VoiceCuePriority.safety) ? _safetyCooldown : _generalCooldown;
      if (now.difference(_lastSpokenTime!) < cooldown) {
        return; // Suppress duplicate spam
      }
    }

    // Priority Preemption Hierarchy
    if (_isSpeaking && _currentPriority != null) {
      if (priority.level < _currentPriority!.level) {
        // High priority safety cue INTERRUPTS active lower priority speech!
        try {
          await _tts.stop();
        } catch (_) {}
        _onSpeechComplete();
      } else {
        // Allow newer rep milestone to update if previous rep is mostly spoken (>800ms)
        if (priority == VoiceCuePriority.milestone &&
            _currentPriority == VoiceCuePriority.milestone &&
            _lastSpokenTime != null &&
            now.difference(_lastSpokenTime!).inMilliseconds > 800) {
          try {
            await _tts.stop();
          } catch (_) {}
          _onSpeechComplete();
        } else {
          return; // Lower or equal priority cue is DROPPED while higher/equal is speaking
        }
      }
    }

    try {
      _isSpeaking = true;
      _currentPriority = priority;
      _lastSpokenCue = cueText;
      _lastSpokenTime = now;

      // Arm 3.0s watchdog timer: guarantees _isSpeaking never hangs on Android native TTS
      _watchdogTimer?.cancel();
      _watchdogTimer = Timer(const Duration(milliseconds: 3000), () {
        _onSpeechComplete();
      });

      await _tts.speak(cueText);
    } catch (e) {
      _onSpeechComplete();
    }
  }

  Future<void> stop() async {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    try {
      await _tts.stop();
    } catch (_) {}
    _isSpeaking = false;
    _currentPriority = null;
  }
}
