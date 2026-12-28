part of 'now_playing_page.dart';

/// The player for videos: the picture on the whole screen, and everything else on top of it when it is wanted.
final class _VideoView extends ConsumerStatefulWidget {
  const _VideoView(this.item, {super.key});

  final MediaItem item;

  @override
  ConsumerState<_VideoView> createState() => _VideoViewState();
}

final class _VideoViewState extends ConsumerState<_VideoView> with WidgetsBindingObserver {
  static const _step = Duration(seconds: 10);

  late final PlayerEngine _engine = ref.read(engineProvider);
  late final PlaybackController _player = ref.read(playbackProvider.notifier);

  /// `null` where the engine has no pictures.
  VideoController? _video;

  bool _controls = true;
  bool _locked = false;
  bool _floating = false;
  bool _canFloat = false;
  bool _landscape = false;
  BoxFit _fit = BoxFit.contain;
  Timer? _hideTimer;

  /// What a gesture is doing right now.
  String? _hint;
  Timer? _hintTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_engine case final VideoPlayback engine) _video = engine.showVideo();
    ScreenControl.onFloating((floating) => setState(() => _floating = floating));
    ScreenControl.canFloat().then((can) {
      if (mounted) setState(() => _canFloat = can);
    });
    ScreenControl.brightness().then((value) => _systemBrightness = value ?? 0.5);
    _hideSoon();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _hintTimer?.cancel();
    if (_engine case final VideoPlayback engine) {
      engine.hideVideo();
      forgetTracks(engine);
    }
    ScreenControl.onFloating(null);
    if (_brightness != null) ScreenControl.setBrightness(null);
    // What comes next would otherwise be too quiet for no visible reason.
    if (_volume != 1) _engine.setVolume(1);
    if (_fasterThan case final speed?) Future.microtask(() => _player.setSpeed(speed, kind: MediaKind.video));
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// In the background only the sound goes on.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_engine case final VideoPlayback engine) {
      if (state == AppLifecycleState.hidden) engine.hideVideo();
      if (state == AppLifecycleState.resumed) engine.showVideo();
    }
  }

  void _hideSoon() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      // A screen reader could not find what is not there.
      if (!mounted || MediaQuery.accessibleNavigationOf(context) || !ref.read(playbackProvider).playing) return;
      if (ModalRoute.isCurrentOf(context) ?? true) _show(controls: false);
    });
  }

  void _show({required bool controls}) {
    setState(() => _controls = controls);
    SystemChrome.setEnabledSystemUIMode(controls ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
    controls ? _hideSoon() : _hideTimer?.cancel();
  }

  void _say(String? hint) {
    _hintTimer?.cancel();
    setState(() => _hint = hint);
    _hintTimer = Timer(const Duration(milliseconds: 800), () => setState(() => _hint = null));
  }

  // ---- Gestures. Every one of them has a button or a setting of the system that does the same.

  Offset _doubleTap = Offset.zero;
  Offset? _dragStart;
  Axis? _axis;
  bool _zooming = false;

  /// Where dragging sideways will lead.
  Duration? _target;
  Duration _targetStart = Duration.zero;

  double _volume = 1;
  double? _brightness;
  double _systemBrightness = 0.5;
  double _valueStart = 0;

  /// The speed before the finger was held down.
  double? _fasterThan;

  void _jump() {
    final back = _doubleTap.dx < MediaQuery.sizeOf(context).width / 2;
    _player.seekBy(back ? -_step : _step);
    _say(back ? '−10 s' : '+10 s');
  }

  void _startDrag(ScaleStartDetails details) {
    _dragStart = details.localFocalPoint;
    _axis = null;
    _target = null;
    _zooming = details.pointerCount > 1;
  }

  void _drag(ScaleUpdateDetails details) {
    if (details.pointerCount > 1) _zooming = true;
    if (_zooming) {
      if (details.scale > 1.15) setState(() => _fit = BoxFit.cover);
      if (details.scale < 0.87) setState(() => _fit = BoxFit.contain);
      return;
    }
    final l10n = AppLocalizations.of(context);
    final size = MediaQuery.sizeOf(context);
    final moved = details.localFocalPoint - _dragStart!;
    if (_axis == null) {
      if (moved.distance < 16) return;
      _axis = moved.dx.abs() > moved.dy.abs() ? Axis.horizontal : Axis.vertical;
      final left = _dragStart!.dx < size.width / 2;
      _targetStart = ref.read(positionProvider);
      _valueStart = left ? _brightness ?? _systemBrightness : _volume;
    }
    if (_axis == Axis.horizontal) {
      final total = ref.read(durationProvider);
      // The width of the screen is a minute and a half, however long the video is.
      final target = _targetStart + const Duration(seconds: 90) * (moved.dx / size.width);
      _target = target < Duration.zero ? Duration.zero : (total > Duration.zero && target > total ? total : target);
      return _say(formatDuration(_target!));
    }
    final value = (_valueStart - moved.dy / (size.height * 0.7)).clamp(0.0, 1.0);
    final percent = '${(value * 100).round()} %';
    if (_dragStart!.dx < size.width / 2) {
      _brightness = value;
      _say('${l10n.brightness} $percent');
      ScreenControl.setBrightness(value);
    } else {
      _volume = value;
      _say('${l10n.volume} $percent');
      _engine.setVolume(value);
    }
  }

  void _endDrag(ScaleEndDetails _) {
    if (_target case final target?) _player.seek(target);
    _target = null;
  }

  void _fast({required bool on}) {
    if (on) {
      _fasterThan = ref.read(playbackProvider).speed;
      _player.setSpeed(_fasterThan! * 2);
      _say('${_fasterThan! * 2}×');
    } else if (_fasterThan case final speed?) {
      _fasterThan = null;
      _player.setSpeed(speed, kind: MediaKind.video);
    }
  }

  // ---- Buttons

  void _rotate() {
    _landscape = !_landscape;
    SystemChrome.setPreferredOrientations(
      _landscape ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : const [],
    );
    _hideSoon();
  }

  Future<void> _float() async {
    final state = _video?.player.state;
    await ScreenControl.float(state?.width ?? 16, state?.height ?? 9);
  }

  (IconData, String) _fitButton(AppLocalizations l10n) => switch (_nextFit) {
    BoxFit.cover => (Icons.crop, l10n.videoFill),
    BoxFit.fill => (Icons.aspect_ratio, l10n.videoStretch),
    _ => (Icons.fit_screen, l10n.videoFit),
  };

  BoxFit get _nextFit => _following(const [BoxFit.contain, BoxFit.cover, BoxFit.fill], _fit);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (accent, hue, contrast, gestures) = ref.watch(
      currentSettingsProvider.select((s) => (s.accent, s.accentHue, s.highContrast, s.videoGestures)),
    );
    final video = _video;
    final picture = video == null
        ? const ColoredBox(color: Colors.black)
        : Video(
            controller: video,
            fit: _fit,
            controls: NoVideoControls,
            pauseUponEnteringBackgroundMode: false,
            // Follows the text size of the system like everything else.
            subtitleViewConfiguration: SubtitleViewConfiguration(textScaler: MediaQuery.textScalerOf(context)),
          );
    // Too small for anything else.
    if (_floating) return ColoredBox(color: Colors.black, child: picture);
    final canGesture = gestures && !_locked;
    return Theme(
      data: auraTheme(Brightness.dark, accent: accent, accentHue: hue, amoled: true, highContrast: contrast),
      child: PopScope(
        canPop: !_locked,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(child: picture),
              Semantics(
                button: true,
                label: l10n.videoControls,
                onTap: () => _show(controls: !_controls),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: () => _show(controls: !_controls),
                  onDoubleTapDown: canGesture ? (details) => _doubleTap = details.localPosition : null,
                  onDoubleTap: canGesture ? _jump : null,
                  onLongPressStart: canGesture ? (_) => _fast(on: true) : null,
                  onLongPressEnd: canGesture ? (_) => _fast(on: false) : null,
                  onScaleStart: canGesture ? _startDrag : null,
                  onScaleUpdate: canGesture ? _drag : null,
                  onScaleEnd: canGesture ? _endDrag : null,
                ),
              ),
              if (_hint case final hint?)
                IgnorePointer(
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(12)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(hint, style: const TextStyle(color: Colors.white, fontSize: 20)),
                      ),
                    ),
                  ),
                ),
              if (_controls && _locked)
                SafeArea(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: _margin,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.lock_open),
                        label: Text(l10n.videoUnlock),
                        onPressed: () => setState(() => _locked = false),
                      ),
                    ),
                  ),
                )
              else if (_controls)
                // Below the theme, which is always dark here.
                Builder(builder: (context) => _buildControls(context, l10n)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControls(BuildContext context, AppLocalizations l10n) {
    const shade = Color(0xCC000000);
    final (fitIcon, fitLabel) = _fitButton(l10n);
    Widget button(IconData icon, String label, VoidCallback onPressed) =>
        IconButton(icon: Icon(icon), tooltip: label, onPressed: onPressed);
    // Touching a control keeps all of them there.
    return Listener(
      onPointerDown: (_) => _hideSoon(),
      child: Column(
        children: [
          ColoredBox(
            color: shade,
            child: SafeArea(
              bottom: false,
              child: Row(
                children: [
                  button(Icons.keyboard_arrow_down, l10n.close, () => Navigator.pop(context)),
                  Expanded(
                    child: Text(
                      widget.item.title,
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (!widget.item.isGuest)
                    button(Icons.more_horiz, l10n.more, () => showItemMenu(context, widget.item)),
                ],
              ),
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ColoredBox(
                color: shade,
                child: SafeArea(
                  top: false,
                  minimum: _margin,
                  child: SingleChildScrollView(
                    reverse: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const _ChapterName(),
                        const _SeekBar(),
                        _Transport(widget.item),
                        _Extras(
                          widget.item,
                          more: [
                            button(Icons.lock_outline, l10n.videoLock, () => setState(() => _locked = true)),
                            button(fitIcon, fitLabel, () => setState(() => _fit = _nextFit)),
                            button(Icons.screen_rotation, l10n.videoRotate, _rotate),
                            if (_canFloat) button(Icons.picture_in_picture_alt, l10n.videoFloat, _float),
                            button(Icons.subtitles_outlined, l10n.tracks, () => showTracks(context)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
