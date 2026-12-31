import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWasm, kIsWeb, kProfileMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'counting_canvas.dart';
import 'native_host_stub.dart' if (dart.library.io) 'native_host_io.dart';
import 'scenarios.dart';

/// How trails are captured while reference images are taken.
enum TrailPass() {
  /// Full resolution, one synchronous capture per frame: what the trail should
  /// look like.
  exact,

  /// What a running sketch does, unless `trailBatch` or `trailFactor` pin it.
  /// Compared with [exact], it shows what the trail gives up for speed.
  live,
}

/// What to run and how, from the page's address or the native runner.
class BenchConfig({
  required final String mode,
  required final List<String> scenarios,
  required final int warmupFrames,
  required final int measuredFrames,
  required final int maxWarmupMs,
  required final int maxMeasuredMs,
  required final int minMeasuredFrames,
  required final int refFrames,
  required final double refPixelRatio,
  required final TrailPass trailPass,

  /// The frames to capture instead of those a scene names itself.
  required final List<int>? captureSteps,
  required final String captureMode,

  /// Trail ring depth to pin, or `0` to leave the library's own choice.
  required final int trailBatch,

  /// Trail capture resolution to pin, or `0` to leave the library's default.
  required final double trailFactor,

  /// See [BenchScenario.glyphShift].
  required final int glyphShift,

  /// See [BenchScenario.oneIn].
  required final int oneIn,

  /// Milliseconds every frame computes before it draws, like a sketch with a lot
  /// to work out by itself.
  required final double busyMs,

  /// How far the canvas is moved to the right, in logical pixels, as in a page
  /// that centres it.
  required final double offset,

  /// Frame rate to hold a benchmark at, or `0` to let it run as fast as it can.
  required final double frameRateCap,
}) {
  factory BenchConfig.fromEnvironment() {
    final settings = kIsWeb ? Uri.base.queryParameters : readNativeSettings();
    String readStr(String key, String fallback) {
      final value = settings[key];
      return value == null || value.isEmpty ? fallback : value;
    }

    int readInt(String key, int fallback) =>
        int.tryParse(readStr(key, '$fallback')) ?? fallback;

    double readDouble(String key, double fallback) =>
        double.tryParse(readStr(key, '$fallback')) ?? fallback;

    final mode = readStr('mode', 'bench');
    final rawScenarios = readStr('scenario', '');
    final scenarios = rawScenarios.isEmpty
        ? benchScenarioCatalog.map((s) => s.id).toList()
        : rawScenarios
              .split(',')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList();

    final rawSteps = readStr('steps', '');

    return BenchConfig(
      mode: mode,
      scenarios: scenarios,
      warmupFrames: readInt('warmup', 30),
      measuredFrames: readInt('measured', 120),
      maxWarmupMs: readInt('maxWarmupMs', 4000),
      maxMeasuredMs: readInt('maxMeasuredMs', 12000),
      minMeasuredFrames: readInt('minMeasured', 10),
      refFrames: readInt('refFrames', 20),
      refPixelRatio: readDouble('refDpr', 2),
      trailPass: TrailPass.values.byName(readStr('trailPass', 'exact')),
      captureSteps: rawSteps.isEmpty
          ? null
          : rawSteps.split(',').map(int.parse).toList(),
      captureMode: readStr('capture', 'boundary'),
      trailBatch: readInt('trailBatch', 0),
      trailFactor: readDouble('trailFactor', 0),
      glyphShift: readInt('glyphShift', 0),
      oneIn: readInt('oneIn', 1),
      busyMs: readDouble('busy', 0),
      offset: readDouble('offset', 0),
      frameRateCap: readDouble('cap', 0),
    );
  }
}

Map<String, Object> _stats(List<double> values) {
  if (values.isEmpty) {
    return {'avg': 0.0, 'p50': 0.0, 'p95': 0.0, 'max': 0.0, 'count': 0};
  }
  final sorted = [...values]..sort();
  double sum = 0;
  for (final v in sorted) {
    sum += v;
  }
  double pct(double p) => sorted[((sorted.length - 1) * p).round()];
  return {
    'avg': double.parse((sum / sorted.length).toStringAsFixed(3)),
    'p50': double.parse(pct(0.50).toStringAsFixed(3)),
    'p95': double.parse(pct(0.95).toStringAsFixed(3)),
    'max': double.parse(sorted.last.toStringAsFixed(3)),
    'count': sorted.length,
  };
}

