import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hand_landmarker/hand_landmarker.dart';

import '../../../app.dart';
import '../../../core/config/app_config.dart';
import '../../../core/services/bisindo_api_service.dart';
import '../../../src/rust/api/bisindo_engine.dart';
import '../models/translation_models.dart';
import '../services/gesture_classifier.dart';
import '../widgets/avatar_player.dart';

class TranslatorScreen extends StatefulWidget {
  final AccessibilitySettings settings;
  final void Function({ThemeMode? mode, double? textScale, bool? highContrast}) onSettingsChanged;
  const TranslatorScreen({super.key, required this.settings, required this.onSettingsChanged});

  @override
  State<TranslatorScreen> createState() => _TranslatorScreenState();
}

class _TranslatorScreenState extends State<TranslatorScreen> with WidgetsBindingObserver {
  BisindoApiService _api = BisindoApiService();
  final FlutterTts _tts = FlutterTts();
  final TextEditingController _textController = TextEditingController();
  final TextEditingController _apiUrlController = TextEditingController();

  int _tab = 0;
  List<String> _glossBuffer = [];
  String _translatedText = '';
  String _expression = 'netral';
  TextToGlossResult? _avatarResult;
  bool _loading = false;
  String? _error;
  String? _info;
  bool _autoSpeak = true;

  // Camera / detection
  CameraController? _camera;
  List<CameraDescription> _cameras = const [];
  bool _cameraReady = false;
  bool _cameraStarting = false;
  bool _detecting = false;
  String _detectedGloss = '-';
  double _detectedConfidence = 0;
  Timer? _mockDetectTimer;
  bool _useMockDetector = AppConfig.demoDetectionMode;
  bool _mirrorPreview = true;

  // Real-time hand landmark detection (MediaPipe via hand_landmarker, on-device/free)
  HandLandmarkerPlugin? _handLandmarker;
  StreamSubscription<List<Hand>>? _landmarkSub;
  bool _mlReady = false;
  bool _processingFrame = false;
  DateTime _lastFrameTs = DateTime.fromMillisecondsSinceEpoch(0);
  String _detectorStatus = 'Belum aktif';

  // Avatar playback
  bool _playingAvatar = false;

