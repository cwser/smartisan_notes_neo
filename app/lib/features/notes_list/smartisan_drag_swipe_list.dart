import '../../l10n/strings.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/smartisan_icons.dart';
import '../../widgets/note_search_result.dart';

const double kSmartisanNoteCardHeight = 75.0;
const double kSmartisanSwipeNormalReveal = 84.0;
const double kSmartisanSwipeTrashReveal = 110.0;
const double _swipeOvershoot = 20;
const double kSmartisanSwipeSnapRatio = 0.5;

// Keep drag friction and normal scrolling. Once the finger leaves the
// overscrolled header, return monotonically instead of applying fling energy.
class SmartisanListPhysics extends BouncingScrollPhysics {
  const SmartisanListPhysics({super.parent});

  @override
  SmartisanListPhysics applyTo(ScrollPhysics? ancestor) =>
      SmartisanListPhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if (position.pixels < position.minScrollExtent) {
      return ScrollSpringSimulation(
        SpringDescription.withDampingRatio(mass: 1, stiffness: 340, ratio: 1),
        position.pixels,
        position.minScrollExtent,
        0,
        tolerance: toleranceFor(position),
      );
    }
    return super.createBallisticSimulation(position, velocity);
  }
}

const _swapDuration = Duration(milliseconds: 250);
const kDeleteGapDuration = Duration(milliseconds: 200);

const double kSmartisanMaxDragScrollPxPerSec = 540.0;

class SmartisanDragSwipeList extends StatefulWidget {
  const SmartisanDragSwipeList({
    super.key,
    required this.header,
    required this.notes,
    required this.palette,
    required this.slidOpenNoteId,
    required this.collapsingIds,
    required this.onSlideChanged,
    required this.onTapNote,
    required this.onToggleStar,
    required this.onTogglePin,
    required this.onDeleteNote,
    required this.onReorderNotes,
    this.searchSnippets,
    this.onRestore,
    this.emptyResult,
    this.selectedNoteId,
    this.onBeforeChange,
    this.compact = false,
  });

  final Widget header;
  final bool compact;
  final Widget? emptyResult;
  final String? selectedNoteId;
  final Future<bool> Function()? onBeforeChange;
  final Map<String, String>? searchSnippets;
  final ValueChanged<NoteSummaryModel>? onRestore;

  bool get isTrash => onRestore != null;
  bool get canReorder =>
      !isTrash && searchSnippets == null && notes.length > 1 && collapsingIds.isEmpty;

  final List<NoteSummaryModel> notes;
  final SmartisanPalette palette;
  final String? slidOpenNoteId;
  final Set<String> collapsingIds;
  final ValueChanged<String?> onSlideChanged;
  final ValueChanged<NoteSummaryModel> onTapNote;
  final ValueChanged<NoteSummaryModel> onToggleStar;
  final ValueChanged<NoteSummaryModel> onTogglePin;
  final ValueChanged<NoteSummaryModel> onDeleteNote;
  final Future<void> Function(int oldIndex, int newIndex) onReorderNotes;

  @override
  State<SmartisanDragSwipeList> createState() => _SmartisanDragSwipeListState();
}

