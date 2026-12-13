import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show SynchronousFuture, ValueListenable;
import 'package:flutter/material.dart';
import 'package:video_compress/video_compress.dart';

import '../../app/scrapbook.dart';
import 'album_api.dart';
import 'album_widgets.dart';
import '../media/compression.dart';
import 'post_editor.dart';
import 'post_screen.dart';

enum _PostSource { camera, library }

typedef _AlbumMedia = ({AlbumRow post, AlbumRow item});

class AlbumScreen extends StatefulWidget {
  const AlbumScreen(
    this.api, {
    super.key,
    this.active = true,
    this.refreshRequests,
    this.updateBanner,
  });
  final AlbumApi api;
  final bool active;
  final ValueListenable<int>? refreshRequests;
  final Widget? updateBanner;

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  late Future<(List<AlbumRow>, AlbumRow)> album = load();
  String? child;
  int? year;
  int? selectedMonth;
  bool forward = true;
  final more = <AlbumRow>[];
  String? page;
  bool loadingMore = false;
  bool paginationFailed = false;
  (int, int)? visiblePage;
  bool busy = false;
  Timer? refreshTimer;
  bool refreshing = false;
  bool refreshAgain = false;

  @override
  void initState() {
    super.initState();
    widget.refreshRequests?.addListener(scheduleRefresh);
  }