  static const _glossOptions = <String>[
    'SAYA', 'KAMU', 'MAU', 'MINTA_TOLONG', 'DAFTAR', 'KULIAH', 'DIMANA', 'KAPAN',
    'TERIMA_KASIH', 'HALO', 'TIDAK', 'IYA', 'BAIK', 'BANTU', 'NAMA', 'APA'
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _apiUrlController.text = _api.baseUrl;
    _initTts();
    _initCameras();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _mockDetectTimer?.cancel();
    _landmarkSub?.cancel();
    _handLandmarker?.dispose();
    _camera?.dispose();
    _textController.dispose();
    _apiUrlController.dispose();
    _tts.stop();
    _api.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final cam = _camera;
    if (cam == null || !cam.value.isInitialized) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _stopCamera();
    } else if (state == AppLifecycleState.resumed && _tab == 0) {
      _initCameras();
    }
  }

  Future<void> _initTts() async {
    try {
      await _tts.setLanguage('id-ID');
      await _tts.setSpeechRate(0.48);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(false);
    } catch (_) {}
  }

  Future<void> _initCameras() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        setState(() => _info = 'Kamera tidak ditemukan. Gunakan input manual di bawah.');
        return;
      }
      await _startCamera(_pickCamera(_cameras));
      await _initHandLandmarker();
    } catch (e) {
      setState(() => _info = 'Izin kamera belum diberikan atau kamera tidak tersedia. Kamu tetap bisa pakai input manual.');
    }
  }

  Future<void> _initHandLandmarker() async {
    if (_handLandmarker != null || _mlReady) return;
    if (kIsWeb) {
      setState(() => _detectorStatus = 'Model ML hanya tersedia di Android (mode demo aktif).');
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.android) {
      setState(() => _detectorStatus = 'Model hand-landmarker tersedia di Android. Mode demo aktif di platform ini.');
      return;
    }
    try {
      final plugin = HandLandmarkerPlugin.create(
        numHands: 1,
        minHandDetectionConfidence: 0.6,
        delegate: HandLandmarkerDelegate.gpu,
      );
      _handLandmarker = plugin;
      _landmarkSub = plugin.landmarkStream.listen(_onLandmarks, onError: (e) {
        if (!mounted) return;
        setState(() => _detectorStatus = 'Detektor error: $e');
      });
      setState(() {
        _mlReady = true;
        _useMockDetector = false; // real model available
        _detectorStatus = 'Model MediaPipe Hand Landmarker siap (on-device).';
      });
    } catch (e) {
      setState(() {
        _mlReady = false;
        _useMockDetector = true;
        _detectorStatus = 'Model ML tidak tersedia, pakai mode demo. ($e)';
      });
    }
  }

  CameraDescription _pickCamera(List<CameraDescription> cams) {
    final front = cams.where((c) => c.lensDirection == CameraLensDirection.front);
    return front.isNotEmpty ? front.first : cams.first;
  }

  Future<void> _startCamera(CameraDescription desc) async {
    if (_cameraStarting) return;
    setState(() {
      _cameraStarting = true;
      _error = null;
    });
    try {
      final old = _camera;
      _camera = null;
      await old?.dispose();
      final controller = CameraController(
        desc,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _cameraReady = true;
      });
    } catch (_) {
      setState(() {
        _cameraReady = false;
        _error = 'Gagal membuka kamera. Pastikan izin kamera diaktifkan.';
      });
    } finally {
      if (mounted) setState(() => _cameraStarting = false);
    }
  }

  Future<void> _stopCamera() async {
    _mockDetectTimer?.cancel();
    _mockDetectTimer = null;
    final cam = _camera;
    if (cam != null && cam.value.isInitialized && cam.value.isStreamingImages) {
      try { await cam.stopImageStream(); } catch (_) {}
    }
    _camera = null;
    _cameraReady = false;
    _detecting = false;
    _processingFrame = false;
    if (mounted) setState(() {});
    await cam?.dispose();
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    final current = _camera?.description;
    final next = _cameras.firstWhere((c) => c.name != current?.name, orElse: () => _cameras.first);
    await _startCamera(next);
  }

  void _pushGloss(String rawGloss, {double confidence = 0.95}) {
    GestureResult? res;
    for (int i = 0; i < 4; i++) {
      res = processGestureFrame(rawGloss: rawGloss, confidence: confidence);
    }
    if (!mounted || res == null) return;
    setState(() {
      _glossBuffer = res!.sentenceBuffer;
      _detectedGloss = res.stableGloss ?? rawGloss.toUpperCase();
      _detectedConfidence = confidence;
    });
  }

  Future<void> _toggleDetection() async {
    if (_detecting) {
      await _stopDetection();
      return;
    }
    setState(() {
      _detecting = true;
      _error = null;
    });

    if (_mlReady && _handLandmarker != null && _camera != null) {
      try {
        await _startRealDetection();
        setState(() => _info = 'Deteksi tangan real-time aktif (MediaPipe, on-device).');
        return;
      } catch (e) {
        // fall back to demo mode
        setState(() {
          _useMockDetector = true;
          _info = 'Deteksi real-time gagal dimulai, fallback ke mode demo. ($e)';
        });
      }
    }

    // Demo fallback (also used on non-Android / when model unavailable)
    setState(() {
      _useMockDetector = true;
      _info = 'Mode demo deteksi aktif: simulasi mengenali gestur. Di Android, model MediaPipe akan dipakai otomatis bila tersedia.';
    });
    var i = 0;
    _mockDetectTimer?.cancel();
    _mockDetectTimer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      if (!_detecting || !mounted) return;
      _pushGloss(_glossOptions[i % _glossOptions.length], confidence: 0.93);
      i++;
    });
  }

  Future<void> _startRealDetection() async {
    final cam = _camera;
    if (cam == null || !cam.value.isInitialized) {
      throw Exception('Kamera belum siap');
    }
    if (cam.value.isStreamingImages) return;
    _processingFrame = false;
    await cam.startImageStream((CameraImage image) {
      if (!_detecting || _processingFrame) return;
      final now = DateTime.now();
      if (now.difference(_lastFrameTs).inMilliseconds < 180) return; // throttle ~5-6 fps
      _lastFrameTs = now;
      _processingFrame = true;
      try {
        final sensor = cam.description.sensorOrientation;
        _handLandmarker?.processFrame(image, sensor);
      } catch (_) {
        // ignore frame errors
      } finally {
        _processingFrame = false;
      }
    });
  }

  void _onLandmarks(List<Hand> hands) {
    if (!_detecting || !mounted) return;
    if (hands.isEmpty) {
      setState(() {
        _detectedConfidence = 0;
        _detectorStatus = _mlReady ? 'Tangan tidak terdeteksi' : _detectorStatus;
      });
      return;
    }
    final match = GestureClassifier.classify(hands.first);
    if (match == null) {
      setState(() {
        _detectorStatus = 'Tangan terdeteksi, gestur belum dikenali';
        _detectedConfidence = 0.35;
      });
      return;
    }
    setState(() => _detectorStatus = 'Tangan terdeteksi');
    _pushGloss(match.gloss, confidence: match.confidence);
  }

  Future<void> _stopDetection() async {
    _mockDetectTimer?.cancel();
    _mockDetectTimer = null;
    final cam = _camera;
    if (cam != null && cam.value.isInitialized && cam.value.isStreamingImages) {
      try { await cam.stopImageStream(); } catch (_) {}
    }
    if (mounted) setState(() => _detecting = false);
  }

  Future<void> _translateSignToText() async {
    if (_glossBuffer.isEmpty) {
      setState(() => _error = 'Belum ada isyarat. Nyalakan deteksi atau pilih gloss manual.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _api.glossToText(_glossBuffer, expression: _expression);
      setState(() => _translatedText = result.naturalText);
      if (_autoSpeak && result.naturalText.trim().isNotEmpty) {
        await _tts.speak(result.naturalText);
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _clearBuffer() {
    final cleared = resetGestureBuffer();
    setState(() {
      _glossBuffer = cleared;
      _translatedText = '';
      _error = null;
      _detectedGloss = '-';
      _detectedConfidence = 0;
    });
  }

  Future<void> _translateTextToSign() async {
    final text = _textController.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Masukkan kalimat dulu ya.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _playingAvatar = false;
    });
    try {
      final res = await _api.textToGloss(text);
      setState(() {
        _avatarResult = res;
        _playingAvatar = res.avatarSequence.isNotEmpty;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyApiUrl() {
    final url = _apiUrlController.text.trim();
    if (url.isEmpty) return;
    final old = _api;
    setState(() {
      _api = BisindoApiService(baseUrl: url);
      _info = 'Alamat server diperbarui.';
      _error = null;
    });
    old.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('BISINDO Translator', style: TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'Pengaturan aksesibilitas',
            icon: const Icon(Icons.accessibility_new_rounded),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 980;
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: wide ? 20 : 14, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHero(cs),
                  const SizedBox(height: 12),
                  _buildModeSwitch(),
                  const SizedBox(height: 12),
                  if (_error != null) _banner(_error!, cs.errorContainer, cs.onErrorContainer, Icons.error_outline),
                  if (_info != null) _banner(_info!, cs.secondaryContainer, cs.onSecondaryContainer, Icons.info_outline),
                  const SizedBox(height: 8),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: _tab == 0 ? _buildSignToText(wide: wide) : _buildTextToSign(wide: wide),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHero(ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [cs.primaryContainer, cs.surfaceContainerHighest],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: cs.primary,
            child: Icon(Icons.sign_language_rounded, color: cs.onPrimary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Penerjemah BISINDO dua arah',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  'Ramah disabilitas: teks besar, kontras tinggi, suara, dan avatar isyarat.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeSwitch() {
    return SegmentedButton<int>(
      segments: const [
        ButtonSegment(value: 0, label: Text('Isyarat → Teks/Suara'), icon: Icon(Icons.sign_language)),
        ButtonSegment(value: 1, label: Text('Teks/Suara → Isyarat'), icon: Icon(Icons.record_voice_over)),
      ],
      selected: {_tab},
      onSelectionChanged: (v) => setState(() {
        _tab = v.first;
        _error = null;
      }),
    );
  }

  Widget _banner(String msg, Color bg, Color fg, IconData icon) {
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: fg),
            const SizedBox(width: 8),
            Expanded(child: Text(msg, style: TextStyle(color: fg))),
            IconButton(
              tooltip: 'Tutup pesan',
              onPressed: () => setState(() { _error = null; _info = null; }),
              icon: Icon(Icons.close, color: fg, size: 18),
            )
          ],
        ),
      ),
    );
  }

  Widget _buildSignToText({required bool wide}) {
    final cameraPanel = _cameraPanel();
    final resultPanel = _signResultPanel();
    if (wide) {
      return Row(
        key: const ValueKey('sign-wide'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 6, child: cameraPanel),
          const SizedBox(width: 14),
          Expanded(flex: 5, child: resultPanel),
        ],
      );
    }
    return ListView(
      key: const ValueKey('sign-narrow'),
      children: [cameraPanel, const SizedBox(height: 12), resultPanel],
    );
  }

  Widget _cameraPanel() {
    final cs = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.videocam_rounded),
                const SizedBox(width: 8),
                const Expanded(child: Text('Kamera & Deteksi Tangan', style: TextStyle(fontWeight: FontWeight.w700))),
                IconButton(
                  tooltip: 'Ganti kamera depan/belakang',
                  onPressed: _cameras.length > 1 ? _switchCamera : null,
                  icon: const Icon(Icons.cameraswitch_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: 4 / 3,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: _cameraReady && _camera != null
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          _mirrorPreview
                              ? Transform(
                                  alignment: Alignment.center,
                                  transform: Matrix4.diagonal3Values(-1, 1, 1),
                                  child: CameraPreview(_camera!),
                                )
                              : CameraPreview(_camera!),
                          _detectionOverlay(cs),
                        ],
                      )
                    : Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.videocam_off_rounded, size: 44, color: Colors.white70),
                              const SizedBox(height: 10),
                              Text(
                                _cameraStarting ? 'Menyiapkan kamera...' : 'Kamera belum aktif.\nIzinkan akses kamera untuk deteksi real-time.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white70),
                              ),
                              const SizedBox(height: 10),
                              FilledButton.tonal(
                                onPressed: _initCameras,
                                child: const Text('Aktifkan kamera'),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: _toggleDetection,
                  icon: Icon(_detecting ? Icons.stop_circle_outlined : Icons.play_circle_outline),
                  label: Text(_detecting ? 'Hentikan deteksi' : 'Mulai deteksi'),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() => _mirrorPreview = !_mirrorPreview),
                  icon: const Icon(Icons.flip),
                  label: Text(_mirrorPreview ? 'Mirror: ON' : 'Mirror: OFF'),
                ),
                if (_mlReady)
                  FilterChip(
                    label: const Text('Model ML (MediaPipe)'),
                    selected: !_useMockDetector,
                    onSelected: (v) => setState(() {
                      _useMockDetector = !v;
                      _info = _useMockDetector ? 'Mode demo aktif (simulasi).' : 'Model MediaPipe Hand Landmarker aktif (on-device).';
                    }),
                    avatar: const Icon(Icons.memory, size: 18),
                  )
                else
                  const Chip(
                    avatar: Icon(Icons.science_outlined, size: 18),
                    label: Text('Mode demo (tanpa model ML)'),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _detectedBadge(cs),
            const SizedBox(height: 8),
            Text('Pilih gloss manual (untuk tes / fallback):',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _glossOptions
                  .map((g) => ActionChip(
                        label: Text(g),
                        onPressed: () => _pushGloss(g, confidence: 0.96),
                        avatar: const Icon(Icons.back_hand, size: 16),
                      ))
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detectionOverlay(ColorScheme cs) {
    return IgnorePointer(
      child: Stack(
        children: [
          Center(
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                border: Border.all(color: _detecting ? Colors.greenAccent : Colors.white54, width: 2),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          Positioned(
            left: 10,
            top: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 10, color: _detecting ? Colors.greenAccent : Colors.white38),
                  const SizedBox(width: 6),
                  Text(_detecting ? 'Mendeteksi...' : 'Kamera aktif',
                      style: const TextStyle(color: Colors.white, fontSize: 12)),
                ],
              ),
            ),
          ),
          Positioned(
            right: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
              child: Text(
                _useMockDetector
                    ? 'Pipeline: Kamera → (demo) → Rust Stabilizer → AI'
                    : 'Pipeline: Kamera → MediaPipe Hands → Rust Stabilizer → AI',
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detectedBadge(ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.pan_tool_alt_rounded),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Terdeteksi: $_detectedGloss',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              Text('${(_detectedConfidence * 100).toStringAsFixed(0)}%',
                  style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _detectorStatus,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _signResultPanel() {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Hasil Terjemahan', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 10),
            Row(
              children: [
                const Text('Ekspresi: '),
                const SizedBox(width: 8),
                DropdownButton<String>(
                  value: _expression,
                  items: const [
                    DropdownMenuItem(value: 'netral', child: Text('Netral')),
                    DropdownMenuItem(value: 'tanya', child: Text('Tanya (?)')),
                    DropdownMenuItem(value: 'senang', child: Text('Senang')),
                    DropdownMenuItem(value: 'terkejut', child: Text('Terkejut')),
                  ],
                  onChanged: (v) => setState(() => _expression = v ?? 'netral'),
                ),
                const Spacer(),
                IconButton(
                  tooltip: _autoSpeak ? 'Suara otomatis: ON' : 'Suara otomatis: OFF',
                  onPressed: () => setState(() => _autoSpeak = !_autoSpeak),
                  icon: Icon(_autoSpeak ? Icons.volume_up_rounded : Icons.volume_off_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Buffer gloss (stabil oleh Rust):',
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 6),
                  Text(
                    _glossBuffer.isEmpty ? '(Belum ada isyarat)' : _glossBuffer.join('  •  '),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _loading ? null : _translateSignToText,
                    icon: _loading
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.translate_rounded),
                    label: Text(_loading ? 'Menerjemahkan...' : 'Terjemahkan & Suarakan'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _clearBuffer,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reset'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cs.primary.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('Kalimat Indonesia:', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Putar suara',
                        onPressed: _translatedText.isEmpty ? null : () => _tts.speak(_translatedText),
                        icon: const Icon(Icons.volume_up),
                      ),
                      IconButton(
                        tooltip: 'Salin teks',
                        onPressed: _translatedText.isEmpty
                            ? null
                            : () async {
                                await Clipboard.setData(ClipboardData(text: _translatedText));
                                if (mounted) setState(() => _info = 'Teks disalin.');
                              },
                        icon: const Icon(Icons.copy),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    _translatedText.isEmpty ? 'Hasil terjemahan akan muncul di sini.' : _translatedText,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: _translatedText.isEmpty ? cs.onSurfaceVariant : cs.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTextToSign({required bool wide}) {
    final inputPanel = _textInputPanel();
    final avatarPanel = _avatarPanel();
    if (wide) {
      return Row(
        key: const ValueKey('text-wide'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 5, child: inputPanel),
          const SizedBox(width: 14),
          Expanded(flex: 6, child: avatarPanel),
        ],
      );
    }
    return ListView(
      key: const ValueKey('text-narrow'),
      children: [inputPanel, const SizedBox(height: 12), avatarPanel],
    );
  }

  Widget _textInputPanel() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Masukkan Teks / Ucapan', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 10),
            TextField(
              controller: _textController,
              maxLines: 4,
              minLines: 3,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Ketik kalimat',
                hintText: 'Contoh: Permisi, saya mau tanya pendaftaran kuliah di mana ya?',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _loading ? null : _translateTextToSign,
                  icon: _loading
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.auto_awesome),
                  label: Text(_loading ? 'Memproses...' : 'Ubah ke Isyarat BISINDO'),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() { _textController.clear(); _avatarResult = null; _error = null; }),
                  icon: const Icon(Icons.clear),
                  label: const Text('Bersihkan'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text('Contoh cepat:', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                'Saya mau daftar kuliah di mana?',
                'Terima kasih atas bantuannya',
                'Permisi, saya butuh bantuan',
              ].map((s) => ActionChip(label: Text(s, overflow: TextOverflow.ellipsis), onPressed: () => _textController.text = s)).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _avatarPanel() {
    final cs = Theme.of(context).colorScheme;
    final seq = _avatarResult?.avatarSequence ?? const [];
    final tokens = seq.map((e) => e.token).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Avatar / Gesture Player', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                if (_avatarResult != null)
                  Chip(
                    label: Text(_avatarResult!.cached ? 'Cache' : 'AI'),
                    avatar: Icon(_avatarResult!.cached ? Icons.bolt : Icons.auto_awesome, size: 16),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Center(
                child: AvatarPlayer(
                  sequence: tokens.isEmpty ? const ['SIAP'] : tokens,
                  playing: _playingAvatar,
                  large: true,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: tokens.isEmpty ? null : () => setState(() => _playingAvatar = !_playingAvatar),
                  icon: Icon(_playingAvatar ? Icons.pause : Icons.play_arrow),
                  label: Text(_playingAvatar ? 'Jeda' : 'Putar'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: tokens.isEmpty ? null : () { setState(() { _playingAvatar = false; }); /* restart by rebuilding */ setState(() { _playingAvatar = true; }); },
                  icon: const Icon(Icons.replay),
                  label: const Text('Ulangi'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_avatarResult != null) ...[
              Text('Kalimat ringkas: "${_avatarResult!.simplifiedText}"',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text('Urutan gloss:', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: seq
                    .map((s) => Chip(
                          avatar: const Icon(Icons.front_hand, size: 16),
                          label: Text(s.token),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 10),
              ...seq.map((step) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(child: Icon(Icons.motion_photos_on)),
                    title: Text(step.token, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('Asset: ${step.animationKey}'),
                  )),
            ] else
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text('Hasil urutan isyarat dan avatar akan muncul di sini.'),
              ),
          ],
        ),
      ),
    );
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(builder: (context, setModalState) {
          final s = widget.settings;
          return Padding(
            padding: EdgeInsets.only(
              left: 16, right: 16, top: 4,
              bottom: MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Aksesibilitas & Pengaturan', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mode gelap'),
                    subtitle: const Text('Nyaman untuk mata di kondisi minim cahaya'),
                    value: s.mode == ThemeMode.dark,
                    onChanged: (v) {
                      widget.onSettingsChanged(mode: v ? ThemeMode.dark : ThemeMode.light);
                      setModalState(() {});
                      setState(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Kontras tinggi'),
                    subtitle: const Text('Membantu keterbacaan untuk low-vision'),
                    value: s.highContrast,
                    onChanged: (v) {
                      widget.onSettingsChanged(highContrast: v);
                      setModalState(() {});
                      setState(() {});
                    },
                  ),
                  const SizedBox(height: 8),
                  Text('Ukuran teks: ${s.textScale.toStringAsFixed(1)}x'),
                  Slider(
                    min: 0.9,
                    max: 1.6,
                    divisions: 7,
                    value: s.textScale,
                    label: '${s.textScale.toStringAsFixed(1)}x',
                    onChanged: (v) {
                      widget.onSettingsChanged(textScale: v);
                      setModalState(() {});
                      setState(() {});
                    },
                  ),
                  const Divider(),
                  Text('Server API', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _apiUrlController,
                    decoration: const InputDecoration(
                      labelText: 'Base URL API',
                      hintText: 'http://10.0.2.2:8080/api/v1',
                      border: OutlineInputBorder(),
                      helperText: 'Android emulator: 10.0.2.2 | HP fisik: IP laptop',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: () { _applyApiUrl(); Navigator.pop(context); },
                      icon: const Icon(Icons.save),
                      label: const Text('Simpan alamat server'),
                    ),
                  ),
                ],
              ),
            ),
          );
        });
      },
    );
  }
}