class _SmartisanDragSwipeListState extends State<SmartisanDragSwipeList>
    with TickerProviderStateMixin {
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _headerKey = GlobalKey();
  final ValueNotifier<double> _floatTopY = ValueNotifier(0);

  late final AnimationController _dropAnim;
  late final AnimationController _clips;
  late final Ticker _edgeScrollTicker;

  int _firstDragSlot = 0;
  int _lastDragSlot = 0;
  int? _dragFromIndex;
  final _dragHoverIndex = ValueNotifier<int>(0);
  double _edgeSpeed = 0;
  int? _activeDragPointer;
  int? _lastDownPointer;
  NoteSummaryModel? _draggedNote;
  double _lastPointerLocalY = 0;
  double _grabOffset = 0;
  double _dropStartY = 0;
  double _dropTargetY = 0;
  bool _dropping = false;
  Duration _lastTickElapsed = Duration.zero;

  double get _rowHeight => widget.compact ? 56.5 : kSmartisanNoteCardHeight;
  bool get _isDragging => _dragFromIndex != null && _draggedNote != null;

  @override
  void initState() {
    super.initState();
    _clips = AnimationController(vsync: this, duration: const Duration(milliseconds: 140));
    _dropAnim = AnimationController(vsync: this, duration: _swapDuration);
    _dropAnim.addListener(_onDropAnimTick);
    _edgeScrollTicker = createTicker(_onEdgeScrollTick);
  }

  @override
  void didUpdateWidget(covariant SmartisanDragSwipeList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging) return;
    final sameOrder =
        oldWidget.notes.length == widget.notes.length &&
        oldWidget.notes.asMap().entries.every((entry) {
          final current = widget.notes[entry.key];
          return entry.value.id == current.id && entry.value.isPinned == current.isPinned;
        });
    if (sameOrder && widget.canReorder) return;
    _edgeScrollTicker.stop();
    _dropAnim.stop();
    _clearDrag();
  }

  void _clearDrag() {
    _activeDragPointer = null;
    _dragFromIndex = null;
    _edgeSpeed = 0;
    _draggedNote = null;
    _dropping = false;
  }

  @override
  void dispose() {
    _edgeScrollTicker.dispose();
    _dropAnim.removeListener(_onDropAnimTick);
    _dropAnim.dispose();
    _clips.dispose();
    _floatTopY.dispose();
    _dragHoverIndex.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  double _measureHeaderHeight() {
    final box = _headerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      return box.size.height;
    }
    return widget.isTrash ? 0 : 43;
  }

  double _viewportHeight() {
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) return box.size.height;
    return MediaQuery.sizeOf(context).height;
  }

  double _globalToLocalY(Offset globalPosition) {
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return globalPosition.dy;
    return box.globalToLocal(globalPosition).dy;
  }

  double _scrollOffset() {
    return _scrollCtrl.hasClients ? _scrollCtrl.offset : 0.0;
  }

  double _slotTopInViewport(int slotIndex) {
    return _measureHeaderHeight() + slotIndex * _rowHeight - _scrollOffset();
  }

  void _startDrag(int index, Offset globalPosition) {
    if (_isDragging || !widget.canReorder || index < 0 || index >= widget.notes.length) return;
    final pinnedCount = widget.notes.takeWhile((n) => n.isPinned).length;
    final pinned = widget.notes[index].isPinned;
    _firstDragSlot = pinned ? 0 : pinnedCount;
    _lastDragSlot = pinned ? pinnedCount - 1 : widget.notes.length - 1;
    if (_firstDragSlot > _lastDragSlot) return;

    HapticFeedback.mediumImpact();
    if (widget.slidOpenNoteId != null) {
      widget.onSlideChanged(null);
    }

    final localY = _globalToLocalY(globalPosition);
    final slotTop = _slotTopInViewport(index);
    FocusScope.of(context).unfocus();
    _lastPointerLocalY = localY;
    _grabOffset = (localY - slotTop).clamp(0.0, _rowHeight);
    _activeDragPointer = _lastDownPointer;
    _floatTopY.value = slotTop;
    _clips.forward(from: 0);

    setState(() {
      _dragFromIndex = index;
      _dragHoverIndex.value = index;
      _draggedNote = widget.notes[index];
      _dropping = false;
    });

    _updateEdgeScroll();
  }

  void _updateDrag(Offset globalPosition) {
    if (!_isDragging || _dropping) return;
    final localY = _globalToLocalY(globalPosition);
    _lastPointerLocalY = localY;
    _trackFinger();
    _updateEdgeScroll();
  }

  void _trackFinger() {
    final minY = math.max(_slotTopInViewport(_firstDragSlot), 35.0 - _rowHeight / 2);
    final maxY = math.min(_slotTopInViewport(_lastDragSlot), _viewportHeight() - _rowHeight);
    _floatTopY.value = (_lastPointerLocalY - _grabOffset).clamp(minY, math.max(minY, maxY));
    _recomputeHoverIndex();
  }

  void _recomputeHoverIndex() {
    if (!_isDragging || widget.notes.isEmpty) return;
    final headerH = _measureHeaderHeight();
    final centerInContent = _floatTopY.value + _scrollOffset() + _rowHeight * 0.5;
    final raw = ((centerInContent - headerH) / _rowHeight).floor();
    final clamped = raw.clamp(_firstDragSlot, _lastDragSlot);
    if (clamped != _dragHoverIndex.value) {
      HapticFeedback.selectionClick();
      _dragHoverIndex.value = clamped;
    }
  }

  void _updateEdgeScroll() {
    final vh = _viewportHeight();
    final band = math.min(_rowHeight, vh / 2);
    final distance = _lastPointerLocalY - _lastPointerLocalY.clamp(band, vh - band);
    final factor = band <= 0 ? 0.0 : (distance / band).clamp(-1.0, 1.0);
    _edgeSpeed = factor * kSmartisanMaxDragScrollPxPerSec;
    if (factor.abs() <= 0.01 || !_scrollCtrl.hasClients) {
      _edgeScrollTicker.stop();
    } else if (!_edgeScrollTicker.isActive) {
      _lastTickElapsed = Duration.zero;
      _edgeScrollTicker.start();
    }
  }

  void _onEdgeScrollTick(Duration elapsed) {
    if (!_isDragging || _dropping || !_scrollCtrl.hasClients) {
      _edgeScrollTicker.stop();
      return;
    }
    final dt = _lastTickElapsed == Duration.zero
        ? 0.016
        : ((elapsed - _lastTickElapsed).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    _lastTickElapsed = elapsed;
    final pos = _scrollCtrl.position;
    final next = (pos.pixels + _edgeSpeed * dt).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if (next == pos.pixels) {
      _edgeScrollTicker.stop();
      return;
    }
    _scrollCtrl.jumpTo(next);
    _trackFinger();
  }

  void _onDropAnimTick() {
    final t = Curves.easeOut.transform(_dropAnim.value);
    _floatTopY.value = _dropStartY + (_dropTargetY - _dropStartY) * t;
  }

  Future<void> _endDrag({bool cancelled = false}) async {
    if (!_isDragging || _dropping) return;
    _activeDragPointer = null;
    if (_edgeScrollTicker.isActive) {
      _edgeScrollTicker.stop();
    }

    final from = _dragFromIndex!;
    final to = cancelled ? from : _dragHoverIndex.value;
    _dropStartY = _floatTopY.value;
    _dropTargetY = _slotTopInViewport(to);

    _dropping = true;
    _dragHoverIndex.value = to;

    _clips.reverse();
    await _dropAnim.forward(from: 0);
    if (!mounted) return;

    // Keep the gap and the floating copy alive until a delayed change
    // to manual sorting publishes the new order. Otherwise the old row
    // flashes back at its original index for one frame.
    final dragged = _draggedNote;
    try {
      if (!cancelled && from != to && from < widget.notes.length && to < widget.notes.length) {
        await widget.onReorderNotes(from, to);
      }
    } catch (_) {
      if (mounted) showSmartisanToast(context, '排序失败，请重试');
    } finally {
      if (mounted && _draggedNote == dragged) setState(_clearDrag);
    }
  }

  double _visualShiftForIndex(int index, int hover) {
    final from = _dragFromIndex;
    if (from == null) return 0.0;
    if (index == from) {
      return (hover - from) * _rowHeight;
    }
    if (from < hover && index > from && index <= hover) {
      return -_rowHeight;
    }
    if (from > hover && index >= hover && index < from) {
      return _rowHeight;
    }
    return 0.0;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _lastDownPointer ??= e.pointer;
      },
      onPointerMove: (e) {
        if (_isDragging &&
            !_dropping &&
            (_activeDragPointer == null || e.pointer == _activeDragPointer)) {
          _updateDrag(e.position);
        }
      },
      onPointerUp: (e) {
        if (_isDragging &&
            !_dropping &&
            (_activeDragPointer == null || e.pointer == _activeDragPointer)) {
          _endDrag(cancelled: false);
        }
        if (_lastDownPointer == e.pointer) _lastDownPointer = null;
      },
      onPointerCancel: (e) {
        if (_isDragging &&
            !_dropping &&
            (_activeDragPointer == null || e.pointer == _activeDragPointer)) {
          _endDrag(cancelled: true);
        }
        if (_lastDownPointer == e.pointer) _lastDownPointer = null;
      },
      child: Stack(
        key: _stackKey,
        clipBehavior: Clip.none,
        children: [
          ListView.builder(
            controller: _scrollCtrl,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: _isDragging
                ? const NeverScrollableScrollPhysics()
                : const SmartisanListPhysics(parent: AlwaysScrollableScrollPhysics()),
            scrollCacheExtent: const ScrollCacheExtent.pixels(600),
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 44),
            itemCount: widget.notes.length + 1 + (widget.emptyResult == null ? 0 : 1),
            itemBuilder: (ctx, rawIndex) {
              if (rawIndex == 0) {
                return KeyedSubtree(key: _headerKey, child: widget.header);
              }
              if (rawIndex > widget.notes.length) return widget.emptyResult!;
              final index = rawIndex - 1;
              final note = widget.notes[index];
              final collapsing = widget.collapsingIds.contains(note.id);
              final isDraggedRow = _dragFromIndex == index;

              return AnimatedSize(
                key: ValueKey('row_${note.id}'),
                duration: kDeleteGapDuration,
                curve: Curves.easeOutCubic,
                child: collapsing
                    ? const SizedBox(width: double.infinity, height: 0)
                    : ValueListenableBuilder<int>(
                        valueListenable: _dragHoverIndex,
                        builder: (_, hover, card) => TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: _visualShiftForIndex(index, hover)),
                          duration: _isDragging ? _swapDuration : Duration.zero,
                          curve: Curves.easeOut,
                          builder: (ctx, dy, child) =>
                              Transform.translate(offset: Offset(0, dy), child: child),
                          child: card,
                        ),
                        child: RepaintBoundary(
                          child: SmartisanSwipeNoteCard(
                            key: ValueKey('card_${note.id}'),
                            note: note,
                            compact: widget.compact,
                            palette: widget.palette,
                            isTrash: widget.isTrash,
                            selected: widget.selectedNoteId == note.id,
                            hideClip: _isDragging,
                            onBeforeDelete: widget.selectedNoteId == note.id
                                ? widget.onBeforeChange
                                : null,
                            onRestore: widget.isTrash ? () => widget.onRestore!(note) : null,
                            highlightSnippet: widget.searchSnippets?[note.id],
                            slidOpen: widget.slidOpenNoteId == note.id,
                            emptySlotOnly: isDraggedRow,
                            dragEnabled: widget.canReorder,
                            onSlideChanged: (open) => widget.onSlideChanged(open ? note.id : null),
                            onTap: () => widget.onTapNote(note),
                            onToggleStar: () => widget.onToggleStar(note),
                            onTogglePin: () => widget.onTogglePin(note),
                            onDelete: () => widget.onDeleteNote(note),
                            onDragStart: (globalPos) => _startDrag(index, globalPos),
                          ),
                        ),
                      ),
              );
            },
          ),
          if (_isDragging)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<double>(
                valueListenable: _floatTopY,
                builder: (_, topY, card) =>
                    Transform.translate(offset: Offset(0, topY), child: card),
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: SmartisanSwipeNoteCard(
                      key: const ValueKey('floating_drag_card'),
                      note: _draggedNote!,
                      compact: widget.compact,
                      palette: widget.palette,
                      isTrash: false,
                      slidOpen: false,
                      hideClip: true,
                      forcePressed: true,
                      onSlideChanged: (_) {},
                      onTap: () {},
                      onToggleStar: () {},
                      onTogglePin: () {},
                      onDelete: () {},
                    ),
                  ),
                ),
              ),
            ),
          // Clips are fixed to the board, above both the moving paper and the lifted copy.
          if (_isDragging && !widget.compact)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_scrollCtrl, _clips]),
                  builder: (context, _) {
                    final start = _slotTopInViewport(0);
                    final first = math.max(0, (-start / _rowHeight).floor());
                    final end = math.min(
                      widget.notes.length,
                      ((_viewportHeight() - start) / _rowHeight).ceil(),
                    );
                    final lifted = Curves.easeOut.transform(_clips.value);
                    return Stack(
                      children: [
                        for (var i = first; i < end; i++)
                          Positioned(
                            key: ValueKey('board_clip_$i'),
                            left: 0,
                            top: start + _rowHeight * i,
                            child: _NoteClip(isDark: widget.palette.isDark, lifted: lifted),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NoteClip extends StatelessWidget {
  const _NoteClip({required this.isDark, required this.lifted});

  final bool isDark;
  final double lifted;

  @override
  Widget build(BuildContext context) {
    Widget clip(String asset) => Image(
      image: SmartisanAssets.imageProvider(asset, isDark: isDark, scale: 3),
      width: 29,
      height: 75,
      gaplessPlayback: true,
      fit: BoxFit.contain,
    );
    if (lifted == 0) return clip('clip_normal');
    if (lifted == 1) return clip('clip_up');
    return Stack(
      children: [
        Transform.scale(
          scaleX: 1 - .46 * lifted,
          alignment: Alignment.centerLeft,
          child: Opacity(opacity: 1 - lifted, child: clip('clip_normal')),
        ),
        Opacity(opacity: lifted, child: clip('clip_up')),
      ],
    );
  }
}

class SmartisanSwipeNoteCard extends StatefulWidget {
  const SmartisanSwipeNoteCard({
    super.key,
    required this.note,
    required this.palette,
    required this.isTrash,
    required this.slidOpen,
    required this.onSlideChanged,
    required this.onTap,
    required this.onToggleStar,
    required this.onTogglePin,
    required this.onDelete,
    this.onRestore,
    this.highlightSnippet,
    this.hideClip = false,
    this.compact = false,
    this.selected = false,
    this.onBeforeDelete,
    this.forcePressed = false,
    this.emptySlotOnly = false,
    this.dragEnabled = false,
    this.onDragStart,
  });

  final NoteSummaryModel note;
  final SmartisanPalette palette;
  final bool isTrash;
  final bool slidOpen;
  final ValueChanged<bool> onSlideChanged;
  final VoidCallback onTap;
  final VoidCallback onToggleStar;
  final VoidCallback onTogglePin;
  final VoidCallback onDelete;
  final VoidCallback? onRestore;
  final String? highlightSnippet;
  final bool hideClip;
  final bool compact;
  final bool selected;
  final Future<bool> Function()? onBeforeDelete;
  final bool forcePressed;
  final bool emptySlotOnly;
  final bool dragEnabled;
  final ValueChanged<Offset>? onDragStart;

  @override
  State<SmartisanSwipeNoteCard> createState() => _SmartisanSwipeNoteCardState();
}

class _SmartisanSwipeNoteCardState extends State<SmartisanSwipeNoteCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slideAnimCtrl;
  double _animFromDx = 0;
  double _animToDx = 0;
  final _slideOffset = ValueNotifier(0.0);
  double get _dx => _slideOffset.value;
  bool _draggingHorizontal = false;
  double _dragDistance = 0;
  bool _pressed = false;
  bool _deletePressed = false;
  bool _flyingOut = false;
  bool _confirming = false;

  double get _revealWidth =>
      widget.isTrash ? kSmartisanSwipeTrashReveal : kSmartisanSwipeNormalReveal;

  @override
  void initState() {
    super.initState();
    _slideOffset.value = widget.slidOpen ? _revealWidth : 0.0;
    _slideAnimCtrl = AnimationController(vsync: this, duration: SmartisanMotion.slideReveal)
      ..addListener(_onSlideAnimTick);
  }

  @override
  void dispose() {
    _slideAnimCtrl.removeListener(_onSlideAnimTick);
    _slideAnimCtrl.dispose();
    _slideOffset.dispose();
    super.dispose();
  }

  void _onSlideAnimTick() {
    if (_flyingOut) {
      final card = const Interval(
        .2,
        1,
        curve: Curves.easeOutCubic,
      ).transform(_slideAnimCtrl.value);
      _slideOffset.value = _animFromDx + (_animToDx - _animFromDx) * card;
    } else {
      final t = Curves.easeOut.transform(_slideAnimCtrl.value);
      _slideOffset.value = _animFromDx + (_animToDx - _animFromDx) * t;
    }
  }

  void _animateTo(double target, {Duration duration = SmartisanMotion.slideReveal}) {
    if (_slideAnimCtrl.isAnimating && _animToDx == target) return;
    _slideAnimCtrl.stop();
    _animFromDx = _dx;
    _animToDx = target;
    if ((_animToDx - _animFromDx).abs() < 0.2) {
      _slideOffset.value = target;
      return;
    }
    _slideAnimCtrl.duration = duration;
    _slideAnimCtrl.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant SmartisanSwipeNoteCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slidOpen != widget.slidOpen && !_draggingHorizontal && !_flyingOut) {
      _animateTo(widget.slidOpen ? _revealWidth : 0.0);
    }
  }

  Future<void> _triggerFlyOutDelete() async {
    if (_flyingOut || _confirming) return;
    if (_deletePressed) setState(() => _deletePressed = false);
    final id = widget.note.id;
    final permanent = widget.isTrash;
    bool sameTarget() => widget.note.id == id && widget.isTrash == permanent;
    _confirming = true;
    try {
      if (permanent) {
        final confirmed = await confirmNoteDeletion(
          context,
          isDark: widget.palette.isDark,
          permanent: true,
        );
        if (!confirmed || !mounted || !sameTarget()) return;
      }
      final before = widget.onBeforeDelete;
      if (before != null && !await before()) return;
      if (!mounted || !sameTarget()) return;
    } finally {
      _confirming = false;
    }
    HapticFeedback.mediumImpact();
    final cardWidth = context.size!.width;
    setState(() => _flyingOut = true);
    _animFromDx = _dx;
    _animToDx = cardWidth;
    _slideAnimCtrl.duration = const Duration(milliseconds: 400);
    await _slideAnimCtrl.forward(from: 0);
    if (mounted && sameTarget()) widget.onDelete();
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    if (_flyingOut || widget.emptySlotOnly) return;
    _slideAnimCtrl.stop();
    _draggingHorizontal = true;
    _dragDistance = _dx;
    if (_pressed) setState(() => _pressed = false);
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (!_draggingHorizontal || _flyingOut) return;
    _dragDistance = (_dragDistance + details.delta.dx).clamp(0.0, double.infinity);
    final excess = _dragDistance - _revealWidth;
    _slideOffset.value = excess <= 0
        ? _dragDistance
        : _revealWidth + excess * _swipeOvershoot / (excess + _swipeOvershoot);
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    if (!_draggingHorizontal || _flyingOut) return;
    _draggingHorizontal = false;
    final velocity = details.primaryVelocity ?? 0.0;
    final bool shouldOpen;
    if (velocity > 240.0) {
      shouldOpen = true;
    } else if (velocity < -240.0) {
      shouldOpen = false;
    } else {
      shouldOpen = _dx >= _revealWidth * kSmartisanSwipeSnapRatio;
    }
    if (shouldOpen && !widget.slidOpen) HapticFeedback.selectionClick();
    _animateTo(shouldOpen ? _revealWidth : 0.0);
    widget.onSlideChanged(shouldOpen);
  }

  void _onHorizontalDragCancel() {
    if (!_draggingHorizontal || _flyingOut) return;
    _draggingHorizontal = false;
    _animateTo(widget.slidOpen ? _revealWidth : 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final isDark = p.isDark;
    final note = widget.note;
    final cachedThumbPath = note.firstImageHash != null
        ? RustCore.instance.cachedAttachmentPath(note.firstImageHash!)
        : null;

    final compact = widget.compact;
    final pressed = _pressed || widget.forcePressed;
    final height = compact ? 56.5 : kSmartisanNoteCardHeight;
    final cardBody = Container(
      height: height,
      decoration: compact
          ? BoxDecoration(
              color: pressed || widget.selected
                  ? (isDark ? const Color(0xFF393539) : const Color(0xFFF0EADD))
                  : (isDark ? p.cardBg : const Color(0xFFFBF7ED)),
              border: Border(bottom: BorderSide(color: p.dividerDark, width: 0.5)),
            )
          : BoxDecoration(
              image: DecorationImage(
                image: SmartisanAssets.imageProvider(
                  pressed ? 'list_item_bg_down' : 'list_item_bg',
                  isDark: isDark,
                ),
                fit: BoxFit.fill,
                centerSlice: isDark
                    ? const Rect.fromLTRB(39, 26, 305, 45)
                    : const Rect.fromLTRB(44, 26, 399, 45),
              ),
            ),
      child: Stack(
        children: [
          Positioned(
            top: compact ? 1 : 4,
            left: compact ? 16 : 52,
            right: 82,
            height: 24,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _formatSmartisanTime(note.updatedAt.toLocal()),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: p.timeText,
                  fontSize: compact ? 11 : 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          Positioned(
            top: compact ? 21 : 29,
            height: compact ? 34 : 42,
            left: compact ? 16 : 52,
            right: compact
                ? 88
                : (cachedThumbPath != null || note.hasImages)
                ? 56
                : 25,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (note.isLocked) ...[
                  Icon(Icons.lock_outline_rounded, size: 15, color: p.quoteText),
                  const SizedBox(width: 5),
                ],
                Expanded(
                  child: widget.highlightSnippet != null && widget.highlightSnippet!.isNotEmpty
                      ? NoteSearchResult(note: note, snippet: widget.highlightSnippet!, palette: p)
                      : Text(
                          note.isLocked
                              ? (context.english ? 'Encrypted note' : '${note.title}（已加密）')
                              : note.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.listTitle,
                            fontSize: compact ? 16 : SmartisanMetrics.listTitleSize,
                            height: 1.25,
                          ),
                        ),
                ),
              ],
            ),
          ),
          if (cachedThumbPath != null && !compact)
            Positioned(
              right: 14,
              bottom: 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Image.file(
                  File(cachedThumbPath),
                  width: 34,
                  height: 34,
                  cacheWidth: 102,
                  fit: BoxFit.cover,
                ),
              ),
            )
          else if (note.hasImages && !compact)
            Positioned(
              right: 0,
              bottom: 0,
              child: Image(
                image: SmartisanAssets.imageProvider('list_img_icon', isDark: isDark, scale: 3.0),
              ),
            ),
          if (!widget.isTrash) ...[
            Positioned(
              top: compact ? 6 : 0,
              right: 44,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.lightImpact();
                  widget.onTogglePin();
                },
                child: Semantics(
                  label: note.isPinned ? '取消置顶' : '置顶便签',
                  button: true,
                  child: SizedBox(
                    width: 40,
                    height: 44,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: compact ? 0 : 10),
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 160),
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(scale: animation, child: child),
                          child: Image(
                            key: ValueKey(note.isPinned),
                            image: SmartisanAssets.imageProvider(
                              note.isPinned ? 'icon_top_checked' : 'icon_top_normal',
                              isDark: isDark,
                            ),
                            width: 28,
                            height: 24,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: compact ? 6 : 0,
              right: 6,
              child: StarBounceButton(
                starred: note.isStarred,
                compact: compact,
                isDark: isDark,
                onTap: widget.onToggleStar,
              ),
            ),
          ],
        ],
      ),
    );

    final gestures = <Type, GestureRecognizerFactory>{
      HorizontalDragGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
            () => HorizontalDragGestureRecognizer(),
            (instance) {
              instance
                ..dragStartBehavior = DragStartBehavior.down
                ..onStart = _onHorizontalDragStart
                ..onUpdate = _onHorizontalDragUpdate
                ..onEnd = _onHorizontalDragEnd
                ..onCancel = _onHorizontalDragCancel;
            },
          ),
      TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
        () => TapGestureRecognizer(),
        (instance) {
          instance
            ..onTapDown = (_) {
              if (!_flyingOut) setState(() => _pressed = true);
            }
            ..onTapCancel = () {
              if (_pressed) setState(() => _pressed = false);
            }
            ..onSecondaryTap = () {
              if (!_flyingOut && !widget.emptySlotOnly) widget.onSlideChanged(!widget.slidOpen);
            }
            ..onTapUp = (details) {
              if (_pressed) setState(() => _pressed = false);
              if (_flyingOut || widget.emptySlotOnly) return;
              widget.onTap();
            };
        },
      ),
      if (widget.dragEnabled && widget.onDragStart != null)
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(),
              (instance) {
                instance.onLongPressStart = (details) {
                  if (_pressed) setState(() => _pressed = false);
                  if (_dx > 4.0) return;
                  widget.onDragStart?.call(details.globalPosition);
                };
              },
            ),
    };

    // Resolve these once per card state change, and only when the swipe reveals them.
    late final deleteArea = Positioned(
      left: compact ? 0 : 21,
      width: 157,
      height: 71,
      child: IgnorePointer(
        ignoring: _flyingOut,
        child: AnimatedBuilder(
          animation: _slideAnimCtrl,
          builder: (_, child) {
            if (!_flyingOut) return child!;
            final t = const Interval(0, .3, curve: Curves.easeOut).transform(_slideAnimCtrl.value);
            return Opacity(
              opacity: 1 - t,
              child: Transform.translate(offset: Offset(107 * t, 0), child: child),
            );
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
              image: DecorationImage(
                image: SmartisanAssets.imageProvider(
                  widget.isTrash
                      ? (_deletePressed ? 'bg_slider_delete_p' : 'bg_slide_recycle')
                      : (_deletePressed ? 'btn_slide_delete_press' : 'btn_slide_delete'),
                  isDark: isDark,
                ),
                fit: BoxFit.fill,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(left: 5, top: 8),
              child: Row(
                children: [
                  if (widget.isTrash)
                    GestureDetector(
                      key: ValueKey('slide_restore_btn_${note.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onRestore,
                      child: SizedBox(
                        width: 46,
                        height: 44,
                        child: Center(
                          child: Image(
                            image: SmartisanAssets.imageProvider(
                              'btn_slide_restore',
                              isDark: isDark,
                            ),
                            semanticLabel: context.tr('恢复便签'),
                            width: 45,
                            height: 28.5,
                          ),
                        ),
                      ),
                    ),
                  GestureDetector(
                    key: ValueKey('slide_${widget.isTrash ? "purge" : "delete"}_btn_${note.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (_) => setState(() => _deletePressed = true),
                    onTapCancel: () => setState(() => _deletePressed = false),
                    onTapUp: (_) => _triggerFlyOutDelete(),
                    child: SizedBox(
                      width: widget.isTrash ? 46 : 68,
                      height: 44,
                      child: widget.isTrash
                          ? Center(
                              child: Image(
                                image: SmartisanAssets.imageProvider(
                                  'btn_slide_delete_complete',
                                  isDark: isDark,
                                ),
                                semanticLabel: context.tr('永久删除便签'),
                                width: 45,
                                height: 28.5,
                              ),
                            )
                          : Padding(
                              padding: const EdgeInsets.only(left: 31),
                              child: Center(
                                child: Text(
                                  context.tr('删除'),
                                  semanticsLabel: context.tr('移入回收站'),
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: context.english ? 10 : 13,
                                    shadows: [
                                      Shadow(color: Color(0x4D551810), offset: Offset(0, -1)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    late final loweredClip = _NoteClip(isDark: isDark, lifted: 0);
    late final raisedClip = _NoteClip(isDark: isDark, lifted: 1);

    return SizedBox(
      height: height,
      child: ValueListenableBuilder<double>(
        valueListenable: _slideOffset,
        child: Listener(
          onPointerCancel: (_) => _onHorizontalDragCancel(),
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: gestures,
            child: Visibility(
              visible: !widget.emptySlotOnly,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Semantics(
                selected: widget.selected,
                child: RepaintBoundary(child: cardBody),
              ),
            ),
          ),
        ),
        builder: (context, dx, body) {
          final clipUp = widget.emptySlotOnly || dx > 2.0;
          final showDeleteArea = !widget.emptySlotOnly && dx > 0.5 && !widget.forcePressed;
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerLeft,
            children: [
              if (showDeleteArea) deleteArea,
              Transform.translate(offset: Offset(widget.emptySlotOnly ? 0 : dx, 0), child: body),
              if (!widget.hideClip && !compact && !_flyingOut)
                Positioned(left: 0, child: IgnorePointer(child: clipUp ? raisedClip : loweredClip)),
            ],
          );
        },
      ),
    );
  }

  String _formatSmartisanTime(DateTime dt) {
    if (context.english) return DateFormat('MMM d, yyyy · HH:mm', 'en').format(dt);
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '今天 ${DateFormat('HH:mm').format(dt)}';
    }
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    if (dt.year == yesterday.year && dt.month == yesterday.month && dt.day == yesterday.day) {
      return '昨天 ${DateFormat('HH:mm').format(dt)}';
    }
    if (dt.year == now.year) {
      return DateFormat('M月d日 HH:mm').format(dt);
    }
    return DateFormat('yyyy年M月d日').format(dt);
  }
}
