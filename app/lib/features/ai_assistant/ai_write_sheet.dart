import '../../l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';

ImageProvider aiAsset(String name, bool dark) =>
    ExactAssetImage('assets/ios_ai/${dark ? "dark_" : ""}$name.png', scale: 3);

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

enum AiApplyMode { replace, append, saveAsNew }

const List<AiFeatureSpec> _kAiFeatures = [
  AiFeatureSpec(
    id: 'free_prompt',
    label: 'AI 写作',
    iconKey: 'icon_ai_general',
    needsTopicAlways: true,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'continue',
    label: '续写',
    iconKey: 'icon_ai_expand',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'make_longer',
    label: '扩写',
    iconKey: 'icon_ai_make_longer',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'make_shorter',
    label: '简写',
    iconKey: 'icon_ai_make_shorter',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
  AiFeatureSpec(
    id: 'outline',
    label: '大纲',
    iconKey: 'icon_ai_outline',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'brainstorm',
    label: '头脑风暴',
    iconKey: 'icon_ai_brain_storm',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'polish',
    label: '润色',
    iconKey: 'icon_ai_polish',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
  AiFeatureSpec(
    id: 'rectify',
    label: '校正',
    iconKey: 'icon_ai_rectify',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
  AiFeatureSpec(
    id: 'typesetting',
    label: '排版',
    iconKey: 'icon_ai_type_setting',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
  AiFeatureSpec(
    id: 'keypoint',
    label: '提炼',
    iconKey: 'icon_ai_key_point',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
  ),
  AiFeatureSpec(
    id: 'ideas',
    label: '创意',
    iconKey: 'icon_ai_idea',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'ad',
    label: '推广文案',
    iconKey: 'icon_ai_xiaohongshu',
    needsTopicAlways: false,
    needsTopicWhenEmpty: true,
  ),
  AiFeatureSpec(
    id: 'dialogue',
    label: 'AI 对话',
    iconKey: 'icon_ai_knowledgebase',
    needsTopicAlways: false,
    needsTopicWhenEmpty: false,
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
  const SelectedAiAction({required this.feature, this.toneLabel, this.toneDesc});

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
    return {'custom': '请结合以下内容，以「$toneDesc」的语气重写或创作，保留清晰 Markdown 排版，直接输出正文，不要附加解释。'};
  }

  final topicText = topic?.trim() ?? '';
  switch (feature.id) {
    case 'free_prompt':
      return {'custom': '请围绕主题「$topicText」撰写一篇结构清晰、文笔克制优雅的便签文章，使用合适的 Markdown 排版，直接输出正文。'};
    case 'continue':
      return {
        'custom': topicText.isNotEmpty
            ? '请围绕「$topicText」自然续写后续段落，保持文风连贯，直接输出续写正文。'
            : '请紧接以下便签内容自然续写后续段落，保持原有语境与文风连贯，直接输出续写正文。',
      };
    case 'make_longer':
      return 'expand';
    case 'make_shorter':
      return {'custom': '请精简以下内容，去除冗余表达，保留最核心的信息与逻辑，直接输出精简后的正文。'};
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
      return {'custom': '请保持原文意思不变，仅对以下内容进行精致排版（合理划分段落、添加标题、列表、引用或重点加粗），直接输出排版后的 Markdown 全文。'};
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
    final barBg = isDark ? const Color(0xFF272527) : Colors.white;
    final fieldBg = isDark ? const Color(0xFF373537) : const Color(0x08000000);
    final textColor = isDark ? const Color(0xFFEDEDED) : const Color(0x99000000);
    final hintColor = isDark ? const Color(0xFF535353) : const Color(0x40000000);
    final borderColor = isDark ? const Color(0xFF494949) : const Color(0x14000000);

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
                    border: Border.all(color: borderColor, width: .7),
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
                  child: Opacity(
                    opacity: hasText ? 1 : .38,
                    child: Image(
                      image: aiAsset('ai_topic_send_button', isDark),
                      width: 36,
                      height: 36,
                    ),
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
    final divider = isDark ? const Color(0xFF3A383A) : const Color(0x14000000);
    final actionTextColor = isDark ? const Color(0xFFACACAC) : const Color(0xFF897661);

    Widget wrapShadow(Widget child) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -29,
              right: -29,
              top: -19,
              height: 89,
              child: IgnorePointer(
                child: Image(
                  image: aiAsset('icon_ai_operation_bar_shadow', isDark),
                  centerSlice: const Rect.fromLTRB(44, 42, 46, 45),
                  fit: BoxFit.fill,
                ),
              ),
            ),
            SizedBox(
              height: 48,
              child: ClipRRect(borderRadius: BorderRadius.circular(10), child: child),
            ),
          ],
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
              Image(image: aiAsset('icon_ai_stop', isDark), width: 18, height: 18),
              const SizedBox(width: 7),
              Text(
                context.tr('停止生成'),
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
                iconKey: 'icon_ai_subject',
                isDark: isDark,
                textColor: isDark ? const Color(0xFF7CA7FF) : const Color(0xFF3965CC),
                onTap: onOpenConfig,
              ),
            ),
            Container(width: 0.7, height: 22, color: divider),
            Expanded(
              child: _AiResultBarBtn(
                label: '取消',
                iconKey: 'icon_ai_cancel',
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
            iconKey: 'icon_ai_apply',
            isDark: isDark,
            textColor: actionTextColor,
            onTap: onApply,
          ),
        ),
      Expanded(
        child: _AiResultBarBtn(
          label: hasOutput ? '重写' : '生成',
          iconKey: 'icon_ai_retry',
          isDark: isDark,
          textColor: actionTextColor,
          onTap: onRefresh,
        ),
      ),
      if (showTopicAction)
        Expanded(
          child: _AiResultBarBtn(
            label: '主题',
            iconKey: 'icon_ai_subject',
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
          iconKey: 'icon_ai_cancel',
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
    final divider = isDark ? const Color(0xFF2E2C2E) : const Color(0x08000000);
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
                    context.tr(_inTonePicker ? '语气转变' : 'AI 助手'),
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
                          image: aiAsset('ai_navigation_bar_close', isDark),
                          width: 32,
                          height: 32,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 0.8, color: divider),
            Flexible(
              child: SingleChildScrollView(
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: AnimatedSwitcher(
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
  const _AiGridItem({required this.feature, required this.isDark, required this.onTap});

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
    final labelColor = widget.isDark ? const Color(0xFFACACAC) : const Color(0x99000000);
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
              image: widget.feature.id == 'tone'
                  ? SmartisanAssets.imageProvider(
                      widget.feature.iconKey,
                      isDark: widget.isDark,
                      scale: 3,
                    )
                  : aiAsset(widget.feature.iconKey, widget.isDark),
              width: widget.feature.id == 'tone' || widget.feature.id == 'dialogue' ? 24 : 34,
              height: 34,
              fit: BoxFit.contain,
              color: widget.feature.id == 'tone'
                  ? (widget.isDark ? const Color(0xFFA2A2A2) : const Color(0xFF8C8C8C))
                  : null,
            ),
            const SizedBox(height: 6),
            Text(
              context.tr(widget.feature.label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: labelColor, fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _AiToneCell extends StatefulWidget {
  const _AiToneCell({required this.label, required this.isDark, required this.onTap});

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
          context.tr(widget.label),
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
    final pressedBg = widget.isDark ? const Color(0xFF494949) : const Color(0xFFF3EFE6);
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
              image: widget.tintIcon
                  ? SmartisanAssets.imageProvider(widget.iconKey, isDark: widget.isDark, scale: 3)
                  : aiAsset(widget.iconKey, widget.isDark),
              width: 17,
              height: 17,
              color: widget.tintIcon ? widget.textColor : null,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                context.tr(widget.label),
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
