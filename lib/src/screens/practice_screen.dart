part of '../../main.dart';

/// Practice answers "what do I do" — today's suggestion, the user's own pinned
/// set, then the full catalogue. Colour marks ownership: pinned practices take
/// a hue per pin slot; catalogue rows stay grey.
class PracticeScreen extends ConsumerStatefulWidget {
  const PracticeScreen({super.key});

  @override
  ConsumerState<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends ConsumerState<PracticeScreen> {
  String _cat = 'sport';
  bool _editing = false;
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final ring = ref.watch(ringControllerProvider);
    final dashboard = HomeDashboard.from(ring);
    final state = ring.currentWellnessState();
    final intentState = ref.watch(dayIntentProvider);
    final intent = intentState.intent ?? DayIntent.recover;
    final pins = ref.watch(pinnedPracticesProvider);
    final sessions = ref.watch(recentSessionsProvider).valueOrNull ?? const [];
    final category = kActivityCategories.firstWhere((c) => c.id == _cat);
    // Watched so the user's own sports appear without a restart.
    ref.watch(userActivitiesProvider);
    final searching = _query.trim().isNotEmpty;
    final activities =
        searching ? searchActivities(_query) : allActivitiesByCat(_cat);
    // Item 56: pinned first, in the user's own pin order, then the rest.
    final split = splitByPins(activities, pins);
    final moment = homeMomentAt(DateTime.now());
    // Bug 45: the same rule as Home, so "Suggested today" here and the card
    // on Home can never be two different practices.
    final suggestion = homeSuggestionFor(
      tracksBody: ref.watch(
        ringControllerProvider.select((c) => c.tracksBody),
      ),
      intent: intent,
      state: state,
      readiness: dashboard.readinessScore,
      moment: moment,
      now: DateTime.now(),
      pins: pins,
      history: [
        for (final s in sessions)
          if (s.endedAt != null) s,
      ],
      todaysFinished: todaysFinishedSessions(sessions),
      plan: ref.watch(weeklyPlanProvider),
      // Item 94: what has been stood down for today, so both screens agree
      // about which planned practice is on offer.
      // Item 103: the state, not the notifier. Watching the notifier never
      // rebuilt on a skip, so "Not today" and Undo changed nothing on
      // screen until something else did.
      skippedToday:
          ref.watch(plannedSkipsProvider).skippedOn(DateTime.now()),
    );
    final suggested = suggestion.activity;
    final look = scoreLook(
      dashboard.readinessScore,
      t,
      hrvOnly: dashboard.readinessIsHrvOnly,
    );
    final noPins = pins.isEmpty;
    if (noPins && _editing) _editing = false;

    // The catalogue must be a real scroller: category lists differ in length
    // and will grow, so nothing here is clipped under the nav.
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 176),
      children: [
        VAppBar(
          title: 'Practice',
          actions: [
            // Bug 10: history's only entry point was a calendar icon buried
            // on Weekly Insights. It belongs where practices are.
            IconBtn(
              icon: 'calendar',
              onTap: () => openSessionHistory(context),
            ),
            const SizedBox(width: 8),
            IconBtn(icon: 'insights', onTap: () => openYourWeek(context)),
          ],
        ),
        // Bug 30: the eyebrow printed SUGGESTED TODAY either way, so beside
        // the intent chip it read as "your status is only a suggestion" even
        // after the user had chosen it. Home's heading stays "Suggested
        // practice" — that names the practice, not the status.
        // Per the design: SUGGESTED TODAY ── line ── intent chip · score.
        // The chip is editable here (same stored value as Home); the score
        // deep-links to Metrics. No sentence — the reason lives in the card.
        // When the eyebrow and the chip cannot share a line (large text,
        // narrow screen) the status wraps below instead of truncating.
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final intentEyebrow =
                intentState.confirmed ? 'FOR TODAY' : 'SUGGESTED TODAY';
            final status = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _IntentStatusChip(intent: intent),
                if (dashboard.readinessScore != null) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => openMetricsTab(context, ref),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: Text(
                        '${dashboard.readinessScore}',
                        style: VyanaType.caption.copyWith(
                          color: look.hue,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
            if (constraints.maxWidth < 340 * scale) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MonoEyebrow(intentEyebrow, size: 11, spacing: 0.9),
                  const SizedBox(height: 8),
                  status,
                ],
              );
            }
            return Row(
              children: [
                MonoEyebrow(intentEyebrow, size: 11, spacing: 0.9),
                const SizedBox(width: 8),
                Expanded(child: Container(height: 1, color: t.hairline)),
                const SizedBox(width: 8),
                status,
              ],
            );
          },
        ),
        const SizedBox(height: 9),
        SuggestedPracticeBlock(
          intent: intent,
          activity: suggested,
          reason: suggestion.reason,
          heading: suggestion.heading,
          minutes: suggestion.minutes,
          meta: suggestion.meta,
          offerPin: suggestion.offerPin,
          setsTarget: suggestion.setsTarget,
          // Item 84 (bug 45): the same line Home shows. Both screens read
          // one suggestion, so showing the alternative on one and not the
          // other meant the plan was offered a gentler option in one place
          // and presented flat in the other.
          footnote: _LowReadinessAlternative(suggestion: suggestion),
          onPin: () => unawaited(
            ref
                .read(pinnedPracticesProvider.notifier)
                .pin(suggestion.activityId),
          ),
          compact: true,
        ),
        const SizedBox(height: 24),
        // ── Your practices ────────────────────────────────────────────────
        Row(
          children: [
            Expanded(
              child: Text(
                noPins
                    ? 'Pin your practices'
                    : _editing
                    ? 'Hold a card to move it'
                    : 'Your practices',
                style: VyanaType.label.copyWith(
                  color: t.heading,
                  fontSize: 16.5,
                ),
              ),
            ),
            if (!noPins)
              InkWell(
                onTap: () => setState(() => _editing = !_editing),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Text(
                    _editing ? 'Done' : 'Edit',
                    style: VyanaType.caption.copyWith(
                      color: _editing ? intent.soft(t) : t.mutedInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (noPins)
          _PinTile(
            label: 'Add a practice',
            fullWidth: true,
            onTap: () => _openPinPicker(context),
          )
        else
          _PinRail(
            pins: pins,
            sessions: sessions,
            editing: _editing,
            onRemove: (id) =>
                ref.read(pinnedPracticesProvider.notifier).unpin(id),
            onReorder: (from, to) =>
                ref.read(pinnedPracticesProvider.notifier).reorder(from, to),
            onAdd: () => _openPinPicker(context),
          ),
        const SizedBox(height: 20),
        // §5 / mock 12c: the last session, openable. One line, because the
        // point is to be able to get back to it, not to re-report it.
        _RecentLine(sessions: sessions),
        // §5: LAST 7 DAYS sits under Recent and opens Your practice. Hidden until
        // the first session ever — an empty chart is not an invitation.
        const ThisWeekCard(),
        const SizedBox(height: 20),
        // ── Catalogue ─────────────────────────────────────────────────────
        // §5: Movement is past thirty rows, so there has to be a way in
        // other than scrolling. Search matches across all three categories.
        _CatalogueSearch(
          controller: _search,
          onChanged: (value) => setState(() => _query = value),
        ),
        const SizedBox(height: 10),
        if (!searching) ...[
          _CategoryControl(
            active: _cat,
            onPick: (id) => setState(() => _cat = id),
          ),
          const SizedBox(height: 12),
          // Item 56: the category's own eyebrow still heads the list when
          // nothing here is pinned. With pins, PINNED and ALL head the two
          // groups instead — three eyebrows stacked would be noise, and the
          // category is already named by the control just above.
          if (split.pinned.isEmpty)
            MonoEyebrow(category.eyebrow, size: 11, spacing: 0.9),
        ] else
          MonoEyebrow(
            activities.isEmpty
                ? 'NO MATCHES'
                : '${activities.length} '
                    '${activities.length == 1 ? 'MATCH' : 'MATCHES'}',
            size: 11,
            spacing: 0.9,
          ),
        const SizedBox(height: 8),
        // Searching stays one flat list: a match is a match, and grouping
        // results by pin would bury the thing someone just typed.
        if (searching)
          for (final a in activities) _row(ref, a, pins)
        else ...[
          if (split.pinned.isNotEmpty) ...[
            const MonoEyebrow('PINNED', size: 11, spacing: 0.9),
            const SizedBox(height: 8),
            for (final a in split.pinned) _row(ref, a, pins),
            const SizedBox(height: 6),
            const MonoEyebrow('ALL', size: 11, spacing: 0.9),
            const SizedBox(height: 8),
          ],
          for (final a in split.rest) _row(ref, a, pins),
        ],
        // Last row of Movement, and the fallback when search finds nothing.
        if (searching || _cat == 'sport')
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: _AddYourOwnRow(
              query: _query.trim(),
              onTap: () => showAddYourOwnSportSheet(
                context,
                ref,
                prefill: _query.trim(),
              ),
            ),
          ),
      ],
    );
  }

  /// One catalogue row, used by both groups and by search, so they cannot
  /// drift apart in how a row looks or what pinning does.
  Widget _row(WidgetRef ref, Activity a, List<String> pins) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: _CatalogueRow(
          activity: a,
          pinned: pins.contains(a.id),
          onPin: () => ref.read(pinnedPracticesProvider.notifier).toggle(a.id),
        ),
      );

  Future<void> _openPinPicker(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _PinPickerSheet(),
    );
  }
}

