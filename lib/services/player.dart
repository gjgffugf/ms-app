import 'dart:async';
import 'dart:math' as math;
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import '../core/models.dart';
import '../state/app_state.dart';
import 'artwork.dart';
import 'lx_source.dart';
import 'search.dart';

late MusicAudioHandler audioHandler;

MediaItem mediaItemOf(Track t, String? art) => MediaItem(
      id: t.key,
      title: t.name.isEmpty ? '未知歌曲' : t.name,
      artist: t.singer.isEmpty ? '未知歌手' : t.singer,
      album: t.album,
      duration: t.durationMs > 0 ? Duration(milliseconds: t.durationMs) : null,
      artUri: (art != null && art.startsWith('http')) ? Uri.tryParse(art) : null,
    );

/// audio_service 后台音频处理器：通知栏 / 锁屏 / 耳机按键 / 蓝牙车载
class MusicAudioHandler extends BaseAudioHandler with SeekHandler {
  final AudioPlayer _player = AudioPlayer();
  VoidCallback? onSkipNext;
  VoidCallback? onSkipPrevious;

  MusicAudioHandler() {
    _player.playbackEventStream.listen(_broadcast, onError: (_) {});
    _player.processingStateStream.listen((s) {
      if (s == ProcessingState.completed) onSkipNext?.call();
    });
  }

  Future<void> load(String url, MediaItem item, {bool autoplay = true}) async {
    mediaItem.add(item);
    await _player.setAudioSource(AudioSource.uri(Uri.parse(url), tag: item.id));
    if (autoplay) await _player.play();
  }

  @override Future<void> play() => _player.play();
  @override Future<void> pause() => _player.pause();
  @override Future<void> seek(Duration p) => _player.seek(p);
  @override Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }
  @override Future<void> skipToNext() async => onSkipNext?.call();
  @override Future<void> skipToPrevious() async => onSkipPrevious?.call();
  @override Future<void> fastForward() async =>
      _player.seek(_player.position + const Duration(seconds: 15));
  @override Future<void> rewind() async {
    final p = _player.position - const Duration(seconds: 15);
    await _player.seek(p.isNegative ? Duration.zero : p);
  }

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<bool> get playingStream => _player.playingStream;
  Duration get position => _player.position;
  bool get playing => _player.playing;
  Future<void> setVolume(double v) => _player.setVolume(v);

  void _broadcast(PlaybackEvent e) {
    const states = <ProcessingState, AudioProcessingState>{
      ProcessingState.idle: AudioProcessingState.idle,
      ProcessingState.loading: AudioProcessingState.loading,
      ProcessingState.buffering: AudioProcessingState.buffering,
      ProcessingState.ready: AudioProcessingState.ready,
      ProcessingState.completed: AudioProcessingState.completed,
    };
    playbackState.add(playbackState.valueOrNull?.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        MediaControl.rewind,
        _player.playing ? MediaControl.pause : MediaControl.play,
        MediaControl.fastForward,
        MediaControl.skipToNext,
      ],
      androidCompactActionIndices: const [0, 2, 4],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
      },
      processingState: states[_player.processingState] ?? AudioProcessingState.idle,
      playing: _player.playing,
      updatePosition: e.updatePosition,
      bufferedPosition: e.bufferedPosition,
      speed: _player.speed,
    ) ?? PlaybackState(
      controls: [MediaControl.play],
      playing: _player.playing,
      updatePosition: e.updatePosition,
      processingState: states[_player.processingState] ?? AudioProcessingState.idle,
    ));
  }
}

enum RepeatMode { off, all, one }

/// UI 侧的播放队列 / 音质 / 歌词 / 睡眠定时控制器
class PlayerController extends ChangeNotifier {
  final AppState app;
  final LxSource source;
  final ArtworkService artwork;
  final SearchService search = SearchService();

  PlayerController({required this.app, required this.source, required this.artwork}) {
    audioHandler.onSkipNext = next;
    audioHandler.onSkipPrevious = previous;
    _subs = [
      audioHandler.positionStream.listen((p) {
        _position = p;
        final now = DateTime.now();
        if (now.difference(_lastPosNotify).inMilliseconds >= 220) {
          _lastPosNotify = now;
          notifyListeners();
        }
      }),
      audioHandler.durationStream.listen((d) { _duration = d ?? Duration.zero; notifyListeners(); }),
      audioHandler.playingStream.listen((v) { _playing = v; notifyListeners(); }),
    ];
    audioHandler.setVolume(app.volume);
  }

  late final List<StreamSubscription<dynamic>> _subs;
  DateTime _lastPosNotify = DateTime.fromMillisecondsSinceEpoch(0);
  List<Track> _queue = [];
  int _index = -1;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool loading = false;
  String? notice;
  String? coverUrl;
  List<LyricLine> lyrics = [];
  RepeatMode repeat = RepeatMode.all;
  bool shuffle = false;
  Timer? _sleepTimer;
  Duration? sleepLeft;

  List<Track> get queue => List.unmodifiable(_queue);
  int get index => _index;
  Track? get current => (_index >= 0 && _index < _queue.length) ? _queue[_index] : null;
  bool get playing => _playing;
  Duration get position => _position;
  Duration get duration => _duration;
  Stream<Duration> get positionStream => audioHandler.positionStream;
  Stream<Duration?> get durationStream => audioHandler.durationStream;
  Stream<bool> get playingStream => audioHandler.playingStream;

  String effectiveQuality(String src) {
    final list = source.availableQualities(src);
    if (list.contains(app.quality)) return app.quality;
    for (final q in ['320k', 'flac', '128k']) {
      if (list.contains(q)) return q;
    }
    return list.isNotEmpty ? list.first : '128k';
  }