/// Entrypoint widget that runs either `bench` (uncapped live throughput +
/// FrameTiming + CountingCanvas draw calls) or `reference` (deterministic
/// full-DPR RepaintBoundary PNG capture).
class const BenchRunnerApp({super.key, required final BenchConfig config})
    extends StatefulWidget {
  @override
  State<BenchRunnerApp> createState() => _BenchRunnerAppState();
}

class _BenchRunnerAppState() extends State<BenchRunnerApp> {
  final GlobalKey _repaintKey = GlobalKey();
  int _scenarioIndex = 0;
  bool _done = false;
  late _BenchHostSketch _activeSketch;

  // FrameTiming collection shared across the active scenario window.
  int? _firstMeasuredFrameNum;
  int? _lastMeasuredFrameNum;
  final List<double> _buildMs = [];
  final List<double> _rasterMs = [];
  final List<double> _totalSpanMs = [];

  /// When each measured frame was done on the raster side, in microseconds.
  final List<int> _rasterFinishUs = [];
  late final TimingsCallback _timingsCallback;

  @override
  void initState() {
    super.initState();
    _timingsCallback = _onTimings;
    SchedulerBinding.instance.addTimingsCallback(_timingsCallback);
    _mountCurrentScenario();
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_timingsCallback);
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    final first = _firstMeasuredFrameNum;
    final last = _lastMeasuredFrameNum;
    if (first == null) return;
    for (final t in timings) {
      if (t.frameNumber < first) continue;
      if (last != null && t.frameNumber > last) continue;
      _buildMs.add(t.buildDuration.inMicroseconds / 1000.0);
      _rasterMs.add(t.rasterDuration.inMicroseconds / 1000.0);
      _totalSpanMs.add(t.totalSpan.inMicroseconds / 1000.0);
      _rasterFinishUs.add(
        t.timestampInMicroseconds(ui.FramePhase.rasterFinish),
      );
    }
  }

  void _mountCurrentScenario() {
    if (_scenarioIndex >= widget.config.scenarios.length) {
      _done = true;
      // ignore: avoid_print
      print('BENCH_ALL_DONE');
      if (!kIsWeb) Timer(const Duration(milliseconds: 100), exitNativeApp);
      return;
    }
    final id = widget.config.scenarios[_scenarioIndex];
    final spec = findBenchScenario(id);
    if (spec == null) {
      // ignore: avoid_print
      print('BENCH_ERROR:unknown scenario $id');
      _scenarioIndex++;
      _mountCurrentScenario();
      return;
    }
    _firstMeasuredFrameNum = null;
    _lastMeasuredFrameNum = null;
    _buildMs.clear();
    _rasterMs.clear();
    _totalSpanMs.clear();
    _rasterFinishUs.clear();

    _activeSketch = _BenchHostSketch(
      spec: spec,
      config: widget.config,
      repaintKey: _repaintKey,
      onStartMeasure: (frameNum) {
        _firstMeasuredFrameNum = frameNum;
        // ignore: avoid_print
        print('BENCH_MEASURE_START:${spec.id}');
      },
      onStopMeasure: (frameNum) {
        _lastMeasuredFrameNum = frameNum;
        // ignore: avoid_print
        print('BENCH_MEASURE_END:${spec.id}');
      },
      readTimings: () => (
        build: List<double>.from(_buildMs),
        raster: List<double>.from(_rasterMs),
        totalSpan: List<double>.from(_totalSpanMs),
        rasterFinishUs: List<int>.from(_rasterFinishUs),
      ),
      countFinishedFrames: () => _rasterFinishUs.length,
      onFinished: () {
        if (!mounted) return;
        setState(() {
          _scenarioIndex++;
          _mountCurrentScenario();
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_done) {
      return const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(body: Center(child: Text('BENCH_ALL_DONE'))),
      );
    }
    final isRef = widget.config.mode == 'reference';
    final canvas = RepaintBoundary(
      key: _repaintKey,
      child: Flut5Canvas(
        key: ValueKey('${_activeSketch.spec.id}_$_scenarioIndex'),
        sketch: _activeSketch,
      ),
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.transparent,
        body: isRef
            ? Center(
                child: Padding(
                  // Twice, as half of it goes to the other side.
                  padding: EdgeInsets.only(left: 2 * widget.config.offset),
                  child: SizedBox.fromSize(
                    size: _activeSketch.spec.referenceSize,
                    child: canvas,
                  ),
                ),
              )
            : Padding(
                padding: EdgeInsets.only(left: widget.config.offset),
                child: SizedBox.expand(child: canvas),
              ),
      ),
    );
  }
}

