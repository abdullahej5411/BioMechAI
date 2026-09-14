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

  // Client-side debounce safety net per Step 3
  String? _lastSpokenCue;
  DateTime? _lastSpokenTime;
  final Duration _safetyCooldown = const Duration(milliseconds: 3500);
  final Duration _generalCooldown = const Duration(milliseconds: 1500);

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
        _isSpeaking = false;
        _currentPriority = null;
      });

      _tts.setErrorHandler((msg) {
        // Fail-safe: fail silently for audio only; visual HUD never affected
        _isSpeaking = false;
        _currentPriority = null;
      });

      _isInitialized = true;
    } catch (e) {
      _isInitialized = false;
    }
  }

  VoiceCuePriority _classifyPriority(String cue) {
    final lower = cue.toLowerCase();
    if (lower.contains("push your knees") || lower.contains("step back") || lower.contains("warn")) {
      return VoiceCuePriority.safety;
    } else if (lower.startsWith("rep")) {
      return VoiceCuePriority.milestone;
    } else {
      return VoiceCuePriority.recovery;
    }
  }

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
      } else {
        // Lower or equal priority cue is DROPPED while higher/equal is speaking
        return;
      }
    }

    try {
      _isSpeaking = true;
      _currentPriority = priority;
      _lastSpokenCue = cueText;
      _lastSpokenTime = now;
      await _tts.speak(cueText);
    } catch (e) {
      _isSpeaking = false;
      _currentPriority = null;
    }
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
    _isSpeaking = false;
    _currentPriority = null;
  }
}