/// Intent chip in its own colour with a caret; tapping opens the three
/// options and writes to the same stored value Home reads.
class _IntentStatusChip extends ConsumerWidget {
  const _IntentStatusChip({required this.intent});
  final DayIntent intent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    final hue = intent.hue(t);
    final soft = t.isDark ? intent.soft(t) : hue;
    // Pre-set (not yet confirmed today): dashed outline, same as Home.
    final confirmed = ref.watch(dayIntentProvider).confirmed;
    return PopupMenuButton<DayIntent>(
      onSelected: (i) => ref.read(dayIntentProvider.notifier).set(i),
      color: t.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: t.border),
      ),
      itemBuilder: (_) => [
        for (final i in DayIntent.values)
          PopupMenuItem<DayIntent>(
            value: i,
            child: Text(
              i.label,
              style: VyanaType.caption.copyWith(
                color: i == intent
                    ? (t.isDark ? i.soft(t) : i.hue(t))
                    : t.textSec,
                fontWeight: i == intent ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
      ],
      child: CustomPaint(
        painter: confirmed ? null : DashedPillPainter(color: hue),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 5, 7, 6),
          decoration: BoxDecoration(
            color: hue.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(100),
            border: confirmed
                ? Border.all(color: hue.withValues(alpha: 0.35))
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MonoEyebrow(intent.eyebrow, size: 11, spacing: 0.9, color: soft),
              const SizedBox(width: 2),
              VyanaIcon('chevD', size: 13, color: soft),
            ],
          ),
        ),
      ),
    );
  }
}

/// A horizontal rail of 132px tiles with an edge fade — constant height at
/// any number of pins. The dashed Pin tile sits permanently at the end. In
/// edit mode the rail becomes a reorderable list: drag a card to move it.
class _PinRail extends StatelessWidget {
  const _PinRail({
    required this.pins,
    required this.sessions,
    required this.editing,
    required this.onRemove,
    required this.onReorder,
    required this.onAdd,
  });

  final List<String> pins;
  final List<SessionRow> sessions;
  final bool editing;
  final ValueChanged<String> onRemove;
  final void Function(int oldIndex, int newIndex) onReorder;
  final VoidCallback onAdd;

