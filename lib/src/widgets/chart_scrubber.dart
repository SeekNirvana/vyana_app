part of '../../main.dart';

/// "Tue 12 Dec", with " · 14:30" when [withTime].
String scrubDateLabel(DateTime d, {bool withTime = false}) {
  final day = '${kShortWeekdays[d.weekday - 1]} ${d.day} '
      '${kShortMonths[d.month - 1]}';
  return withTime ? '$day · ${timeOfDayLabel(d)}' : day;
}

/// The point nearest [dx] among [xs]: what a finger at [dx] is on.
int nearestScrubIndex(List<double> xs, double dx) {
  var best = 0;
  for (var i = 1; i < xs.length; i++) {
    if ((xs[i] - dx).abs() < (xs[best] - dx).abs()) best = i;
  }
  return best;
}

/// Hold a finger on a chart and drag: a line, a dot and a label follow the
/// nearest point. A long press, so a quick swipe still scrolls the page.
class ChartScrubber extends StatefulWidget {
  const ChartScrubber({
    super.key,
    required this.count,
    required this.pointAt,
    required this.labelFor,
    required this.color,
    required this.child,
  });

  final int count;

  /// Where point i sits in a chart of [Size].
  final Offset Function(int i, Size size) pointAt;

  /// The label's two lines for point i: when, then what.
  final (String, String) Function(int i) labelFor;
  final Color color;
  final Widget child;

  @override
  State<ChartScrubber> createState() => _ChartScrubberState();
}

class _ChartScrubberState extends State<ChartScrubber> {
  int? _index;

  void _move(double dx, Size size) {
    if (widget.count == 0) return;
    final xs = [
      for (var i = 0; i < widget.count; i++) widget.pointAt(i, size).dx,
    ];
    final i = nearestScrubIndex(xs, dx);
    if (i == _index) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      final i = _index;
      final at = i == null || i >= widget.count ? null : widget.pointAt(i, size);
      final label = at == null ? null : widget.labelFor(i!);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: (d) => _move(d.localPosition.dx, size),
        onLongPressMoveUpdate: (d) => _move(d.localPosition.dx, size),
        onLongPressEnd: (_) => setState(() => _index = null),
        onLongPressCancel: () => setState(() => _index = null),
        child: Stack(
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            widget.child,
            if (at != null && label != null) ...[
              Positioned(
                left: at.dx - 0.75,
                top: 0,
                bottom: 0,
                child: Container(width: 1.5, color: t.textMuted),
              ),
              Positioned(
                left: at.dx - 7,
                top: at.dy - 7,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color,
                    border: Border.all(color: t.card, width: 2),
                  ),
                ),
              ),
              // Above the chart, kept inside its width so it never clips.
              Positioned(
                left: (at.dx - 85).clamp(0.0, math.max(0.0, size.width - 170)),
                bottom: size.height + 6,
                width: 170,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 7),
                  decoration: BoxDecoration(
                    color: t.card,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.hairline),
                    boxShadow: const [
                      BoxShadow(color: Color(0x22000000), blurRadius: 10),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label.$1,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.fade,
                          style: VyanaType.mono10.copyWith(color: t.textMuted)),
                      const SizedBox(height: 2),
                      Text(label.$2,
                          style: VyanaType.label.copyWith(color: t.text)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    });
  }
}
