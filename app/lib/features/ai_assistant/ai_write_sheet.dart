import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_icons.dart';

class AiWriteSheet extends StatefulWidget {
  const AiWriteSheet({
    super.key,
    required this.palette,
    required this.selectedText,
    required this.fullContext,
    required this.onApply,
  });

  final SmartisanPalette palette;
  final String selectedText;
  final String fullContext;
  final void Function(String result, bool replace) onApply;

  @override
  State<AiWriteSheet> createState() => _AiWriteSheetState();
}

class _AiWriteSheetState extends State<AiWriteSheet> {
  final TextEditingController _customPromptCtrl = TextEditingController();
  RustStreamHandle? _streamHandle;
  StreamSubscription<Map<String, dynamic>>? _sub;

  String _output = '';
  DiffHunkModel? _diff;
  String? _error;
  bool _streaming = false;
  bool _showDiff = false;
  String _activeLabel = '';

  @override
  void dispose() {
    _cancelStream();
    _customPromptCtrl.dispose();
    super.dispose();
  }

  void _cancelStream() {
    _sub?.cancel();
    _streamHandle?.cancel();
    _sub = null;
    _streamHandle = null;
  }

  void _runAction(String label, dynamic actionPayload) {
    _cancelStream();
    HapticFeedback.lightImpact();
    setState(() {
      _activeLabel = label;
      _output = '';
      _diff = null;
      _error = null;
      _streaming = true;
      _showDiff = false;
    });

    final handle = RustCore.instance.startStream('ai.stream_write', {
      'action': actionPayload,
      'selected_text': widget.selectedText,
      'context': widget.fullContext,
    });
    _streamHandle = handle;

    _sub = handle.stream.listen((event) {
      if (!mounted) return;
      final type = event['type'] as String?;
      if (type == 'delta') {
        setState(() => _output += (event['text'] as String? ?? ''));
      } else if (type == 'done') {
        final full = (event['full_text'] as String?) ?? _output;
        final diffMap = event['diff'] as Map<String, dynamic>?;
        setState(() {
          _output = full;
          _diff = diffMap != null ? DiffHunkModel.fromJson(diffMap) : null;
          _streaming = false;
        });
      } else if (type == 'error') {
        setState(() {
          _error = (event['message'] as String?) ?? 'AI 调用失败，请先在设置中配置 API Key';
          _streaming = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
        decoration: BoxDecoration(
          color: p.surfaceElevated,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          border: Border.all(color: p.dividerDark),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: p.dividerDark,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 14, 10),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, size: 20, color: p.markdownAccent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _activeLabel.isEmpty ? 'AI 写作助手（BYOK）' : 'AI · $_activeLabel',
                        style: TextStyle(
                          color: p.listTitle,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (_diff != null)
                      TextButton(
                        onPressed: () => setState(() => _showDiff = !_showDiff),
                        child: Text(_showDiff ? '预览全文' : '对比 Diff'),
                      ),
                    if (_streaming)
                      TextButton(
                        onPressed: () {
                          _cancelStream();
                          setState(() => _streaming = false);
                        },
                        child: Text('停止', style: TextStyle(color: p.warningRed)),
                      ),
                  ],
                ),
              ),
              SmartisanDivider(palette: p),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ActionPill(label: '润色文字', palette: p, onTap: () => _runAction('润色文字', 'polish')),
                    _ActionPill(label: '扩写细节', palette: p, onTap: () => _runAction('扩写细节', 'expand')),
                    _ActionPill(label: '提炼摘要', palette: p, onTap: () => _runAction('提炼摘要', 'summarize')),
                    _ActionPill(label: '中英互译', palette: p, onTap: () => _runAction('中英互译', 'translate_zh_en')),
                    _ActionPill(label: '纠错校对', palette: p, onTap: () => _runAction('纠错校对', 'fix_grammar')),
                    _ActionPill(label: '提取待办', palette: p, onTap: () => _runAction('提取待办', 'extract_todos')),
                    _ActionPill(
                      label: '更专业',
                      palette: p,
                      onTap: () => _runAction('专业语气', {'change_tone': '干练专业'}),
                    ),
                    _ActionPill(
                      label: '更文艺',
                      palette: p,
                      onTap: () => _runAction('文艺语气', {'change_tone': '细腻文艺、克制优雅'}),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _customPromptCtrl,
                        style: TextStyle(color: p.bodyText, fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '输入自定义指令（例如：整理成 3 条演讲提纲）',
                          hintStyle: TextStyle(color: p.timeText, fontSize: 13),
                          filled: true,
                          fillColor: p.paperBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.dividerDark),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.dividerDark),
                          ),
                        ),
                        onSubmitted: (v) {
                          if (v.trim().isNotEmpty) {
                            _runAction('自定义指令', {'custom': v.trim()});
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        final v = _customPromptCtrl.text.trim();
                        if (v.isNotEmpty) {
                          _runAction('自定义指令', {'custom': v});
                        }
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: p.titleBarBottom,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('发送'),
                    ),
                  ],
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.warningRed.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(_error!, style: TextStyle(color: p.warningRed, fontSize: 13)),
                  ),
                ),
              if (_output.isNotEmpty || _streaming)
                Flexible(
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    padding: const EdgeInsets.all(14),
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: p.paperBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.dividerDark),
                    ),
                    child: SingleChildScrollView(
                      child: _showDiff && _diff != null
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: _diff!.lines.map((line) {
                                final bg = switch (line.tag) {
                                  'insert' => p.successGreen.withValues(alpha: 0.18),
                                  'delete' => p.warningRed.withValues(alpha: 0.16),
                                  _ => Colors.transparent,
                                };
                                final pre = switch (line.tag) {
                                  'insert' => '+ ',
                                  'delete' => '- ',
                                  _ => '  ',
                                };
                                return Container(
                                  color: bg,
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                  child: Text(
                                    '$pre${line.content}',
                                    style: TextStyle(
                                      color: p.bodyText,
                                      fontSize: 13.5,
                                      height: 1.5,
                                    ),
                                  ),
                                );
                              }).toList(),
                            )
                          : SelectableText(
                              _streaming && _output.isEmpty ? '正在思考中…' : _output,
                              style: TextStyle(
                                color: p.bodyText,
                                fontSize: 14.5,
                                height: 1.65,
                              ),
                            ),
                    ),
                  ),
                ),
              if (!_streaming && _output.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            widget.onApply(_output, false);
                            Navigator.pop(context);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.listTitle,
                            side: BorderSide(color: p.dividerDark),
                          ),
                          child: const Text('插入下方'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () {
                            widget.onApply(_output, true);
                            Navigator.pop(context);
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: p.markdownAccent,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('替换原文'),
                        ),
                      ),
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

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.label,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final SmartisanPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: palette.paperBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.dividerDark),
        ),
        child: Text(
          label,
          style: TextStyle(color: palette.listTitle, fontSize: 12.5, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }
}
