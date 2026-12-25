import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// On-Device Speech-To-Text & Lecture Recording Timer Service.
/// Uses native iPadOS SFSpeechRecognizer / Android SpeechRecognizer (0 KRW cloud STT cost)
/// and gracefully supports live lecture simulation on emulators without hardware microphones.
class AudioSttService {
  final SpeechToText _speech = SpeechToText();
  bool _sttInitialized = false;
  bool _isRecording = false;
  bool _isUsingLiveMic = false;
  int _elapsedMs = 0;
  Timer? _clockTimer;

  bool get isRecording => _isRecording;
  bool get isUsingLiveMic => _isUsingLiveMic;
  int get elapsedMs => _elapsedMs;

  Future<bool> initializeOnDeviceStt() async {
    if (_sttInitialized) return true;
    try {
      _sttInitialized = await _speech.initialize(
        debugLogging: false,
        onError: (_) {},
      );
    } catch (_) {
      _sttInitialized = false;
    }
    return _sttInitialized;
  }

  Future<void> startSession({
    required int initialElapsedMs,
    required void Function(int elapsedMs) onTick,
    required void Function(String recognizedChunk) onSpeechChunk,
  }) async {
    _elapsedMs = initialElapsedMs;
    _isRecording = true;
    _isUsingLiveMic = false;

    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _elapsedMs += 1000;
      onTick(_elapsedMs);
    });

    // Attempt real On-Device STT (non-fatal fallback on emulator/web without mic)
    try {
      final ready = await initializeOnDeviceStt();
      if (ready && !kIsWeb) {
        _isUsingLiveMic = true;
        await _speech.listen(
          listenOptions: SpeechListenOptions(
            localeId: 'ko_KR',
            onDevice: true,
            partialResults: false,
            listenMode: ListenMode.dictation,
          ),
          onResult: (result) {
            final text = result.recognizedWords.trim();
            if (result.finalResult && text.isNotEmpty) {
              onSpeechChunk(text);
            }
          },
        );
      }
    } catch (_) {
      _isUsingLiveMic = false;
    }
  }

  Future<void> stopSession() async {
    _isRecording = false;
    _isUsingLiveMic = false;
    _clockTimer?.cancel();
    _clockTimer = null;
    try {
      if (_speech.isListening) {
        await _speech.stop();
      }
    } catch (_) {}
  }

  void dispose() {
    _clockTimer?.cancel();
    try {
      _speech.cancel();
    } catch (_) {}
  }

  static String formatDuration(int ms) {
    final totalSec = (ms / 1000).floor();
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}