  Future<void> playTrack(Track t, {List<Track>? queue}) async {
    _queue = List<Track>.from(queue ?? [t]);
    _index = _queue.indexWhere((e) => e.key == t.key);
    if (_index < 0) { _queue.insert(0, t); _index = 0; }
    await _loadCurrent(autoplay: true);
  }

  Future<void> playQueue(List<Track> list) async {
    if (list.isEmpty) return;
    _queue = List<Track>.from(list);
    _index = 0;
    await _loadCurrent(autoplay: true);
  }

  Future<void> enqueue(Track t, {bool next = false}) async {
    if (next && _index >= 0) {
      _queue.insert(_index + 1, t);
    } else {
      _queue.add(t);
    }
    if (_index < 0) { _index = 0; await _loadCurrent(autoplay: false); }
    notifyListeners();
  }

  Future<void> removeAt(int i) async {
    if (i < 0 || i >= _queue.length) return;
    _queue.removeAt(i);
    if (i < _index) _index--;
    if (_queue.isEmpty) { _index = -1; await audioHandler.stop(); }
    else if (i == _index) { _index = _index.clamp(0, _queue.length - 1); await _loadCurrent(autoplay: _playing); }
    notifyListeners();
  }

  Future<void> _loadCurrent({bool autoplay = true, Duration? seekTo}) async {
    final t = current;
    if (t == null) return;
    loading = true;
    notice = null;
    lyrics = [];
    coverUrl = normalizeArtUrl(t.cover) ?? t.cover;
    notifyListeners();
    try {
      final q = effectiveQuality(t.source);
      final url = await source.musicUrl(t, q);
      var art = coverUrl;
      if (art == null || art.isEmpty) {
        try { art = await source.pic(t); } catch (_) {}
        art ??= (t.source == 'kg' && (t.hash ?? '').isNotEmpty)
            ? await search.kugouCover(t.hash!)
            : null;
        coverUrl = normalizeArtUrl(art) ?? art;
      }
      var resolvedArt = normalizeArtUrl(coverUrl);
      if (resolvedArt == null) {
        try { resolvedArt = normalizeArtUrl(await artwork.resolve(t)); } catch (_) {}
      }
      if (resolvedArt != null) {
        unawaited(artwork.accept(t, resolvedArt));
        coverUrl = resolvedArt;
        if (resolvedArt != t.cover && _index >= 0 && _index < _queue.length) {
          _queue[_index] = t.copyWith(cover: resolvedArt);
          app.updateCover(t.key, resolvedArt);
        }
      }
      await audioHandler.load(url, mediaItemOf(t, resolvedArt), autoplay: autoplay);
      if (seekTo != null && seekTo > Duration.zero) await audioHandler.seek(seekTo);
      app.addRecent(t);
      loading = false;
      notifyListeners();
      unawaited(_loadLyrics(t));
    } catch (e) {
      loading = false;
      notice = '获取播放链接失败：${e.toString().replaceFirst('Exception: ', '')}';
      notifyListeners();
    }
  }

  Future<void> _loadLyrics(Track t) async {
    String? raw;
    if (t.source == 'wy') {
      raw = await search.neteaseLyric(t.id);
    } else {
      try { raw = await source.lyric(t); } catch (_) {}
    }
    if (current?.key == t.key) {
      lyrics = parseLrc(raw);
      notifyListeners();
    }
  }

  Future<void> next() async {
    if (_queue.isEmpty) return;
    if (repeat == RepeatMode.one && !shuffle) {
      await _loadCurrent(autoplay: true);
      return;
    }
    if (shuffle && _queue.length > 1) {
      var i = _index;
      while (i == _index) i = math.Random().nextInt(_queue.length);
      _index = i;
    } else {
      _index = (_index + 1) % _queue.length;
      if (_index == 0 && repeat == RepeatMode.off) {
        await audioHandler.pause();
        await audioHandler.seek(Duration.zero);
        notifyListeners();
        return;
      }
    }
    await _loadCurrent(autoplay: true);
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;
    if (audioHandler.position > const Duration(seconds: 3)) {
      await audioHandler.seek(Duration.zero);
      return;
    }
    _index = (_index - 1 + _queue.length) % _queue.length;
    await _loadCurrent(autoplay: true);
  }

  Future<void> toggle() async {
    if (current == null) return;
    if (_playing) await audioHandler.pause();
    else await audioHandler.play();
  }

  Future<void> seek(Duration p) => audioHandler.seek(p);

  Future<void> setQuality(String q) async {
    app.quality = q;
    if (current == null) return;
    final pos = audioHandler.position;
    await _loadCurrent(autoplay: _playing, seekTo: pos);
  }

  void setRepeat(RepeatMode m) { repeat = m; notifyListeners(); }
  void toggleShuffle() { shuffle = !shuffle; notifyListeners(); }
  Future<void> setVolume(double v) async { app.volume = v; await audioHandler.setVolume(v); notifyListeners(); }

  void setSleepTimer(Duration? d) {
    _sleepTimer?.cancel();
    sleepLeft = d;
    if (d == null) { notifyListeners(); return; }
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) async {
      final left = (sleepLeft ?? Duration.zero) - const Duration(seconds: 1);
      sleepLeft = left.isNegative ? Duration.zero : left;
      if (sleepLeft == Duration.zero) {
        t.cancel();
        await audioHandler.pause();
        sleepLeft = null;
      }
      notifyListeners();
    });
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) s.cancel();
    _sleepTimer?.cancel();
    super.dispose();
  }
}
