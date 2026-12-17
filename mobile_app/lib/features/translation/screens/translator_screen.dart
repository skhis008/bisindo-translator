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
import '../../../core/theme/app_theme.dart';
import '../../../src/rust/api/bisindo_engine.dart';
import '../models/translation_models.dart';
import '../services/gesture_classifier.dart';
import '../widgets/avatar_player.dart';
import '../widgets/ui_kit.dart';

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
  int _avatarReplay = 0;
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
    'TERIMA_KASIH', 'HALO', 'TIDAK', 'IYA', 'BAIK', 'BANTU', 'NAMA', 'APA',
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
        _useMockDetector = false;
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
        ResolutionPreset.high,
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
      try {
        await cam.stopImageStream();
      } catch (_) {}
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
        setState(() {
          _useMockDetector = true;
          _info = 'Deteksi real-time gagal dimulai, fallback ke mode demo. ($e)';
        });
      }
    }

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
      if (now.difference(_lastFrameTs).inMilliseconds < 180) return;
      _lastFrameTs = now;
      _processingFrame = true;
      try {
        final sensor = cam.description.sensorOrientation;
        _handLandmarker?.processFrame(image, sensor);
      } catch (_) {
        // frame errors are ignored so the stream keeps running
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
      try {
        await cam.stopImageStream();
      } catch (_) {}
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
        _avatarReplay++;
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
      appBar: _buildAppBar(cs),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 1040;
            return Padding(
              padding: EdgeInsets.fromLTRB(wide ? 28 : 16, 12, wide ? 28 : 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildModeSwitch(cs),
                  const SizedBox(height: 14),
                  if (_error != null) ...[
                    _buildBanner(_error!, cs.errorContainer, cs.onErrorContainer, Icons.error_outline_rounded),
                    const SizedBox(height: 10),
                  ],
                  if (_info != null) ...[
                    _buildBanner(_info!, cs.secondaryContainer, cs.onSecondaryContainer, Icons.info_outline_rounded),
                    const SizedBox(height: 10),
                  ],
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOut,
                      child: _tab == 0 ? _buildSignToText(wide) : _buildTextToSign(wide),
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

  PreferredSizeWidget _buildAppBar(ColorScheme cs) {
    return AppBar(
      toolbarHeight: 76,
      leading: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 0, 12),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [cs.primary, cs.tertiary],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(color: cs.primary.withValues(alpha: 0.28), blurRadius: 12, offset: const Offset(0, 4)),
            ],
          ),
          child: Icon(Icons.sign_language_rounded, color: cs.onPrimary, size: 24),
        ),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('BISINDO Translator'),
          Text('Penerjemah isyarat dua arah', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: IconAction(
            icon: Icons.tune_rounded,
            tooltip: 'Pengaturan aksesibilitas',
            onPressed: _openSettings,
          ),
        ),
      ],
    );
  }

  Widget _buildModeSwitch(ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          _modeOption(0, Icons.sign_language_rounded, 'Isyarat → Teks', cs),
          const SizedBox(width: 4),
          _modeOption(1, Icons.record_voice_over_rounded, 'Teks → Isyarat', cs),
        ],
      ),
    );
  }

  Widget _modeOption(int index, IconData icon, String label, ColorScheme cs) {
    final selected = _tab == index;
    return Expanded(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: selected ? cs.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          boxShadow: selected
              ? [BoxShadow(color: cs.primary.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 3))]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() {
              _tab = index;
              _error = null;
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 19, color: selected ? cs.onPrimary : cs.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: selected ? cs.onPrimary : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBanner(String msg, Color bg, Color fg, IconData icon) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Icon(icon, color: fg, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(msg, style: TextStyle(color: fg, fontWeight: FontWeight.w500))),
            IconAction(
              icon: Icons.close_rounded,
              tooltip: 'Tutup pesan',
              color: fg,
              onPressed: () => setState(() {
                _error = null;
                _info = null;
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSignToText(bool wide) {
    final camera = _cameraSection();
    final result = _resultSection();
    if (wide) {
      return Row(
        key: const ValueKey('sign'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 6, child: SingleChildScrollView(child: camera)),
          const SizedBox(width: 16),
          Expanded(flex: 5, child: SingleChildScrollView(child: result)),
        ],
      );
    }
    return SingleChildScrollView(
      key: const ValueKey('sign'),
      physics: const BouncingScrollPhysics(),
      child: Column(
        children: [camera, const SizedBox(height: 14), result, _buildTip()],
      ),
    );
  }

  Widget _buildTextToSign(bool wide) {
    final input = _inputSection();
    final avatar = _avatarSection();
    if (wide) {
      return Row(
        key: const ValueKey('text'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 5, child: SingleChildScrollView(child: input)),
          const SizedBox(width: 16),
          Expanded(flex: 6, child: SingleChildScrollView(child: avatar)),
        ],
      );
    }
    return SingleChildScrollView(
      key: const ValueKey('text'),
      physics: const BouncingScrollPhysics(),
      child: Column(
        children: [input, const SizedBox(height: 14), avatar, _buildTip()],
      ),
    );
  }

  Widget _cameraSection() {
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      icon: Icons.videocam_rounded,
      title: 'Kamera & Deteksi',
      subtitle: 'Arahkan kamera ke tangan Anda',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconAction(
            icon: Icons.cameraswitch_rounded,
            tooltip: 'Ganti kamera depan/belakang',
            onPressed: _cameras.length > 1 ? _switchCamera : null,
          ),
          const SizedBox(width: 8),
          IconAction(
            icon: Icons.flip_rounded,
            tooltip: _mirrorPreview ? 'Matikan cermin' : 'Aktifkan cermin',
            filled: _mirrorPreview,
            color: cs.primary,
            onPressed: () => setState(() => _mirrorPreview = !_mirrorPreview),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cameraStage(cs),
          const SizedBox(height: 12),
          Row(
            children: [
              StatusPill(
                label: _detecting ? 'LIVE' : 'STANDBY',
                color: _detecting ? Colors.greenAccent.shade400 : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _useMockDetector ? 'Mode demo' : 'Model ML aktif',
                  style: Theme.of(context).textTheme.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _toggleDetection,
            icon: Icon(_detecting ? Icons.stop_rounded : Icons.play_arrow_rounded),
            label: Text(_detecting ? 'Hentikan deteksi' : 'Mulai deteksi'),
          ),
          const SizedBox(height: 14),
          _detectedPanel(cs),
          const SizedBox(height: 16),
          _manualGloss(cs),
        ],
      ),
    );
  }

  Widget _cameraStage(ColorScheme cs) {
    final cam = _camera;
    final ready = _cameraReady && cam != null && cam.value.isInitialized;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 250, maxHeight: 380),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AppTheme.ink, Color(0xFF182544)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: ready ? _livePreview(cam, cs) : _cameraOffState(cs),
      ),
    );
  }

  Widget _livePreview(CameraController cam, ColorScheme cs) {
    final ratio = cam.value.aspectRatio;
    return Center(
      child: AspectRatio(
        aspectRatio: ratio > 0 ? ratio : 4 / 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _mirrorPreview
                ? Transform.scale(scaleX: -1, child: CameraPreview(cam))
                : CameraPreview(cam),
            _detectionOverlay(cs),
          ],
        ),
      ),
    );
  }

  Widget _cameraOffState(ColorScheme cs) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), shape: BoxShape.circle),
              child: const Icon(Icons.videocam_off_rounded, size: 34, color: Colors.white70),
            ),
            const SizedBox(height: 14),
            Text(
              _cameraStarting ? 'Menyiapkan kamera…' : 'Kamera belum aktif',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'Izinkan akses kamera untuk mendeteksi isyarat secara real-time.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white60, fontSize: 13),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _cameraStarting ? null : _initCameras,
              icon: const Icon(Icons.camera_alt_rounded, size: 18),
              label: const Text('Aktifkan kamera'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(190, 46),
                backgroundColor: Colors.white,
                foregroundColor: AppTheme.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detectionOverlay(ColorScheme cs) {
    final focus = _detecting ? Colors.greenAccent : Colors.white.withValues(alpha: 0.75);
    return IgnorePointer(
      child: Stack(
        children: [
          Center(
            child: FractionallySizedBox(
              widthFactor: 0.64,
              heightFactor: 0.74,
              child: Stack(
                children: [
                  _focusCorner(Alignment.topLeft, focus),
                  _focusCorner(Alignment.topRight, focus),
                  _focusCorner(Alignment.bottomLeft, focus),
                  _focusCorner(Alignment.bottomRight, focus),
                ],
              ),
            ),
          ),
          Positioned(
            left: 12,
            top: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(999)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _detecting ? Colors.greenAccent : Colors.white54,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _detecting ? 'Mendeteksi…' : 'Siap',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(999)),
              child: Text(
                _useMockDetector ? 'Demo · Stabilizer · AI' : 'MediaPipe · Stabilizer · AI',
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _focusCorner(Alignment alignment, Color color) {
    return Align(
      alignment: alignment,
      child: SizedBox(
        width: 34,
        height: 34,
        child: CustomPaint(painter: _CornerPainter(color: color, alignment: alignment)),
      ),
    );
  }

  Widget _detectedPanel(ColorScheme cs) {
    final active = _detecting && _detectedGloss != '-';
    return SoftPanel(
      color: active ? cs.primaryContainer.withValues(alpha: 0.55) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.front_hand_rounded, size: 20, color: active ? cs.primary : cs.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Isyarat terdeteksi', style: TextStyle(fontWeight: FontWeight.w800, color: cs.onSurface)),
              ),
              Text(
                '${(_detectedConfidence * 100).round()}%',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: active ? cs.primary : cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _detectedGloss,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: active ? cs.onPrimaryContainer : cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: _detectedConfidence,
              minHeight: 6,
              backgroundColor: cs.outlineVariant.withValues(alpha: 0.5),
              color: cs.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(_detectorStatus, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _manualGloss(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Pilih isyarat manual', style: Theme.of(context).textTheme.titleSmall),
            const Spacer(),
            TextButton.icon(
              onPressed: _clearBuffer,
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('Reset'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _glossOptions
              .map((g) => ActionChip(
                    avatar: Icon(Icons.back_hand_rounded, size: 16, color: cs.primary),
                    label: Text(g, style: const TextStyle(fontWeight: FontWeight.w700)),
                    onPressed: () => _pushGloss(g, confidence: 0.96),
                  ))
              .toList(),
        ),
      ],
    );
  }

  Widget _resultSection() {
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      icon: Icons.auto_awesome_rounded,
      title: 'Hasil Terjemahan',
      subtitle: 'Isyarat menjadi kalimat bahasa Indonesia',
      accent: cs.tertiary,
      trailing: IconAction(
        icon: _autoSpeak ? Icons.volume_up_rounded : Icons.volume_off_rounded,
        tooltip: _autoSpeak ? 'Suara otomatis: ON' : 'Suara otomatis: OFF',
        filled: _autoSpeak,
        onPressed: () => setState(() => _autoSpeak = !_autoSpeak),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Nada:', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(width: 10),
              Expanded(child: _expressionDropdown()),
            ],
          ),
          const SizedBox(height: 14),
          _glossBufferCard(cs),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _loading ? null : _translateSignToText,
            icon: _loading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.translate_rounded),
            label: Text(_loading ? 'Menerjemahkan…' : 'Terjemahkan & suarakan'),
          ),
          const SizedBox(height: 14),
          _translatedCard(cs),
        ],
      ),
    );
  }

  Widget _expressionDropdown() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: DropdownButton<String>(
        value: _expression,
        isExpanded: true,
        isDense: true,
        underline: const SizedBox.shrink(),
        items: const [
          DropdownMenuItem(value: 'netral', child: Text('Netral')),
          DropdownMenuItem(value: 'tanya', child: Text('Tanya (?)')),
          DropdownMenuItem(value: 'senang', child: Text('Senang')),
          DropdownMenuItem(value: 'terkejut', child: Text('Terkejut')),
        ],
        onChanged: (v) => setState(() => _expression = v ?? 'netral'),
      ),
    );
  }

  Widget _glossBufferCard(ColorScheme cs) {
    return SoftPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.data_object_rounded, size: 17, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Text('Urutan isyarat', style: Theme.of(context).textTheme.bodySmall),
              const Spacer(),
              Text('${_glossBuffer.length} token', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _glossBuffer.isEmpty ? 'Belum ada isyarat. Nyalakan deteksi atau pilih gloss manual.' : _glossBuffer.join('  ·  '),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: _glossBuffer.isEmpty ? cs.onSurfaceVariant : cs.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  Widget _translatedCard(ColorScheme cs) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [cs.primaryContainer, cs.secondaryContainer.withValues(alpha: 0.55)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.subtitles_rounded, size: 18, color: cs.onPrimaryContainer),
              const SizedBox(width: 8),
              Text('Kalimat Indonesia', style: TextStyle(fontWeight: FontWeight.w700, color: cs.onPrimaryContainer)),
              const Spacer(),
              IconAction(
                icon: Icons.volume_up_rounded,
                tooltip: 'Putar suara',
                color: cs.onPrimaryContainer,
                onPressed: _translatedText.isEmpty ? null : () => _tts.speak(_translatedText),
              ),
              const SizedBox(width: 8),
              IconAction(
                icon: Icons.copy_rounded,
                tooltip: 'Salin teks',
                color: cs.onPrimaryContainer,
                onPressed: _translatedText.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: _translatedText));
                        if (mounted) setState(() => _info = 'Teks disalin.');
                      },
              ),
            ],
          ),
          const SizedBox(height: 12),
          SelectableText(
            _translatedText.isEmpty ? 'Hasil terjemahan akan tampil di sini.' : _translatedText,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              height: 1.35,
              letterSpacing: -0.3,
              color: _translatedText.isEmpty
                  ? cs.onPrimaryContainer.withValues(alpha: 0.6)
                  : cs.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }

  Widget _inputSection() {
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      icon: Icons.edit_note_rounded,
      title: 'Tulis kalimat',
      subtitle: 'Teks akan diubah menjadi isyarat BISINDO',
      trailing: IconAction(
        icon: Icons.clear_all_rounded,
        tooltip: 'Bersihkan',
        onPressed: () => setState(() {
          _textController.clear();
          _avatarResult = null;
          _error = null;
        }),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _textController,
            maxLines: 4,
            minLines: 3,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'Ketik kalimat',
              hintText: 'Contoh: Permisi, saya mau tanya pendaftaran kuliah di mana ya?',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _loading ? null : _translateTextToSign,
            icon: _loading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome_rounded),
            label: Text(_loading ? 'Memproses…' : 'Ubah ke isyarat BISINDO'),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Icon(Icons.bolt_rounded, size: 17, color: cs.tertiary),
              const SizedBox(width: 6),
              Text('Contoh cepat', style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              'Saya mau daftar kuliah di mana?',
              'Terima kasih atas bantuannya',
              'Permisi, saya butuh bantuan',
            ]
                .map((s) => ActionChip(
                      avatar: Icon(Icons.chat_bubble_outline_rounded, size: 15, color: cs.primary),
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 240),
                        child: Text(s, overflow: TextOverflow.ellipsis),
                      ),
                      onPressed: () => setState(() => _textController.text = s),
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _avatarSection() {
    final cs = Theme.of(context).colorScheme;
    final seq = _avatarResult?.avatarSequence ?? const <AvatarStep>[];
    final tokens = seq.map((e) => e.token).toList();
    return SectionCard(
      icon: Icons.play_circle_rounded,
      title: 'Avatar Isyarat',
      subtitle: 'Putar gerakan isyarat BISINDO',
      accent: cs.tertiary,
      trailing: _avatarResult == null
          ? null
          : StatusPill(
              label: _avatarResult!.cached ? 'Cache' : 'AI',
              color: _avatarResult!.cached ? Colors.teal : cs.tertiary,
              icon: _avatarResult!.cached ? Icons.bolt_rounded : Icons.auto_awesome_rounded,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  cs.primaryContainer.withValues(alpha: 0.55),
                  cs.secondaryContainer.withValues(alpha: 0.3),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Center(
              child: AvatarPlayer(
                sequence: tokens.isEmpty ? const ['SIAP'] : tokens,
                playing: _playingAvatar,
                large: true,
                restartToken: _avatarReplay,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: tokens.isEmpty ? null : () => setState(() => _playingAvatar = !_playingAvatar),
                  icon: Icon(_playingAvatar ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  label: Text(_playingAvatar ? 'Jeda' : 'Putar'),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: tokens.isEmpty ? null : () => setState(() {
                  _avatarReplay++;
                  _playingAvatar = true;
                }),
                icon: const Icon(Icons.replay_rounded),
                label: const Text('Ulangi'),
              ),
            ],
          ),
          if (_avatarResult != null) ...[
            const SizedBox(height: 16),
            SoftPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.short_text_rounded, size: 17, color: cs.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Text('Kalimat ringkas', style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _avatarResult!.simplifiedText,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 14),
                  Text('Urutan isyarat', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: tokens
                        .map((t) => Chip(
                              avatar: Icon(Icons.front_hand_rounded, size: 15, color: cs.primary),
                              label: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
                            ))
                        .toList(),
                  ),
                ],
              ),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'Urutan isyarat dan avatar akan muncul di sini setelah kamu menerjemahkan teks.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTip() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        children: [
          Icon(Icons.lightbulb_outline_rounded, size: 18, color: cs.tertiary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Tips: pastikan tangan terlihat jelas dan pencahayaan cukup agar deteksi lebih akurat.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(builder: (context, setModalState) {
          final s = widget.settings;
          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 4,
              bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Pengaturan', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text('Sesuaikan tampilan dan kenyamanan penggunaan.', style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 20),
                  _settingsGroup(
                    icon: Icons.palette_rounded,
                    title: 'Tampilan',
                    children: [
                      Text('Mode tema', style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ThemeMode>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: ThemeMode.system,
                              icon: Icon(Icons.brightness_auto_rounded, size: 17),
                              label: Text('Sistem'),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              icon: Icon(Icons.light_mode_rounded, size: 17),
                              label: Text('Terang'),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              icon: Icon(Icons.dark_mode_rounded, size: 17),
                              label: Text('Gelap'),
                            ),
                          ],
                          selected: {s.mode},
                          onSelectionChanged: (v) {
                            widget.onSettingsChanged(mode: v.first);
                            setModalState(() {});
                            setState(() {});
                          },
                        ),
                      ),
                      const SizedBox(height: 8),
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
                      Row(
                        children: [
                          Text('Ukuran teks: ${s.textScale.toStringAsFixed(1)}x',
                              style: Theme.of(context).textTheme.titleSmall),
                        ],
                      ),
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
                    ],
                  ),
                  const SizedBox(height: 16),
                  _settingsGroup(
                    icon: Icons.cloud_rounded,
                    title: 'Koneksi server',
                    children: [
                      TextField(
                        controller: _apiUrlController,
                        decoration: const InputDecoration(
                          labelText: 'Base URL API',
                          hintText: 'http://10.0.2.2:8080/api/v1',
                          helperText: 'Emulator: 10.0.2.2 | HP fisik: IP laptop',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () {
                          _applyApiUrl();
                          Navigator.pop(context);
                        },
                        icon: const Icon(Icons.save_rounded),
                        label: const Text('Simpan alamat server'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        });
      },
    );
  }

  Widget _settingsGroup({
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _CornerPainter extends CustomPainter {
  final Color color;
  final Alignment alignment;

  const _CornerPainter({required this.color, required this.alignment});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final x = alignment.x < 0 ? 0.0 : size.width;
    final y = alignment.y < 0 ? 0.0 : size.height;
    final dx = alignment.x < 0 ? 26.0 : -26.0;
    final dy = alignment.y < 0 ? 26.0 : -26.0;
    canvas.drawLine(Offset(x, y), Offset(x + dx, y), paint);
    canvas.drawLine(Offset(x, y), Offset(x, y + dy), paint);
  }

  @override
  bool shouldRepaint(covariant _CornerPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.alignment != alignment;
  }
}
