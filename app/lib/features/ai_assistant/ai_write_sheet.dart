import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../animations/smartisan_transitions.dart';
import '../../bridge/rust_bridge.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../settings/settings_page.dart';

class AiFeatureSpec {
  const AiFeatureSpec({
    required this.id,
    required this.label,
    required this.iconKey,
    required this.needsTopicAlways,
    required this.needsTopicWhenEmpty,
  });

  final String id;
  final String label;
  final String iconKey;
  final bool needsTopicAlways;
  final bool needsTopicWhenEmpty;
}

class AiApplyDecision {
  const AiApplyDecision({
    required this.text,
    required this.mode,
  });

  final String text;
  final AiApplyMode mode;
}

enum AiApplyMode { replace, append, saveAsNew }

const List<AiFeatureSpec> _kAiFeatures = [
  AiFeatureSpec(
    id: 'free_prompt',
    label: 'AI 写作',
    iconKey: 'ai_feat_free_prompt',
    needsTopicAlways: true,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'continue',
    label: '续写',
    iconKey: 'ai_feat_expand',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'make_longer',
    label: '扩写',
    iconKey: 'ai_feat_make_longer',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'make_shorter',
    label: '简写',
    iconKey: 'ai_feat_make_shorter',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
  AiFeatureSpec(
    id: 'outline',
    label: '大纲',
    iconKey: 'ai_feat_outline',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'brainstorm',
    label: '头脑风暴',
    iconKey: 'ai_feat_brainstorm',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'polish',
    label: '润色',
    iconKey: 'ai_feat_polish',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
  AiFeatureSpec(
    id: 'rectify',
    label: '校正',
    iconKey: 'ai_feat_rectify',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
  AiFeatureSpec(
    id: 'typesetting',
    label: '排版',
    iconKey: 'ai_feat_typesetting',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
  AiFeatureSpec(
    id: 'keypoint',
    label: '提炼',
    iconKey: 'ai_feat_keypoint',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
  AiFeatureSpec(
    id: 'ideas',
    label: '创意',
    iconKey: 'ai_feat_ideas',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'ad',
    label: '推广文案',
    iconKey: 'ai_feat_ad',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'tone',
    label: '语气转变',
    iconKey: 'ai_result_tone_icon',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
];

const List<(String, String)> kAiTones = [
  ('专业', '严谨干练、专业可靠'),
  ('友好', '温暖亲切、自然友好'),
  ('坦诚', '真诚直率、简明恳切'),
  ('自信', '笃定有力、充满自信'),
  ('口语化', '轻松自然、口语表达'),
  ('现代诗', '意象凝练、富有韵律的现代诗'),
];

class SelectedAiAction {
  const SelectedAiAction({
    required this.feature,
    this.toneLabel,
    this.toneDesc,
  });

  final AiFeatureSpec feature;
  final String? toneLabel;
  final String? toneDesc;
}

Future<SelectedAiAction?> showSmartisanAiFeatureChooser({
  required BuildContext context,
  required bool isDark,
}) {
  return showModalBottomSheet<SelectedAiAction>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.56 : 0.34),
    sheetAnimationStyle: const AnimationStyle(
      duration: SmartisanMotion.bottomSheet,
      reverseDuration: SmartisanMotion.bottomSheet,
      curve: SmartisanMotion.decelerateExpo,
      reverseCurve: SmartisanMotion.decelerateQuint,
    ),
    builder: (ctx) => _AiFeatureChooserSheet(isDark: isDark),
  );
}

dynamic buildSmartisanAiActionPayload({
  required AiFeatureSpec feature,
  String? topic,
  String? toneDesc,
  bool hasExistingOutput = false,
}) {
  if (toneDesc != null) {
    if (feature.id == 'tone' || !hasExistingOutput) {
      return {'change_tone': toneDesc};
    }
    return {
      'custom':
          '请结合以下内容，以「$toneDesc」的语气重写或创作，保留清晰 Markdown 排版，直接输出正文，不要附加解释。',
    };
  }

  final topicText = topic?.trim() ?? '';
  switch (feature.id) {
    case 'free_prompt':
      return {
        'custom':
            '请围绕主题「$topicText」撰写一篇结构清晰、文笔克制优雅的便签文章，使用合适的 Markdown 排版，直接输出正文。',
      };
    case 'continue':
      return {
        'custom': topicText.isNotEmpty
            ? '请围绕「$topicText」自然续写后续段落，保持文风连贯，直接输出续写正文。'
            : '请紧接以下便签内容自然续写后续段落，保持原有语境与文风连贯，直接输出续写正文。',
      };
    case 'make_longer':
      return 'expand';
    case 'make_shorter':
      return {
        'custom': '请精简以下内容，去除冗余表达，保留最核心的信息与逻辑，直接输出精简后的正文。',
      };
    case 'outline':
      return {
        'custom': topicText.isNotEmpty
            ? '请围绕主题「$topicText」生成一份层次分明的 Markdown 大纲，使用标题与列表清晰呈现。'
            : '请基于以下内容梳理生成一份层次分明的 Markdown 大纲，使用标题与列表清晰呈现。',
      };
    case 'brainstorm':
      return {
        'custom': topicText.isNotEmpty
            ? '请围绕「$topicText」进行头脑风暴，从多个角度提出 6 到 8 条有启发性的点子，用清晰列表输出。'
            : '请基于以下便签内容进行头脑风暴，拓展出 6 到 8 条有启发性的灵感与延伸思路，用清晰列表输出。',
      };
    case 'polish':
      return 'polish';
    case 'rectify':
      return 'fix_grammar';
    case 'typesetting':
      return {
        'custom':
            '请保持原文意思不变，仅对以下内容进行精致排版（合理划分段落、添加标题、列表、引用或重点加粗），直接输出排版后的 Markdown 全文。',
      };
    case 'keypoint':
      return 'summarize';
    case 'ideas':
      return {
        'custom': topicText.isNotEmpty
            ? '请围绕「$topicText」提供富有想象力与可执行性的创意方案，条理清晰地输出。'
            : '请基于以下内容激发并整理 5 条富有新意的创意方向，条理清晰地输出。',
      };
    case 'ad':
      return {
        'custom': topicText.isNotEmpty
            ? '请围绕「$topicText」创作 3 版不同风格的推广文案（含吸睛标题与正文），克制高级不浮夸。'
            : '请基于以下内容创作 3 版不同风格的推广文案（含吸睛标题与正文），克制高级不浮夸。',
      };
    default:
      return 'polish';
  }
}

Future<AiApplyDecision?> openSmartisanAiFlow({
  required BuildContext context,
  required AppController controller,
  required String selectedText,
  required String fullContext,
}) async {
  final isDark = controller.paletteFor(context).isDark;

  final picked = await showSmartisanAiFeatureChooser(context: context, isDark: isDark);
  if (picked == null || !context.mounted) return null;

  final noteEmpty = selectedText.trim().isEmpty && fullContext.trim().isEmpty;
  String? topic;

  if (picked.feature.needsTopicAlways || (picked.feature.needsTopicWhenEmpty && noteEmpty)) {
    topic = await showSmartisanAiTopicInputBar(
      context: context,
      isDark: isDark,
      hintText: aiTopicHintFor(picked.feature.id),
    );
    if (topic == null || topic.trim().isEmpty || !context.mounted) return null;
  } else if (noteEmpty) {
    showSmartisanToast(context, '请先在便签中输入内容后再使用「${picked.feature.label}」');
    return null;
  }

  return Navigator.of(context).push<AiApplyDecision>(
    SmartisanPaperRoute<AiApplyDecision>(
      builder: (_) => AiDetailPage(
        controller: controller,
        feature: picked.feature,
        initialTopic: topic,
        initialToneLabel: picked.toneLabel,
        initialToneDesc: picked.toneDesc,
        selectedText: selectedText,
        fullContext: fullContext,
      ),
    ),
  );
}

String aiTopicHintFor(String id) {
  switch (id) {
    case 'outline':
      return '请输入大纲主题，例如：年度产品复盘';
    case 'brainstorm':
      return '请输入头脑风暴主题，例如：周末露营企划';
    case 'ideas':
      return '请输入创意方向，例如：咖啡馆开业活动';
    case 'ad':
      return '请输入要推广的产品或主题';
    default:
      return '请输入主题，例如：秋天';
  }
}

class SmartisanAiInlineInputBar extends StatefulWidget {
  const SmartisanAiInlineInputBar({
    super.key,
    required this.isDark,
    required this.hintText,
    required this.onSubmit,
    required this.onClose,
    this.initialValue = '',
  });

  final bool isDark;
  final String hintText;
  final ValueChanged<String> onSubmit;
  final VoidCallback onClose;
  final String initialValue;

  @override
  State<SmartisanAiInlineInputBar> createState() => _SmartisanAiInlineInputBarState();
}

class _SmartisanAiInlineInputBarState extends State<SmartisanAiInlineInputBar> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.lightImpact();
    widget.onSubmit(text);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final barBg = isDark ? const Color(0xFF242224) : Colors.white;
    final fieldBg = isDark ? const Color(0xFF191719) : const Color(0x0D000000);
    final textColor = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF333333);
    final hintColor = isDark ? const Color(0xFF6B6B6B) : const Color(0x55000000);
    final borderColor = isDark ? const Color(0xFF343234) : const Color(0x18000000);

    return Container(
      decoration: BoxDecoration(
        color: barBg,
        border: Border(top: BorderSide(color: borderColor, width: 0.7)),
      ),
      padding: EdgeInsets.fromLTRB(8, 9, 10, 9 + (viewInsets > 0 ? 0 : bottomPad)),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _ctrl,
        builder: (ctx, val, _) {
          final hasText = val.text.trim().isNotEmpty;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onClose,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Image(
                    image: SmartisanAssets.imageProvider(
                      'ai_close_icon',
                      isDark: isDark,
                      scale: 3.0,
                    ),
                    width: 20,
                    height: 20,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
                  decoration: BoxDecoration(
                    color: fieldBg,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _ctrl,
                          autofocus: true,
                          minLines: 1,
                          maxLines: 3,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _submit(),
                          style: TextStyle(color: textColor, fontSize: 15, height: 1.35),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            hintText: widget.hintText,
                            hintStyle: TextStyle(color: hintColor, fontSize: 14.5),
                          ),
                        ),
                      ),
                      if (val.text.isNotEmpty)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _ctrl.clear(),
                          child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Image(
                              image: SmartisanAssets.imageProvider(
                                'ai_input_close_ic',
                                isDark: false,
                                scale: 3.0,
                              ),
                              width: 18,
                              height: 18,
                              color: isDark ? const Color(0xFF8A8A8A) : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: hasText ? _submit : null,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Image(
                    image: SmartisanAssets.imageProvider(
                      hasText ? 'ai_input_go_icon' : 'ai_input_go_icon_disable',
                      isDark: isDark,
                      scale: 3.0,
                    ),
                    width: 30,
                    height: 30,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class SmartisanAiFloatingBar extends StatelessWidget {
  const SmartisanAiFloatingBar({
    super.key,
    required this.isDark,
    required this.streaming,
    required this.needsConfig,
    required this.hasOutput,
    required this.showTopicAction,
    required this.onStop,
    required this.onApply,
    required this.onRefresh,
    required this.onEditTopic,
    required this.onPickTone,
    required this.onOpenConfig,
    required this.onCancel,
  });

  final bool isDark;
  final bool streaming;
  final bool needsConfig;
  final bool hasOutput;
  final bool showTopicAction;
  final VoidCallback onStop;
  final VoidCallback onApply;
  final VoidCallback onRefresh;
  final VoidCallback onEditTopic;
  final VoidCallback onPickTone;
  final VoidCallback onOpenConfig;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final cardBg = isDark ? const Color(0xFF282628) : Colors.white;
    final divider = isDark ? const Color(0xFF3A383A) : const Color(0x14000000);
    final actionTextColor = isDark ? const Color(0xFFCBBBA8) : const Color(0xFF897661);

    Widget wrapShadow(Widget child) {
      return Container(
        padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
        decoration: BoxDecoration(
          image: SmartisanAssets.ninePatchDecoration(
            'ai_round_btn_shadow',
            isDark: isDark,
            scale: 3.0,
          ),
        ),
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      );
    }

    if (streaming) {
      return wrapShadow(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onStop,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image(
                image: SmartisanAssets.imageProvider('ai_stop_ic', isDark: false, scale: 3.0),
                width: 18,
                height: 18,
              ),
              const SizedBox(width: 7),
              const Text(
                '停止生成',
                style: TextStyle(
                  color: Color(0xFFE65C53),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (needsConfig && !hasOutput) {
      return wrapShadow(
        Row(
          children: [
            Expanded(
              child: _AiResultBarBtn(
                label: '去配置 AI 接口',
                iconKey: 'ai_result_edit_icon',
                isDark: isDark,
                textColor: isDark ? const Color(0xFF7CA7FF) : const Color(0xFF3965CC),
                onTap: onOpenConfig,
              ),
            ),
            Container(width: 0.7, height: 22, color: divider),
            Expanded(
              child: _AiResultBarBtn(
                label: '取消',
                iconKey: 'ai_result_cancel_icon',
                isDark: isDark,
                textColor: actionTextColor,
                onTap: onCancel,
              ),
            ),
          ],
        ),
      );
    }

    final buttons = <Widget>[
      if (hasOutput)
        Expanded(
          child: _AiResultBarBtn(
            label: '应用',
            iconKey: 'ai_result_apply_icon',
            isDark: isDark,
            textColor: actionTextColor,
            onTap: onApply,
          ),
        ),
      Expanded(
        child: _AiResultBarBtn(
          label: '重写',
          iconKey: 'ai_result_refresh_icon',
          isDark: isDark,
          textColor: actionTextColor,
          onTap: onRefresh,
        ),
      ),
      if (showTopicAction)
        Expanded(
          child: _AiResultBarBtn(
            label: '主题',
            iconKey: 'ai_result_edit_icon',
            isDark: isDark,
            textColor: actionTextColor,
            onTap: onEditTopic,
          ),
        ),
      Expanded(
        child: _AiResultBarBtn(
          label: '语气',
          iconKey: 'ai_result_tone_icon',
          isDark: isDark,
          textColor: actionTextColor,
          tintIcon: true,
          onTap: onPickTone,
        ),
      ),
      Expanded(
        child: _AiResultBarBtn(
          label: '取消',
          iconKey: 'ai_result_cancel_icon',
          isDark: isDark,
          textColor: actionTextColor,
          onTap: onCancel,
        ),
      ),
    ];

    final separated = <Widget>[];
    for (var i = 0; i < buttons.length; i++) {
      if (i > 0) separated.add(Container(width: 0.7, height: 22, color: divider));
      separated.add(buttons[i]);
    }
    return wrapShadow(Row(children: separated));
  }
}

Future<String?> showSmartisanAiTopicInputBar({
  required BuildContext context,
  required bool isDark,
  String initialValue = '',
  String hintText = '请输入主题，例如：秋天',
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.48 : 0.24),
    sheetAnimationStyle: const AnimationStyle(
      duration: SmartisanMotion.bottomSheet,
      reverseDuration: SmartisanMotion.bottomSheet,
      curve: SmartisanMotion.decelerateExpo,
      reverseCurve: SmartisanMotion.decelerateQuint,
    ),
    builder: (ctx) => _AiTopicInputBar(
      isDark: isDark,
      initialValue: initialValue,
      hintText: hintText,
    ),
  );
}

class _AiFeatureChooserSheet extends StatefulWidget {
  const _AiFeatureChooserSheet({required this.isDark});

  final bool isDark;

  @override
  State<_AiFeatureChooserSheet> createState() => _AiFeatureChooserSheetState();
}

class _AiFeatureChooserSheetState extends State<_AiFeatureChooserSheet> {
  bool _inTonePicker = false;

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final sheetBg = isDark ? const Color(0xFF1C1A1C) : const Color(0xFFF7F7F7);
    final divider = isDark ? const Color(0xFF2E2C2E) : const Color(0x0D000000);
    final titleColor = isDark ? const Color(0xFFA8A8A8) : const Color(0xFF666666);

    return Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 48,
              decoration: BoxDecoration(
                image: DecorationImage(
                  image: AssetImage(SmartisanAssets.path('dialog_title_bg', isDark: isDark)),
                  fit: BoxFit.fill,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (_inTonePicker)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _inTonePicker = false);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Image(
                            image: SmartisanAssets.imageProvider(
                              'dialog_back',
                              isDark: false,
                              scale: 3.0,
                            ),
                            width: 24,
                            height: 24,
                            color: isDark ? const Color(0xFFA8A8A8) : null,
                          ),
                        ),
                      ),
                    ),
                  Text(
                    _inTonePicker ? '语气转变' : 'AI 助手',
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(context).pop(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Image(
                          image: SmartisanAssets.imageProvider(
                            'dialog_close',
                            isDark: isDark,
                            scale: 3.0,
                          ),
                          width: 24,
                          height: 24,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 0.8, color: divider),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: _inTonePicker
                  ? Padding(
                      key: const ValueKey('tones'),
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                      child: GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: kAiTones.length,
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisExtent: 64,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemBuilder: (ctx, i) {
                          final tone = kAiTones[i];
                          return _AiToneCell(
                            label: tone.$1,
                            isDark: isDark,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              Navigator.of(context).pop(
                                SelectedAiAction(
                                  feature: _kAiFeatures.last,
                                  toneLabel: tone.$1,
                                  toneDesc: tone.$2,
                                ),
                              );
                            },
                          );
                        },
                      ),
                    )
                  : Padding(
                      key: const ValueKey('features'),
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                      child: GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _kAiFeatures.length,
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisExtent: 74,
                        ),
                        itemBuilder: (ctx, i) {
                          final feat = _kAiFeatures[i];
                          return _AiGridItem(
                            feature: feat,
                            isDark: isDark,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              if (feat.id == 'tone') {
                                setState(() => _inTonePicker = true);
                              } else {
                                Navigator.of(context).pop(SelectedAiAction(feature: feat));
                              }
                            },
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AiGridItem extends StatefulWidget {
  const _AiGridItem({
    required this.feature,
    required this.isDark,
    required this.onTap,
  });

  final AiFeatureSpec feature;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_AiGridItem> createState() => _AiGridItemState();
}

class _AiGridItemState extends State<_AiGridItem> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final labelColor = widget.isDark ? const Color(0xFFBDBDBD) : const Color(0x99000000);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _down ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 90),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image(
              image: SmartisanAssets.imageProvider(
                widget.feature.iconKey,
                isDark: widget.isDark,
                scale: 3.0,
              ),
              width: 24,
              height: 24,
              color: widget.feature.id == 'tone'
                  ? (widget.isDark ? const Color(0xFFA2A2A2) : const Color(0xFF8C8C8C))
                  : null,
            ),
            const SizedBox(height: 6),
            Text(
              widget.feature.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: labelColor,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AiToneCell extends StatefulWidget {
  const _AiToneCell({
    required this.label,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_AiToneCell> createState() => _AiToneCellState();
}

class _AiToneCellState extends State<_AiToneCell> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final bg = _down
        ? (widget.isDark ? const Color(0xFF322F32) : const Color(0xFFEAEAEA))
        : (widget.isDark ? const Color(0xFF252325) : Colors.white);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: widget.isDark ? const Color(0xFF353335) : const Color(0x14000000),
            width: 0.7,
          ),
        ),
        child: Text(
          widget.label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: widget.isDark ? const Color(0xFFD6D6D6) : const Color(0xFF4A4A4A),
          ),
        ),
      ),
    );
  }
}

class _AiTopicInputBar extends StatefulWidget {
  const _AiTopicInputBar({
    required this.isDark,
    required this.initialValue,
    required this.hintText,
  });

  final bool isDark;
  final String initialValue;
  final String hintText;

  @override
  State<_AiTopicInputBar> createState() => _AiTopicInputBarState();
}

class _AiTopicInputBarState extends State<_AiTopicInputBar> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final barBg = isDark ? const Color(0xFF242224) : Colors.white;
    final fieldBg = isDark ? const Color(0xFF191719) : const Color(0x0D000000);
    final textColor = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF333333);
    final hintColor = isDark ? const Color(0xFF6B6B6B) : const Color(0x55000000);

    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      padding: EdgeInsets.only(bottom: viewInsets),
      child: Container(
        color: barBg,
        padding: EdgeInsets.fromLTRB(10, 9, 10, 9 + (viewInsets > 0 ? 0 : bottomPad)),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _ctrl,
          builder: (ctx, val, _) {
            final hasText = val.text.trim().isNotEmpty;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 36),
                    padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
                    decoration: BoxDecoration(
                      color: fieldBg,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _ctrl,
                            autofocus: true,
                            minLines: 1,
                            maxLines: 3,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _submit(),
                            style: TextStyle(color: textColor, fontSize: 15, height: 1.35),
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(vertical: 8),
                              hintText: widget.hintText,
                              hintStyle: TextStyle(color: hintColor, fontSize: 14.5),
                            ),
                          ),
                        ),
                        if (val.text.isNotEmpty)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _ctrl.clear(),
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: Image(
                                image: SmartisanAssets.imageProvider(
                                  'ai_input_close_ic',
                                  isDark: false,
                                  scale: 3.0,
                                ),
                                width: 18,
                                height: 18,
                                color: isDark ? const Color(0xFF8A8A8A) : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: hasText ? _submit : null,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Image(
                      image: SmartisanAssets.imageProvider(
                        hasText ? 'ai_input_go_icon' : 'ai_input_go_icon_disable',
                        isDark: isDark,
                        scale: 3.0,
                      ),
                      width: 30,
                      height: 30,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class AiDetailPage extends StatefulWidget {
  const AiDetailPage({
    super.key,
    required this.controller,
    required this.feature,
    required this.selectedText,
    required this.fullContext,
    this.initialTopic,
    this.initialToneLabel,
    this.initialToneDesc,
  });

  final AppController controller;
  final AiFeatureSpec feature;
  final String selectedText;
  final String fullContext;
  final String? initialTopic;
  final String? initialToneLabel;
  final String? initialToneDesc;

  @override
  State<AiDetailPage> createState() => _AiDetailPageState();
}

class _AiDetailPageState extends State<AiDetailPage> {
  final ScrollController _scrollCtrl = ScrollController();

  RustStreamHandle? _streamHandle;
  StreamSubscription<Map<String, dynamic>>? _sub;

  late String? _topic;
  late String? _toneLabel;
  late String? _toneDesc;

  String _output = '';
  String? _error;
  bool _needsConfig = false;
  bool _streaming = false;

  @override
  void initState() {
    super.initState();
    _topic = widget.initialTopic;
    _toneLabel = widget.initialToneLabel;
    _toneDesc = widget.initialToneDesc;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startGeneration();
    });
  }

  @override
  void dispose() {
    _cancelStream();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _cancelStream() {
    _sub?.cancel();
    _streamHandle?.cancel();
    _sub = null;
    _streamHandle = null;
  }

  String get _barTitle {
    if (_toneLabel != null && widget.feature.id == 'tone') {
      return '语气转变 · $_toneLabel';
    }
    if (_toneLabel != null) {
      return '${widget.feature.label} · $_toneLabel';
    }
    return widget.feature.label;
  }

  dynamic _buildActionPayload() {
    return buildSmartisanAiActionPayload(
      feature: widget.feature,
      topic: _topic,
      toneDesc: _toneDesc,
      hasExistingOutput: _output.isNotEmpty,
    );
  }

  void _startGeneration() {
    _cancelStream();
    if (!widget.controller.hasAiConfigured) {
      setState(() {
        _streaming = false;
        _needsConfig = true;
        _error = '尚未配置 AI 模型接口，前往设置填写 API Key 后即可使用';
      });
      return;
    }

    setState(() {
      _output = '';
      _error = null;
      _needsConfig = false;
      _streaming = true;
    });

    final sourceText = widget.selectedText.trim().isNotEmpty
        ? widget.selectedText
        : (_topic?.trim() ?? widget.fullContext);

    final handle = RustCore.instance.startStream('ai.stream_write', {
      'action': _buildActionPayload(),
      'selected_text': sourceText,
      'context': widget.fullContext,
    });
    _streamHandle = handle;

    _sub = handle.stream.listen((event) {
      if (!mounted) return;
      final type = event['type'] as String?;
      if (type == 'delta') {
        setState(() => _output += (event['text'] as String? ?? ''));
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
        }
      } else if (type == 'done') {
        final full = (event['full_text'] as String?) ?? _output;
        setState(() {
          _output = full;
          _streaming = false;
        });
      } else if (type == 'error') {
        setState(() {
          _error = (event['message'] as String?) ?? 'AI 请求失败，请检查网络或接口配置';
          _streaming = false;
        });
      }
    });
  }

  void _stopGeneration() {
    HapticFeedback.lightImpact();
    _cancelStream();
    setState(() => _streaming = false);
  }

  Future<void> _openSettingsForAi() async {
    await Navigator.of(context).push(
      SmartisanPaperRoute<void>(
        builder: (_) => SettingsPage(controller: widget.controller, openAiConfigDirectly: true),
      ),
    );
    if (mounted && widget.controller.hasAiConfigured) {
      _startGeneration();
    }
  }

  Future<void> _editTopic() async {
    final isDark = widget.controller.paletteFor(context).isDark;
    final nextTopic = await showSmartisanAiTopicInputBar(
      context: context,
      isDark: isDark,
      initialValue: _topic ?? '',
      hintText: aiTopicHintFor(widget.feature.id),
    );
    if (nextTopic != null && nextTopic.trim().isNotEmpty && mounted) {
      setState(() => _topic = nextTopic.trim());
      _startGeneration();
    }
  }

  Future<void> _pickTone() async {
    final isDark = widget.controller.paletteFor(context).isDark;
    final picked = await showSmartisanActionSheet<(String, String)>(
      context: context,
      isDark: isDark,
      title: '切换语气',
      actions: [
        for (final t in kAiTones)
          SmartisanSheetAction(
            label: t.$1,
            subtitle: t.$2,
            value: t,
            checked: _toneLabel == t.$1,
          ),
      ],
    );
    if (picked != null && mounted) {
      setState(() {
        _toneLabel = picked.$1;
        _toneDesc = picked.$2;
      });
      _startGeneration();
    }
  }

  Future<void> _applyResult() async {
    if (_output.trim().isEmpty) return;
    final isDark = widget.controller.paletteFor(context).isDark;
    final mode = await showSmartisanActionSheet<AiApplyMode>(
      context: context,
      isDark: isDark,
      title: '使用 AI 生成的内容',
      actions: const [
        SmartisanSheetAction(
          label: '应用到当前便签',
          subtitle: '替换当前内容',
          value: AiApplyMode.replace,
        ),
        SmartisanSheetAction(
          label: '插入到当前便签末尾',
          value: AiApplyMode.append,
        ),
        SmartisanSheetAction(
          label: '另存为新便签',
          value: AiApplyMode.saveAsNew,
        ),
      ],
    );
    if (mode != null && mounted) {
      Navigator.of(context).pop(AiApplyDecision(text: _output, mode: mode));
    }
  }

  Future<void> _handleExit() async {
    if (_streaming) {
      _cancelStream();
    }
    if (_output.trim().isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final isDark = widget.controller.paletteFor(context).isDark;
    final discard = await showSmartisanDialog(
      context: context,
      isDark: isDark,
      title: '放弃本次 AI 生成内容？',
      message: '关闭后尚未应用的生成内容将不会保留。',
      cancelText: '继续查看',
      confirmText: '放弃',
      destructive: true,
    );
    if (discard == true && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;
        final paper = c.lightPaperStyle.isDark ? PaperStyle.classic : c.lightPaperStyle;
        final topInset = MediaQuery.paddingOf(ctx).top;
        final bottomInset = MediaQuery.paddingOf(ctx).bottom;

        final barBg = isDark ? const Color(0xFF1F1D1F) : const Color(0xFFFBF7ED);
        final barTitleColor = isDark ? const Color(0xFFD6C4AC) : const Color(0xFF6F4E2D);
        final aiTextColor = isDark ? const Color(0xFFD89242) : const Color(0xFFC27B2B);
        final actionTextColor = isDark ? const Color(0xFFCBBBA8) : const Color(0xFF897661);
        final showTopicAction = widget.feature.needsTopicAlways || (_topic?.isNotEmpty ?? false);

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _handleExit();
          },
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
              statusBarColor: Colors.transparent,
            ),
            child: Scaffold(
              backgroundColor: p.windowBg,
              body: SmartisanWoodBackground(
                isDark: isDark,
                child: Column(
                  children: [
                    Container(
                      padding: EdgeInsets.only(top: topInset),
                      decoration: BoxDecoration(
                        color: barBg,
                        border: Border(
                          bottom: BorderSide(
                            color: isDark ? const Color(0xFF2F2D2F) : const Color(0x145F5A53),
                            width: 1.0,
                          ),
                        ),
                      ),
                      child: SizedBox(
                        height: 48,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: _handleExit,
                                  child: Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Image(
                                      image: SmartisanAssets.imageProvider(
                                        'ai_close_icon',
                                        isDark: isDark,
                                        scale: 3.0,
                                      ),
                                      width: 24,
                                      height: 24,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 56),
                              child: Text(
                                _barTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: barTitleColor,
                                  fontSize: 17.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_error != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF2B1C1C) : const Color(0xFFFDF0EE),
                          border: Border(
                            bottom: BorderSide(
                              color: isDark ? const Color(0xFF472828) : const Color(0x26CC3E39),
                              width: 0.7,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: p.warningRed,
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _needsConfig ? _openSettingsForAi : _startGeneration,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: p.warningRed.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  _needsConfig ? '去配置' : '重试',
                                  style: TextStyle(
                                    color: p.warningRed,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: Stack(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(0, 1, 0, 0),
                            child: Column(
                              children: [
                                Container(
                                  height: 51,
                                  decoration: BoxDecoration(
                                    image: SmartisanAssets.ninePatchDecoration(
                                      paper.headerAssetKey,
                                      isDark: isDark,
                                      scale: 3.0,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(39, 0, 18, 0),
                                    child: Row(
                                      children: [
                                        Text(
                                          _streaming
                                              ? 'AI 正在生成…'
                                              : (_output.isNotEmpty
                                                  ? 'AI 生成结果 · ${_output.replaceAll(RegExp(r'\s+'), '').length} 字'
                                                  : 'AI 写作预览'),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: p.folderText,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        const Spacer(),
                                        if (_topic != null && _topic!.isNotEmpty)
                                          Flexible(
                                            child: Text(
                                              '主题：$_topic',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                color: p.timeText,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    width: double.infinity,
                                    decoration: BoxDecoration(
                                      image: SmartisanAssets.ninePatchDecoration(
                                        paper.footerAssetKey,
                                        isDark: isDark,
                                        scale: 3.0,
                                      ),
                                    ),
                                    child: SingleChildScrollView(
                                      controller: _scrollCtrl,
                                      physics: const BouncingScrollPhysics(
                                        parent: AlwaysScrollableScrollPhysics(),
                                      ),
                                      padding: EdgeInsets.fromLTRB(
                                        39,
                                        14,
                                        18,
                                        98 + bottomInset,
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          if (_output.isNotEmpty)
                                            SelectableText(
                                              _output,
                                              style: TextStyle(
                                                color: aiTextColor,
                                                fontSize:
                                                    SmartisanMetrics.detailBodySize * c.fontScale,
                                                height: 1.75,
                                              ),
                                            )
                                          else if (_streaming)
                                            Row(
                                              children: [
                                                SizedBox(
                                                  width: 14,
                                                  height: 14,
                                                  child: CircularProgressIndicator(
                                                    strokeWidth: 1.8,
                                                    color: aiTextColor,
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Text(
                                                  '正在构思内容…',
                                                  style: TextStyle(
                                                    color: aiTextColor.withValues(alpha: 0.8),
                                                    fontSize: 15,
                                                  ),
                                                ),
                                              ],
                                            )
                                          else if (_needsConfig)
                                            Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '当前为纯本地模式，尚未绑定自定义 AI 模型接口。',
                                                  style: TextStyle(
                                                    color: p.bodyText,
                                                    fontSize: 15.5,
                                                    height: 1.75,
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  '支持 DeepSeek、OpenAI、Claude、Gemini 以及本地 Ollama，数据直接从本机发往您配置的接口。',
                                                  style: TextStyle(
                                                    color: p.quoteText,
                                                    fontSize: 13.5,
                                                    height: 1.7,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          if (_output.isNotEmpty) ...[
                                            const SizedBox(height: 22),
                                            Text(
                                              '以上内容由 AI 生成，请谨慎参考和使用',
                                              style: TextStyle(
                                                color: p.timeText.withValues(alpha: 0.75),
                                                fontSize: 11.5,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            left: 10,
                            right: 10,
                            bottom: 8 + bottomInset,
                            child: _buildFloatingBottomBar(
                              isDark: isDark,
                              actionTextColor: actionTextColor,
                              showTopicAction: showTopicAction,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFloatingBottomBar({
    required bool isDark,
    required Color actionTextColor,
    required bool showTopicAction,
  }) {
    final cardBg = isDark ? const Color(0xFF282628) : Colors.white;
    final divider = isDark ? const Color(0xFF3A383A) : const Color(0x14000000);

    Widget wrapShadow(Widget child) {
      return Container(
        padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
        decoration: BoxDecoration(
          image: SmartisanAssets.ninePatchDecoration(
            'ai_round_btn_shadow',
            isDark: isDark,
            scale: 3.0,
          ),
        ),
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      );
    }

    if (_streaming) {
      return wrapShadow(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _stopGeneration,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image(
                image: SmartisanAssets.imageProvider('ai_stop_ic', isDark: false, scale: 3.0),
                width: 18,
                height: 18,
              ),
              const SizedBox(width: 7),
              const Text(
                '停止生成',
                style: TextStyle(
                  color: Color(0xFFE65C53),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_needsConfig && _output.isEmpty) {
      return wrapShadow(
        Row(
          children: [
            Expanded(
              child: _AiResultBarBtn(
                label: '去配置 AI 接口',
                iconKey: 'ai_result_edit_icon',
                isDark: isDark,
                textColor: isDark ? const Color(0xFF7CA7FF) : const Color(0xFF3965CC),
                onTap: _openSettingsForAi,
              ),
            ),
            Container(width: 0.7, height: 22, color: divider),
            Expanded(
              child: _AiResultBarBtn(
                label: '取消',
                iconKey: 'ai_result_cancel_icon',
                isDark: isDark,
                textColor: actionTextColor,
                onTap: _handleExit,
              ),
            ),
          ],
        ),
      );
    }

    final buttons = <Widget>[
      if (_output.trim().isNotEmpty)
        Expanded(
          child: _AiResultBarBtn(
            label: '应用',
            iconKey: 'ai_result_apply_icon',
            isDark: isDark,
            textColor: actionTextColor,
            onTap: _applyResult,
          ),
        ),
      Expanded(
        child: _AiResultBarBtn(
          label: '重写',
          iconKey: 'ai_result_refresh_icon',
          isDark: isDark,
          textColor: actionTextColor,
          onTap: _startGeneration,
        ),
      ),
      if (showTopicAction)
        Expanded(
          child: _AiResultBarBtn(
            label: '主题',
            iconKey: 'ai_result_edit_icon',
            isDark: isDark,
            textColor: actionTextColor,
            onTap: _editTopic,
          ),
        ),
      Expanded(
        child: _AiResultBarBtn(
          label: '语气',
          iconKey: 'ai_result_tone_icon',
          isDark: isDark,
          textColor: actionTextColor,
          tintIcon: true,
          onTap: _pickTone,
        ),
      ),
      Expanded(
        child: _AiResultBarBtn(
          label: '取消',
          iconKey: 'ai_result_cancel_icon',
          isDark: isDark,
          textColor: actionTextColor,
          onTap: _handleExit,
        ),
      ),
    ];

    final separated = <Widget>[];
    for (var i = 0; i < buttons.length; i++) {
      if (i > 0) separated.add(Container(width: 0.7, height: 22, color: divider));
      separated.add(buttons[i]);
    }
    return wrapShadow(Row(children: separated));
  }
}

class _AiResultBarBtn extends StatefulWidget {
  const _AiResultBarBtn({
    required this.label,
    required this.iconKey,
    required this.isDark,
    required this.textColor,
    required this.onTap,
    this.tintIcon = false,
  });

  final String label;
  final String iconKey;
  final bool isDark;
  final Color textColor;
  final VoidCallback onTap;
  final bool tintIcon;

  @override
  State<_AiResultBarBtn> createState() => _AiResultBarBtnState();
}

class _AiResultBarBtnState extends State<_AiResultBarBtn> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final pressedBg = widget.isDark ? const Color(0xFF343234) : const Color(0xFFF3EFE6);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      child: Container(
        color: _down ? pressedBg : Colors.transparent,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image(
              image: SmartisanAssets.imageProvider(
                widget.iconKey,
                isDark: widget.isDark,
                scale: 3.0,
              ),
              width: 17,
              height: 17,
              color: widget.tintIcon ? widget.textColor : null,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.textColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
