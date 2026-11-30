import 'package:flutter/material.dart';

const scrapbookPaper = Color(0xFFF7EAD6);
const scrapbookInk = Color(0xFF563B2B);
const scrapbookEdge = Color(0xFFCCAF8E);
const scrapbookTape = Color(0xFFDEC09A);

class Scrapbook extends StatelessWidget {
  const Scrapbook({super.key, required this.child, this.onNextPage});
  final Widget child;
  final VoidCallback? onNextPage;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.white,
    child: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF977356),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(13, 4, 5, 7),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scrapbookPaper,
                    border: Border.all(color: scrapbookEdge),
                    borderRadius: BorderRadius.circular(13),
                    boxShadow: const [
                      BoxShadow(color: scrapbookEdge, offset: Offset(0, 2)),
                      BoxShadow(color: Color(0xFFB99775), offset: Offset(0, 4)),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Theme(
                      data: Theme.of(context).copyWith(
                        scaffoldBackgroundColor: scrapbookPaper,
                        appBarTheme: const AppBarTheme(
                          backgroundColor: scrapbookPaper,
                          foregroundColor: scrapbookInk,
                          surfaceTintColor: Colors.transparent,
                          elevation: 0,
                          scrolledUnderElevation: 0,
                        ),
                      ),
                      child: child,
                    ),
                  ),
                ),
              ),
              const IgnorePointer(child: CustomPaint(painter: _Binding())),
              if (onNextPage != null)
                Positioned(
                  top: 4,
                  right: 5,
                  child: Semantics(
                    button: true,
                    label: '次の写真',
                    onTap: onNextPage,
                    child: GestureDetector(
                      excludeFromSemantics: true,
                      onTap: onNextPage,
                      child: const CustomPaint(
                        size: Size.square(46),
                        painter: _FoldedCorner(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Binding extends CustomPainter {
  const _Binding();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var i = 1; i <= 7; i++) {
      final y = size.height * i / 8;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, y, 19, 4),
          const Radius.circular(2),
        ),
        paint..color = const Color(0xFF876348),
      );
      canvas.drawLine(
        Offset(2, y + 1),
        Offset(16, y + 1),
        paint..color = const Color(0xFFC5A786),
      );
    }
  }

  @override
  bool shouldRepaint(_Binding oldDelegate) => false;
}

class _FoldedCorner extends CustomPainter {
  const _FoldedCorner();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final underneath = Path()
      ..moveTo(0, 0)
      ..lineTo(w - 12, 0)
      ..quadraticBezierTo(w, 0, w, 12)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(underneath, Paint()..color = const Color(0xFFD5B38D));
    final fold = Path()
      ..moveTo(0, 0)
      ..cubicTo(w * .38, h * .05, w * .73, h * .48, w, h)
      ..quadraticBezierTo(w * .66, h * .66, w * .40, h * .66)
      ..quadraticBezierTo(w * .38, h * .24, 0, 0)
      ..close();
    canvas.drawShadow(fold, scrapbookInk, 1.5, false);
    canvas.drawPath(
      fold,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFC9A77F), Color(0xFFFFF4DE)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_FoldedCorner oldDelegate) => false;
}

class PaperTurn extends StatelessWidget {
  const PaperTurn({super.key, required this.child, this.forward = true});
  final Widget child;
  final bool forward;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 420),
      switchOutCurve: Curves.easeInOutCubic,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [
          ?current,
          for (final old in previous)
            ExcludeSemantics(child: IgnorePointer(child: old)),
        ],
      ),
      transitionBuilder: (page, animation) => AnimatedBuilder(
        animation: animation,
        child: page,
        builder: (context, sheet) {
          final progress = animation.status == AnimationStatus.reverse
              ? 1 - animation.value
              : 0.0;
          return CustomPaint(
            foregroundPainter: _TurningPaper(progress, forward),
            child: ClipPath(
              clipper: _TurningSheet(progress, forward),
              child: sheet,
            ),
          );
        },
      ),
      child: child,
    ),
  );
}

class _TurningSheet extends CustomClipper<Path> {
  const _TurningSheet(this.progress, this.forward);
  final double progress;
  final bool forward;

  // Sweep a curved edge across the sheet to reveal the next page beneath it.
  Path edge(Size size) {
    final x = size.width * (1 - progress);
    final bend = size.shortestSide * .25 * (1 - (2 * progress - 1).abs());
    return Path()
      ..moveTo(x - bend * .64, 0)
      ..cubicTo(
        x + bend,
        size.height * .24,
        x + bend * .55,
        size.height * .74,
        x,
        size.height,
      );
  }

  Path orient(Path path, Size size) => forward
      ? path
      : path.transform(
          (Matrix4.identity()
                ..setEntry(0, 0, -1)
                ..setEntry(0, 3, size.width))
              .storage,
        );

  @override
  Path getClip(Size size) => orient(
    edge(size)
      ..lineTo(0, size.height)
      ..lineTo(0, 0)
      ..close(),
    size,
  );

  @override
  bool shouldReclip(_TurningSheet oldClipper) =>
      progress != oldClipper.progress || forward != oldClipper.forward;
}

class _TurningPaper extends CustomPainter {
  const _TurningPaper(this.progress, this.forward);
  final double progress;
  final bool forward;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.shortestSide * .18 * (1 - (2 * progress - 1).abs());
    if (width <= 0) return;
    final sheet = _TurningSheet(progress, forward);
    final edge = sheet.orient(sheet.edge(size), size);
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = scrapbookInk.withValues(alpha: .22)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, width / 3),
    );
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * .52
        ..color = const Color(0xFFF3DDBE),
    );
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * .13
        ..color = const Color(0xFFFFF1DA),
    );
  }

  @override
  bool shouldRepaint(_TurningPaper oldDelegate) =>
      progress != oldDelegate.progress || forward != oldDelegate.forward;
}

class AlbumStickyNavigation extends StatelessWidget {
  const AlbumStickyNavigation({
    super.key,
    required this.selected,
    required this.onSelect,
  });
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 11),
    child: Row(
      children: [
        for (final (index, label, icon) in const [
          (0, 'アルバム', Icons.photo_library_outlined),
          (1, 'お知らせ', Icons.notifications_none_outlined),
          (2, '設定', Icons.settings_outlined),
        ])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Semantics(
                selected: selected == index,
                child: AnimatedRotation(
                  turns: selected == index ? -.012 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Material(
                    color: selected == index
                        ? const Color(0xFFD9B180)
                        : const Color(0xFFECDBC1),
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.all(Radius.circular(4)),
                      side: BorderSide(color: scrapbookEdge),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onSelect(index),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const ColoredBox(
                            color: scrapbookEdge,
                            child: SizedBox(width: double.infinity, height: 4),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              children: [
                                Icon(icon, size: 20, color: scrapbookInk),
                                Text(
                                  label,
                                  style: const TextStyle(color: scrapbookInk),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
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
