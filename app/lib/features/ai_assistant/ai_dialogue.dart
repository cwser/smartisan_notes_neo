import '../../widgets/smartisan_resize.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import '../../l10n/strings.dart';
import '../../theme/smartisan_theme.dart';
import '../editor/editor_surfaces.dart';
import 'ai_attachments.dart';
import 'ai_edit_preview.dart';

import 'ai_conversation.dart';
import 'chat_controls.dart';

export 'ai_conversation.dart';

class AiDialoguePage extends StatefulWidget {
  const AiDialoguePage({
    super.key,
    required this.controller,
    required this.source,
    required this.isSelection,
    required this.canSend,
    this.initial,
    this.editorId,
    this.references = const [],
    this.onEdited,
    this.applyLabel = '用于便签',
  });

  final AppController controller;
  final String source;
  final bool isSelection;
  final FutureOr<bool> Function() canSend;
  final AiTurn? initial;
  final String? editorId;
  final List<NoteDetailModel> references;
  final Future<void> Function(String)? onEdited;
  final String applyLabel;

  @override
  State<AiDialoguePage> createState() => _AiDialoguePageState();
}

class _AiDialoguePageState extends State<AiDialoguePage> {
  late final _archiveId = chatArchiveId(
    widget.controller.activeAiProfile,
    editorId: widget.editorId,
    selection: widget.isSelection ? widget.source : null,
    references: widget.references.map((n) => n.id),
  );
  final _sessions = <AiConversation>[];
  AiConversation get _chat => _sessions.first;
  final _scroll = ScrollController();
  final _focus = FocusNode();
  final _attachments = <ChatAttachment>[];
  bool _working = false;
  bool _restoring = true;
  bool _readFailed = false;
  int _saveRevision = 0;
  Timer? _draftTimer;
  late final AppLifecycleListener _lifecycle;

