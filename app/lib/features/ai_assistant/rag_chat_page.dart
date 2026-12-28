import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/paper_surface.dart';
import '../../widgets/smartisan_app_bar.dart';

class _RagTurn {
  _RagTurn({
    required this.role,
    required this.content,
  });

  final String role;
  String content;
  List<RagCitationModel> citations = const [];
}

class RagChatPage extends StatefulWidget {
  const RagChatPage({
    super.key,
    required this.controller,
    required this.onOpenNoteById,
  });

  final AppController controller;
  final ValueChanged<String> onOpenNoteById;

  @override
  State<RagChatPage> createState() => _RagChatPageState();
}

class _RagChatPageState extends State<RagChatPage> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final List<_RagTurn> _turns = [];

  RustStreamHandle? _streamHandle;
  StreamSubscription<Map<String, dynamic>>? _sub;
  bool _streaming = false;
  bool _indexing = false;
  String? _indexInfo;

  @override
  void dispose() {
    _sub?.cancel();
    _streamHandle?.cancel();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _rebuildIndex() async {
    setState(() {
      _indexing = true;
      _indexInfo = '正在增量构建本地向量索引…';
    });
    try {
      final stats = await RustCore.instance.indexRag();
      if (!mounted) return;
      final notes = stats['indexed_notes'] ?? 0;
      final chunks = stats['indexed_chunks'] ?? 0;
      final skipped = stats['skipped_locked'] ?? 0;
      setState(() {
        _indexInfo = '索引完成：更新 $notes 篇（$chunks 切片），已跳过 $skipped 篇加密私密便签';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _indexInfo = '未配置 Embedding 模型，当前将使用本地 FTS5+拼音混合检索 ($e)');
    } finally {
      if (mounted) setState(() => _indexing = false);
    }
  }

  void _sendQuestion([String? preset]) {
    final q = (preset ?? _inputCtrl.text).trim();
    if (q.isEmpty || _streaming) return;
    _inputCtrl.clear();
    HapticFeedback.lightImpact();

    final history = _turns
        .take(8)
        .map((t) => {'role': t.role, 'content': t.content})
        .toList();

    final assistantTurn = _RagTurn(role: 'assistant', content: '');
    setState(() {
      _turns.add(_RagTurn(role: 'user', content: q));
      _turns.add(assistantTurn);
      _streaming = true;
    });
    _scrollToBottom();

    final handle = RustCore.instance.startStream('ai.stream_rag', {
      'question': q,
      'history': history,
    });
    _streamHandle = handle;

    _sub = handle.stream.listen((event) {
      if (!mounted) return;
      final type = event['type'] as String?;
      if (type == 'delta') {
        setState(() => assistantTurn.content += (event['text'] as String? ?? ''));
        _scrollToBottom();
      } else if (type == 'citations') {
        final rawItems = (event['items'] as List?) ?? const [];
        setState(() {
          assistantTurn.citations = rawItems
              .map((e) => RagCitationModel.fromJson(e as Map<String, dynamic>))
              .toList();
        });
      } else if (type == 'done') {
        setState(() => _streaming = false);
      } else if (type == 'error') {
        setState(() {
          assistantTurn.content =
              '请求失败：${event['message']}\n\n请前往「设置 → AI 模型配置」填写您的 DeepSeek / OpenAI / Gemini / Ollama 接口信息。';
          _streaming = false;
        });
      }
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.controller.palette;
    final profile = widget.controller.activeAiProfile;

    return Scaffold(
      backgroundColor: p.paperBg,
      body: PaperSurface(
        palette: p,
        child: Column(
          children: [
            SmartisanTitleBar(
              palette: p,
              title: '问笔记 · 本地 RAG',
              subtitle: '${profile.name} · ${profile.chatModel}',
              leading: SmartisanBarButton(
                palette: p,
                icon: Icons.arrow_back_ios_new_rounded,
                label: '返回',
                onTap: () => Navigator.pop(context),
              ),
              trailing: SmartisanBarButton(
                palette: p,
                icon: _indexing ? Icons.hourglass_top_rounded : Icons.hub_outlined,
                tooltip: '更新本地向量索引',
                onTap: _indexing ? () {} : _rebuildIndex,
              ),
            ),
            if (_indexInfo != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                color: p.markdownAccent.withValues(alpha: 0.14),
                child: Text(_indexInfo!, style: TextStyle(fontSize: 12, color: p.listTitle)),
              ),
            Expanded(
              child: _turns.isEmpty ? _buildEmptyPrompts(p) : _buildMessages(p),
            ),
            _buildInputBar(p),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyPrompts(SmartisanPalette p) {
    final suggestions = [
      '总结我最近记录的核心想法和未完成待办',
      '我的便签里提到了哪些写作技巧？',
      '帮我回顾一下本周必做清单中还没完成的事项',
    ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_rounded, size: 44, color: p.markdownAccent),
            const SizedBox(height: 12),
            Text(
              '向你的私人笔记库提问',
              style: TextStyle(color: p.listTitle, fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              '纯本地检索（FTS5 + 拼音 + 向量混合 RRF），加密笔记永不参与索引',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.timeText, fontSize: 12.5),
            ),
            const SizedBox(height: 22),
            for (final s in suggestions)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  onTap: () => _sendQuestion(s),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: p.cardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.dividerDark),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(s, style: TextStyle(color: p.bodyText, fontSize: 14)),
                        ),
                        Icon(Icons.north_east_rounded, size: 16, color: p.timeText),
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

  Widget _buildMessages(SmartisanPalette p) {
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      itemCount: _turns.length,
      itemBuilder: (ctx, idx) {
        final t = _turns[idx];
        final isUser = t.role == 'user';
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Container(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.84),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: isUser ? p.titleBarBottom : p.cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: isUser ? null : Border.all(color: p.dividerDark),
                ),
                child: SelectableText(
                  t.content.isEmpty && _streaming ? '正在检索并组织回答…' : t.content,
                  style: TextStyle(
                    color: isUser ? Colors.white : p.bodyText,
                    fontSize: 14.5,
                    height: 1.6,
                  ),
                ),
              ),
              if (t.citations.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: t.citations.map((c) {
                    return ActionChip(
                      avatar: CircleAvatar(
                        radius: 9,
                        backgroundColor: p.markdownAccent,
                        child: Text(
                          '${c.index}',
                          style: const TextStyle(color: Colors.white, fontSize: 10),
                        ),
                      ),
                      label: Text(
                        c.noteTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.listTitle, fontSize: 12),
                      ),
                      backgroundColor: p.surfaceElevated,
                      side: BorderSide(color: p.dividerDark),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onOpenNoteById(c.noteId);
                      },
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildInputBar(SmartisanPalette p) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, bottom > 0 ? bottom : 10),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        border: Border(top: BorderSide(color: p.dividerDark)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _inputCtrl,
              style: TextStyle(color: p.bodyText, fontSize: 14.5),
              decoration: InputDecoration(
                isDense: true,
                hintText: '问任何关于你笔记的问题…',
                hintStyle: TextStyle(color: p.timeText, fontSize: 14),
                filled: true,
                fillColor: p.paperBg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide(color: p.dividerDark),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide(color: p.dividerDark),
                ),
              ),
              onSubmitted: (_) => _sendQuestion(),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            onPressed: _streaming
                ? () {
                    _streamHandle?.cancel();
                    setState(() => _streaming = false);
                  }
                : _sendQuestion,
            style: IconButton.styleFrom(
              backgroundColor: _streaming ? p.warningRed : p.titleBarBottom,
              foregroundColor: Colors.white,
            ),
            icon: Icon(_streaming ? Icons.stop_rounded : Icons.arrow_upward_rounded),
          ),
        ],
      ),
    );
  }
}
