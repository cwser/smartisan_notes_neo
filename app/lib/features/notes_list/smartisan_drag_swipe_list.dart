import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_icons.dart';

const double kSmartisanNoteCardHeight = 78.3;
const double kSmartisanSwipeNormalReveal = 104.0;
const double kSmartisanSwipeTrashReveal = 146.0;
const double kSmartisanSwipeOverflowFactor = 0.2;
const double kSmartisanSwipeSnapRatio = 0.5;
const double kSmartisanDragScrollEdgeRatio = 0.25;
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
  });

  final Widget header;
  final List<NoteSummaryModel> notes;
  final SmartisanPalette palette;
  final String? slidOpenNoteId;
  final Set<String> collapsingIds;
  final ValueChanged<String?> onSlideChanged;
  final void Function(NoteSummaryModel note, double tapY) onTapNote;
  final ValueChanged<NoteSummaryModel> onToggleStar;
  final ValueChanged<NoteSummaryModel> onTogglePin;
  final ValueChanged<NoteSummaryModel> onDeleteNote;
  final void Function(int oldIndex, int newIndex) onReorderNotes;

  @override
  State<SmartisanDragSwipeList> createState() => _SmartisanDragSwipeListState();
}

class _SmartisanDragSwipeListState extends State<SmartisanDragSwipeList>
    with TickerProviderStateMixin {
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _headerKey = GlobalKey();
  final ValueNotifier<double> _floatTopY = ValueNotifier(0);

  late final AnimationController _liftAnim;
  late final AnimationController _dropAnim;
  late final Ticker _edgeScrollTicker;

  int? _dragFromIndex;
  int? _dragHoverIndex;
  int? _activeDragPointer;
  int? _lastDownPointer;
  NoteSummaryModel? _draggedNote;
  double _grabOffsetInCard = 0;
  double _lastPointerLocalY = 0;
  double _dropStartY = 0;
  double _dropTargetY = 0;
  bool _dropping = false;
  Duration _lastTickElapsed = Duration.zero;

  bool get _isDragging => _dragFromIndex != null && _draggedNote != null;

  @override
  void initState() {
    super.initState();
    _liftAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
    );
    _dropAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 185),
    );
    _dropAnim.addListener(_onDropAnimTick);
    _edgeScrollTicker = createTicker(_onEdgeScrollTick);
  }

  @override
  void dispose() {
    _edgeScrollTicker.dispose();
    _dropAnim.removeListener(_onDropAnimTick);
    _dropAnim.dispose();
    _liftAnim.dispose();
    _floatTopY.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  double _measureHeaderHeight() {
    final box = _headerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize && box.size.height > 0) {
      return box.size.height;
    }
    return 49.0;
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
    return _measureHeaderHeight() + slotIndex * kSmartisanNoteCardHeight - _scrollOffset();
  }

  void _startDrag(int index, Offset globalPosition) {
    if (_dropping || index < 0 || index >= widget.notes.length) return;
    if (widget.notes.length <= 1) return;

    HapticFeedback.mediumImpact();
    if (widget.slidOpenNoteId != null) {
      widget.onSlideChanged(null);
    }

    final localY = _globalToLocalY(globalPosition);
    final slotTop = _slotTopInViewport(index);
    final grab = (localY - slotTop).clamp(8.0, kSmartisanNoteCardHeight - 8.0);

    _grabOffsetInCard = grab;
    _lastPointerLocalY = localY;
    _activeDragPointer = _lastDownPointer;
    _floatTopY.value = slotTop;

    setState(() {
      _dragFromIndex = index;
      _dragHoverIndex = index;
      _draggedNote = widget.notes[index];
      _dropping = false;
    });

    _liftAnim.forward(from: 0);
    _lastTickElapsed = Duration.zero;
    if (!_edgeScrollTicker.isActive) {
      _edgeScrollTicker.start();
    }
  }

  void _updateDrag(Offset globalPosition) {
    if (!_isDragging || _dropping) return;
    final localY = _globalToLocalY(globalPosition);
    _lastPointerLocalY = localY;

    final vh = _viewportHeight();
    final minY = -kSmartisanNoteCardHeight * 0.25;
    final maxY = vh - kSmartisanNoteCardHeight * 0.75;
    _floatTopY.value = (localY - _grabOffsetInCard).clamp(minY, maxY);
    _recomputeHoverIndex();
  }

  void _recomputeHoverIndex() {
    if (!_isDragging || widget.notes.isEmpty) return;
    final headerH = _measureHeaderHeight();
    final centerInContent = _floatTopY.value + _scrollOffset() + kSmartisanNoteCardHeight * 0.5;
    final raw = ((centerInContent - headerH) / kSmartisanNoteCardHeight).floor();
    final clamped = raw.clamp(0, widget.notes.length - 1);
    if (clamped != _dragHoverIndex) {
      HapticFeedback.selectionClick();
      setState(() => _dragHoverIndex = clamped);
    }
  }

  void _onEdgeScrollTick(Duration elapsed) {
    if (!_isDragging || _dropping || !_scrollCtrl.hasClients) return;
    final dt = _lastTickElapsed == Duration.zero
        ? 0.016
        : ((elapsed - _lastTickElapsed).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    _lastTickElapsed = elapsed;

    final vh = _viewportHeight();
    if (vh <= 0) return;
    final edgeBand = vh * kSmartisanDragScrollEdgeRatio;
    double speedFactor = 0.0;

    if (_lastPointerLocalY < edgeBand) {
      speedFactor = -((edgeBand - _lastPointerLocalY) / edgeBand).clamp(0.0, 1.0);
    } else if (_lastPointerLocalY > vh - edgeBand) {
      speedFactor = ((_lastPointerLocalY - (vh - edgeBand)) / edgeBand).clamp(0.0, 1.0);
    }

    if (speedFactor.abs() > 0.01) {
      final pos = _scrollCtrl.position;
      final delta = speedFactor * kSmartisanMaxDragScrollPxPerSec * dt;
      final next = (_scrollCtrl.offset + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if ((next - _scrollCtrl.offset).abs() > 0.1) {
        _scrollCtrl.jumpTo(next);
        _recomputeHoverIndex();
      }
    }
  }

  void _onDropAnimTick() {
    final t = SmartisanMotion.decelerateQuint.transform(_dropAnim.value);
    _floatTopY.value = _dropStartY + (_dropTargetY - _dropStartY) * t;
  }

  Future<void> _endDrag({bool cancelled = false}) async {
    if (!_isDragging || _dropping) return;
    _activeDragPointer = null;
    if (_edgeScrollTicker.isActive) {
      _edgeScrollTicker.stop();
    }

    final from = _dragFromIndex!;
    final to = cancelled ? from : (_dragHoverIndex ?? from);
    _dropStartY = _floatTopY.value;
    _dropTargetY = _slotTopInViewport(to);

    setState(() {
      _dropping = true;
      _dragHoverIndex = to;
    });

    _liftAnim.reverse();
    await _dropAnim.forward(from: 0);
    if (!mounted) return;

    setState(() {
      _dragFromIndex = null;
      _dragHoverIndex = null;
      _draggedNote = null;
      _dropping = false;
    });

    if (!cancelled && from != to && from < widget.notes.length && to < widget.notes.length) {
      widget.onReorderNotes(from, to);
    }
  }

  double _visualShiftForIndex(int index) {
    final from = _dragFromIndex;
    final hover = _dragHoverIndex;
    if (from == null || hover == null) return 0.0;
    if (index == from) {
      return (hover - from) * kSmartisanNoteCardHeight;
    }
    if (from < hover && index > from && index <= hover) {
      return -kSmartisanNoteCardHeight;
    }
    if (from > hover && index >= hover && index < from) {
      return kSmartisanNoteCardHeight;
    }
    return 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.palette.isDark;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _lastDownPointer = e.pointer;
      },
      onPointerMove: (e) {
        if (_isDragging && !_dropping && (_activeDragPointer == null || e.pointer == _activeDragPointer)) {
          _updateDrag(e.position);
        }
      },
      onPointerUp: (e) {
        if (_isDragging && !_dropping && (_activeDragPointer == null || e.pointer == _activeDragPointer)) {
          _endDrag(cancelled: false);
        }
        if (_lastDownPointer == e.pointer) _lastDownPointer = null;
      },
      onPointerCancel: (e) {
        if (_isDragging && !_dropping && (_activeDragPointer == null || e.pointer == _activeDragPointer)) {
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
            physics: _isDragging
                ? const NeverScrollableScrollPhysics()
                : const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            cacheExtent: 600,
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 44),
            itemCount: widget.notes.length + 1,
            itemBuilder: (ctx, rawIndex) {
              if (rawIndex == 0) {
                return KeyedSubtree(key: _headerKey, child: widget.header);
              }
              final index = rawIndex - 1;
              final note = widget.notes[index];
              final collapsing = widget.collapsingIds.contains(note.id);
              final isDraggedRow = _dragFromIndex == index;
              final shiftY = _visualShiftForIndex(index);

              return AnimatedSize(
                key: ValueKey('row_${note.id}'),
                duration: SmartisanMotion.listAdjust,
                curve: SmartisanMotion.decelerateQuint,
                child: collapsing
                    ? const SizedBox(width: double.infinity, height: 0)
                    : TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: shiftY),
                        duration: _isDragging ? SmartisanMotion.listAdjust : Duration.zero,
                        curve: SmartisanMotion.decelerateQuint,
                        builder: (ctx, dy, child) => Transform.translate(
                          offset: Offset(0, dy),
                          child: child,
                        ),
                        child: RepaintBoundary(
                          child: SmartisanSwipeNoteCard(
                            key: ValueKey('card_${note.id}'),
                            note: note,
                            palette: widget.palette,
                            isTrash: false,
                            slidOpen: widget.slidOpenNoteId == note.id,
                            emptySlotOnly: isDraggedRow,
                            dragEnabled: widget.notes.length > 1,
                            onSlideChanged: (open) =>
                                widget.onSlideChanged(open ? note.id : null),
                            onTap: (double tapY) => widget.onTapNote(note, tapY),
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
            ValueListenableBuilder<double>(
              valueListenable: _floatTopY,
              builder: (ctx, topY, _) {
                return Positioned(
                  top: topY,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _liftAnim,
                      builder: (ctx, child) {
                        final t = SmartisanMotion.decelerateQuint.transform(_liftAnim.value);
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            if (t > 0.01)
                              Positioned(
                                left: -4,
                                right: -4,
                                top: -7,
                                bottom: -11,
                                child: Opacity(
                                  opacity: t,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      image: SmartisanAssets.ninePatchDecoration(
                                        'dslv_item_shadow',
                                        isDark: isDark,
                                        scale: 3.0,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            child!,
                          ],
                        );
                      },
                      child: SmartisanSwipeNoteCard(
                        key: const ValueKey('floating_drag_card'),
                        note: _draggedNote!,
                        palette: widget.palette,
                        isTrash: false,
                        slidOpen: false,
                        hideClip: true,
                        forcePressed: true,
                        onSlideChanged: (_) {},
                        onTap: (_) {},
                        onToggleStar: () {},
                        onTogglePin: () {},
                        onDelete: () {},
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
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
  final ValueChanged<double> onTap;
  final VoidCallback onToggleStar;
  final VoidCallback onTogglePin;
  final VoidCallback onDelete;
  final VoidCallback? onRestore;
  final String? highlightSnippet;
  final bool hideClip;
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
  double _dx = 0;
  bool _draggingHorizontal = false;
  bool _pressed = false;
  bool _deletePressed = false;
  bool _flyingOut = false;

  double get _revealWidth =>
      widget.isTrash ? kSmartisanSwipeTrashReveal : kSmartisanSwipeNormalReveal;

  @override
  void initState() {
    super.initState();
    _dx = widget.slidOpen ? _revealWidth : 0.0;
    _slideAnimCtrl = AnimationController(
      vsync: this,
      duration: SmartisanMotion.slideReveal,
    )..addListener(_onSlideAnimTick);
  }

  @override
  void dispose() {
    _slideAnimCtrl.removeListener(_onSlideAnimTick);
    _slideAnimCtrl.dispose();
    super.dispose();
  }

  void _onSlideAnimTick() {
    final curve = _flyingOut ? Curves.decelerate : SmartisanMotion.decelerateQuint;
    final t = curve.transform(_slideAnimCtrl.value);
    setState(() {
      _dx = _animFromDx + (_animToDx - _animFromDx) * t;
    });
  }

  void _animateTo(double target, {Duration duration = SmartisanMotion.slideReveal}) {
    _slideAnimCtrl.stop();
    _animFromDx = _dx;
    _animToDx = target;
    if ((_animToDx - _animFromDx).abs() < 0.2) {
      setState(() => _dx = target);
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
    if (_flyingOut) return;
    HapticFeedback.mediumImpact();
    final screenW = MediaQuery.sizeOf(context).width;
    setState(() {
      _flyingOut = true;
      _deletePressed = false;
    });
    _animFromDx = _dx;
    _animToDx = screenW;
    _slideAnimCtrl.duration = SmartisanMotion.listAdjust;
    await _slideAnimCtrl.forward(from: 0);
    if (!mounted) return;
    widget.onDelete();
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    if (_flyingOut || widget.emptySlotOnly) return;
    _slideAnimCtrl.stop();
    _draggingHorizontal = true;
    if (_pressed) setState(() => _pressed = false);
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (!_draggingHorizontal || _flyingOut) return;
    final delta = details.delta.dx;
    double next;
    if (_dx >= _revealWidth && delta > 0) {
      next = _dx + delta * kSmartisanSwipeOverflowFactor;
    } else if (_dx + delta > _revealWidth && delta > 0) {
      final beforeThreshold = _revealWidth - _dx;
      final overflow = delta - beforeThreshold;
      next = _revealWidth + overflow * kSmartisanSwipeOverflowFactor;
    } else {
      next = _dx + delta;
    }
    setState(() {
      _dx = next.clamp(0.0, _revealWidth + 36.0);
    });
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
    _animateTo(shouldOpen ? _revealWidth : 0.0);
    widget.onSlideChanged(shouldOpen);
  }

  void _onHorizontalDragCancel() {
    if (!_draggingHorizontal || _flyingOut) return;
    _draggingHorizontal = false;
    final open = _dx >= _revealWidth * kSmartisanSwipeSnapRatio;
    _animateTo(open ? _revealWidth : 0.0);
    widget.onSlideChanged(open);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final isDark = p.isDark;
    final note = widget.note;
    final clipUp = widget.emptySlotOnly || _dx > 2.0;
    final showDeleteArea = !widget.emptySlotOnly && _dx > 0.5 && !_flyingOut && !widget.forcePressed;
    final cachedThumbPath = note.firstImageHash != null
        ? RustCore.instance.cachedAttachmentPath(note.firstImageHash!)
        : null;

    final cardBody = Container(
      height: 75.3,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        image: SmartisanAssets.ninePatchDecoration(
          (_pressed || widget.forcePressed) ? 'list_item_bg_down' : 'list_item_bg',
          isDark: isDark,
          scale: 3.0,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: 5,
            left: 52,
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
                  fontSize: 12.0,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          Positioned(
            top: 38.5,
            left: 52,
            right: (cachedThumbPath != null || note.hasImages) ? 56 : 25,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (note.isLocked) ...[
                  Icon(Icons.lock_outline_rounded, size: 15, color: p.quoteText),
                  const SizedBox(width: 5),
                ],
                Expanded(
                  child: widget.highlightSnippet != null && widget.highlightSnippet!.isNotEmpty
                      ? _SearchHighlightText(
                          title: note.title,
                          snippet: widget.highlightSnippet!,
                          palette: p,
                        )
                      : Text(
                          note.isLocked ? '${note.title}（已加密）' : note.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.listTitle,
                            fontSize: SmartisanMetrics.listTitleSize,
                            fontWeight: FontWeight.w500,
                            height: 1.25,
                          ),
                        ),
                ),
              ],
            ),
          ),
          if (cachedThumbPath != null)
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
          else if (note.hasImages)
            Positioned(
              right: 14,
              bottom: 8,
              child: Image(
                image: SmartisanAssets.imageProvider('list_img_icon', isDark: isDark, scale: 3.0),
                width: 28,
                height: 32,
              ),
            ),
          if (!widget.isTrash) ...[
            Positioned(
              top: 0,
              right: 43,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.lightImpact();
                  widget.onTogglePin();
                },
                child: Image(
                  image: SmartisanAssets.imageProvider(
                    note.isPinned ? 'icon_top_checked' : 'icon_top_normal',
                    isDark: isDark,
                    scale: 3.0,
                  ),
                  width: 39,
                  height: 47,
                ),
              ),
            ),
            Positioned(
              top: 0,
              right: 4,
              child: StarBounceButton(
                starred: note.isStarred,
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
            ..onTapUp = (details) {
              if (_pressed) setState(() => _pressed = false);
              if (!_flyingOut) widget.onTap(details.globalPosition.dy);
            };
        },
      ),
      if (widget.dragEnabled && widget.onDragStart != null)
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 300)),
          (instance) {
            instance
              ..onLongPressStart = (details) {
                if (_pressed) setState(() => _pressed = false);
                if (_dx > 4.0) return;
                widget.onDragStart?.call(details.globalPosition);
              };
          },
        ),
    };

    return SizedBox(
      height: kSmartisanNoteCardHeight,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.centerLeft,
        children: [
          if (showDeleteArea)
            Positioned(
              left: 22,
              child: widget.isTrash
                  ? Container(
                      width: 115.7,
                      height: 35.7,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        image: DecorationImage(
                          image: SmartisanAssets.imageProvider(
                            'bg_slide_recycle',
                            isDark: isDark,
                            scale: 3.0,
                          ),
                          fit: BoxFit.fill,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: widget.onRestore,
                            child: Image(
                              image: SmartisanAssets.imageProvider(
                                'btn_slide_restore',
                                isDark: isDark,
                                scale: 3.0,
                              ),
                              width: 30,
                              height: 30,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Image(
                            image: SmartisanAssets.imageProvider(
                              'slide_sep',
                              isDark: false,
                              scale: 3.0,
                            ),
                            width: 1,
                            height: 16,
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _triggerFlyOutDelete,
                            child: Image(
                              image: SmartisanAssets.imageProvider(
                                'btn_slide_delete_complete',
                                isDark: isDark,
                                scale: 3.0,
                              ),
                              width: 30,
                              height: 30,
                            ),
                          ),
                        ],
                      ),
                    )
                  : GestureDetector(
                      key: ValueKey('slide_delete_btn_${note.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (_) => setState(() => _deletePressed = true),
                      onTapCancel: () => setState(() => _deletePressed = false),
                      onTapUp: (_) => _triggerFlyOutDelete(),
                      child: Image(
                        image: SmartisanAssets.imageProvider(
                          _deletePressed ? 'btn_slide_delete_press' : 'btn_slide_delete',
                          isDark: isDark,
                          scale: 3.0,
                        ),
                        width: 73.7,
                        height: 35.7,
                      ),
                    ),
            ),
          Transform.translate(
            offset: Offset(widget.emptySlotOnly ? 0 : _dx, 0),
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: gestures,
              child: Visibility(
                visible: !widget.emptySlotOnly,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: cardBody,
              ),
            ),
          ),
          if (!widget.hideClip)
            Positioned(
              left: 0,
              child: IgnorePointer(
                child: Image(
                  image: SmartisanAssets.imageProvider(
                    clipUp ? 'clip_up' : 'clip_normal',
                    isDark: isDark,
                    scale: 3.0,
                  ),
                  width: 28.7,
                  height: 75.3,
                  fit: BoxFit.contain,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _formatSmartisanTime(DateTime dt) {
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '今天 ${DateFormat('HH:mm').format(dt)}';
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (dt.year == yesterday.year &&
        dt.month == yesterday.month &&
        dt.day == yesterday.day) {
      return '昨天 ${DateFormat('HH:mm').format(dt)}';
    }
    if (dt.year == now.year) {
      return DateFormat('M月d日 HH:mm').format(dt);
    }
    return DateFormat('yyyy年M月d日').format(dt);
  }
}

class _SearchHighlightText extends StatelessWidget {
  const _SearchHighlightText({
    required this.title,
    required this.snippet,
    required this.palette,
  });

  final String title;
  final String snippet;
  final SmartisanPalette palette;

  @override
  Widget build(BuildContext context) {
    final spans = <TextSpan>[];
    var rest = snippet;
    while (true) {
      final start = rest.indexOf('【');
      if (start == -1) {
        if (rest.isNotEmpty) spans.add(TextSpan(text: rest));
        break;
      }
      if (start > 0) spans.add(TextSpan(text: rest.substring(0, start)));
      final end = rest.indexOf('】', start + 1);
      if (end == -1) {
        spans.add(TextSpan(text: rest.substring(start)));
        break;
      }
      spans.add(
        TextSpan(
          text: rest.substring(start + 1, end),
          style: TextStyle(color: palette.searchMatch, fontWeight: FontWeight.w600),
        ),
      );
      rest = rest.substring(end + 1);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.listTitle,
            fontSize: 15.5,
            fontWeight: FontWeight.w500,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 2),
        Text.rich(
          TextSpan(
            style: TextStyle(color: palette.quoteText, fontSize: 11.5, height: 1.1),
            children: spans,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}