class _BenchHostSketch({
  required final BenchScenarioSpec spec,
  required final BenchConfig config,
  required final GlobalKey repaintKey,
  required final void Function(int frameNumber) onStartMeasure,
  required final void Function(int frameNumber) onStopMeasure,
  required final ({
    List<double> build,
    List<double> raster,
    List<double> totalSpan,
    List<int> rasterFinishUs,
  })
  Function()
  readTimings,

  /// How many frames of the measured window the raster side has finished.
  required final int Function() countFinishedFrames,
  required final VoidCallback onFinished,
}) extends Flut5Sketch {
  late BenchScenario _scenario;
  int _step = 0;

  // Live benchmark state.
  bool _measuring = false;
  bool _capturedCounts = false;
  bool _finished = false;
  int _measuredCount = 0;
  final Stopwatch _warmupWall = Stopwatch();
  final Stopwatch _measureWall = Stopwatch();
  final Stopwatch _drawWatch = Stopwatch();
  final List<double> _drawMs = [];

  /// Times between one draw and the next: how evenly a scene runs.
  final List<double> _intervalMs = [];
  final Stopwatch _intervalWatch = Stopwatch();
  final Map<String, List<double>> _subTimings = {};
  Map<String, Object>? _drawCallSummary;
  int _queueItemCount = 0;
  bool _trailSnapshotActive = false;

  // Reference mode state.
  bool _refStepping = false;

  @override
  Future<void> setup() async {
    Flut5TextCache.instance.clear();
    BenchScenario.glyphShift = config.glyphShift;
    BenchScenario.oneIn = config.oneIn;
    BenchScenario.shiftGlyphs();
    _scenario = spec.create();
    await _scenario.setupScenario();

    if (config.mode == 'reference') {
      noLoop();
      _configureTrailForReference();
      _step = 0;
      _startRefDriver();
    } else {
      // Uncapped frame rate so benchmarks measure real throughput.
      flut5.frameRateCap = config.frameRateCap > 0 ? config.frameRateCap : null;
      _pinTrailSettings();
      _warmupWall.start();
    }
  }

  void _configureTrailForReference() {
    if (!spec.isTrail) return;
    if (config.trailPass == TrailPass.live) {
      _pinTrailSettings();
      return;
    }
    flut5.frameSnapshotResolutionFactor = 1.0;
    flut5.frameSnapshotResolutionFactorMax = 1.0;
    flut5.useSyncSnapshotCapture = true;
  }

  void _pinTrailSettings() {
    if (config.trailBatch > 0) {
      // Looked up at run time, so the harness also builds against versions of
      // the library that replay no frames.
      try {
        (flut5 as dynamic).frameSnapshotBatchFrames = config.trailBatch;
      } on NoSuchMethodError catch (_) {
        // This version has no such setting.
      }
    }
    if (config.trailFactor > 0) {
      flut5.frameSnapshotResolutionFactor = config.trailFactor;
      flut5.frameSnapshotResolutionFactorMax = config.trailFactor;
    }
  }

  void _startRefDriver() {
    if (_refStepping) return;
    _refStepping = true;
    unawaited(_driveReferenceCapture());
  }

  Future<void> _driveReferenceCapture() async {
    // Wait for frame 1 (triggered by Flut5Canvas after setup when noLoop() is set).
    await SchedulerBinding.instance.endOfFrame;
    final pass = spec.isTrail ? '_${config.trailPass.name}' : '';
    final captureSteps = config.captureSteps ?? spec.captureSteps;
    if (captureSteps == null) {
      await _advanceTo(config.refFrames - 1);
      await _captureReference('${spec.id}$pass');
    } else {
      for (final step in captureSteps) {
        await _advanceTo(step);
        await _captureReference('${spec.id}${pass}_f$step');
      }
    }
    onFinished();
  }

  /// Draws frames until [step] is the one on the canvas.
  Future<void> _advanceTo(int step) async {
    while (_step <= step) {
      redraw();
      await SchedulerBinding.instance.endOfFrame;
    }
  }

  /// Waits until skwasm's render worker has drawn every frame. It answers in
  /// order, and the frame after the one it is busy with is handed to it last.
  Future<void> _waitForRenderWorker() async {
    for (var i = 0; i < 3; i++) {
      final recorder = ui.PictureRecorder();
      Canvas(recorder);
      final picture = recorder.endRecording();
      final image = await picture.toImage(1, 1);
      await image.toByteData();
      image.dispose();
      picture.dispose();
    }
  }

  Future<void> _captureReference(String name) async {
    if (config.captureMode == 'cdp') {
      // Wait for skwasm worker presentation, then ask CDP driver to capture
      // the exact RepaintBoundary rect at full DPR.
      await SchedulerBinding.instance.endOfFrame;
      await _waitForRenderWorker();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final box = repaintKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) {
        // ignore: avoid_print
        print('BENCH_ERROR:no RenderBox for $name');
        return;
      }
      final origin = box.localToGlobal(Offset.zero);
      // ignore: avoid_print
      print(
        // From a whole pixel on, or the browser scales the picture.
        'BENCH_CDP_SCREENSHOT:$name:${origin.dx.floor()}:${origin.dy.floor()}:'
        '${box.size.width}:${box.size.height}',
      );
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return;
    }
    // Capture full-resolution PNG via RenderRepaintBoundary.
    final boundary =
        repaintKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      // ignore: avoid_print
      print('BENCH_ERROR:no RenderRepaintBoundary for $name');
      return;
    }
    final image = await boundary.toImage(pixelRatio: config.refPixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final pw = image.width;
    final ph = image.height;
    image.dispose();
    if (byteData == null) {
      // ignore: avoid_print
      print('BENCH_ERROR:null PNG bytes for $name');
      return;
    }
    final pngBytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
    if (writeNativeResult('$name.png', pngBytes)) return;
    final b64 = base64Encode(pngBytes);
    // ignore: avoid_print
    print('BENCH_REF_START:$name:$pw:$ph:${pngBytes.length}');
    const chunkSize = 48 * 1024;
    for (var offset = 0; offset < b64.length; offset += chunkSize) {
      final end = (offset + chunkSize < b64.length)
          ? offset + chunkSize
          : b64.length;
      // ignore: avoid_print
      print('BENCH_REF_CHUNK:$name:${b64.substring(offset, end)}');
    }
    // ignore: avoid_print
    print('BENCH_REF_END:$name');
  }

  final Stopwatch _busyWatch = Stopwatch();

  void _computeAndDraw() {
    if (config.busyMs > 0) {
      _busyWatch
        ..reset()
        ..start();
      while (_busyWatch.elapsedMicroseconds < config.busyMs * 1000) {}
    }
    _scenario.drawScenario(_step);
  }

  @override
  void draw() {
    if (config.mode == 'reference') {
      _scenario.drawScenario(_step);
      _step++;
      return;
    }

    if (_finished) {
      background(const Color(0xFF000000));
      return;
    }

    // Post-window single-frame CountingCanvas replay (zero impact on live FPS).
    if (_capturedCounts) {
      _finished = true;
      noLoop();
      // Give final FrameTiming callbacks a moment to arrive before emitting JSON.
      Timer(const Duration(milliseconds: 350), _emitReport);
      return;
    }

    if (_measuring) {
      if (_intervalWatch.isRunning) {
        _intervalMs.add(_intervalWatch.elapsedMicroseconds / 1000.0);
      }
      _intervalWatch
        ..reset()
        ..start();
      _drawWatch
        ..reset()
        ..start();
      _computeAndDraw();
      _drawWatch.stop();
      _drawMs.add(_drawWatch.elapsedMicroseconds / 1000.0);
      final subs = _scenario.lastSubTimingsMs;
      if (subs != null) {
        for (final entry in subs.entries) {
          _subTimings.putIfAbsent(entry.key, () => []).add(entry.value);
        }
      }
      _measuredCount++;
      _step++;

      // With skwasm this thread runs ahead of the worker that rasterizes, and
      // the engine drops the frames that worker has no time for. Only the
      // finished ones say how fast a scene is.
      final reachedCount =
          (kIsWasm ? countFinishedFrames() : _measuredCount) >=
          config.measuredFrames;
      final reachedTime =
          _measuredCount >= config.minMeasuredFrames &&
          _measureWall.elapsedMilliseconds >= config.maxMeasuredMs;
      if (reachedCount || reachedTime) {
        _measureWall.stop();
        _measuring = false;
        onStopMeasure(
          SchedulerBinding.instance.platformDispatcher.frameData.frameNumber,
        );
        // Count exact draw calls on this completed frame's queue via a throwaway
        // CountingCanvas replay? Wait: instead run one clean counting frame next
        // so this frame's real paint isn't perturbed.
        _measureDrawCallsNow();
        _capturedCounts = true;
      }
      return;
    }

    // Warmup phase.
    _computeAndDraw();
    _step++;
    // A trail's resolution is still being tried out in the first frames.
    final isTrailSettled =
        flut5.frameSnapshotLastPhysicalSize == null ||
        !flut5.frameSnapshotCalibrating;
    final warmupDone =
        (_step >= config.warmupFrames && isTrailSettled) ||
        (_step >= 5 && _warmupWall.elapsedMilliseconds >= config.maxWarmupMs);
    if (warmupDone) {
      _warmupWall.stop();
      _measuring = true;
      _measureWall.start();
      onStartMeasure(
        SchedulerBinding.instance.platformDispatcher.frameData.frameNumber,
      );
    }
  }

  void _measureDrawCallsNow() {
    // Capture queue metadata before Flut5Painter executes and clears it.
    final queue = flut5.renderQueue;
    queue.flushPending();
    _queueItemCount = queue.itemCount;
    _trailSnapshotActive = !queue.lastBackgroundIsOpaqueFullCanvas;

    final rec = ui.PictureRecorder();
    final inner = Canvas(rec, Rect.fromLTWH(0, 0, width, height));
    final counter = CountingCanvas(inner);
    queue.execute(counter);
    rec.endRecording().dispose();
    _drawCallSummary = counter.toJson();
  }

  Future<void> _emitReport() async {
    var timings = readTimings();
    if (kIsWasm && timings.build.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      timings = readTimings();
    }
    final elapsedSec = _measureWall.elapsedMicroseconds / 1e6;
    final uiFps = elapsedSec > 0 ? _measuredCount / elapsedSec : 0.0;
    final avgFps = kIsWasm
        ? _finishedFramesPerSecond(timings.rasterFinishUs)
        : uiFps;
    final buildStats = _stats(timings.build);
    final rasterStats = _stats(timings.raster);
    final totalStats = _stats(timings.totalSpan);
    final drawStats = _stats(_drawMs);

    final avgBuild = (buildStats['avg'] as double);
    final avgRaster = (rasterStats['avg'] as double);
    final avgFrameWork = kIsWeb && !kIsWasm
        ? (avgBuild + avgRaster)
        : (avgBuild > avgRaster ? avgBuild : avgRaster);
    final theoreticalFps = avgFrameWork > 0 ? 1000.0 / avgFrameWork : 0.0;

    final subStats = <String, Object>{
      for (final e in _subTimings.entries) e.key: _stats(e.value),
    };

    final payload = <String, Object?>{
      'scenario': spec.id,
      'title': spec.title,
      'category': spec.category,
      'seed': spec.seed,
      'element_count': spec.elementCount,
      'is_trail': spec.isTrail,
      'env': {
        'kIsWeb': kIsWeb,
        'kIsWasm': kIsWasm,
        'kDebugMode': kDebugMode,
        'kProfileMode': kProfileMode,
        'logical_width': width,
        'logical_height': height,
        'device_pixel_ratio': flut5.devicePixelRatio,
        'frame_rate_cap': flut5.frameRateCap,
      },
      'frames': {
        'warmup': _step - _measuredCount,
        'measured': _measuredCount,
        'wall_seconds': double.parse(elapsedSec.toStringAsFixed(3)),
      },
      'fps': {
        'avg_fps': double.parse(avgFps.toStringAsFixed(2)),
        if (kIsWasm) 'ui_fps': double.parse(uiFps.toStringAsFixed(2)),
        'theoretical_fps': double.parse(theoreticalFps.toStringAsFixed(2)),
      },
      'timings_ms': {
        'build': buildStats,
        'raster': rasterStats,
        'total_span': totalStats,
        'draw': drawStats,
        'interval': _stats(_intervalMs),
        if (subStats.isNotEmpty) 'sub_phases': subStats,
      },
      'draw_calls': {
        'queue_items': _queueItemCount,
        'trail_snapshot_active': _trailSnapshotActive,
        ...?_drawCallSummary,
      },
      'trail_snapshot': {
        'physical_size': flut5.frameSnapshotLastPhysicalSize == null
            ? null
            : [
                flut5.frameSnapshotLastPhysicalSize!.$1,
                flut5.frameSnapshotLastPhysicalSize!.$2,
              ],
        'calibrated_factor': flut5.frameSnapshotCalibratedFactor,
        'calibration_outcome': flut5.frameSnapshotCalibrationOutcome,
        'last_capture_ms': flut5.frameSnapshotLastCaptureMs,
        'dropped_count': flut5.frameSnapshotDroppedCount,
      },
    };
    final json = jsonEncode(payload);
    if (!writeNativeResult('${spec.id}.json', utf8.encode(json))) {
      // ignore: avoid_print
      print('BENCH_JSON:$json');
    }
    onFinished();
  }

  static double _finishedFramesPerSecond(List<int> rasterFinishUs) {
    if (rasterFinishUs.length < 2) return 0;
    final spanUs = rasterFinishUs.last - rasterFinishUs.first;
    return spanUs > 0 ? (rasterFinishUs.length - 1) * 1e6 / spanUs : 0;
  }

  @override
  void dispose() {
    _scenario.disposeScenario();
    super.dispose();
  }
}
