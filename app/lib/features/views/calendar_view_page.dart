import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../editor/editor_overlays.dart';

class CalendarViewPage extends StatefulWidget {
  const CalendarViewPage({
    super.key,
    required this.controller,
    required this.onOpenNote,
  });

  final AppController controller;
  final ValueChanged<String> onOpenNote;

  @override
  State<CalendarViewPage> createState() => _CalendarViewPageState();
}

class _CalendarViewPageState extends State<CalendarViewPage> {
  static final _ymdFormat = DateFormat('yyyy-MM-dd');

  late DateTime _month;
  late DateTime _selectedDay;
  Map<String, int> _dayCounts = const {};
  List<NoteSummaryModel> _dayNotes = const [];
  bool _loadingMonth = true;
  bool _loadingDay = true;
  int _monthGen = 0;
  int _dayGen = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _selectedDay = DateTime(now.year, now.month, now.day);
    _loadMonth();
    _loadDay(_selectedDay);
  }

  String _ymd(DateTime dt) => _ymdFormat.format(dt);

  Future<void> _loadMonth() async {
    final gen = ++_monthGen;
    setState(() => _loadingMonth = true);
    try {
      final counts = await widget.controller.core.listNoteDates(_month.year, _month.month);
      if (mounted && gen == _monthGen) {
        setState(() {
          _dayCounts = counts;
          _loadingMonth = false;
        });
      }
    } catch (_) {
      if (mounted && gen == _monthGen) setState(() => _loadingMonth = false);
    }
  }

  Future<void> _loadDay(DateTime day) async {
    final gen = ++_dayGen;
    setState(() {
      _selectedDay = day;
      _loadingDay = true;
    });
    try {
      final list = await widget.controller.core.listFilteredNotes(
        dateYmd: _ymd(day),
        sortBy: 'updated_desc',
      );
      if (mounted && gen == _dayGen) {
        setState(() {
          _dayNotes = list;
          _loadingDay = false;
        });
      }
    } catch (_) {
      if (mounted && gen == _dayGen) setState(() => _loadingDay = false);
    }
  }

  void _shiftMonth(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
    });
    _loadMonth();
  }

  Future<void> _openDailyForSelected() async {
    final note = await openOrCreateDailyNote(widget.controller, date: _selectedDay);
    if (!mounted) return;
    Navigator.pop(context);
    widget.onOpenNote(note.id);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.paletteFor(context);
    final isDark = p.isDark;
    final accent = isDark ? const Color(0xFFD1AF85) : p.titleBarColor;
    final firstOfMonth = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leadingBlanks = (firstOfMonth.weekday - 1) % 7;
    final now = DateTime.now();
    final todayYmd = _ymd(now);
    final selectedYmd = _ymd(_selectedDay);
    final weekdays = context.english
        ? const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
        : const ['一', '二', '三', '四', '五', '六', '日'];

    return Scaffold(
      backgroundColor: p.windowBg,
      body: SmartisanWoodBackground(
        isDark: isDark,
        child: Column(
          children: [
            SmartisanTitleBar(
              palette: p,
              title: context.tr('日历与时间轴'),
              leading: SmartisanTitleBarIconButton(
                isDark: isDark,
                assetKey: 'btn_back',
                tooltip: context.tr('返回'),
                onTap: () => Navigator.pop(context),
              ),
              trailing: SmartisanTitleBarIconButton(
                isDark: isDark,
                tooltip: context.tr('回到今天'),
                icon: Text(
                  context.tr('今天'),
                  style: TextStyle(
                    color: p.titleBarText,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    shadows: [
                      Shadow(
                        color: p.titleBarShadow.withValues(alpha: 0.8),
                        offset: const Offset(0, -0.5),
                        blurRadius: 0.5,
                      ),
                    ],
                  ),
                ),
                onTap: () {
                  final today = DateTime(now.year, now.month, now.day);
                  setState(() => _month = DateTime(now.year, now.month));
                  _loadMonth();
                  _loadDay(today);
                },
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: CustomScrollView(
                    physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Container(
                          margin: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF222022) : const Color(0xFFFFFCF6),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.dividerDark, width: .7),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  IconButton(
                                    icon: Icon(Icons.chevron_left_rounded, color: p.listTitle),
                                    onPressed: () => _shiftMonth(-1),
                                  ),
                                  Expanded(
                                    child: Text(
                                      context.english
                                          ? DateFormat('MMMM yyyy', 'en').format(_month)
                                          : '${_month.year} 年 ${_month.month} 月',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: p.listTitle,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    icon: Icon(Icons.chevron_right_rounded, color: p.listTitle),
                                    onPressed: () => _shiftMonth(1),
                                  ),
                                ],
                              ),
                              if (_loadingMonth)
                                LinearProgressIndicator(minHeight: 1.5, color: accent)
                              else
                                const SizedBox(height: 1.5),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  for (final w in weekdays)
                                    Expanded(
                                      child: Text(
                                        w,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: p.timeText,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 7,
                                  mainAxisExtent: 42,
                                ),
                                itemCount: leadingBlanks + daysInMonth,
                                itemBuilder: (_, idx) {
                                  if (idx < leadingBlanks) return const SizedBox.shrink();
                                  final dayNum = idx - leadingBlanks + 1;
                                  final date = DateTime(_month.year, _month.month, dayNum);
                                  final key = _ymd(date);
                                  final count = _dayCounts[key] ?? 0;
                                  final isSelected = key == selectedYmd;
                                  final isToday = key == todayYmd;
                                  return GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _loadDay(date),
                                    child: Center(
                                      child: AnimatedContainer(
                                        duration: SmartisanMotion.listAdjust,
                                        curve: SmartisanMotion.decelerateQuint,
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? accent
                                              : isToday
                                              ? accent.withValues(alpha: .15)
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              '$dayNum',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: isSelected || isToday
                                                    ? FontWeight.w700
                                                    : FontWeight.w400,
                                                color: isSelected
                                                    ? p.paperBg
                                                    : (isToday ? accent : p.bodyText),
                                              ),
                                            ),
                                            const SizedBox(height: 1.5),
                                            Container(
                                              width: 4,
                                              height: 4,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: count > 0
                                                    ? (isSelected ? p.paperBg : accent)
                                                    : Colors.transparent,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 14, 6),
                          child: Row(
                            children: [
                              Text(
                                selectedYmd,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: p.listTitle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                context.english
                                    ? '${_dayNotes.length} notes'
                                    : '${_dayNotes.length} 篇便签',
                                style: TextStyle(fontSize: 12.5, color: p.timeText),
                              ),
                              const Spacer(),
                              TextButton.icon(
                                onPressed: _openDailyForSelected,
                                icon: Icon(Icons.edit_calendar_rounded, size: 16, color: accent),
                                label: Text(
                                  context.tr('写当日日记'),
                                  style: TextStyle(color: accent, fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_loadingDay)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 36),
                            child: Center(
                              child: CircularProgressIndicator.adaptive(
                                valueColor: AlwaysStoppedAnimation(accent),
                              ),
                            ),
                          ),
                        )
                      else if (_dayNotes.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 36),
                            child: Center(
                              child: Text(
                                context.tr('这一天还没有记录便签'),
                                style: TextStyle(color: p.timeText, fontSize: 14),
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(12, 2, 12, 24),
                          sliver: SliverList.separated(
                            itemCount: _dayNotes.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final note = _dayNotes[i];
                              final hm = DateFormat('HH:mm').format(note.updatedAt.toLocal());
                              return Material(
                                color: isDark
                                    ? const Color(0xFF222022)
                                    : const Color(0xFFFFFCF6),
                                borderRadius: BorderRadius.circular(10),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () {
                                    Navigator.pop(context);
                                    widget.onOpenNote(note.id);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 11,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: p.dividerDark, width: .6),
                                    ),
                                    child: Row(
                                      children: [
                                        Text(
                                          hm,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: accent,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                note.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: p.listTitle,
                                                ),
                                              ),
                                              if (note.excerpt.isNotEmpty)
                                                Text(
                                                  note.excerpt,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    color: p.timeText,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          size: 17,
                                          color: p.timeText,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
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
    );
  }
}
