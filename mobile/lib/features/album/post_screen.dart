import 'package:flutter/material.dart';

import '../../app/scrapbook.dart';
import '../family/member_avatar.dart';
import 'album_api.dart';
import 'album_widgets.dart';
import 'media_viewer.dart';
import 'post_editor.dart';

class PostPages extends StatefulWidget {
  const PostPages(
    this.api,
    this.children, {
    super.key,
    required this.entries,
    required this.initial,
  });

  final AlbumApi api;
  final List<AlbumRow> children;
  final List<({String post, String media})> entries;
  final int initial;

  @override
  State<PostPages> createState() => _PostPagesState();
}

class _PostPagesState extends State<PostPages> {
  late int current = widget.initial;
  bool forward = true;
  bool changed = false;
  final pointers = <int>{};
  Offset? swipeStart;
  bool zoomed = false;

  void turn(int step) {
    final target = current + step;
    if (target < 0 || target >= widget.entries.length) return;
    FocusScope.of(context).unfocus();
    setState(() {
      forward = step > 0;
      current = target;
      zoomed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entries[current];
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        pointers.add(event.pointer);
        swipeStart = pointers.length == 1 && !zoomed ? event.position : null;
      },
      onPointerCancel: (event) {
        pointers.remove(event.pointer);
        swipeStart = null;
      },
      onPointerUp: (event) {
        pointers.remove(event.pointer);
        final start = swipeStart;
        swipeStart = null;
        if (start == null || zoomed || pointers.isNotEmpty) return;
        final delta = event.position - start;
        if (delta.dx.abs() >= 48 && delta.dx.abs() > delta.dy.abs() * 1.4) {
          turn(delta.dx < 0 ? 1 : -1);
        }
      },
      child: PaperTurn(
        forward: forward,
        child: PostScreen(
          widget.api,
          entry.post,
          widget.children,
          key: ValueKey((current, entry)),
          selectedMediaId: entry.media,
          onNextPage: current + 1 < widget.entries.length
              ? () => turn(1)
              : null,
          onZoomChanged: (value) {
            if (widget.entries[current] == entry) zoomed = value;
          },
          onChanged: () => changed = true,
          onBack: () => Navigator.pop(context, changed),
        ),
      ),
    );
  }
}

class PostScreen extends StatefulWidget {
  const PostScreen(
    this.api,
    this.id,
    this.children, {
    super.key,
    this.selectedMediaId,
    this.onChanged,
    this.onBack,
    this.onNextPage,
    this.onZoomChanged,
  });
  final AlbumApi api;
  final String id;
  final List<AlbumRow> children;
  final String? selectedMediaId;
  final VoidCallback? onChanged;
  final VoidCallback? onBack;
  final VoidCallback? onNextPage;
  final ValueChanged<bool>? onZoomChanged;

  static Future<void> openFromNotice(
    BuildContext context,
    AlbumApi api,
    String id,
  ) async {
    final children = rows((await api.get('children'))['children']);
    if (!context.mounted) return;
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => PostScreen(api, id, children)),
    );
  }

  @override
  State<PostScreen> createState() => _PostScreenState();
}

class _PostScreenState extends State<PostScreen> {
  late Future<AlbumRow> postData = widget.api.get(endpoint);
  late Future<AlbumRow> discussionData = loadDiscussion();
  final more = <AlbumRow>[];
  String? page;
  bool busy = false;
  final commentInput = TextEditingController();
  final updatedComments = <String, AlbumRow>{};
  String? selected;

  @override
  void dispose() {
    commentInput.dispose();
    super.dispose();
  }

  bool changed = false;
  String get endpoint => 'posts/${widget.id}';

  Future<AlbumRow> loadDiscussion() => widget.api.get('$endpoint/discussion');

