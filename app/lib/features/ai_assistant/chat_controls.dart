import '../../widgets/smartisan_resize.dart';
import 'package:flutter/material.dart';

import '../../l10n/strings.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_dialogs.dart';
import 'ai_conversation.dart';
import 'context_settings.dart';
import '../../widgets/settings_controls.dart';
import 'model_picker.dart';

enum ChatAction { fresh, history, notes, clear, compress, summary, info }

Future<T?> showChatPanel<T>(
  BuildContext context,
  SmartisanPalette p,
  Widget child, {
  bool settings = false,
}) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 620),
  backgroundColor: settings ? p.settingsBg : p.paperBg,
  barrierColor: Colors.black.withValues(alpha: p.isDark ? 0.56 : 0.34),
  sheetAnimationStyle: const AnimationStyle(
    duration: SmartisanMotion.bottomSheet,
    reverseDuration: SmartisanMotion.bottomSheet,
    curve: SmartisanMotion.decelerateExpo,
    reverseCurve: SmartisanMotion.decelerateQuint,
  ),
  clipBehavior: Clip.antiAlias,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
  builder: (ctx) => SafeArea(
    top: false,
    child: SizedBox(
      width: double.infinity,
      height: settings ? (MediaQuery.sizeOf(ctx).height * .82).clamp(0.0, 710.0) : null,
      child: child,
    ),
  ),
);

class ChatControls extends StatefulWidget {
  const ChatControls({
    super.key,
    required this.controller,
    required this.chat,
    required this.referenceLabel,
    required this.onChanged,
  });
  final AppController controller;
  final AiConversation chat;
  final String? referenceLabel;
  final ValueChanged<AiProfileModel> onChanged;

  @override
  State<ChatControls> createState() => _ChatControlsState();
}

class _ChatControlsState extends State<ChatControls> {
  late AiProfileModel profile = widget.chat.profile;
  bool fetching = false;

  void update(Map<String, dynamic> values) {
    final next = AiProfileModel.fromJson({...profile.toJson(), ...values});
    final efforts = availableReasoning(next.baseUrl, next.kind, next.chatModel);
    setState(
      () => profile = efforts.contains(next.reasoning)
          ? next
          : AiProfileModel.fromJson({...next.toJson(), 'reasoning_effort': 'auto'}),
    );
    widget.onChanged(profile);
  }

  Future<void> chooseProfile() async {
    final profiles = widget.controller.aiProfiles;
    if (profiles.length <= 1) return;
    final dark = widget.controller.paletteFor(context).isDark;
    final picked = await showSmartisanActionSheet<AiProfileModel>(
      context: context,
      isDark: dark,
      title: '切换接口方案',
      actions: [
        for (final item in profiles)
          SmartisanSheetAction(
            label: item.name,
            subtitle: item.chatModel,
            value: item,
            checked: item.id == profile.id,
          ),
      ],
    );
    if (!mounted || picked == null || picked.id == profile.id) return;
    setState(() => profile = picked);
    widget.onChanged(profile);
  }

