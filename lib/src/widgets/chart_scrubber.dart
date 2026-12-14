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

/// Drag a finger sideways along a chart, or hold it there: a line, a dot and a
/// label follow the nearest point. Up-and-down swipes still scroll the page.
///
/// With [onAsk], letting go keeps the label up with an "Ask Nova" button;
/// a tap anywhere else puts it away. Without it, letting go hides it.
class ChartScrubber extends StatefulWidget {
  const ChartScrubber({
    super.key,
    required this.count,
    required this.pointAt,
    required this.labelFor,
    required this.color,
    required this.child,
    this.onAsk,
  });

  final int count;

  /// Where point i sits in a chart of [Size].
  final Offset Function(int i, Size size) pointAt;

  /// The label's two lines for point i: when, then what.
  final (String, String) Function(int i) labelFor;
  final Color color;
  final Widget child;

  /// "Ask Nova" about point i.
  final ValueChanged<int>? onAsk;

  @override
  State<ChartScrubber> createState() => _ChartScrubberState();
}

class _ChartScrubberState extends State<ChartScrubber> {
  int? _index;
  bool _pinned = false;
  Size _size = Size.zero;
  final _link = LayerLink();
  final _portal = OverlayPortalController();

  void _show(int? index, {bool pinned = false}) {
    setState(() {
      _index = index;
      _pinned = index != null && pinned;
    });
    if (index == null) {
      _portal.hide();
    } else {
      _portal.show();
    }
  }

  void _move(double dx) {
    if (widget.count == 0) return;
    final xs = [
      for (var i = 0; i < widget.count; i++) widget.pointAt(i, _size).dx,
    ];
    final i = nearestScrubIndex(xs, dx);
    if (i == _index && !_pinned) return;
    if (i != _index) unawaited(HapticFeedback.selectionClick());
    _show(i);
  }

  void _release() =>
      _show(widget.onAsk == null ? null : _index, pinned: widget.onAsk != null);

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return LayoutBuilder(builder: (context, box) {
      _size = box.biggest;
      final i = _index;
      final at = i == null || i >= widget.count ? null : widget.pointAt(i, _size);
      return TapRegion(
        groupId: this,
        onTapOutside: _pinned ? (_) => _show(null) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _pinned ? () => _show(null) : null,
          onLongPressStart: (d) => _move(d.localPosition.dx),
          onLongPressMoveUpdate: (d) => _move(d.localPosition.dx),
          onLongPressEnd: (_) => _release(),
          onLongPressCancel: () => _show(null),
          // Holding first is not something people guess, so a sideways
          // drag reads the chart too.
          onHorizontalDragStart: (d) => _move(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => _move(d.localPosition.dx),
          onHorizontalDragEnd: (_) => _release(),
          onHorizontalDragCancel: () => _show(null),
          child: OverlayPortal(
            controller: _portal,
            overlayChildBuilder: _label,
            child: CompositedTransformTarget(
              link: _link,
              child: Stack(
                fit: StackFit.passthrough,
                clipBehavior: Clip.none,
                children: [
                  widget.child,
                  if (at != null) ...[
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
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  /// Drawn in the overlay, above the chart: a button outside the chart's own
  /// box could not be tapped.
  Widget _label(BuildContext context) {
    final i = _index;
    if (i == null || i >= widget.count) return const SizedBox.shrink();
    final t = context.vyana;
    final at = widget.pointAt(i, _size);
    final (whenLine, what) = widget.labelFor(i);
    final onAsk = widget.onAsk;
    // Kept inside the chart's width so it never runs off the screen.
    final left =
        (at.dx - 85).clamp(0.0, math.max(0.0, _size.width - 170)).toDouble();
    return CompositedTransformFollower(
      link: _link,
      showWhenUnlinked: false,
      targetAnchor: Alignment.topLeft,
      followerAnchor: Alignment.bottomLeft,
      offset: Offset(left, -6),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: TapRegion(
          groupId: this,
          child: Container(
            width: 170,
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
                Text(whenLine,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: VyanaType.mono10.copyWith(color: t.textMuted)),
                const SizedBox(height: 2),
                Text(what, style: VyanaType.label.copyWith(color: t.text)),
                if (_pinned && onAsk != null)
                  Semantics(
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        _show(null);
                        onAsk(i);
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            VyanaIcon('sparkles', size: 14, color: t.gold),
                            const SizedBox(width: 5),
                            Text(
                              'Ask Nova',
                              style: VyanaType.caption.copyWith(
                                color: t.heading,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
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
}
