import '../../widgets/smartisan_resize.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/settings_controls.dart';
import '../../widgets/smartisan_dialogs.dart';

class ContextChoice {
  const ContextChoice(this.tokens, this.limit, this.rounds, this.compress);
  ContextChoice.fromProfile(AiProfileModel profile)
    : this(profile.contextTokens, profile.modelWindow, profile.contextRounds, profile.autoCompress);
  final int tokens, limit, rounds;
  final bool compress;

  ContextChoice withModel(int window, {bool reset = true}) => ContextChoice(
    (tokens > 0 && (reset || (window > 0 && tokens > window))) ? 0 : tokens,
    window,
    rounds,
    compress,
  );
  ContextChoice change({int? tokens, int? rounds, bool? compress}) =>
      ContextChoice(tokens ?? this.tokens, limit, rounds ?? this.rounds, compress ?? this.compress);

  List<int> get options => [
    0,
    for (final n in [8000, 16000, 32000, 64000, 128000, 200000, 300000, 500000, 1000000])
      if (limit == 0 || n <= limit) n,
    -1,
  ];

  String label(BuildContext context, int n) {
    if (n < 0) return context.tr('按轮次');
    if (n == 0) {
      return '${context.tr("自动")} · ${limit == 0 ? "≈" : ""}${size(limit == 0 ? 32000 : limit)}';
    }
    return size(n);
  }

  static String size(int n) => n % 1000000 == 0
      ? '${n ~/ 1000000}M'
      : n % 1000 == 0
      ? '${n ~/ 1000}K'
      : n.toString();
}

class ReasoningOptions extends StatelessWidget {
  const ReasoningOptions({
    super.key,
    required this.palette,
    required this.efforts,
    required this.selected,
    required this.onChanged,
  });
  final SmartisanPalette palette;
  final List<AiReasoning> efforts;
  final AiReasoning selected;
  final ValueChanged<AiReasoning> onChanged;
  @override
  Widget build(BuildContext context) => SmartisanSettingsGroup(
    isDark: palette.isDark,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('推理强度'),
              style: TextStyle(
                color: palette.isDark ? palette.listTitle : const Color(0xcc000000),
                fontSize: SmartisanMetrics.settingItemTextSize,
              ),
            ),
            const SizedBox(height: 10),
            SmartisanResize(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in efforts)
                    SmartisanOptionPill(
                      label: e.label,
                      selected: selected == e,
                      isDark: palette.isDark,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onChanged(e);
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class ContextSettings extends StatelessWidget {
  const ContextSettings({
    super.key,
    required this.palette,
    required this.value,
    required this.onChanged,
  });
  final SmartisanPalette palette;
  final ContextChoice value;
  final ValueChanged<ContextChoice> onChanged;

  Future<void> _choose(BuildContext context) async {
    final p = palette;
    final n = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: p.settingsBg,
      constraints: BoxConstraints(maxWidth: 620, maxHeight: MediaQuery.sizeOf(context).height * .84),
      builder: (ctx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      ctx.tr('上下文长度'),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: p.isDark ? p.listTitle : const Color(0xff333333),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: ctx.tr('关闭'),
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                child: Text(
                  value.limit > 0
                      ? '${ctx.tr("模型上限")} · ${value.limit} tokens'
                      : ctx.tr('接口未提供上限，手动选择前请核对模型支持的长度。'),
                  style: TextStyle(fontSize: 14, color: p.isDark ? Colors.white70 : Colors.black54),
                ),
              ),
              SmartisanSettingsGroup(
                isDark: p.isDark,
                children: [
                  for (final option in value.options)
                    ListTile(
                      minTileHeight: 46,
                      title: Text(value.label(ctx, option)),
                      trailing: value.tokens == option
                          ? const Icon(Icons.check, color: Color(0xff3965cc))
                          : null,
                      onTap: () => Navigator.pop(ctx, option),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (context.mounted && n != null) onChanged(value.change(tokens: n));
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    Widget row(String label, Widget control) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Row(
          children: [
            Expanded(
              child: Text(
                context.tr(label),
                style: TextStyle(
                  fontSize: SmartisanMetrics.settingItemTextSize,
                  color: p.isDark ? p.listTitle : const Color(0xcc000000),
                ),
              ),
            ),
            control,
          ],
        ),
      ),
    );
    return SmartisanSettingsGroup(
      isDark: p.isDark,
      children: [
        SettingsNavRow(
          palette: p,
          title: '上下文长度',
          status: value.label(context, value.tokens),
          onTap: () => _choose(context),
        ),
        SmartisanReveal(
          visible: value.tokens < 0,
          child: row(
            '上下文轮次',
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: context.tr('减少轮次'),
                  icon: const Icon(Icons.remove_circle_outline, size: 21),
                  onPressed: value.rounds == 0
                      ? null
                      : () => onChanged(value.change(rounds: value.rounds - 1)),
                ),
                Text(
                  '${value.rounds}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                ),
                IconButton(
                  tooltip: context.tr('增加轮次'),
                  icon: const Icon(Icons.add_circle_outline, size: 21),
                  onPressed: value.rounds == 32
                      ? null
                      : () => onChanged(value.change(rounds: value.rounds + 1)),
                ),
              ],
            ),
          ),
        ),
        SmartisanReveal(
          visible: value.tokens >= 0 || value.rounds > 0,
          child: row(
            '自动压缩上下文',
            SmartisanSwitch(
              isDark: p.isDark,
              value: value.compress,
              onChanged: (v) => onChanged(value.change(compress: v)),
            ),
          ),
        ),
      ],
    );
  }
}
