import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import 'fluid_mesh_fallback.dart';

/// Animated cover-fluid background throttled to 30fps with mesh fallback.
class CoverFluidBackground extends StatefulWidget {
  const CoverFluidBackground({
    super.key,
    this.playing = false,
    this.lyricScrim = 0.0,
    this.fallbackPalette,
    this.shaderAssetPath = 'assets/shaders/cover_fluid.frag',
  });

  final bool playing;
  final double lyricScrim;
  final List<Color>? fallbackPalette;
  final String shaderAssetPath;

  @override
  State<CoverFluidBackground> createState() => _CoverFluidBackgroundState();
}

class _CoverFluidBackgroundState extends State<CoverFluidBackground>
    with SingleTickerProviderStateMixin {
  static const double _initialPhase = 0.7;
  static const int _periodMs = 64000;
  static const int _frameIntervalMs = 33;

  late final Ticker _ticker;
  final ValueNotifier<double> _phaseNotifier = ValueNotifier<double>(
    _initialPhase,
  );

  Duration _lastTick = Duration.zero;
  int _elapsedMs = 0;
  ui.FragmentProgram? _program;
  final bool _coverTextureBound = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _loadShader();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant CoverFluidBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shaderAssetPath != oldWidget.shaderAssetPath) {
      _loadShader();
    }
    _syncTicker();
  }

  Future<void> _loadShader() async {
    try {
      final loaded = await ui.FragmentProgram.fromAsset(widget.shaderAssetPath);
      if (!mounted) return;
      setState(() {
        _program = loaded;
      });
    } on Object {
      if (!mounted) return;
      if (_program != null) {
        setState(() {
          _program = null;
        });
      }
    }
  }

  void _syncTicker() {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final shouldRun = widget.playing && !reduceMotion;
    if (shouldRun && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final deltaMs = (elapsed - _lastTick).inMilliseconds;
    if (deltaMs < _frameIntervalMs) return;

    _lastTick = elapsed;
    _elapsedMs = (_elapsedMs + deltaMs) % _periodMs;
    _phaseNotifier.value =
        _initialPhase + (_elapsedMs / _periodMs) * math.pi * 2.0;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _phaseNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        widget.fallbackPalette ?? FluidMeshFallbackPainter.defaultPalette;

    return RepaintBoundary(
      child: ValueListenableBuilder<double>(
        valueListenable: _phaseNotifier,
        builder: (context, phase, child) {
          final painter = (_program != null && _coverTextureBound)
              ? _CoverFluidShaderPainter(
                  program: _program!,
                  phase: phase,
                  lyricScrim: widget.lyricScrim,
                )
              : FluidMeshFallbackPainter(
                  phase: phase,
                  lyricScrim: widget.lyricScrim,
                  palette: palette,
                );
          return SizedBox.expand(child: CustomPaint(painter: painter));
        },
      ),
    );
  }
}

class _CoverFluidShaderPainter extends CustomPainter {
  const _CoverFluidShaderPainter({
    required this.program,
    required this.phase,
    required this.lyricScrim,
  });

  final ui.FragmentProgram program;
  final double phase;
  final double lyricScrim;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final shader = program.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, phase)
      ..setFloat(3, 1.0)
      ..setFloat(4, lyricScrim.clamp(0.0, 1.0))
      ..setFloat(5, 1.0);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _CoverFluidShaderPainter oldDelegate) {
    return program != oldDelegate.program ||
        phase != oldDelegate.phase ||
        lyricScrim != oldDelegate.lyricScrim;
  }
}