  @override
  void didUpdateWidget(covariant AlbumScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshRequests != oldWidget.refreshRequests) {
      oldWidget.refreshRequests?.removeListener(scheduleRefresh);
      widget.refreshRequests?.addListener(scheduleRefresh);
    }
    if (widget.active && !oldWidget.active) scheduleRefresh();
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    widget.refreshRequests?.removeListener(scheduleRefresh);
    super.dispose();
  }

  Future<(List<AlbumRow>, AlbumRow)> load() async {
    final filter = child;
    final result = await Future.wait([
      widget.api.get('children'),
      widget.api.get('posts', query: {'child': ?filter}),
    ]);
    final children = rows(result[0]['children']);
    if (filter != null && !children.any((item) => item['id'] == filter)) {
      return (children, await widget.api.get('posts'));
    }
    return (children, result[1]);
  }

  void reload() => setState(() {
    refreshTimer?.cancel();
    more.clear();
    page = null;
    loadingMore = false;
    paginationFailed = false;
    album = load();
  });

  void scheduleRefresh() {
    refreshTimer?.cancel();
    // A notification tap and app resume can request the same refresh.
    refreshTimer = Timer(const Duration(milliseconds: 300), refresh);
  }

  Future<void> refresh() async {
    if (refreshing) {
      refreshAgain = true;
      return;
    }
    refreshing = true;
    final previous = album;
    final filter = child;
    try {
      final result = await load();
      final (children, feed) = result;
      final effectiveFilter = children.any((item) => item['id'] == filter)
          ? filter
          : null;
      final refreshedMore = <AlbumRow>[];
      var next = feed['next'] as String;
      final cursors = <String>{};
      // Keep as many older posts loaded as before the refresh.
      while (mounted &&
          previous == album &&
          filter == effectiveFilter &&
          refreshedMore.length < more.length &&
          next.isNotEmpty &&
          cursors.add(next)) {
        final result = await widget.api.get(
          'posts',
          query: {'cursor': next, 'child': ?effectiveFilter},
        );
        refreshedMore.addAll(rows(result['posts']));
        next = result['next'] as String;
      }
      if (!mounted || previous != album || filter != child) return;
      setState(() {
        child = effectiveFilter;
        more
          ..clear()
          ..addAll(refreshedMore);
        page = cursors.contains(next) ? '' : next;
        loadingMore = false;
        paginationFailed = false;
        album = SynchronousFuture(result);
      });
    } catch (_) {
      // Keep the displayed album available if an automatic refresh fails.
    } finally {
      refreshing = false;
      if (mounted && refreshAgain) {
        refreshAgain = false;
        scheduleRefresh();
      }
    }
  }

  DateTime? captured(AlbumRow post) =>
      DateTime.tryParse(post['capturedAt'] as String? ?? '') ??
      DateTime.tryParse(post['createdAt'] as String? ?? '')?.toLocal();

  Future<void> loadMore(String next) async {
    if (!widget.active || loadingMore || (page != null && page != next)) return;
    final requestAlbum = album;
    setState(() {
      loadingMore = true;
      paginationFailed = false;
    });
    try {
      final result = await widget.api.get(
        'posts',
        query: {'cursor': next, 'child': ?child},
      );
      if (!mounted || album != requestAlbum) return;
      setState(() {
        more.addAll(rows(result['posts']));
        final cursor = result['next'] as String;
        page = cursor == next ? '' : cursor;
        loadingMore = false;
      });
    } catch (_) {
      if (!mounted || album != requestAlbum) return;
      setState(() {
        paginationFailed = true;
        loadingMore = false;
      });
    }
  }

  Widget paginationFooter(String next, (int, int) view) {
    final requestAlbum = album;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        // The footer enters the viewport's cache shortly before it is visible.
        if (constraints.remainingCacheExtent > 0 &&
            widget.active &&
            !loadingMore &&
            !paginationFailed) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                album == requestAlbum &&
                visiblePage == view &&
                !paginationFailed) {
              loadMore(next);
            }
          });
        }
        return SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: paginationFailed
                  ? OutlinedButton(
                      onPressed: () => loadMore(next),
                      child: const Text('読み込みを再試行'),
                    )
                  : SizedBox(
                      width: 22,
                      height: 22,
                      child: loadingMore
                          ? const CircularProgressIndicator(
                              strokeWidth: 2,
                              semanticsLabel: '写真を読み込み中',
                            )
                          : null,
                    ),
            ),
          ),
        );
      },
    );
  }

  Future<void> addPost(List<AlbumRow> children) async {
    if (busy) return;
    setState(() => busy = true);
    Compressed? selected;
    try {
      final source = await showModalBottomSheet<_PostSource>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('カメラで撮影'),
                onTap: () => Navigator.pop(context, _PostSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('ライブラリから選択'),
                onTap: () => Navigator.pop(context, _PostSource.library),
              ),
            ],
          ),
        ),
      );
      if (!mounted || source == null) return;
      final compression = Compression();
      selected = source == _PostSource.camera
          ? await compression.capturePhoto()
          : await compression.pickMedia();
    } catch (failure) {
      if (mounted) showFailure(context, failure);
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (selected == null || !mounted) return;
    final posted = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            PostEditor(widget.api, children, selectedMedia: selected),
      ),
    );
    if (posted == true && mounted) {
      year = null;
      selectedMonth = null;
      reload();
    }
  }

  Future<void> openPost(
    List<_AlbumMedia> media,
    List<AlbumRow> children,
    _AlbumMedia selected,
  ) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PostPages(
          widget.api,
          children,
          entries: [
            for (final entry in media)
              (
                post: entry.post['id'] as String,
                media: entry.item['id'] as String,
              ),
          ],
          initial: media.indexOf(selected),
        ),
      ),
    );
    if (changed == true && mounted) reload();
  }

  String childAge(AlbumRow item) {
    final age = ageAt(
      item['birthday'] as String,
      dateLabel(DateTime.now()),
      includeZeroYears: true,
    );
    return age.isEmpty ? '誕生予定' : age;
  }

  Future<void> pickChild(List<AlbumRow> children) async {
    final value = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('すべての子ども'),
              selected: child == null,
              onTap: () => Navigator.pop(context, ''),
            ),
            for (final item in children)
              ListTile(
                leading: ChildAvatar(item['avatar'] as String?, radius: 16),
                title: Text(item['name'] as String),
                subtitle: Text(childAge(item)),
                selected: child == item['id'],
                onTap: () => Navigator.pop(context, item['id'] as String),
              ),
          ],
        ),
      ),
    );
    if (value == null || !mounted || value == (child ?? '')) return;
    child = value.isEmpty ? null : value;
    selectedMonth = null;
    reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: album,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError) {
        return Scaffold(
          appBar: AppBar(title: const Text('アルバム')),
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(errorLabel(snapshot.error)),
                TextButton(onPressed: reload, child: const Text('再試行')),
              ],
            ),
          ),
        );
      }

      final (children, feed) = snapshot.data!;
      if (child != null && !children.any((item) => item['id'] == child)) {
        child = null;
      }
      final posts = [...rows(feed['posts']), ...more];
      final next = page ?? feed['next'] as String;
      final years = <int>{
        DateTime.now().year,
        if (year case final selected?) selected,
        for (final post in posts)
          if (captured(post) case final date?) date.year,
      }.toList()..sort((a, b) => b.compareTo(a));
      final visibleYear =
          year ??
          (posts.isEmpty
              ? DateTime.now().year
              : years.firstWhere(
                  (candidate) =>
                      posts.any((post) => captured(post)?.year == candidate),
                  orElse: () => DateTime.now().year,
                ));
      final months = <int, List<_AlbumMedia>>{};
      final dated =
          [
            for (final post in posts)
              if (captured(post) case final date?) (post: post, date: date),
          ]..sort((a, b) {
            final byCapture = a.date.compareTo(b.date);
            if (byCapture != 0) return byCapture;
            final byCreation = (a.post['createdAt'] as String? ?? '').compareTo(
              b.post['createdAt'] as String? ?? '',
            );
            if (byCreation != 0) return byCreation;
            return (a.post['id'] as String).compareTo(b.post['id'] as String);
          });
      final allMedia = <_AlbumMedia>[
        for (final entry in dated)
          for (final item in rows(entry.post['media']))
            (post: entry.post, item: item),
      ];
      for (final entry in dated) {
        if (entry.date.year != visibleYear) continue;
        final group = months.putIfAbsent(entry.date.month, () => []);
        for (final item in rows(entry.post['media'])) {
          group.add((post: entry.post, item: item));
        }
      }
      final now = DateTime.now();
      final month =
          selectedMonth ??
          months.keys.lastOrNull ??
          (visibleYear == now.year ? now.month : 12);
      final view = (visibleYear, month);
      visiblePage = view;
      final photos = months[month] ?? const <_AlbumMedia>[];
      final selectedChild = children
          .where((item) => item['id'] == child)
          .firstOrNull;
      return Scaffold(
        floatingActionButton: widget.api.family.canPost
            ? FloatingActionButton.extended(
                backgroundColor: scrapbookInk,
                foregroundColor: Colors.white,
                onPressed: busy ? null : () => addPost(children),
                icon: const Icon(Icons.add),
                label: const Text('追加'),
              )
            : null,
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 4, 3),
              child: Row(
                children: [
                  Transform.rotate(
                    angle: -.055,
                    child: ColoredBox(
                      color: scrapbookTape,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<int>(
                            value: visibleYear,
                            style: const TextStyle(
                              color: scrapbookInk,
                              fontWeight: FontWeight.bold,
                            ),
                            items: [
                              for (final value in years)
                                DropdownMenuItem(
                                  value: value,
                                  child: Text('$value年'),
                                ),
                            ],
                            onChanged: (value) => setState(() {
                              year = value;
                              selectedMonth = null;
                            }),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (children.isNotEmpty)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: busy ? null : () => pickChild(children),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (selectedChild != null) ...[
                              ChildAvatar(
                                selectedChild['avatar'] as String?,
                                radius: 12,
                              ),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: Text(
                                selectedChild == null
                                    ? 'すべての子ども'
                                    : '${selectedChild['name']}  ${childAge(selectedChild)}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(Icons.expand_more, size: 16),
                          ],
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  IconButton(
                    tooltip: 'アルバムを更新',
                    onPressed: busy ? null : reload,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ),
            if (widget.updateBanner case final banner?) banner,
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 6, 8, 0),
              child: DefaultTabController(
                key: ValueKey(view),
                length: 12,
                initialIndex: month - 1,
                child: TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: scrapbookEdge,
                  indicatorColor: Colors.transparent,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                  onTap: (index) {
                    final value = index + 1;
                    if (value == month) return;
                    setState(() {
                      forward = value > month;
                      selectedMonth = value;
                    });
                  },
                  tabs: [
                    for (var value = 1; value <= 12; value++)
                      Tab(
                        height: 42,
                        child: Container(
                          alignment: Alignment.center,
                          width: 54,
                          decoration: BoxDecoration(
                            color: value == month
                                ? scrapbookInk
                                : scrapbookTape,
                            border: Border.all(color: scrapbookEdge),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(6),
                            ),
                          ),
                          child: Text(
                            '$value月',
                            style: TextStyle(
                              color: value == month
                                  ? Colors.white
                                  : scrapbookInk,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: PaperTurn(
                forward: forward,
                child: ColoredBox(
                  key: ValueKey(view),
                  color: scrapbookPaper,
                  child: CustomScrollView(
                    slivers: [
                      if (photos.isEmpty && next.isEmpty)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: Text('この月の投稿はまだありません。')),
                          ),
                        ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 175,
                                crossAxisSpacing: 9,
                                mainAxisSpacing: 9,
                                childAspectRatio: .91,
                              ),
                          itemCount: photos.length,
                          itemBuilder: (context, index) {
                            final entry = photos[index];
                            final id = entry.post['id'] as String;
                            final date = captured(entry.post);
                            return _MediaTile(
                              key: ValueKey((id, entry.item['id'])),
                              api: widget.api,
                              postId: id,
                              item: entry.item,
                              date: date == null
                                  ? ''
                                  : '${date.month}月${date.day}日',
                              details: () =>
                                  openPost(allMedia, children, entry),
                            );
                          },
                        ),
                      ),
                      if (next.isNotEmpty) paginationFooter(next, view),
                      if (busy)
                        const SliverToBoxAdapter(
                          child: LinearProgressIndicator(),
                        ),
                      const SliverToBoxAdapter(child: SizedBox(height: 72)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _MediaTile extends StatefulWidget {
  const _MediaTile({
    super.key,
    required this.api,
    required this.postId,
    required this.item,
    required this.details,
    required this.date,
  });
  final AlbumApi api;
  final String postId;
  final AlbumRow item;
  final VoidCallback details;
  final String date;

  @override
  State<_MediaTile> createState() => _MediaTileState();
}

class _MediaTileState extends State<_MediaTile> {
  bool get video => widget.item['type'] == 'video/mp4';
  late final Future<Uint8List?> thumbnail = load();

  Future<Uint8List?> load() async {
    final id = widget.item['id'] as String;
    if (!video) return widget.api.photo(widget.postId, id);
    final data = await widget.api.media(widget.postId, id);
    if (!mounted) return null;
    final temp = await Directory.systemTemp.createTemp('sukusuku-thumb-');
    try {
      final file = await File('${temp.path}/thumb.mp4').writeAsBytes(data);
      return await VideoCompress.getByteThumbnail(file.path, quality: 45);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0xFFFFF6E4),
        boxShadow: [BoxShadow(color: scrapbookEdge, offset: Offset(1, 2))],
      ),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FutureBuilder<Uint8List?>(
                    future: thumbnail,
                    builder: (context, snapshot) {
                      final bytes = snapshot.data;
                      return bytes == null
                          ? ColoredBox(
                              color: colors.surfaceContainerHighest,
                              child: Icon(
                                video
                                    ? Icons.videocam_outlined
                                    : Icons.photo_outlined,
                                color: colors.onSurfaceVariant,
                              ),
                            )
                          : Image.memory(
                              bytes,
                              fit: BoxFit.cover,
                              cacheWidth:
                                  (150 * MediaQuery.devicePixelRatioOf(context))
                                      .round(),
                              excludeFromSemantics: true,
                            );
                    },
                  ),
                  if (video)
                    const Center(
                      child: CircleAvatar(
                        backgroundColor: Colors.black54,
                        child: Icon(Icons.play_arrow, color: Colors.white),
                      ),
                    ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: widget.details,
                      child: Semantics(label: video ? '動画を開く' : '写真を開く'),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              widget.date,
              maxLines: 1,
              style: const TextStyle(fontSize: 12, color: scrapbookInk),
            ),
          ],
        ),
      ),
    );
  }
}