  Future<void> chooseModel() async {
    if (fetching) return;
    setState(() => fetching = true);
    final dark = widget.controller.paletteFor(context).isDark;
    Map<String, int?> models;
    try {
      models = await widget.controller.core.listAiModels(profile);
    } catch (_) {
      models = {};
    }
    if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
    setState(() => fetching = false);
    final id = models.isEmpty
        ? await showSmartisanInputDialog(
            context: context,
            isDark: dark,
            title: '输入模型 ID',
            hintText: '模型',
            initialValue: profile.chatModel,
            confirmText: '确定',
          )
        : await showAiModelPicker(
            context,
            isDark: dark,
            models: models.keys.toList(),
            currentModel: profile.chatModel,
          );
    if (!mounted || id == null || id.trim().isEmpty) return;
    final model = id.trim();
    final same = model == profile.chatModel;
    final limit = models[model] ?? (same ? profile.modelWindow : 0);
    final choice = ContextChoice.fromProfile(profile).withModel(limit, reset: !same);
    update({'chat_model': model, 'model_window': limit, 'context_tokens': choice.tokens});
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.paletteFor(context);
    final tr = context.tr;
    final ink = p.isDark ? p.listTitle : const Color(0xff34343a);
    final chat = widget.chat;
    final hasContext = chat.turns.length > chat.summarized;
    void close(ChatAction action) => Navigator.pop(context, action);
    const space = SizedBox(height: 12);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: p.isDark ? const Color(0xff1c1a1c) : Colors.white,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('对话设置'),
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: ink),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr('完成'), style: const TextStyle(color: Color(0xff4e7fe8), fontSize: 16)),
                ),
              ],
            ),
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
            child: Column(
              children: [
                SmartisanSettingsGroup(
                  isDark: p.isDark,
                  children: [
                    Row(
                      children: [
                        for (final item in [
                          (ChatAction.fresh, Icons.add_comment_outlined, '新对话'),
                          (ChatAction.history, Icons.history, '历史对话'),
                        ])
                          Expanded(
                            child: TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: ink,
                                minimumSize: const Size(0, 52),
                                textStyle: const TextStyle(fontSize: 16),
                              ),
                              onPressed: () => close(item.$1),
                              icon: Icon(item.$2, size: 21),
                              label: Text(tr(item.$3)),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                space,
                SmartisanSettingsGroup(
                  isDark: p.isDark,
                  children: [
                    if (widget.controller.aiProfiles.length > 1)
                      SettingsNavRow(
                        palette: p,
                        title: '接口方案',
                        status: profile.name,
                        onTap: chooseProfile,
                      ),
                    SettingsNavRow(
                      palette: p,
                      title: fetching ? '正在拉取模型…' : '模型',
                      status: profile.chatModel,
                      showDivider: false,
                      onTap: chooseModel,
                    ),
                  ],
                ),
                space,
                ReasoningOptions(
                  palette: p,
                  efforts: availableReasoning(profile.baseUrl, profile.kind, profile.chatModel),
                  selected: profile.reasoning,
                  onChanged: (e) => update({'reasoning_effort': e.name}),
                ),
                space,
                SmartisanSettingsGroup(
                  isDark: p.isDark,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 46),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr('联网搜索'),
                                style: TextStyle(
                                  fontSize: SmartisanMetrics.settingItemTextSize,
                                  color: p.isDark ? p.listTitle : const Color(0xcc000000),
                                ),
                              ),
                            ),
                            SmartisanSwitch(
                              isDark: p.isDark,
                              value: profile.webSearch,
                              onChanged: (v) => update({'web_search': v}),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                space,
                ContextSettings(
                  palette: p,
                  value: ContextChoice.fromProfile(profile),
                  onChanged: (c) => update({
                    'context_tokens': c.tokens,
                    'context_rounds': c.rounds,
                    'auto_compress': c.compress,
                  }),
                ),
                space,
                SmartisanSettingsGroup(
                  isDark: p.isDark,
                  children: [
                    if (widget.referenceLabel != null)
                      SettingsNavRow(
                        palette: p,
                        title: widget.referenceLabel!,
                        onTap: () => close(ChatAction.notes),
                      ),
                    SmartisanReveal(
                      visible: profile.historyEnabled && hasContext,
                      child: SettingsNavRow(
                        palette: p,
                        title: '压缩上下文',
                        onTap: () => close(ChatAction.compress),
                      ),
                    ),
                    if (chat.summary.isNotEmpty)
                      SettingsNavRow(palette: p, title: '查看摘要', onTap: () => close(ChatAction.summary)),
                    SettingsNavRow(
                      palette: p,
                      title: '对话信息',
                      onTap: () => close(ChatAction.info),
                      showDivider: false,
                    ),
                  ],
                ),
                if (hasContext || chat.summary.isNotEmpty) ...[
                  space,
                  SmartisanSettingsGroup(
                    isDark: p.isDark,
                    children: [
                      TextButton(
                        onPressed: () => close(ChatAction.clear),
                        style: TextButton.styleFrom(minimumSize: const Size(0, 52)),
                        child: Text(tr('清除上下文'), style: TextStyle(color: p.warningRed, fontSize: 16)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
