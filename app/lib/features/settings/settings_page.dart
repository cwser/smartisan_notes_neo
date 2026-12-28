import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/paper_surface.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_icons.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late bool _syncEnabled;
  late TextEditingController _davUrlCtrl;
  late TextEditingController _davUserCtrl;
  late TextEditingController _davPassCtrl;
  bool _obscureDavPass = true;
  bool _testingDav = false;
  String? _davStatusMsg;

  late String _aiKind;
  late TextEditingController _aiNameCtrl;
  late TextEditingController _aiBaseCtrl;
  late TextEditingController _aiKeyCtrl;
  late TextEditingController _aiChatModelCtrl;
  late TextEditingController _aiEmbedModelCtrl;
  late double _aiTemp;
  bool _obscureAiKey = true;
  String? _aiStatusMsg;

  late TextEditingController _footerCtrl;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _syncEnabled = c.syncConfig.enabled;
    _davUrlCtrl = TextEditingController(text: c.syncConfig.serverUrl);
    _davUserCtrl = TextEditingController(text: c.syncConfig.username);
    _davPassCtrl = TextEditingController(text: c.syncConfig.password);

    final ai = c.activeAiProfile;
    _aiKind = ai.kind;
    _aiNameCtrl = TextEditingController(text: ai.name);
    _aiBaseCtrl = TextEditingController(text: ai.baseUrl);
    _aiKeyCtrl = TextEditingController(text: ai.apiKey);
    _aiChatModelCtrl = TextEditingController(text: ai.chatModel);
    _aiEmbedModelCtrl = TextEditingController(text: ai.embeddingModel);
    _aiTemp = ai.temperature;

    _footerCtrl = TextEditingController(text: c.shareFooterText);
  }

  @override
  void dispose() {
    _davUrlCtrl.dispose();
    _davUserCtrl.dispose();
    _davPassCtrl.dispose();
    _aiNameCtrl.dispose();
    _aiBaseCtrl.dispose();
    _aiKeyCtrl.dispose();
    _aiChatModelCtrl.dispose();
    _aiEmbedModelCtrl.dispose();
    _footerCtrl.dispose();
    super.dispose();
  }

  SyncConfigModel _buildSyncConfig() => SyncConfigModel(
        enabled: _syncEnabled,
        serverUrl: _davUrlCtrl.text.trim(),
        username: _davUserCtrl.text.trim(),
        password: _davPassCtrl.text.trim(),
        autoSyncIntervalSecs: 60,
      );

  Future<void> _saveAndTestDav() async {
    setState(() {
      _testingDav = true;
      _davStatusMsg = '正在测试坚果云 WebDAV 连接…';
    });
    final cfg = _buildSyncConfig();
    await widget.controller.saveSyncConfig(cfg);
    try {
      final msg = await widget.controller.testSyncConnection(cfg);
      if (mounted) setState(() => _davStatusMsg = msg);
    } catch (e) {
      if (mounted) setState(() => _davStatusMsg = '连接失败：$e');
    } finally {
      if (mounted) setState(() => _testingDav = false);
    }
  }

  Future<void> _syncNow() async {
    await widget.controller.saveSyncConfig(_buildSyncConfig());
    setState(() => _davStatusMsg = '正在执行增量同步…');
    try {
      final r = await widget.controller.triggerSync(silent: false);
      if (mounted && r != null) {
        setState(() {
          _davStatusMsg = r.skippedNoChange
              ? '已是最新状态（ETag 零流量校验）'
              : '同步成功：上传 ${r.pushed} 篇 · 拉取 ${r.pulled} 篇 · 合并 ${r.merged} 篇 · 冲突副本 ${r.conflicts} 篇';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _davStatusMsg = '同步失败：$e');
    }
  }

  void _applyAiPreset(String preset) {
    setState(() {
      switch (preset) {
        case 'deepseek':
          _aiKind = 'open_ai_compatible';
          _aiNameCtrl.text = 'DeepSeek';
          _aiBaseCtrl.text = 'https://api.deepseek.com/v1';
          _aiChatModelCtrl.text = 'deepseek-chat';
          _aiEmbedModelCtrl.text = '';
          break;
        case 'openai':
          _aiKind = 'open_ai_compatible';
          _aiNameCtrl.text = 'OpenAI';
          _aiBaseCtrl.text = 'https://api.openai.com/v1';
          _aiChatModelCtrl.text = 'gpt-4o-mini';
          _aiEmbedModelCtrl.text = 'text-embedding-3-small';
          break;
        case 'claude':
          _aiKind = 'anthropic';
          _aiNameCtrl.text = 'Claude';
          _aiBaseCtrl.text = 'https://api.anthropic.com';
          _aiChatModelCtrl.text = 'claude-3-5-sonnet-latest';
          _aiEmbedModelCtrl.text = '';
          break;
        case 'gemini':
          _aiKind = 'gemini';
          _aiNameCtrl.text = 'Gemini';
          _aiBaseCtrl.text = 'https://generativelanguage.googleapis.com';
          _aiChatModelCtrl.text = 'gemini-2.5-flash';
          _aiEmbedModelCtrl.text = 'text-embedding-004';
          break;
        case 'ollama':
          _aiKind = 'open_ai_compatible';
          _aiNameCtrl.text = '本地 Ollama';
          _aiBaseCtrl.text = 'http://127.0.0.1:11434/v1';
          _aiChatModelCtrl.text = 'qwen2.5:7b';
          _aiEmbedModelCtrl.text = 'nomic-embed-text';
          break;
      }
    });
  }

  Future<void> _saveAiProfile() async {
    final profile = AiProfileModel(
      id: 'default',
      name: _aiNameCtrl.text.trim().isEmpty ? '自定义模型' : _aiNameCtrl.text.trim(),
      kind: _aiKind,
      baseUrl: _aiBaseCtrl.text.trim(),
      apiKey: _aiKeyCtrl.text.trim(),
      chatModel: _aiChatModelCtrl.text.trim(),
      embeddingModel: _aiEmbedModelCtrl.text.trim(),
      temperature: _aiTemp,
      maxTokens: 2048,
    );
    await widget.controller.saveAiProfiles([profile], profile.id);
    if (mounted) {
      setState(() => _aiStatusMsg = '已保存模型配置：${profile.name} (${profile.chatModel})');
    }
  }

  Future<void> _configureVaultPassword() async {
    final c1 = TextEditingController();
    final c2 = TextEditingController();
    final pass = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('设置端到端加密主密码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: c1,
              obscureText: true,
              decoration: const InputDecoration(labelText: '主密码'),
            ),
            TextField(
              controller: c2,
              obscureText: true,
              decoration: const InputDecoration(labelText: '确认主密码'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              if (c1.text.isNotEmpty && c1.text == c2.text) {
                Navigator.pop(ctx, c1.text);
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (pass != null && pass.isNotEmpty) {
      await RustCore.instance.setVaultPassphrase(pass);
      widget.controller.setSessionVaultPassphrase(pass);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('保险箱加密主密码已更新')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = c.palette;

    return Scaffold(
      backgroundColor: p.paperBg,
      body: PaperSurface(
        palette: p,
        child: Column(
          children: [
            SmartisanTitleBar(
              palette: p,
              title: '设置 · 同步 · AI',
              leading: SmartisanBarButton(
                palette: p,
                icon: Icons.arrow_back_ios_new_rounded,
                label: '返回',
                onTap: () => Navigator.pop(context),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
                children: [
                  _SectionCard(
                    palette: p,
                    title: '信纸质感与排版',
                    icon: Icons.palette_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PaperStyleSelector(
                          selected: c.appPaperStyle,
                          onSelect: (style) async {
                            await c.setAppPaperStyle(style);
                            setState(() {});
                          },
                        ),
                        const SizedBox(height: 14),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('编辑页经典信纸横线', style: TextStyle(color: p.bodyText)),
                          value: c.showPaperLines,
                          onChanged: (v) async {
                            await c.setShowPaperLines(v);
                            setState(() {});
                          },
                        ),
                        Row(
                          children: [
                            Text(
                              '字体缩放（${(c.fontScale * 100).round()}%）',
                              style: TextStyle(color: p.bodyText, fontSize: 14),
                            ),
                            Expanded(
                              child: Slider(
                                min: 0.85,
                                max: 1.35,
                                divisions: 10,
                                value: c.fontScale,
                                onChanged: (v) async {
                                  await c.setFontScale(v);
                                  setState(() {});
                                },
                              ),
                            ),
                          ],
                        ),
                        TextField(
                          controller: _footerCtrl,
                          decoration: const InputDecoration(
                            labelText: '长图分享经典落款文案',
                            isDense: true,
                          ),
                          onChanged: (v) => c.setShareFooter(text: v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _SectionCard(
                    palette: p,
                    title: '坚果云 / WebDAV 增量同步',
                    icon: Icons.cloud_sync_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('启用自动增量同步', style: TextStyle(color: p.bodyText)),
                          subtitle: Text(
                            c.syncStatus.lastSyncedAt == null
                                ? '尚未同步 · 待推送 ${c.syncStatus.pendingChanges} 篇'
                                : '上次同步：${DateFormat('MM-dd HH:mm').format(c.syncStatus.lastSyncedAt!.toLocal())} · 云端 ${c.syncStatus.remoteNoteCount} 篇',
                            style: TextStyle(color: p.timeText, fontSize: 12),
                          ),
                          value: _syncEnabled,
                          onChanged: (v) => setState(() => _syncEnabled = v),
                        ),
                        TextField(
                          controller: _davUrlCtrl,
                          decoration: const InputDecoration(
                            labelText: 'WebDAV 目录地址',
                            hintText: 'https://dav.jianguoyun.com/dav/SmartisanNotes/',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _davUserCtrl,
                          decoration: const InputDecoration(
                            labelText: '坚果云账号（邮箱）',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _davPassCtrl,
                          obscureText: _obscureDavPass,
                          decoration: InputDecoration(
                            labelText: '应用专用密码（非登录密码）',
                            isDense: true,
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscureDavPass ? Icons.visibility_off : Icons.visibility,
                                size: 18,
                              ),
                              onPressed: () =>
                                  setState(() => _obscureDavPass = !_obscureDavPass),
                            ),
                          ),
                        ),
                        if (_davStatusMsg != null) ...[
                          const SizedBox(height: 10),
                          Text(_davStatusMsg!, style: TextStyle(color: p.listTitle, fontSize: 12.5)),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: _testingDav ? null : _saveAndTestDav,
                                child: const Text('保存并测试'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton(
                                onPressed: c.syncing ? null : _syncNow,
                                style: FilledButton.styleFrom(
                                  backgroundColor: p.titleBarBottom,
                                  foregroundColor: Colors.white,
                                ),
                                child: const Text('立即增量同步'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _SectionCard(
                    palette: p,
                    title: '自由接入 AI（BYOK & 本地 Ollama）',
                    icon: Icons.auto_awesome_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ActionChip(label: const Text('DeepSeek'), onPressed: () => _applyAiPreset('deepseek')),
                            ActionChip(label: const Text('OpenAI'), onPressed: () => _applyAiPreset('openai')),
                            ActionChip(label: const Text('Claude'), onPressed: () => _applyAiPreset('claude')),
                            ActionChip(label: const Text('Gemini'), onPressed: () => _applyAiPreset('gemini')),
                            ActionChip(label: const Text('本地 Ollama'), onPressed: () => _applyAiPreset('ollama')),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _aiBaseCtrl,
                          decoration: const InputDecoration(labelText: 'API Base URL', isDense: true),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _aiKeyCtrl,
                          obscureText: _obscureAiKey,
                          decoration: InputDecoration(
                            labelText: 'API Key（本地 Ollama 可留空）',
                            isDense: true,
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscureAiKey ? Icons.visibility_off : Icons.visibility,
                                size: 18,
                              ),
                              onPressed: () => setState(() => _obscureAiKey = !_obscureAiKey),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _aiChatModelCtrl,
                          decoration: const InputDecoration(labelText: '对话/写作模型', isDense: true),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _aiEmbedModelCtrl,
                          decoration: const InputDecoration(
                            labelText: '向量 Embedding 模型（选填，留空则用 FTS5+拼音混合检索）',
                            isDense: true,
                          ),
                        ),
                        if (_aiStatusMsg != null) ...[
                          const SizedBox(height: 10),
                          Text(_aiStatusMsg!, style: TextStyle(color: p.markdownAccent, fontSize: 12.5)),
                        ],
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _saveAiProfile,
                          style: FilledButton.styleFrom(
                            backgroundColor: p.markdownAccent,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('保存 AI 配置'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _SectionCard(
                    palette: p,
                    title: '隐私与端到端加密保险箱',
                    icon: Icons.verified_user_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '零广告 · 纯本地 SQLite WAL + Rust 核心 · 单篇私密便签采用 Argon2id + XChaCha20-Poly1305 加密',
                          style: TextStyle(color: p.timeText, fontSize: 12.5, height: 1.5),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _configureVaultPassword,
                                icon: const Icon(Icons.key_rounded, size: 17),
                                label: const Text('设置/重置主密码'),
                              ),
                            ),
                            if (c.sessionVaultPassphrase != null) ...[
                              const SizedBox(width: 10),
                              OutlinedButton(
                                onPressed: () {
                                  c.setSessionVaultPassphrase(null);
                                  setState(() {});
                                },
                                child: const Text('立即锁定'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.palette,
    required this.title,
    required this.icon,
    required this.child,
  });

  final SmartisanPalette palette;
  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.dividerDark),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? 0.28 : 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: palette.listTitle),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  color: palette.listTitle,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SmartisanDivider(palette: palette),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