  void _saveDraft() {
    _draftTimer?.cancel();
    final draft = _draft ?? _input.text;
    if (!_restoring && _chat.draft != draft) {
      _chat.draft = draft;
      unawaited(_save());
    }
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onInactive: _saveDraft);
    _sessions.add(AiConversation(widget.controller.activeAiProfile, initial: widget.initial));
    unawaited(_restore());
  }

  Future<void> _restore() async {
    try {
      final raw = await widget.controller.core.readChatArchive(_archiveId);
      if (!mounted) return;
      if (raw != null) {
        final saved = (jsonDecode(raw) as List)
            .map((data) => AiConversation.restore(_chat.profile, data as Map<String, dynamic>))
            .toList();
        if (saved.isNotEmpty && widget.initial == null) _sessions.clear();
        _sessions.addAll(
          saved.where(
            (chat) => widget.initial == null || chat.turns.isNotEmpty || chat.draft.isNotEmpty,
          ),
        );
      }
    } catch (_) {
      _readFailed = true;
      _error = '无法读取本机对话，新消息暂不保存';
    }
    if (!mounted) return;
    _input.value = TextEditingValue(
      text: _chat.draft,
      selection: TextSelection.collapsed(offset: _chat.draft.length),
    );
    setState(() => _restoring = false);
    _follow(force: true);
    if (widget.initial != null) unawaited(_save());
  }

  Future<void> _save() async {
    if (_readFailed || _restoring) return;
    final revision = ++_saveRevision;
    try {
      final raw = jsonEncode([for (final chat in _sessions) chat.toJson()]);
      await widget.controller.core.writeChatArchive(_archiveId, raw);
    } catch (_) {
      if (mounted && revision == _saveRevision) setState(() => _error = '对话未保存，请检查设备存储');
    }
  }

  void _activate(AiConversation target) {
    if (identical(target, _chat)) return;
    final profile = _chat.profile;
    _chat.draft = _input.text;
    _sessions.remove(target);
    _sessions.removeWhere((c) => c.turns.isEmpty && c.draft.isEmpty);
    _sessions.insert(0, target..profile = profile);
    _attachments.clear();
    _input.value = TextEditingValue(
      text: target.draft,
      selection: TextSelection.collapsed(offset: target.draft.length),
    );
    if (!_readFailed) _error = null;
    _follow(force: true);
  }

  Future<void> _history(SmartisanPalette p) async {
    await showChatPanel<void>(
      context,
      p,
      StatefulBuilder(
        builder: (ctx, refresh) {
          final history = _sessions.where((c) => c.turns.isNotEmpty || c.draft.isNotEmpty).toList();
          return SizedBox(
            height: MediaQuery.sizeOf(ctx).height * .65,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          ctx.tr('历史对话'),
                          style: TextStyle(
                            color: p.bodyText,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: ctx.tr('关闭'),
                        icon: Icon(Icons.close, color: p.bodyText),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                if (history.isEmpty)
                  Expanded(
                    child: Center(
                      child: Text(ctx.tr('暂无对话'), style: TextStyle(color: p.quoteText, fontSize: 16)),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      itemCount: history.length,
                      separatorBuilder: (_, _) => Divider(indent: 16, height: 1, color: p.dividerDark),
                      itemBuilder: (_, i) {
                        final item = history[i];
                        return ListTile(
                          leading: Icon(
                            identical(item, _chat)
                                ? Icons.check_circle_outline
                                : Icons.chat_bubble_outline,
                            color: p.bodyText,
                          ),
                          title: Text(
                            item.turns.isEmpty ? item.draft : item.turns.first.question,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.bodyText),
                          ),
                          subtitle: item.turns.isEmpty
                              ? null
                              : Text(
                                  item.turns.last.answer,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: p.quoteText),
                                ),
                          onTap: () {
                            setState(() => _activate(item));
                            Navigator.pop(ctx);
                            unawaited(_save());
                          },
                          trailing: IconButton(
                            tooltip: ctx.tr('删除对话'),
                            icon: Icon(Icons.delete_outline, color: p.quoteText),
                            onPressed: () async {
                              final yes = await showSmartisanDialog(
                                context: ctx,
                                isDark: p.isDark,
                                title: '删除此对话？',
                                message: '仅删除本机对话，不影响便签。',
                                confirmText: '删除',
                                destructive: true,
                              );
                              if (yes != true || !ctx.mounted || !mounted) return;
                              setState(() {
                                if (identical(item, _chat)) {
                                  _activate(AiConversation(_chat.profile));
                                }
                                _sessions.remove(item);
                              });
                              refresh(() {});
                              await _save();
                            },
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _attach() async {
    setState(() => _working = true);
    try {
      final picked = await pickChatAttachments(
        context,
        widget.controller.paletteFor(context).isDark,
        maxChatAttachments - _attachments.length,
      );
      if (!mounted || picked.isEmpty) return;
      final all = [..._attachments, ...picked];
      if (all.fold(0, (sum, f) => sum + (f.text?.length ?? 0)) > 100000) {
        throw const FormatException('附件文字超过 10 万字，请分批处理');
      }
      if (all.fold(0, (sum, f) => sum + (f.jpeg?.length ?? 0)) > 12 * 1024 * 1024) {
        throw const FormatException('图片总量超过 12 MB');
      }
      setState(() => _attachments.addAll(picked));
    } catch (e) {
      if (mounted) {
        showSmartisanToast(context, e is FormatException ? e.message : '无法读取附件，请检查格式或访问权限');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _edit(String answer) async {
    setState(() => _working = true);
    try {
      final updated = await previewAiEdit(context, widget.controller, widget.references, answer);
      if (updated == null || !mounted) return;
      final index = widget.references.indexWhere((n) => n.id == updated.id);
      widget.references[index] = updated;
      showSmartisanToast(context, '便签已更新');
      await widget.controller.refreshAll();
      if (mounted) await widget.onEdited?.call(updated.id);
    } catch (e) {
      if (mounted) showSmartisanToast(context, e is StateError ? e.message : '无法更新便签，请重新打开检查');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _export(String answer) async {
    setState(() => _working = true);
    try {
      await exportChatAnswer(context, answer, widget.controller.paletteFor(context).isDark);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '导出失败，请检查内容和保存位置');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  final _input = TextEditingController();
  RustStreamHandle? _handle;
  int _generation = 0;
  bool _busy = false;
  bool _compressing = false;
  String? _pending;
  String? _error;
  final _partial = ValueNotifier('');
  final _buffer = StringBuffer();
  Timer? _renderTimer;
  String? _draft;

  void _append(String text) {
    _buffer.write(text);
    // Group provider chunks so long Markdown replies don't reparse for each token.
    _renderTimer ??= Timer(const Duration(milliseconds: 48), () {
      _renderTimer = null;
      _partial.value = _buffer.toString();
      _follow();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _saveDraft();
    _generation++;
    _handle?.cancel();
    _renderTimer?.cancel();
    _partial.dispose();
    _scroll.dispose();
    _focus.dispose();
    _input.dispose();
    super.dispose();
  }

  void _follow({bool force = false}) {
    if (!force && _scroll.hasClients && _scroll.position.extentAfter > 80) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients && !_scroll.position.isScrollingNotifier.value) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<String?> _run(List<Map<String, String>> messages, int generation) async {
    final allowed = await widget.canSend();
    if (!mounted || generation != _generation) return null;
    if (!allowed ||
        widget.controller.appLockedNotifier.value ||
        widget.controller.activeAiProfile.baseUrl != _chat.profile.baseUrl) {
      throw StateError('便签或接口已变更，请返回后重新打开对话');
    }
    final handle = widget.controller.core.startStream(
      'ai.stream_chat',
      chatPayload(messages, _compressing ? [] : _attachments),
    );
    _handle = handle;
    String? result;
    String? error;
    await for (final event in handle.stream) {
      if (generation != _generation || !mounted) return null;
      switch (event['type']) {
        case 'delta':
          if (!_compressing) {
            _append(event['text'] as String);
          }
        case 'error':
          error = event['message'] as String? ?? '请求失败';
        case 'done':
          result = (event['full_text'] as String?)?.trim();
      }
    }
    if (error != null) throw StateError(error);
    if (result == null || result.isEmpty) throw StateError('生成中断，请重试');
    return result;
  }

  Future<void> _send({bool manual = false}) async {
    final text = _input.text.trim();
    final question = manual
        ? null
        : text.isEmpty && _attachments.isNotEmpty
        ? context.tr('请整理附件中的内容')
        : text;
    if (_restoring || _working || _busy || question == '') return;
    final source = [
      if (widget.source.isNotEmpty) widget.source,
      for (final n in widget.references) n.content,
      for (final file in _attachments) '附件 ${file.name}\n${file.text ?? ""}',
    ].join('\n\n---\n\n');

    final images = _attachments.where((a) => a.jpeg != null).length;
    int count;
    try {
      count = manual
          ? _chat.turns.length - _chat.summarized
          : _chat.compressionCount(question!, source, images);
    } on StateError catch (e) {
      setState(() => _error = e.message);
      return;
    }
    if (manual && count == 0) return;
    HapticFeedback.selectionClick();
    final generation = ++_generation;
    setState(() {
      _pending = question;
      if (!manual) {
        _draft = _input.text;
        _input.clear();
      }
      if (!_readFailed) _error = null;
      _busy = true;
      _compressing = count > 0;
    });
    FocusScope.of(context).unfocus();
    _follow(force: true);
    try {
      while (count > 0) {
        final batch = _chat.compressionBatch(count);
        final summary = await _run(_chat.compressionRequest(batch), generation);
        if (!mounted || generation != _generation || summary == null) return;
        setState(() {
          _chat.summary = summary;
          _chat.summarized += batch;
          count -= batch;
          _compressing = count > 0;
        });
        unawaited(_save());
        if (manual && count == 0) showSmartisanToast(context, '已压缩，原对话仍可查看');
      }
      if (question != null) {
        final answer = await _run(_chat.request(question, source, images: images), generation);
        if (!mounted || generation != _generation || answer == null) return;
        if (_attachments.isNotEmpty) {
          _chat.filenames[_chat.turns.length] = [for (final f in _attachments) f.name];
          _attachments.clear();
        }
        _chat.turns.add((question: question, answer: answer));
        _draft = null;
        _chat.draft = '';
        unawaited(_save());
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        _error = e is StateError ? e.message : '请求失败，请检查接口配置';
      }
    } finally {
      if (mounted && generation == _generation) _finish();
    }
  }

  void _finish() {
    setState(() {
      _handle = null;
      _pending = null;
      _renderTimer?.cancel();
      _renderTimer = null;
      _buffer.clear();
      _partial.value = '';
      if (_draft != null) {
        _input.value = TextEditingValue(
          text: _draft!,
          selection: TextSelection.collapsed(offset: _draft!.length),
        );
        _draft = null;
      }
      _busy = false;
      _compressing = false;
    });
    _follow();
  }

  void _stop() {
    _generation++;
    _handle?.cancel();
    _finish();
    showSmartisanToast(context, '已停止，未完成的回答不会带入上下文');
  }

  Future<void> _manualCompress() async {
    final yes = await showSmartisanDialog(
      context: context,
      isDark: widget.controller.paletteFor(context).isDark,
      title: '压缩上下文？',
      message: '将调用当前模型总结此前对话，可能产生费用。后续只发送摘要和新对话，原对话仍可查看。',
      cancelText: '取消',
      confirmText: '压缩',
    );
    if (yes == true && mounted) await _send(manual: true);
  }

  Future<void> _more(SmartisanPalette p) async {
    _focus.unfocus();
    final c = widget.controller;
    var next = _chat.profile;
    final action = await showChatPanel<ChatAction>(
      context,
      p,
      ChatControls(
        controller: c,
        chat: _chat,
        referenceLabel: widget.references.isNotEmpty
            ? '引用便签'
            : widget.source.isNotEmpty
            ? widget.isSelection
                  ? '引用选中文字'
                  : '引用当前正文'
            : null,
        onChanged: (choice) => next = choice,
      ),
      settings: true,
    );
    if (!mounted) return;
    if (next != _chat.profile) {
      setState(() => _working = true);
      try {
        await c.saveAiProfiles([next, ...c.aiProfiles.where((a) => a.id != next.id)], next.id);
        _chat.profile = next;
      } catch (_) {
        if (mounted) showSmartisanToast(context, '保存失败，请检查系统凭据存储权限');
        return;
      } finally {
        if (mounted) setState(() => _working = false);
      }
    }
    if (!mounted || action == null) return;
    switch (action) {
      case ChatAction.fresh:
        setState(() => _activate(AiConversation(next)));
        await _save();
        return;
      case ChatAction.history:
        _saveDraft();
        await _history(p);
        return;
      case ChatAction.compress:
        if (next.historyEnabled) await _manualCompress();
        return;
      case ChatAction.clear:
        final yes = await showSmartisanDialog(
          context: context,
          isDark: p.isDark,
          title: '清除上下文？',
          message: '保留消息，但不再发送此前的问答和摘要。当前引用的便签仍会发送。',
          confirmText: '清除',
        );
        if (yes == true && mounted) {
          setState(_chat.clearContext);
          await _save();
          if (mounted) showSmartisanToast(context, '已清除上下文');
        }
        return;
      case ChatAction.summary:
      case ChatAction.notes:
      case ChatAction.info:
        final text = switch (action) {
          ChatAction.summary => _chat.summary,
          ChatAction.notes => [
            if (widget.source.isNotEmpty) widget.source,
            for (final n in widget.references) n.content,
          ].join('\n\n────────\n\n'),
          _ => [
            next.chatModel,
            Uri.tryParse(next.baseUrl)?.host ?? '',
            context.tr(next.reasoning.label),
            context.english
                ? 'Window: ${next.tokenWindow} tokens · ${_chat.recent} turns'
                : '上下文：${next.tokenWindow} tokens · ${_chat.recent} 轮',
            context.tr('对话加密保存在本机，附件仅随当次问题发送。'),
          ].join('\n'),
        };
        await showChatPanel<void>(
          context,
          p,
          SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: SelectableText(text, style: TextStyle(color: p.bodyText, fontSize: 16, height: 1.7)),
          ),
        );
    }
  }

  Widget _reply(String text, SmartisanPalette p, {bool streaming = false}) {
    if (text.isEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: SizedBox.square(
            dimension: 17,
            child: CircularProgressIndicator.adaptive(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation(p.bodyText),
            ),
          ),
        ),
      );
    }
    final ink = p.bodyText;
    final body = TextStyle(color: ink, fontSize: 16, height: 1.62);
    TextStyle heading(double size) =>
        body.copyWith(fontSize: size, fontWeight: FontWeight.w600, height: 1.38);
    final code = TextStyle(color: ink, fontFamily: 'monospace', fontSize: 14, height: 1.5);
    return MarkdownBody(
      data: text,
      selectable: !streaming,
      // Model responses must not initiate network or local file reads.
      imageBuilder: (uri, title, alt) => Text(alt ?? context.tr('图片')),
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: body,
        h1: heading(23),
        h2: heading(20),
        h3: heading(18),
        h4: heading(16),
        h5: heading(16),
        h6: heading(16),
        listBullet: body,
        strong: const TextStyle(fontWeight: FontWeight.w700),
        blockquote: body.copyWith(color: ink.withValues(alpha: .82)),
        blockquoteDecoration: BoxDecoration(
          color: ink.withValues(alpha: .045),
          border: Border(left: BorderSide(width: 3, color: p.quoteText)),
        ),
        code: code,
        codeblockDecoration: BoxDecoration(
          color: ink.withValues(alpha: .07),
          borderRadius: BorderRadius.circular(6),
        ),
        tableBody: body.copyWith(fontSize: 15),
        tableHead: heading(15),
        tableBorder: TableBorder.all(color: ink.withValues(alpha: .24)),
        tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        horizontalRuleDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: p.dividerDark)),
        ),
      ),
    );
  }

  Widget _turn(int i, String question, String answer, SmartisanPalette p, {bool pending = false}) {
    final files = pending ? [for (final f in _attachments) f.name] : _chat.filenames[i] ?? [];
    final ink = p.bodyText;
    final active = !_restoring && !_busy && !_working;
    Widget tool(String label, IconData icon, VoidCallback? onTap) => IconButton(
      tooltip: context.tr(label),
      onPressed: onTap,
      icon: Icon(icon, size: 19),
      color: ink.withValues(alpha: .76),
      visualDensity: VisualDensity.compact,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            margin: const EdgeInsets.only(left: 32, top: 6, bottom: 18),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Color.alphaBlend(ink.withValues(alpha: .09), p.paperBg),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(15),
                topRight: Radius.circular(15),
                bottomLeft: Radius.circular(15),
                bottomRight: Radius.circular(4),
              ),
              border: Border.all(color: p.dividerDark, width: .6),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (files.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      files.join(' · '),
                      style: TextStyle(color: p.quoteText, fontSize: 13),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                SelectableText(question, style: TextStyle(color: ink, fontSize: 16, height: 1.45)),
              ],
            ),
          ),
        ),
        if (pending)
          ValueListenableBuilder(
            valueListenable: _partial,
            builder: (_, text, _) => _reply(text, p, streaming: true),
          )
        else ...[
          _reply(answer, p),
          Padding(
            padding: const EdgeInsets.only(top: 5, bottom: 14),
            child: Wrap(
              children: [
                tool('复制', Icons.copy_outlined, () async {
                  await Clipboard.setData(ClipboardData(text: answer));
                  if (mounted) showSmartisanToast(context, '已复制');
                }),
                tool('导出回答', Icons.ios_share, active ? () => _export(answer) : null),
                if (widget.references.isNotEmpty)
                  tool('修改便签', Icons.edit_note_rounded, active ? () => _edit(answer) : null),
                tool(
                  widget.applyLabel,
                  widget.references.isEmpty && widget.source.isNotEmpty
                      ? Icons.check_rounded
                      : Icons.note_add_outlined,
                  active ? () => Navigator.pop(context, answer) : null,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _empty(SmartisanPalette p) {
    final ink = p.bodyText;
    Widget prompt(IconData icon, String label, String value) {
      return TextButton.icon(
        onPressed: () {
          final text = context.tr(value);
          _input.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
          _focus.requestFocus();
        },
        style: TextButton.styleFrom(
          foregroundColor: ink,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
        ),
        icon: Icon(icon, size: 21),
        label: Text(context.tr(label)),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.auto_awesome_outlined, color: p.quoteText, size: 32),
        const SizedBox(height: 10),
        Text(
          context.tr(widget.references.isEmpty && widget.source.isEmpty ? '有什么可以帮你？' : '想怎样处理便签？'),
          style: TextStyle(color: ink, fontSize: 21, fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        prompt(Icons.edit_note, '整理成便签', '整理为一篇结构清晰的便签，保留关键事实和待办事项。'),
        prompt(Icons.table_chart_outlined, '提取表格', '提取可比较的信息，整理成 Markdown 表格，不补写缺失的数据。'),
        prompt(Icons.slideshow_outlined, '制作演示文稿', '整理为演示文稿，每页使用二级标题和简短要点。'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.paletteFor(context);
    final active = !_restoring && !_busy && !_working;
    final empty = _chat.turns.isEmpty && _pending == null;
    final ink = p.bodyText;
    return Scaffold(
      backgroundColor: p.windowBg,
      body: SmartisanWoodBackground(
        isDark: p.isDark,
        child: Column(
          children: [
            SmartisanTitleBar(
              palette: p,
              title: context.tr('AI 对话'),
              leading: SmartisanTitleBarIconButton(
                isDark: p.isDark,
                assetKey: 'btn_back',
                tooltip: '返回',
                onTap: () => Navigator.maybePop(context),
              ),
              trailing: IconButton(
                tooltip: context.tr('更多操作'),
                color: p.titleBarText,
                disabledColor: p.titleBarText.withValues(alpha: .4),
                onPressed: active ? () => _more(p) : null,
                icon: const Icon(Icons.more_horiz, size: 26),
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: DecoratedBox(
                    decoration: EditorPaper(
                      style: widget.controller.lightPaperStyle,
                      dark: p.isDark,
                      lineHeight: editorLineHeight(widget.controller.fontScale),
                    ),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 10),
                      color: p.paperBg.withValues(alpha: empty ? .32 : .86),
                      child: Column(
                        children: [
                          if (_restoring ||
                              (_working && ModalRoute.isCurrentOf(context) == true) ||
                              (_compressing && _pending == null))
                            LinearProgressIndicator(
                              minHeight: 2,
                              color: p.quoteText,
                              backgroundColor: Colors.transparent,
                            ),
                          Expanded(
                            child: empty
                                ? Center(
                                    child: SingleChildScrollView(
                                      padding: const EdgeInsets.symmetric(vertical: 16),
                                      child: _empty(p),
                                    ),
                                  )
                                : ListView.builder(
                                    controller: _scroll,
                                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                                    padding: const EdgeInsets.fromLTRB(13, 14, 13, 12),
                                    itemCount: _chat.turns.length + (_pending == null ? 0 : 1),
                                    itemBuilder: (_, i) {
                                      if (i == _chat.turns.length) {
                                        return _turn(i, _pending!, '', p, pending: true);
                                      }
                                      final item = _chat.turns[i];
                                      return _turn(i, item.question, item.answer, p);
                                    },
                                  ),
                          ),
                          SmartisanResize(
                            alignment: Alignment.bottomCenter,
                            child: _error == null
                                ? const SizedBox.shrink()
                                : Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                                    child: Text(
                                      context.tr(_error!),
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: p.warningRed, fontSize: 14),
                                    ),
                                  ),
                          ),
                          _composer(p, active, ink),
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
    );
  }

  Widget _composer(SmartisanPalette p, bool active, Color ink) {
    final tr = context.tr;
    final accent = p.isDark ? const Color(0xffd1af85) : p.titleBarColor;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(6, 6, 6, 12),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: p.isDark ? p.surfaceElevated : p.cardBg,
          border: Border.all(color: ink.withValues(alpha: .26), width: .7),
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [BoxShadow(color: Color(0x19523210), blurRadius: 7, offset: Offset(0, 2))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SmartisanReveal(
              visible: _attachments.isNotEmpty && _pending == null,
              child: SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  children: [
                    for (final f in _attachments)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InputChip(
                          backgroundColor: p.paperBg,
                          side: BorderSide(color: p.dividerDark),
                          labelStyle: TextStyle(color: ink),
                          deleteIconColor: ink,
                          avatar: f.icon(26),
                          label: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 140),
                            child: Text(f.name, overflow: TextOverflow.ellipsis),
                          ),
                          onDeleted: active ? () => setState(() => _attachments.remove(f)) : null,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: tr('添加附件'),
                  onPressed: active && _attachments.length < maxChatAttachments ? _attach : null,
                  icon: Icon(Icons.add_circle_outline, size: 25, color: ink),
                ),
                Expanded(
                  child: SmartisanResize(
                    alignment: Alignment.bottomCenter,
                    child: TextField(
                      enabled: active,
                      controller: _input,
                      onChanged: (_) {
                        _draftTimer?.cancel();
                        _draftTimer = Timer(const Duration(milliseconds: 800), _saveDraft);
                      },
                      focusNode: _focus,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.newline,
                      onTap: () => _follow(force: true),
                      cursorColor: p.cursorColor,
                      style: TextStyle(color: ink, fontSize: 16),
                      decoration: InputDecoration(
                        hintText: tr(_chat.turns.isEmpty ? '输入问题' : '继续追问'),
                        hintStyle: TextStyle(color: ink.withValues(alpha: .56)),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ),
                ValueListenableBuilder(
                  valueListenable: _input,
                  builder: (_, v, _) {
                    final enabled = active && (v.text.trim().isNotEmpty || _attachments.isNotEmpty);
                    return IconButton(
                      tooltip: tr(_busy ? '停止生成' : '发送'),
                      onPressed: _busy
                          ? _stop
                          : enabled
                          ? () => _send()
                          : null,
                      icon: CircleAvatar(
                        radius: 17,
                        backgroundColor: _busy || enabled ? accent : ink.withValues(alpha: .16),
                        child: Icon(
                          _busy ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                          size: 22,
                          color: p.paperBg,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
