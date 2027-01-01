import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../services/lx_source.dart';
import '../../services/player.dart';
import '../../services/search.dart';
import '../glass.dart';
import '../widgets/sheets.dart';
import '../widgets/track_tile.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> with AutomaticKeepAliveClientMixin {
  final _ctrl = TextEditingController();
  final _service = SearchService();
  final _scroll = ScrollController();
  String _platform = 'all';
  List<Track> _results = [];
  int _page = 0;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;
  String _keyword = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 260) {
        _search(more: true);
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _search({bool more = false}) async {
    if (_loading) return;
    if (more && (!_hasMore || _results.isEmpty)) return;
    final kw = more ? _keyword : _ctrl.text.trim();
    if (kw.isEmpty) return;
    setState(() { _loading = true; _error = null; if (!more) { _page = 0; _keyword = kw; } });
    try {
      final page = more ? _page + 1 : 0;
      final list = await _service.search(kw, _platform, page);
      if (!mounted) return;
      setState(() {
        _page = page;
        if (more) _results.addAll(list); else _results = List<Track>.from(list);
        _hasMore = list.length >= 20;
        _loading = false;
        if (_results.isEmpty) _error = '没有找到相关歌曲，换个关键词试试';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = '搜索失败：$e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
          child: Row(children: [
            Expanded(child: Text('发现音乐',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: cs.onSurface))),
            Consumer<LxSource>(builder: (_, s, __) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: (s.ready ? Colors.green : cs.error).withOpacity(.13),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(s.status, style: TextStyle(fontSize: 11,
                  color: s.ready ? Colors.green.shade700 : cs.error, fontWeight: FontWeight.w600)),
            )),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: GlassSurface(
            radius: 18,
            blur: 12,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            force: isGlass(context),
            child: TextField(
              controller: _ctrl,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: '搜索歌曲 / 歌手',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: () => _search()),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            children: [
              for (final e in const [
                ('all', '全部'), ('wy', '网易云'), ('kg', '酷狗')
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
                  child: ChoiceChip(
                    label: Text(e.$2),
                    selected: _platform == e.$1,
                    onSelected: (_) {
                      setState(() => _platform = e.$1);
                      if (_keyword.isNotEmpty) _search();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _results.isEmpty
              ? Center(
                  child: _loading
                      ? const CircularProgressIndicator()
                      : Padding(
                          padding: const EdgeInsets.all(30),
                          child: Text(_error ?? '输入关键词，从网易云 / 酷狗获取歌曲 ID\n再交由星海音源解析播放',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, height: 1.7, color: cs.onSurface.withOpacity(.55))),
                        ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.only(top: 4, bottom: 96),
                  itemCount: _results.length + 1,
                  itemBuilder: (c, i) {
                    if (i == _results.length) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Center(child: Text(_loading ? '加载中…' : (_hasMore ? '上拉加载更多' : '已经到底啦'),
                            style: TextStyle(fontSize: 11.5, color: cs.onSurface.withOpacity(.5)))),
                      );
                    }
                    final t = _results[i];
                    final player = c.read<PlayerController>();
                    return TweenAnimationBuilder<double>(
                      key: ValueKey('${t.key}-$_page-$i'),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, child) => Opacity(
                        opacity: v,
                        child: Transform.translate(offset: Offset(0, 10 * (1 - v)), child: child),
                      ),
                      child: TrackTile(
                        track: t,
                        active: player.current?.key == t.key,
                        onTap: () => player.playTrack(t, queue: List<Track>.from(_results)),
                        onMore: () => showTrackSheet(c, t),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