  Future<void> act(
    Future<void> Function() operation, {
    bool reload = true,
  }) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await operation();
      if (mounted && reload) {
        setState(() {
          discussionData = loadDiscussion();
          more.clear();
          updatedComments.clear();
          page = null;
        });
      }
    } catch (failure) {
      if (mounted) showFailure(context, failure);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editComment(AlbumRow item) async {
    final value = await textDialog(
      context,
      'コメントを編集',
      label: 'コメント',
      initial: item['body'] as String? ?? '',
      maxLength: 800,
    );
    if (value == null || value.trim().isEmpty || !mounted) return;
    await act(() async {
      await widget.api.change('$endpoint/comments/${item['id']}', 'PUT', {
        'body': value,
      });
    });
  }

  Future<void> sendComment() async {
    final text = commentInput.text.trim();
    if (text.isEmpty) return;
    await act(() async {
      await widget.api.change('$endpoint/comments', 'POST', {'body': text});
      if (mounted) commentInput.clear();
    });
  }

  Future<void> reactToComment(AlbumRow item, String kind, bool enabled) async {
    final id = item['id'] as String;
    await act(() async {
      await widget.api.change('$endpoint/comments/$id/reactions/$kind', 'PUT', {
        'enabled': enabled,
      });
      if (!mounted) return;
      final current = updatedComments[id] ?? item;
      final counts = {...?current['reactions'] as AlbumRow?};
      final own = {...?current['own'] as List?};
      if (enabled ? own.add(kind) : own.remove(kind)) {
        counts[kind] = (counts[kind] as int? ?? 0) + (enabled ? 1 : -1);
      }
      setState(
        () => updatedComments[id] = {
          ...current,
          'reactions': counts,
          'own': own.toList(),
        },
      );
    }, reload: false);
  }

  Future<String?> pickReaction(String title) => showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    builder: (context) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 10,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final entry in reactions.entries)
                  InkWell(
                    onTap: () => Navigator.pop(context, entry.key),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          entry.value,
                          style: const TextStyle(fontSize: 22),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget reactionBar({
    required AlbumRow counts,
    required List<dynamic> own,
    required String title,
    required void Function(String kind, bool enabled) onChanged,
    WrapAlignment alignment = WrapAlignment.start,
  }) => Wrap(
    alignment: alignment,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      for (final entry in reactions.entries)
        if ((counts[entry.key] as int? ?? 0) > 0)
          FilterChip(
            visualDensity: VisualDensity.compact,
            showCheckmark: false,
            label: Text('${entry.value} ${counts[entry.key]}'),
            selected: own.contains(entry.key),
            onSelected: busy
                ? null
                : (enabled) => onChanged(entry.key, enabled),
          ),
      IconButton(
        tooltip: title,
        icon: const Icon(Icons.add_reaction_outlined),
        onPressed: busy
            ? null
            : () async {
                final kind = await pickReaction(title);
                if (kind != null && mounted)
                  onChanged(kind, !own.contains(kind));
              },
      ),
    ],
  );

  Widget commentBubble(AlbumRow item, {Widget? menu}) {
    final current = updatedComments[item['id']] ?? item;
    final mine = item['mine'] == true;
    final colors = Theme.of(context).colorScheme;
    final alignment = mine ? WrapAlignment.end : WrapAlignment.start;
    final avatar = MemberAvatar(item['avatar'] as String?);
    final nickname = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!mine) ...[avatar, const SizedBox(width: 8)],
        Flexible(
          child: Text(
            item['name'] as String,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        if (mine) ...[const SizedBox(width: 8), avatar],
      ],
    );
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: .86,
        child: Column(
          crossAxisAlignment: mine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: alignment,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                if (!mine) nickname,
                Tooltip(
                  message: timeLabel(item['at']),
                  child: Text(
                    relativeTime(item['at']),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                ?menu,
                if (mine) nickname,
              ],
            ),
            const SizedBox(height: 4),
            DecoratedBox(
              decoration: BoxDecoration(
                color: mine
                    ? colors.primaryContainer
                    : colors.surfaceContainerHighest,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(mine ? 18 : 4),
                  topRight: Radius.circular(mine ? 4 : 18),
                  bottomLeft: const Radius.circular(18),
                  bottomRight: const Radius.circular(18),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                child: Text(
                  item['body'] as String,
                  style: TextStyle(
                    color: mine ? colors.onPrimaryContainer : colors.onSurface,
                  ),
                ),
              ),
            ),
            reactionBar(
              counts: current['reactions'] as AlbumRow? ?? {},
              own: current['own'] as List? ?? [],
              title: 'コメントにリアクション',
              alignment: alignment,
              onChanged: (kind, enabled) =>
                  reactToComment(current, kind, enabled),
            ),
          ],
        ),
      ),
    );
  }

  Widget authorLine(String name, Object? timestamp, String? avatar) => Row(
    children: [
      MemberAvatar(avatar),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      Tooltip(
        message: timeLabel(timestamp),
        child: Text(
          relativeTime(timestamp),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scrapbook(
    onNextPage: widget.onNextPage,
    child: Scaffold(
      backgroundColor: scrapbookPaper,
      appBar: AppBar(
        centerTitle: true,
        actions: [if (widget.onNextPage != null) const SizedBox(width: 46)],
        toolbarHeight: 68,
        title: FutureBuilder(
          future: postData,
          builder: (context, snapshot) {
            final post = snapshot.data;
            if (post == null) return const Text('投稿');
            final day = DateTime.tryParse(post['capturedAt'] as String? ?? '');
            final title = day == null
                ? '投稿'
                : '${day.year}年${day.month}月${day.day}日';
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_outline, size: 14),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        scopes[post['scope']] ?? '',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        leading: BackButton(
          onPressed: widget.onBack ?? () => Navigator.pop(context, changed),
        ),
      ),
      body: FutureBuilder<AlbumRow>(
        future: discussionData,
        builder: (context, discussionSnapshot) => FutureBuilder<AlbumRow>(
          future: postData,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done &&
                !snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text(errorLabel(snapshot.error)));
            }
            final post = snapshot.data!;
            final discussion = discussionSnapshot.data ?? {};
            final counts = discussion['reactions'] as AlbumRow? ?? {};
            final own = discussion['own'] as List? ?? [];
            final next = page ?? discussion['next'] as String? ?? '';
            final comments =
                {
                  for (final item in [...more, ...rows(discussion['comments'])])
                    item['id']: item,
                }.values.toList()..sort((a, b) {
                  final order = (a['at'] as String? ?? '').compareTo(
                    b['at'] as String? ?? '',
                  );
                  return order != 0
                      ? order
                      : (a['id'] as String).compareTo(b['id'] as String);
                });
            final images = rows(post['media']);
            final media =
                images
                    .where(
                      (item) =>
                          item['id'] == (selected ?? widget.selectedMediaId),
                    )
                    .firstOrNull ??
                images.firstOrNull;
            final mediaIndex = images.indexWhere(
              (item) => item['id'] == media?['id'],
            );
            final path = widget.api;
            final body = post['body'] as String? ?? '';
            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
              children: [
                if (media != null || body.isNotEmpty)
                  Container(
                    key: const ValueKey('post-photo-frame'),
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 9),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFF6E4),
                      boxShadow: [
                        BoxShadow(color: scrapbookEdge, offset: Offset(2, 3)),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (media != null)
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              SizedBox(
                                height: (MediaQuery.sizeOf(context).width * .86)
                                    .clamp(210.0, 530.0)
                                    .toDouble(),
                                child: MediaViewer(
                                  path,
                                  widget.id,
                                  media,
                                  key: ValueKey(media['id']),
                                  inline: true,
                                  onZoomChanged: widget.onZoomChanged,
                                ),
                              ),
                              const Positioned(
                                left: -3,
                                top: -4,
                                child: _PhotoTape(angle: -.22),
                              ),
                              const Positioned(
                                right: -3,
                                top: -4,
                                child: _PhotoTape(angle: .22),
                              ),
                            ],
                          ),
                        if (body.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 8,
                            ),
                            child: Text(
                              body,
                              style: Theme.of(context).textTheme.bodyLarge
                                  ?.copyWith(height: 1.45),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (images.length > 1)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: '前のメディア',
                        onPressed: mediaIndex > 0
                            ? () => setState(
                                () => selected =
                                    images[mediaIndex - 1]['id'] as String,
                              )
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text('${mediaIndex + 1} / ${images.length}'),
                      IconButton(
                        tooltip: '次のメディア',
                        onPressed: mediaIndex + 1 < images.length
                            ? () => setState(
                                () => selected =
                                    images[mediaIndex + 1]['id'] as String,
                              )
                            : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                  child: authorLine(
                    post['author'] as String,
                    post['createdAt'],
                    post['avatar'] as String?,
                  ),
                ),
                for (final child in widget.children)
                  if ((post['childIds'] as List).contains(child['id']))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                      child: Text(
                        '${child['name']}  ${ageAt(child['birthday'] as String, post['capturedAt'] as String)}',
                      ),
                    ),
                if (post['mine'] == true || post['canDelete'] == true)
                  Wrap(
                    spacing: 8,
                    children: [
                      if (post['mine'] == true)
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  final saved = await Navigator.push<bool>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => PostEditor(
                                        path,
                                        widget.children,
                                        post: post,
                                      ),
                                    ),
                                  );
                                  if (saved == true && mounted) {
                                    setState(() {
                                      changed = true;
                                      widget.onChanged?.call();
                                      postData = widget.api.get(endpoint);
                                    });
                                  }
                                },
                          child: const Text('編集'),
                        ),
                      if (post['canDelete'] == true)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  if (!await confirm(
                                        context,
                                        '投稿を削除',
                                        '写真・動画、コメントも削除されます。',
                                      ) ||
                                      !mounted) {
                                    return;
                                  }
                                  await act(() async {
                                    await path.change(endpoint, 'DELETE');
                                    if (mounted)
                                      Navigator.pop(this.context, true);
                                  }, reload: false);
                                },
                          child: const Text('削除'),
                        ),
                    ],
                  ),
                const Divider(),
                if (discussionSnapshot.hasError)
                  TextButton(
                    onPressed: () =>
                        setState(() => discussionData = loadDiscussion()),
                    child: const Text('コメントとリアクションを再読み込み'),
                  )
                else if (discussionSnapshot.connectionState !=
                    ConnectionState.done)
                  const LinearProgressIndicator(),
                if (discussionSnapshot.hasData)
                  Row(
                    children: [
                      Expanded(
                        child: reactionBar(
                          counts: counts,
                          own: own,
                          title: '投稿にリアクション',
                          onChanged: (kind, enabled) => act(() async {
                            await path.change(
                              '$endpoint/reactions/$kind',
                              'PUT',
                              {'enabled': enabled},
                            );
                          }),
                        ),
                      ),
                      const Icon(
                        Icons.chat_bubble_outline,
                        size: 17,
                        color: scrapbookInk,
                      ),
                      const SizedBox(width: 5),
                      Text('コメント ${comments.length}${next.isEmpty ? '' : '+'}'),
                    ],
                  ),
                for (final item in comments)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: commentBubble(
                      item,
                      menu: item['mine'] == true || path.family.canInvite
                          ? PopupMenuButton<String>(
                              tooltip: 'コメントの操作',
                              enabled: !busy,
                              onSelected: (value) async {
                                if (value == 'edit') {
                                  await editComment(item);
                                  return;
                                }
                                if (!await confirm(
                                      context,
                                      'コメントを削除',
                                      'このコメントを削除します。',
                                    ) ||
                                    !mounted) {
                                  return;
                                }
                                await act(() async {
                                  await path.change(
                                    '$endpoint/comments/${item['id']}',
                                    'DELETE',
                                  );
                                });
                              },
                              itemBuilder: (_) => [
                                if (item['mine'] == true)
                                  const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('編集'),
                                  ),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text('削除'),
                                ),
                              ],
                            )
                          : null,
                    ),
                  ),
                const SizedBox(height: 16),
                TextField(
                  controller: commentInput,
                  enabled: !busy,
                  maxLength: 800,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: 'コメントを入力',
                    suffixIcon: IconButton(
                      onPressed: busy ? null : sendComment,
                      tooltip: 'コメントを送信',
                      icon: const Icon(Icons.send_outlined),
                    ),
                  ),
                ),
                if (next.isNotEmpty)
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => act(() async {
                            final result = await path.get(
                              '$endpoint/discussion',
                              query: {'cursor': next},
                            );
                            if (mounted) {
                              setState(() {
                                more.addAll(rows(result['comments']));
                                page = result['next'] as String;
                              });
                            }
                          }, reload: false),
                    child: const Text('以前のコメントを表示'),
                  ),
                if (busy) const LinearProgressIndicator(),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _PhotoTape extends StatelessWidget {
  const _PhotoTape({required this.angle});
  final double angle;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Transform.rotate(
      angle: angle,
      child: const CustomPaint(size: Size(49, 15), painter: _TapeShape()),
    ),
  );
}

class _TapeShape extends CustomPainter {
  const _TapeShape();

  @override
  void paint(Canvas canvas, Size size) {
    final edge = size.width;
    final tape = Path()
      ..moveTo(0, 0)
      ..lineTo(edge, 0)
      ..lineTo(edge - 3, 4)
      ..lineTo(edge, 8)
      ..lineTo(edge - 2, 11)
      ..lineTo(edge, size.height)
      ..lineTo(0, size.height)
      ..lineTo(3, 10)
      ..lineTo(0, 6)
      ..lineTo(2, 3)
      ..close();
    canvas.drawPath(tape, Paint()..color = const Color(0xE6C9A676));
    canvas.drawLine(
      const Offset(4, 3),
      Offset(edge - 5, 3),
      Paint()..color = const Color(0xFFDDBD94),
    );
  }

  @override
  bool shouldRepaint(_TapeShape oldDelegate) => false;
}