  static const _tileWidth = 132.0;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final mask = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: const [Colors.white, Colors.white, Colors.transparent],
      stops: const [0, 0.92, 1],
    );
    // Fixed rail height so the reorderable list has bounds; scales with the
    // user's text size so nothing clips.
    final railHeight = MediaQuery.textScalerOf(context).scale(126);

    Widget card(int i) => _PinCard(
      activity: activityById(pins[i])!,
      hue: t.pinPalette[i % t.pinPalette.length],
      meta: pinMetaFor(sessions, pins[i]),
      editing: editing,
      onRemove: () => onRemove(pins[i]),
    );

    if (!editing) {
      return ShaderMask(
        shaderCallback: mask.createShader,
        blendMode: BlendMode.dstIn,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: const EdgeInsets.only(top: 6, right: 24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < pins.length; i++) ...[
                card(i),
                const SizedBox(width: 8),
              ],
              _PinTile(label: 'Pin', fullWidth: false, onTap: onAdd),
            ],
          ),
        ),
      );
    }

    // Edit mode: drag to reorder. The Pin tile is the last, undraggable item.
    return SizedBox(
      height: railHeight,
      child: ShaderMask(
        shaderCallback: mask.createShader,
        blendMode: BlendMode.dstIn,
        child: ReorderableListView.builder(
          scrollDirection: Axis.horizontal,
          buildDefaultDragHandles: false,
          padding: const EdgeInsets.only(top: 6, right: 24),
          clipBehavior: Clip.none,
          itemCount: pins.length + 1,
          proxyDecorator: (child, index, animation) => Material(
            color: Colors.transparent,
            child: Transform.scale(scale: 1.04, child: child),
          ),
          // onReorderItem already accounts for the removed item, so `to` is
          // the final slot. Nothing moves past the Pin tile, and the tile
          // itself stays put.
          onReorderItem: (from, to) {
            if (from >= pins.length) return;
            onReorder(from, to.clamp(0, pins.length - 1));
          },
          itemBuilder: (context, i) {
            if (i == pins.length) {
              return Padding(
                key: const ValueKey('pin-tile'),
                padding: const EdgeInsets.only(left: 0),
                child: _PinTile(label: 'Pin', fullWidth: false, onTap: onAdd),
              );
            }
            return Padding(
              key: ValueKey('pin-${pins[i]}'),
              padding: const EdgeInsets.only(right: 8),
              // Hold to lift, then drag; a plain swipe still scrolls the rail
              // so the Pin tile at the end stays reachable in edit mode.
              child: ReorderableDelayedDragStartListener(
                index: i,
                child: card(i),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PinCard extends StatelessWidget {
  const _PinCard({
    required this.activity,
    required this.hue,
    required this.meta,
    required this.editing,
    required this.onRemove,
  });

  final Activity activity;
  final Color hue;
  final String? meta;
  final bool editing;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SizedBox(
          width: _PinRail._tileWidth,
          child: HairlineCard(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
            color: hue.withValues(alpha: 0.08),
            borderColor: hue.withValues(alpha: editing ? 0.5 : 0.25),
            onTap: editing ? null : () => openActivityDetail(context, activity),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: hue.withValues(alpha: 0.19),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Center(
                    child: VyanaIcon(activity.icon, size: 16, color: hue),
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  activity.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VyanaType.caption.copyWith(
                    color: t.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                  ),
                ),
                const SizedBox(height: 4),
                MonoEyebrow(meta ?? 'NOT YET DONE', size: 10.5, spacing: 0.5),
              ],
            ),
          ),
        ),
        if (editing)
          Positioned(
            top: -5,
            right: -5,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: t.qPoor,
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: VyanaIcon('x', size: 14, color: Color(0xFF071211)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Dashed pin tile — permanent, so the rail's height never changes between
/// modes; full-width in the empty state.
class _PinTile extends StatelessWidget {
  const _PinTile({
    required this.label,
    required this.fullWidth,
    required this.onTap,
  });

  final String label;
  final bool fullWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final tile = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: CustomPaint(
          painter: _DashedBorderPainter(
            color: t.mutedInk.withValues(alpha: 0.45),
            radius: 14,
          ),
          child: Container(
            width: fullWidth ? double.infinity : 132,
            padding: const EdgeInsets.fromLTRB(10, 16, 10, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                VyanaIcon('plus', size: 18, color: t.mutedInk),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: VyanaType.caption.copyWith(
                    color: t.mutedInk,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return fullWidth
        ? tile
        : Padding(padding: const EdgeInsets.only(top: 0), child: tile);
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect.deflate(0.5));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        final next = math.min(d + 5, metric.length);
        canvas.drawPath(metric.extractPath(d, next), paint);
        d = next + 4;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}

/// Compact segmented control — three tall icon cards would push the catalogue
/// off the fold now that the pinned rail sits above it.
class _CategoryControl extends StatelessWidget {
  const _CategoryControl({required this.active, required this.onPick});
  final String active;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.mutedInk.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final c in kActivityCategories)
            Expanded(
              child: InkWell(
                onTap: () => onPick(c.id),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.id == active
                        ? t.heading.withValues(alpha: 0.14)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      c.label,
                      maxLines: 1,
                      style: VyanaType.caption.copyWith(
                        color: c.id == active ? t.text : t.mutedInk,
                        fontWeight: c.id == active
                            ? FontWeight.w700
                            : FontWeight.w500,
                        fontSize: 14,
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

/// Catalogue row: neutral grey icon (colour is reserved for what is yours),
/// blurb, duration + guidance chips, and a pin glyph.
class _CatalogueRow extends ConsumerWidget {
  const _CatalogueRow({
    required this.activity,
    required this.pinned,
    required this.onPin,
  });

  final Activity activity;
  final bool pinned;
  final VoidCallback onPin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    final guide = activity.id == kLucidDreamingId
        ? 'Arms wake capture'
        : guidanceLabel(activity.guidance);
    return HairlineCard(
      padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
      onTap: () => openActivityDetail(context, activity),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: t.mutedInk.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Center(
              child: VyanaIcon(activity.icon, size: 19, color: t.mutedInk),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        activity.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VyanaType.caption.copyWith(
                          color: t.text,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (activity.gps) ...[
                      const SizedBox(width: 6),
                      VyanaIcon('mapPin', size: 12, color: t.textMuted),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  practiceBlurb(
                    activity,
                    tracksBody: ref.watch(
                      ringControllerProvider.select((c) => c.tracksBody),
                    ),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: VyanaType.caption.copyWith(
                    color: t.textSec,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    // §5 Length: a duration is only shown where the practice
                    // actually has one. Start/end sessions were advertising a
                    // "35 min" they never enforced.
                    if (activity.isTimed)
                      _MetaChip(label: '${activity.dur} min'),
                    _MetaChip(label: guide),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onPin,
            tooltip: pinned ? 'Unpin' : 'Pin',
            icon: VyanaIcon(
              pinned ? 'pin' : 'pinOff',
              size: 19,
              color: pinned ? t.heading : t.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pick a practice to pin, grouped by category.
class _PinPickerSheet extends ConsumerWidget {
  const _PinPickerSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.vyana;
    final pins = ref.watch(pinnedPracticesProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Panel(
          pad: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pin a practice',
                style: VyanaType.titleSerif.copyWith(
                  color: t.text,
                  fontSize: 21,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Pinned practices take the next free colour. Tap again to unpin.',
                style: VyanaType.bodySm.copyWith(color: t.textSec),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in kActivityCategories) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 6),
                        child: MonoEyebrow(c.eyebrow, size: 10.5),
                      ),
                      for (final a in activitiesByCat(c.id))
                        InkWell(
                          onTap: () => ref
                              .read(pinnedPracticesProvider.notifier)
                              .toggle(a.id),
                          borderRadius: BorderRadius.circular(10),
                          child: ConstrainedBox(
                            // 48dp rows: a list you pick from needs full
                            // touch targets, not 36px lines.
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  VyanaIcon(
                                    a.icon,
                                    size: 20,
                                    color: t.mutedInk,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      a.name,
                                      style: VyanaType.bodySm.copyWith(
                                        color: t.text,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  VyanaIcon(
                                    pins.contains(a.id) ? 'pin' : 'pinOff',
                                    size: 20,
                                    color: pins.contains(a.id)
                                        ? t.heading
                                        : t.textMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 4, 9, 5),
      decoration: BoxDecoration(
        color: t.mutedInk.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: t.hairline),
      ),
      child: MonoEyebrow(label, size: 10.5, spacing: 0.5),
    );
  }
}

/// Explains how to practice, then starts a session.
class ActivityDetailScreen extends ConsumerStatefulWidget {
  const ActivityDetailScreen({required this.activity, this.minutes, super.key});
  final Activity activity;

  /// Pre-selected length (the short suggested dose); null = catalogue default.
  final int? minutes;

  @override
  ConsumerState<ActivityDetailScreen> createState() =>
      _ActivityDetailScreenState();
}

/// Gym's remembered mode (§5, mock 12d).
const _gymModeKey = 'vyana.practice.gymTracksSets';

/// "On my own" is remembered per practice, not globally: someone may want a
/// voice for Yoga Flow and silence for Breathwork.
const _onMyOwnKeyPrefix = 'vyana.practice.onMyOwn.';

class _ActivityDetailScreenState extends ConsumerState<ActivityDetailScreen> {
  /// Null for open-ended sessions: no preset length except timed practices.
  late int _duration = widget.minutes ?? widget.activity.dur;

  /// Gym only. Defaults to "Start and end", as the handover specifies.
  bool _tracksSets = false;

  /// §5 (12f). Guided is the default; the choice is remembered per practice.
  bool _onMyOwn = false;

  /// §5 "Optional target", remembered per practice and offered pre-set.
  PracticeTarget? _target;

  @override
  void initState() {
    super.initState();
    if (widget.activity.kind == 'strength') {
      unawaited(_loadGymMode());
    }
    if (offersOnMyOwn(widget.activity)) unawaited(_loadOnMyOwn());
    unawaited(_loadTarget());
  }

  /// A suggestion from Home always opens Guided with its preset length, so
  /// the practice it promised is the practice that runs.
  bool get _suggested => widget.minutes != null;

  Future<void> _loadOnMyOwn() async {
    if (_suggested) return;
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getBool('$_onMyOwnKeyPrefix${widget.activity.id}');
    if (mounted && stored != null) setState(() => _onMyOwn = stored);
  }

  Future<void> _loadTarget() async {
    final row = await ref.read(databaseProvider).practiceTarget(
          widget.activity.id,
        );
    if (!mounted || row == null) return;
    final kind = PracticeTarget.kindFromName(row.kind);
    if (kind == null) return;
    setState(() => _target = PracticeTarget(kind: kind, value: row.value));
  }

  Future<void> _setTarget(PracticeTarget? target) async {
    setState(() => _target = target);
    final db = ref.read(databaseProvider);
    if (target == null) {
      await db.clearPracticeTarget(widget.activity.id);
    } else {
      await db.setPracticeTarget(
        activityId: widget.activity.id,
        kind: target.kind.name,
        value: target.value,
      );
    }
  }

  /// A user-added sport can be removed from its own practice screen. Its
  /// past sessions stay, since they are stored by id and still carry the
  /// name in their summary.
  Future<void> _deleteUserSport(BuildContext context) async {
    final confirmed = await showVyanaConfirmDialog<bool>(
      context: context,
      title: 'Remove ${widget.activity.name}?',
      message: 'It leaves your catalogue. Sessions you already recorded are '
          'kept.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (confirmed != true) return;
    await ref.read(databaseProvider).deleteUserActivity(widget.activity.id);
    await ref.read(pinnedPracticesProvider.notifier).unpin(widget.activity.id);
    if (context.mounted) Navigator.of(context).pop();
  }

  Future<void> _loadGymMode() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getBool(_gymModeKey) ?? false;
    if (mounted) setState(() => _tracksSets = stored);
  }

  /// §5 Length: only a timed practice has a length to choose, because only a
  /// timed practice keeps it. Movement is open-ended and counts up, so
  /// offering it a preset would promise an end it never delivers.
  /// On my own has no length to choose: a countdown is guidance, which is the
  /// thing that mode turns off. It gets the optional target instead.
  bool get _hasLengthChooser => widget.activity.isTimed && !_onMyOwn;

  List<int> get _lengthOptions {
    final base = widget.activity.dur;
    return {
      ?widget.minutes,
      (base / 2).round().clamp(2, base),
      base,
      base * 2,
    }.toList()..sort();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final a = widget.activity;
    final pins = ref.watch(pinnedPracticesProvider);
    final pinIndex = pins.indexOf(a.id);
    final pinned = pinIndex >= 0;
    // §5/§11: the icon takes its pin-slot hue when pinned and grey otherwise.
    // The old per-activity `t.vit(a.accent)` broke the colour rule — identity
    // colour belongs to the four key metrics, not to every practice.
    final ac = pinned
        ? t.pinPalette[pinIndex % t.pinPalette.length]
        : t.mutedInk;
    final sessions = <SessionRow>[
      for (final row in ref.watch(recentSessionsProvider).valueOrNull ??
          const <SessionRow>[])
        if (row.vyanaActivityType == a.id && row.endedAt != null) row,
    ];
    final everDone = sessions.isNotEmpty;
    final category =
        kActivityCategories.firstWhere((c) => c.id == a.cat).eyebrow;
    final tracksBody =
        ref.watch(ringControllerProvider.select((c) => c.tracksBody));
    final takesReadings =
        ref.watch(ringControllerProvider.select((c) => c.takesReadings));

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: t.bgGradient),
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                  children: [
                    Row(
                      children: [
                        IconBtn(
                          icon: 'chevL',
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const Spacer(),
                        // 12c: an unpinned practice gets the same pin toggle
                        // as its catalogue row, at the header's right.
                        IconBtn(
                          icon: pinned ? 'pin' : 'pinOff',
                          active: pinned,
                          onTap: () => ref
                              .read(pinnedPracticesProvider.notifier)
                              .toggle(a.id),
                        ),
                        if (a.id.startsWith('user_')) ...[
                          const SizedBox(width: 8),
                          IconBtn(
                            icon: 'trash',
                            onTap: () => _deleteUserSport(context),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Header row: icon + name, then CATEGORY · PINNED.
                    Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: ac.withValues(alpha: t.isDark ? 0.2 : 0.13),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Center(
                            child: VyanaIcon(a.icon, size: 25, color: ac),
                          ),
                        ),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MonoEyebrow(
                                pinned
                                    ? '${category.toUpperCase()} · PINNED'
                                    : category.toUpperCase(),
                                size: 11.5,
                                spacing: 0.9,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                a.name,
                                style: VyanaType.titleSerif.copyWith(
                                  color: t.text,
                                  fontSize: 24,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      practiceBlurb(
                        a,
                        tracksBody: tracksBody,
                        takesReadings: takesReadings,
                      ),
                      style: VyanaType.bodySm.copyWith(
                        color: t.textSec,
                        height: 1.5,
                      ),
                    ),
                    // The meta chips (GPS / guidance / Ring: …), the "What
                    // Vyana tracks" chips and the coaching panel are gone:
                    // they described the app, not the practice.
                    if (everDone) ...[
                      const SizedBox(height: 20),
                      _ActivityHistory(activity: a, sessions: sessions),
                    ],
                    const SizedBox(height: 18),
                    // Open by default until the practice has been done once.
                    _HowItWorks(
                      activity: a,
                      steps: practiceSteps(
                        howStepsFor(
                          a,
                          gymTracksSets: _tracksSets,
                          onMyOwn: _onMyOwn,
                          hasTarget: _target != null,
                        ),
                        tracksBody: tracksBody,
                        takesReadings: takesReadings,
                      ),
                      accent: ac,
                      initiallyOpen: !everDone,
                    ),
                    if (offersTarget(a, onMyOwn: _onMyOwn)) ...[
                      const SizedBox(height: 6),
                      _TargetRow(
                        activity: a,
                        target: _target,
                        accent: ac,
                        onPick: _setTarget,
                      ),
                    ],
                    if (_hasLengthChooser) ...[
                      const SizedBox(height: 18),
                      const SectionHead(eyebrow: 'Length', title: 'How long?'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final m in _lengthOptions)
                            Pill(
                              label: '$m min',
                              active: _duration == m,
                              accent: ac,
                              onTap: () => setState(() => _duration = m),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              // §5 (12d): Gym's mode switch sits directly above Start, with
              // a one-line hint, and the choice is remembered.
              if (a.kind == 'strength')
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                  child: _ModeSwitch(
                    leftLabel: 'Start and end',
                    rightLabel: 'Track sets & rest',
                    rightSelected: _tracksSets,
                    // Bug 27: say what you get, not what to tap — the steps
                    // in "How it works" now cover the tapping.
                    hint: switch ((_tracksSets, takesReadings)) {
                      (true, true) => 'Sets, rest times and heart-rate recovery',
                      (true, false) => 'Sets and rest times',
                      (false, true) => 'Time and heart rate',
                      (false, false) => 'Just the time',
                    },
                    onPick: (value) async {
                      setState(() => _tracksSets = value);
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool(_gymModeKey, value);
                    },
                  ),
                ),
              // §5 (12f): the same switch shape as Gym's, directly above
              // Start. A suggestion from Home always runs Guided.
              if (offersOnMyOwn(a) && !_suggested)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                  child: _ModeSwitch(
                    leftLabel: 'Guided',
                    rightLabel: 'On my own',
                    rightSelected: _onMyOwn,
                    hint: _onMyOwn
                        ? 'Start and end. No voice or cues.'
                            '${tracksBody ? ' The ring still measures how it helps.' : ''}'
                        // Item 89: the voice is Nova's, not the app's.
                        : "Nova's voice, pacer and cues lead the practice.",
                    onPick: (value) async {
                      setState(() => _onMyOwn = value);
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool('$_onMyOwnKeyPrefix${a.id}', value);
                    },
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                child: Cta(
                  label: a.cat == 'sport' ? 'Start session' : 'Begin',
                  icon: 'play',
                  onTap: () => _begin(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _begin(BuildContext context) async {
    final controller = ref.read(sessionControllerProvider);
    // Item 85 (g): a session already running is a different practice, and
    // tapping Begin on this one used to open that one — so Begin on a Walk
    // silently opened a Run that had been going since this morning. Only
    // one runs at a time, so the choice is the person's to make.
    final running = controller.activity;
    if (controller.active && running != null && running.id != widget.activity.id) {
      final end = await showVyanaConfirmDialog<bool>(
        context: context,
        title: '${running.name} is still running',
        message: 'Only one practice runs at a time. End ${running.name} and '
            'start ${widget.activity.name}?',
        confirmLabel: 'End and start',
        cancelLabel: 'Keep ${running.name}',
      );
      if (end != true) return;
      if (!context.mounted) return;
      await controller.end();
      if (!context.mounted) return;
    }
    // If the same practice is already running, jump back into it.
    if (!controller.active) {
      // Item 142: every start of a heat or cold practice shows its card.
      if (heatColdStartCard(widget.activity) case final card?) {
        await showVyanaConfirmDialog<bool>(
          context: context,
          title: isRingOffPractice(widget.activity)
              ? 'Ring off for this one'
              : 'Before you plunge',
          message: card,
          confirmLabel: 'OK',
          cancelLabel: null,
        );
        if (!context.mounted) return;
      }
      // Item 98: the first practice with voice cues asks, once, whether to
      // download Nova's voice. Answering either way starts the practice.
      await maybeOfferNovaVoiceForCues(context, ref);
      if (!context.mounted) return;
      // Bug 12: the chosen length now reaches the session, so a suggested
      // three minutes counts down and ends instead of running forever.
      final error = await controller.start(
        widget.activity,
        minutes: _hasLengthChooser ? _duration : null,
        tracksSets: _tracksSets,
        onMyOwn: _onMyOwn && !_suggested,
        target: offersTarget(widget.activity, onMyOwn: _onMyOwn)
            ? _target
            : null,
      );
      if (!context.mounted) return;
      if (error != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error)));
        return;
      }
    }
    if (!context.mounted) return;
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(
      settings: const RouteSettings(name: kLiveSessionRouteName),
      builder: (_) => const LiveSessionScreen(),
    ));
  }
}

class _HowStep extends StatelessWidget {
  const _HowStep({
    required this.index,
    required this.text,
    required this.accent,
  });
  final int index;
  final String text;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: t.isDark ? 0.2 : 0.13),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                '$index',
                style: VyanaType.mono12.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                text,
                style: VyanaType.bodySm.copyWith(
                  color: t.textSec,
                  height: 1.45,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// §5 "Recent": the RECENT eyebrow with See all on the right, then the last
/// three finished sessions of any practice — each as name + mono day. Wraps
/// to a second line rather than scrolling or truncating a name.
class _RecentLine extends StatelessWidget {
  const _RecentLine({required this.sessions});

  final List<SessionRow> sessions;

  @override
  Widget build(BuildContext context) {
    final finished = [
      for (final s in sessions)
        if (s.endedAt != null) s,
    ].take(3).toList();
    if (finished.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: MonoEyebrow('RECENT', size: 11.5, spacing: 0.9)),
            // Bug 38: a plain grey text link, not a BorderedPill. The pill
            // put a second button beside the eyebrow and competed with the
            // practices underneath it.
            _SeeAllLink(onTap: () => openSessionHistory(context)),
          ],
        ),
        const SizedBox(height: 8),
        // Bug 38: plain text, 16 px apart, wrapping to a second line — not
        // three bordered pills.
        Wrap(
          spacing: 16,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final row in finished)
              _RecentChip(
                row: row,
                // A name opens that practice with its history (12a).
                onTap: () {
                  final activity = activityById(row.vyanaActivityType);
                  if (activity == null) {
                    openPastSession(context, row);
                    return;
                  }
                  openActivityDetail(context, activity);
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// One recent session: name then day, as text. Bug 38: this was a bordered
/// pill, so three finished practices read as three buttons. The tap height
/// stays at 44 px — from padding, not from a border.
class _RecentChip extends StatelessWidget {
  const _RecentChip({required this.row, required this.onTap});

  final SessionRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final activity = activityById(row.vyanaActivityType);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            // Never truncated: the whole name stays, the row wraps instead.
            Text(
              activity?.name ?? 'Session',
              style: VyanaType.caption.copyWith(
                color: t.heading,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            MonoEyebrow(
              _recentDay(row.startedAt),
              size: 10,
              spacing: 0.9,
              color: t.mutedInk,
            ),
          ],
        ),
      ),
    );
  }
}

/// "See all ›" — a text link, used where a button would be too loud.
class _SeeAllLink extends StatelessWidget {
  const _SeeAllLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'See all',
              style: VyanaType.caption.copyWith(
                color: t.textSec,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(width: 4),
            VyanaIcon('chevR', size: 14, color: t.mutedInk),
          ],
        ),
      ),
    );
  }
}

/// TODAY for today, the weekday within the last week, a date beyond that.
String _recentDay(DateTime at) {
  const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  const months = [
    'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
    'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
  ];
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(at.year, at.month, at.day);
  final ago = today.difference(day).inDays;
  if (ago == 0) return 'TODAY';
  if (ago < 7) return days[at.weekday - 1];
  return '${at.day} ${months[at.month - 1]}';
}

/// §5 "Catalogue search": a single field above the category control.
class _CatalogueSearch extends StatelessWidget {
  const _CatalogueSearch({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.hairline),
      ),
      child: Row(
        children: [
          VyanaIcon('search', size: 17, color: t.mutedInk),
          const SizedBox(width: 9),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: VyanaType.bodySm.copyWith(color: t.text, fontSize: 14),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: 'Search practices',
                hintStyle:
                    VyanaType.bodySm.copyWith(color: t.mutedInk, fontSize: 14),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            InkWell(
              onTap: () {
                controller.clear();
                onChanged('');
              },
              borderRadius: BorderRadius.circular(100),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: VyanaIcon('x', size: 15, color: t.mutedInk),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Add your own sport", or "Add 'Curling' as your own sport" when a search
/// found nothing (§5).
class _AddYourOwnRow extends StatelessWidget {
  const _AddYourOwnRow({required this.query, required this.onTap});

  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return HairlineCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      onTap: onTap,
      child: Row(
        children: [
          VyanaIcon('sports', size: 18, color: t.mutedInk),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              query.isEmpty
                  ? 'Add your own sport'
                  : "Add '$query' as your own sport",
              style: VyanaType.label.copyWith(color: t.text, fontSize: 14),
            ),
          ),
          VyanaIcon('chevR', size: 16, color: t.mutedInk),
        ],
      ),
    );
  }
}

/// One name and one question — "Where do you do it?" — because that is all
/// the app actually needs to know to track it (§5, mock 12e).
Future<void> showAddYourOwnSportSheet(
  BuildContext context,
  WidgetRef ref, {
  String prefill = '',
}) {
  final t = context.vyana;
  final name = TextEditingController(text: prefill);
  var icon = 'sports';
  var saving = false;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.fromLTRB(
        16, 0, 16, 16 + MediaQuery.viewInsetsOf(sheetContext).bottom +
            MediaQuery.paddingOf(sheetContext).bottom,
      ),
      child: StatefulBuilder(
        builder: (context, setState) {
          // Item 73: the id is minted from the clock, so two taps make two
          // sports with the same name rather than one — and the second pop
          // closes whatever came up after the sheet.
          Future<void> add(String kind) async {
            if (saving) return;
            final label = name.text.trim();
            if (label.isEmpty) return;
            setState(() => saving = true);
            final navigator = Navigator.of(sheetContext);
            await ref.read(databaseProvider).upsertUserActivity(
                  id: 'user_${DateTime.now().microsecondsSinceEpoch}',
                  name: label,
                  kind: kind,
                  icon: icon,
                );
            if (navigator.canPop()) navigator.pop();
          }

          return Panel(
            pad: 18,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MonoEyebrow('YOUR OWN SPORT', size: 9),
                const SizedBox(height: 6),
                Text(
                  'What do you call it?',
                  style:
                      VyanaType.titleSerif.copyWith(color: t.text, fontSize: 21),
                ),
                const SizedBox(height: 12),
                Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: t.hairline),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: name,
                          autofocus: prefill.isEmpty,
                          onChanged: (_) => setState(() {}),
                          style: VyanaType.bodySm
                              .copyWith(color: t.text, fontSize: 14),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: 'Curling',
                            hintStyle: VyanaType.bodySm
                                .copyWith(color: t.mutedInk, fontSize: 14),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                MonoEyebrow('GLYPH', size: 9),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final glyph in const [
                      'sports', 'run', 'bike', 'swim', 'racket', 'volleyball',
                      'hockey', 'boxing', 'ski', 'skate', 'surf', 'kayak',
                    ])
                      InkWell(
                        onTap: () => setState(() => icon = glyph),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: icon == glyph ? t.green : t.hairline,
                              width: icon == glyph ? 1.6 : 1,
                            ),
                          ),
                          child: Center(
                            child: VyanaIcon(
                              glyph,
                              size: 20,
                              color: icon == glyph ? t.green : t.mutedInk,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Where do you do it?',
                  style: VyanaType.label.copyWith(color: t.text, fontSize: 15),
                ),
                const SizedBox(height: 10),
                Panel(
                  pad: 13,
                  onTap: name.text.trim().isEmpty || saving
                      ? null
                      : () => add('gps'),
                  child: Row(
                    children: [
                      VyanaIcon('mapPin', size: 17, color: t.mutedInk),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          'Outdoors, moving around',
                          style: VyanaType.label.copyWith(color: t.text),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Panel(
                  pad: 13,
                  onTap: name.text.trim().isEmpty || saving
                      ? null
                      : () => add('indoor'),
                  child: Row(
                    children: [
                      VyanaIcon('dumbbell', size: 17, color: t.mutedInk),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          'Indoors or in one place',
                          style: VyanaType.label.copyWith(color: t.text),
                        ),
                      ),
                    ],
                  ),
                ),
                if (name.text.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    "Adds ${name.text.trim()} to Movement, where it can be "
                    'pinned and keeps its own history.',
                    style: VyanaType.caption
                        .copyWith(color: t.mutedInk, fontSize: 12.5),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// Gym's two modes, with the hint that says what each one asks of you.
/// §5 "Optional target": a collapsed row under "How it works". A target is a
/// goal, never a limit — the session counts up and only the user ends it —
/// so this sets a cue, not a timer.
class _TargetRow extends StatefulWidget {
  const _TargetRow({
    required this.activity,
    required this.target,
    required this.accent,
    required this.onPick,
  });

  final Activity activity;
  final PracticeTarget? target;
  final Color accent;
  final ValueChanged<PracticeTarget?> onPick;

  @override
  State<_TargetRow> createState() => _TargetRowState();
}

class _TargetRowState extends State<_TargetRow> {
  bool _open = false;

  static const List<double> _minutes = [15, 30, 45, 60];
  static const List<double> _kilometres = [1, 3, 5, 10];

  Future<void> _custom(PracticeTargetKind kind) async {
    final value = await showVyanaNumberDialog(
      context: context,
      title: kind == PracticeTargetKind.time ? 'Target time' : 'Target distance',
      suffix: kind == PracticeTargetKind.time ? 'min' : 'km',
      allowDecimal: kind == PracticeTargetKind.distance,
    );
    if (value == null || value <= 0) return;
    widget.onPick(PracticeTarget(kind: kind, value: value));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final target = widget.target;
    final showsDistance = widget.activity.gps;

    Widget choices(PracticeTargetKind kind, List<double> values) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final v in values)
              Pill(
                label: PracticeTarget(kind: kind, value: v).label,
                active: target?.kind == kind && target?.value == v,
                accent: widget.accent,
                onTap: () => widget.onPick(
                  PracticeTarget(kind: kind, value: v),
                ),
              ),
            Pill(
              label: 'Custom',
              active: target?.kind == kind && !values.contains(target?.value),
              accent: widget.accent,
              onTap: () => _custom(kind),
            ),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    target == null ? 'Set a target' : 'Target',
                    style: VyanaType.label
                        .copyWith(color: t.heading, fontSize: 16.5),
                  ),
                ),
                if (target != null) ...[
                  Text(
                    target.label,
                    style: VyanaType.mono12.copyWith(
                      color: widget.accent,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 6),
                  // The × is the only way a target is cleared, so it stays
                  // visible rather than hiding inside the open panel.
                  InkWell(
                    onTap: () => widget.onPick(null),
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: VyanaIcon('x', size: 14, color: t.mutedInk),
                    ),
                  ),
                ] else
                  VyanaIcon(
                    _open ? 'chevU' : 'chevD',
                    size: 18,
                    color: t.mutedInk,
                  ),
              ],
            ),
          ),
        ),
        if (_open || target != null) ...[
          choices(PracticeTargetKind.time, _minutes),
          if (showsDistance) ...[
            const SizedBox(height: 10),
            Text(
              'DISTANCE',
              style: VyanaType.mono12.copyWith(color: t.mutedInk, fontSize: 11),
            ),
            const SizedBox(height: 8),
            choices(PracticeTargetKind.distance, _kilometres),
          ],
        ],
      ],
    );
  }
}

/// A two-option switch directly above Start, with one line saying what the
/// selected mode gives you. Gym (mock 12d) and On my own (12f) share it, so
/// the two never drift into looking like different kinds of choice.
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({
    required this.leftLabel,
    required this.rightLabel,
    required this.rightSelected,
    required this.hint,
    required this.onPick,
  });

  final String leftLabel;
  final String rightLabel;
  final bool rightSelected;
  final String hint;
  final ValueChanged<bool> onPick;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    Widget option(String label, bool value) {
      final active = rightSelected == value;
      return Expanded(
        child: InkWell(
          onTap: () => onPick(value),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            decoration: BoxDecoration(
              color: active ? t.elevated : null,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: active ? t.green : t.hairline),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: VyanaType.caption.copyWith(
                  color: active ? t.text : t.textSec,
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            option(leftLabel, false),
            const SizedBox(width: 8),
            option(rightLabel, true),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          hint,
          style: VyanaType.caption.copyWith(color: t.mutedInk, fontSize: 12.5),
        ),
      ],
    );
  }
}

/// §5 (12a): "Your history" — three tiles for the last 30 days, then this
/// activity's sessions newest first. Hidden when the practice has never been
/// done, which the caller checks.
class _ActivityHistory extends ConsumerWidget {
  const _ActivityHistory({required this.activity, required this.sessions});

  final Activity activity;
  final List<SessionRow> sessions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final takesReadings =
        ref.watch(ringControllerProvider.select((c) => c.takesReadings));
    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    final recent = [
      for (final s in sessions)
        if (s.startedAt.isAfter(cutoff)) s,
    ];
    var totalMinutes = 0;
    var totalSeconds = 0;
    final hrs = <int>[];
    for (final s in recent) {
      // Item 80: active minutes, rounded, so fifty-second sessions add up
      // to something rather than each truncating to nothing.
      totalMinutes += sessionMinutes(
        summaryJson: s.summaryJson,
        startedAt: s.startedAt,
        endedAt: s.endedAt,
      );
      totalSeconds += sessionSeconds(
        summaryJson: s.summaryJson,
        startedAt: s.startedAt,
        endedAt: s.endedAt,
      );
      final hr = _avgHrOf(s);
      if (hr != null) hrs.add(hr);
    }
    final avgHr = hrs.isEmpty
        ? null
        : (hrs.reduce((a, b) => a + b) / hrs.length).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHead(eyebrow: 'Last 30 days', title: 'Your history'),
        Row(
          children: [
            _HistoryTile(label: 'SESSIONS', value: '${recent.length}'),
            const SizedBox(width: 8),
            // Item 80: "under 1m" rather than "0m". Three fifty-second
            // practices are not nothing, and a screen saying 0 about them
            // is simply wrong.
            _HistoryTile(
              label: 'TOTAL',
              value: minutesLabel(totalMinutes, seconds: totalSeconds),
            ),
            if (takesReadings || avgHr != null) ...[
              const SizedBox(width: 8),
              _HistoryTile(
                label: 'AVG HR',
                value: avgHr == null ? '—' : '$avgHr',
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        for (final s in sessions.take(10))
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: _ActivitySessionRow(row: s),
          ),
      ],
    );
  }
}

int? _avgHrOf(SessionRow row) {
  final raw = row.summaryJson;
  if (raw == null) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      final v = decoded['avgHr'];
      if (v is num && v > 0) return v.round();
    }
  } catch (_) {}
  return null;
}

int? _maxHrOf(SessionRow row) {
  final raw = row.summaryJson;
  if (raw == null) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      final v = decoded['maxHr'];
      if (v is num && v > 0) return v.round();
    }
  } catch (_) {}
  return null;
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
        decoration: BoxDecoration(
          color: t.elevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: t.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            MonoEyebrow(label, size: 11.5, spacing: 0.9),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: VyanaType.label.copyWith(color: t.text, fontSize: 18),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivitySessionRow extends StatelessWidget {
  const _ActivitySessionRow({required this.row});

  final SessionRow row;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final minutes = sessionMinutes(
      summaryJson: row.summaryJson,
      startedAt: row.startedAt,
      endedAt: row.endedAt,
    );
    final avg = _avgHrOf(row);
    final max = _maxHrOf(row);
    return HairlineCard(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      onTap: () => openPastSession(context, row),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 4,
        children: [
          Text(
            '${_recentDay(row.startedAt)} · '
            '${row.startedAt.hour.toString().padLeft(2, '0')}:'
            '${row.startedAt.minute.toString().padLeft(2, '0')}',
            style: VyanaType.caption.copyWith(color: t.text, fontSize: 13.5),
          ),
          Text(
            '${minutes}m'
            '${avg == null ? '' : ' · $avg'}'
            '${max == null ? '' : ' · $max bpm'}',
            style: VyanaType.mono10.copyWith(color: t.mutedInk),
          ),
        ],
      ),
    );
  }
}

/// One collapsed row, open by default until the practice has been done once.
class _HowItWorks extends StatefulWidget {
  const _HowItWorks({
    required this.activity,
    required this.steps,
    required this.accent,
    required this.initiallyOpen,
  });

  final Activity activity;

  /// From [howStepsFor], so the steps follow the Gym / On my own switch and
  /// any target rather than describing one fixed way of practising.
  final List<String> steps;
  final Color accent;
  final bool initiallyOpen;

  @override
  State<_HowItWorks> createState() => _HowItWorksState();
}

class _HowItWorksState extends State<_HowItWorks> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final t = context.vyana;
    final a = widget.activity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'How it works',
                    style: VyanaType.label
                        .copyWith(color: t.heading, fontSize: 16.5),
                  ),
                ),
                VyanaIcon(
                  _open ? 'chevU' : 'chevD',
                  size: 18,
                  color: t.mutedInk,
                ),
              ],
            ),
          ),
        ),
        if (_open) ...[
          for (var i = 0; i < widget.steps.length; i++)
            _HowStep(index: i + 1, text: widget.steps[i], accent: widget.accent),
          // dur appears only as a broad first-time suggestion, never a timer.
          if (!a.isTimed && a.dur > 0) ...[
            const SizedBox(height: 8),
            Text(
              'Most people start with around ${a.dur} minutes, but this one '
              'runs until you end it.',
              style: VyanaType.caption.copyWith(
                color: t.mutedInk,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
          ],
        ],
      ],
    );
  }
}
