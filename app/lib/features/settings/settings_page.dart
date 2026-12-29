import 'package:flutter/material.dart';

import '../../animations/smartisan_transitions.dart';
import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Future<void> _push(Widget page) async {
    await Navigator.of(context).push(SmartisanPaperRoute<void>(builder: (_) => page));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;

        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: '设置',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 36),
                    children: [
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          _SettingsNavRow(
                            palette: p,
                            title: '默认排版模式',
                            onTap: () => _push(_FormatModeSettingsPage(controller: c)),
                          ),
                          _SettingsNavRow(
                            palette: p,
                            title: '字体大小',
                            onTap: () => _push(_FontSizeSettingsPage(controller: c)),
                          ),
                          _SettingsNavRow(
                            palette: p,
                            title: '外观与背景色',
                            onTap: () => _push(_AppearanceSettingsPage(controller: c)),
                          ),
                          _SettingsNavRow(
                            palette: p,
                            title: '便签列表排序方式',
                            onTap: () => _push(_SortOrderSettingsPage(controller: c)),
                          ),
                          _SettingsNavRow(
                            palette: p,
                            title: '页脚展示',
                            onTap: () => _push(_FooterSettingsPage(controller: c)),
                          ),
                          _SettingsNavRow(
                            palette: p,
                            title: '私密密码锁',
                            showDivider: false,
                            onTap: () => _push(_VaultPasswordPage(controller: c)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          _SettingsNavRow(
                            palette: p,
                            title: '坚果云同步',
                            onTap: () => _push(_WebDavSyncConfigPage(controller: c)),
                          ),
                          _SettingsNavRow(
                            palette: p,
                            title: 'AI 写作接口',
                            showDivider: false,
                            onTap: () => _push(_AiConfigPage(controller: c)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FormatModeSettingsPage extends StatefulWidget {
  const _FormatModeSettingsPage({required this.controller});

  final AppController controller;

  @override
  State<_FormatModeSettingsPage> createState() => _FormatModeSettingsPageState();
}

class _FormatModeSettingsPageState extends State<_FormatModeSettingsPage> {
  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;

        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: '默认排版模式',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          for (var i = 0; i < EditorFormatMode.values.length; i++)
                            _SettingsCheckRow(
                              palette: p,
                              title: EditorFormatMode.values[i].displayName,
                              checked: c.defaultFormatMode == EditorFormatMode.values[i],
                              showDivider: i < EditorFormatMode.values.length - 1,
                              onTap: () async {
                                await c.setDefaultFormatMode(EditorFormatMode.values[i]);
                                if (mounted) setState(() {});
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FontSizeSettingsPage extends StatefulWidget {
  const _FontSizeSettingsPage({required this.controller});

  final AppController controller;

  @override
  State<_FontSizeSettingsPage> createState() => _FontSizeSettingsPageState();
}

class _FontSizeSettingsPageState extends State<_FontSizeSettingsPage> {
  static const _options = [
    ('小', 0.90),
    ('标准', 1.00),
    ('大', 1.12),
    ('超大', 1.25),
  ];

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;

        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: '字体大小',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          for (var i = 0; i < _options.length; i++)
                            _SettingsCheckRow(
                              palette: p,
                              title: _options[i].$1,
                              checked: (c.fontScale - _options[i].$2).abs() < 0.04,
                              showDivider: i < _options.length - 1,
                              onTap: () async {
                                await c.setFontScale(_options[i].$2);
                                if (mounted) setState(() {});
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SortOrderSettingsPage extends StatefulWidget {
  const _SortOrderSettingsPage({required this.controller});

  final AppController controller;

  @override
  State<_SortOrderSettingsPage> createState() => _SortOrderSettingsPageState();
}

class _SortOrderSettingsPageState extends State<_SortOrderSettingsPage> {
  static const _options = [
    ('手动排序', 'manual'),
    ('按修改时间排序', 'updated_desc'),
    ('按创建时间排序', 'created_desc'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;

        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: '便签列表排序方式',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          for (var i = 0; i < _options.length; i++)
                            _SettingsCheckRow(
                              palette: p,
                              title: _options[i].$1,
                              checked: c.sortBy == _options[i].$2,
                              showDivider: i < _options.length - 1,
                              onTap: () async {
                                await c.setSortBy(_options[i].$2);
                                if (mounted) setState(() {});
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FooterSettingsPage extends StatefulWidget {
  const _FooterSettingsPage({required this.controller});

  final AppController controller;

  @override
  State<_FooterSettingsPage> createState() => _FooterSettingsPageState();
}

class _FooterSettingsPageState extends State<_FooterSettingsPage> {
  late TextEditingController _ctrl;
  late bool _show;

  @override
  void initState() {
    super.initState();
    _show = widget.controller.showShareFooter;
    _ctrl = TextEditingController(text: widget.controller.shareFooterText);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;

        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: '页脚展示',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          _SettingsCheckRow(
                            palette: p,
                            title: '显示页脚落款',
                            checked: _show,
                            onTap: () async {
                              setState(() => _show = true);
                              await c.setShareFooter(show: true);
                            },
                          ),
                          _SettingsCheckRow(
                            palette: p,
                            title: '不显示页脚落款',
                            checked: !_show,
                            showDivider: false,
                            onTap: () async {
                              setState(() => _show = false);
                              await c.setShareFooter(show: false);
                            },
                          ),
                        ],
                      ),
                      if (_show) ...[
                        const SizedBox(height: 16),
                        _SmartisanSettingsGroup(
                          isDark: isDark,
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  TextField(
                                    controller: _ctrl,
                                    decoration: const InputDecoration(labelText: '自定义落款文字'),
                                  ),
                                  const SizedBox(height: 14),
                                  FilledButton(
                                    onPressed: () async {
                                      await c.setShareFooter(
                                        text: _ctrl.text.trim().isEmpty
                                            ? '由锤子便签发送'
                                            : _ctrl.text.trim(),
                                        show: true,
                                      );
                                      if (ctx.mounted) {
                                        ScaffoldMessenger.of(ctx).showSnackBar(
                                          const SnackBar(content: Text('已保存落款文字')),
                                        );
                                      }
                                    },
                                    style: FilledButton.styleFrom(
                                      backgroundColor: p.titleBarColor,
                                      foregroundColor: Colors.white,
                                    ),
                                    child: const Text('保存'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _VaultPasswordPage extends StatefulWidget {
  const _VaultPasswordPage({required this.controller});

  final AppController controller;

  @override
  State<_VaultPasswordPage> createState() => _VaultPasswordPageState();
}

class _VaultPasswordPageState extends State<_VaultPasswordPage> {
  final TextEditingController _c1 = TextEditingController();
  final TextEditingController _c2 = TextEditingController();
  String? _tip;

  @override
  void dispose() {
    _c1.dispose();
    _c2.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;

        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: '私密密码锁',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: _c1,
                                  obscureText: true,
                                  decoration: const InputDecoration(labelText: '设置加密主密码'),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _c2,
                                  obscureText: true,
                                  decoration: const InputDecoration(labelText: '确认主密码'),
                                ),
                                if (_tip != null) ...[
                                  const SizedBox(height: 12),
                                  Text(_tip!, style: TextStyle(color: p.listTitle, fontSize: 13)),
                                ],
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: () async {
                                    if (_c1.text.isEmpty || _c1.text != _c2.text) {
                                      setState(() => _tip = '两次输入的密码不一致');
                                      return;
                                    }
                                    await RustCore.instance.setVaultPassphrase(_c1.text);
                                    c.setSessionVaultPassphrase(_c1.text);
                                    _c1.clear();
                                    _c2.clear();
                                    if (mounted) setState(() => _tip = '私密密码锁已保存');
                                  },
                                  style: FilledButton.styleFrom(
                                    backgroundColor: p.titleBarColor,
                                    foregroundColor: Colors.white,
                                  ),
                                  child: const Text('保存密码'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AppearanceSettingsPage extends StatefulWidget {
  const _AppearanceSettingsPage({required this.controller});

  final AppController controller;

  @override
  State<_AppearanceSettingsPage> createState() => _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState extends State<_AppearanceSettingsPage> {
  static const List<PaperStyle> _lightPapers = [
    PaperStyle.light,
    PaperStyle.classic,
    PaperStyle.warm,
    PaperStyle.vintage,
  ];

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;

        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: '外观与背景色',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 6, bottom: 10),
                        child: Text(
                          '外观',
                          style: TextStyle(
                            fontSize: 14,
                            color: isDark ? p.timeText : const Color(0xFF767A82),
                          ),
                        ),
                      ),
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          for (var i = 0; i < AppThemePreference.values.length; i++)
                            _SettingsCheckRow(
                              palette: p,
                              title: AppThemePreference.values[i].displayName,
                              checked: c.themePref == AppThemePreference.values[i],
                              showDivider: i < AppThemePreference.values.length - 1,
                              onTap: () async {
                                await c.setThemePreference(AppThemePreference.values[i]);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 28),
                      Padding(
                        padding: const EdgeInsets.only(left: 6, bottom: 10),
                        child: Text(
                          '写作背景色（不同背景色设置仅在浅色外观生效）',
                          style: TextStyle(
                            fontSize: 14,
                            color: isDark ? p.timeText : const Color(0xFF767A82),
                          ),
                        ),
                      ),
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          for (var i = 0; i < _lightPapers.length; i++)
                            _SettingsCheckRow(
                              palette: p,
                              title: _lightPapers[i].displayName,
                              checked: c.lightPaperStyle == _lightPapers[i],
                              showDivider: i < _lightPapers.length - 1,
                              leadingSwatch: SmartisanPalette.resolve(
                                isDark: false,
                                paperStyle: _lightPapers[i],
                              ).paperBg,
                              onTap: () async {
                                await c.setLightPaperStyle(_lightPapers[i]);
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _WebDavSyncConfigPage extends StatefulWidget {
  const _WebDavSyncConfigPage({required this.controller});

  final AppController controller;

  @override
  State<_WebDavSyncConfigPage> createState() => _WebDavSyncConfigPageState();
}

class _WebDavSyncConfigPageState extends State<_WebDavSyncConfigPage> {
  late bool _enabled;
  late TextEditingController _urlCtrl;
  late TextEditingController _userCtrl;
  late TextEditingController _passCtrl;
  bool _busy = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    final cfg = widget.controller.syncConfig;
    _enabled = cfg.enabled;
    _urlCtrl = TextEditingController(text: cfg.serverUrl);
    _userCtrl = TextEditingController(text: cfg.username);
    _passCtrl = TextEditingController(text: cfg.password);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  SyncConfigModel _current() => SyncConfigModel(
        enabled: _enabled,
        serverUrl: _urlCtrl.text.trim(),
        username: _userCtrl.text.trim(),
        password: _passCtrl.text.trim(),
        autoSyncIntervalSecs: 60,
      );

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);

        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: p.isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: '坚果云同步',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      _SmartisanSettingsGroup(
                        isDark: p.isDark,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('启用坚果云 WebDAV 同步'),
                                  value: _enabled,
                                  onChanged: (v) => setState(() => _enabled = v),
                                ),
                                TextField(
                                  controller: _urlCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'WebDAV 地址',
                                    hintText: 'https://dav.jianguoyun.com/dav/SmartisanNotes/',
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _userCtrl,
                                  decoration: const InputDecoration(labelText: '坚果云账号'),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _passCtrl,
                                  obscureText: true,
                                  decoration: const InputDecoration(labelText: '应用专用密码'),
                                ),
                                if (_statusMsg != null) ...[
                                  const SizedBox(height: 12),
                                  Text(_statusMsg!, style: TextStyle(color: p.listTitle, fontSize: 13)),
                                ],
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: _busy
                                            ? null
                                            : () async {
                                                setState(() {
                                                  _busy = true;
                                                  _statusMsg = '正在测试连接…';
                                                });
                                                final cfg = _current();
                                                await c.saveSyncConfig(cfg);
                                                try {
                                                  final msg = await c.testSyncConnection(cfg);
                                                  if (mounted) setState(() => _statusMsg = msg);
                                                } catch (e) {
                                                  if (mounted) {
                                                    setState(() => _statusMsg = '连接失败：$e');
                                                  }
                                                } finally {
                                                  if (mounted) setState(() => _busy = false);
                                                }
                                              },
                                        child: const Text('保存并测试'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: FilledButton(
                                        onPressed: _busy
                                            ? null
                                            : () async {
                                                setState(() {
                                                  _busy = true;
                                                  _statusMsg = '正在同步…';
                                                });
                                                await c.saveSyncConfig(_current());
                                                try {
                                                  final r = await c.triggerSync(silent: false);
                                                  if (mounted && r != null) {
                                                    setState(() {
                                                      _statusMsg = r.skippedNoChange
                                                          ? '已是最新'
                                                          : '同步完成：上传 ${r.pushed} · 拉取 ${r.pulled}';
                                                    });
                                                  }
                                                } catch (e) {
                                                  if (mounted) {
                                                    setState(() => _statusMsg = '同步失败：$e');
                                                  }
                                                } finally {
                                                  if (mounted) setState(() => _busy = false);
                                                }
                                              },
                                        style: FilledButton.styleFrom(
                                          backgroundColor: p.titleBarColor,
                                          foregroundColor: Colors.white,
                                        ),
                                        child: const Text('立即同步'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AiConfigPage extends StatefulWidget {
  const _AiConfigPage({required this.controller});

  final AppController controller;

  @override
  State<_AiConfigPage> createState() => _AiConfigPageState();
}

class _AiConfigPageState extends State<_AiConfigPage> {
  late String _kind;
  late TextEditingController _nameCtrl;
  late TextEditingController _baseCtrl;
  late TextEditingController _keyCtrl;
  late TextEditingController _modelCtrl;
  String? _savedTip;

  @override
  void initState() {
    super.initState();
    final ai = widget.controller.activeAiProfile;
    _kind = ai.kind;
    _nameCtrl = TextEditingController(text: ai.name);
    _baseCtrl = TextEditingController(text: ai.baseUrl);
    _keyCtrl = TextEditingController(text: ai.apiKey);
    _modelCtrl = TextEditingController(text: ai.chatModel);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _baseCtrl.dispose();
    _keyCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  void _preset(String id) {
    setState(() {
      switch (id) {
        case 'deepseek':
          _kind = 'open_ai_compatible';
          _nameCtrl.text = 'DeepSeek';
          _baseCtrl.text = 'https://api.deepseek.com/v1';
          _modelCtrl.text = 'deepseek-chat';
          break;
        case 'openai':
          _kind = 'open_ai_compatible';
          _nameCtrl.text = 'OpenAI';
          _baseCtrl.text = 'https://api.openai.com/v1';
          _modelCtrl.text = 'gpt-4o-mini';
          break;
        case 'claude':
          _kind = 'anthropic';
          _nameCtrl.text = 'Claude';
          _baseCtrl.text = 'https://api.anthropic.com';
          _modelCtrl.text = 'claude-3-5-sonnet-latest';
          break;
        case 'gemini':
          _kind = 'gemini';
          _nameCtrl.text = 'Gemini';
          _baseCtrl.text = 'https://generativelanguage.googleapis.com';
          _modelCtrl.text = 'gemini-2.5-flash';
          break;
        case 'ollama':
          _kind = 'open_ai_compatible';
          _nameCtrl.text = '本地 Ollama';
          _baseCtrl.text = 'http://127.0.0.1:11434/v1';
          _modelCtrl.text = 'qwen2.5:7b';
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);

        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: p.isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: 'AI 写作接口',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      _SmartisanSettingsGroup(
                        isDark: p.isDark,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    ActionChip(
                                      label: const Text('DeepSeek'),
                                      onPressed: () => _preset('deepseek'),
                                    ),
                                    ActionChip(
                                      label: const Text('OpenAI'),
                                      onPressed: () => _preset('openai'),
                                    ),
                                    ActionChip(
                                      label: const Text('Claude'),
                                      onPressed: () => _preset('claude'),
                                    ),
                                    ActionChip(
                                      label: const Text('Gemini'),
                                      onPressed: () => _preset('gemini'),
                                    ),
                                    ActionChip(
                                      label: const Text('本地 Ollama'),
                                      onPressed: () => _preset('ollama'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _baseCtrl,
                                  decoration: const InputDecoration(labelText: 'Base URL'),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _keyCtrl,
                                  obscureText: true,
                                  decoration: const InputDecoration(labelText: 'API Key'),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _modelCtrl,
                                  decoration: const InputDecoration(labelText: '模型名称'),
                                ),
                                if (_savedTip != null) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    _savedTip!,
                                    style: TextStyle(color: p.markdownAccent, fontSize: 13),
                                  ),
                                ],
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: () async {
                                    final prof = AiProfileModel(
                                      id: 'default',
                                      name: _nameCtrl.text.trim().isEmpty
                                          ? '自定义'
                                          : _nameCtrl.text.trim(),
                                      kind: _kind,
                                      baseUrl: _baseCtrl.text.trim(),
                                      apiKey: _keyCtrl.text.trim(),
                                      chatModel: _modelCtrl.text.trim(),
                                      embeddingModel: '',
                                      temperature: 0.7,
                                      maxTokens: 2048,
                                    );
                                    await c.saveAiProfiles([prof], prof.id);
                                    if (mounted) setState(() => _savedTip = '已保存 AI 接口配置');
                                  },
                                  style: FilledButton.styleFrom(
                                    backgroundColor: p.titleBarColor,
                                    foregroundColor: Colors.white,
                                  ),
                                  child: const Text('保存配置'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SmartisanSettingsBackdrop extends StatelessWidget {
  const _SmartisanSettingsBackdrop({
    required this.isDark,
    required this.fallbackColor,
    required this.child,
  });

  final bool isDark;
  final Color fallbackColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (isDark) {
      return ColoredBox(color: fallbackColor, child: child);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fallbackColor,
        image: DecorationImage(
          image: AssetImage(SmartisanAssets.path('settings_bg', isDark: false)),
          repeat: ImageRepeat.repeat,
          filterQuality: FilterQuality.low,
        ),
      ),
      child: child,
    );
  }
}

class _SmartisanSettingsGroup extends StatelessWidget {
  const _SmartisanSettingsGroup({
    required this.isDark,
    required this.children,
  });

  final bool isDark;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final count = children.length;
    if (count == 0) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              image: SmartisanAssets.ninePatchDecoration(
                count == 1
                    ? 'group_single'
                    : (i == 0
                        ? 'group_top'
                        : (i == count - 1 ? 'group_bottom' : 'group_mid')),
                isDark: isDark,
                scale: 3.0,
              ),
            ),
            child: children[i],
          ),
      ],
    );
  }
}

class _SettingsNavRow extends StatelessWidget {
  const _SettingsNavRow({
    required this.palette,
    required this.title,
    required this.onTap,
    this.showDivider = true,
  });

  final SmartisanPalette palette;
  final String title;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 54,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        color: palette.isDark ? const Color(0xFFDCDCDC) : const Color(0xFF333333),
                      ),
                    ),
                  ),
                  Image(
                    image: SmartisanAssets.imageProvider(
                      'setting_item_arrow',
                      isDark: false,
                      scale: 3.0,
                    ),
                    width: 28,
                    height: 36,
                    color: palette.isDark ? const Color(0xFF7A7A7A) : null,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showDivider)
          Container(
            height: 0.6,
            margin: const EdgeInsets.only(left: 16),
            color: palette.isDark ? const Color(0xFF2D2B2D) : const Color(0xFFEAEAEA),
          ),
      ],
    );
  }
}

class _SettingsCheckRow extends StatelessWidget {
  const _SettingsCheckRow({
    required this.palette,
    required this.title,
    required this.checked,
    required this.onTap,
    this.leadingSwatch,
    this.showDivider = true,
  });

  final SmartisanPalette palette;
  final String title;
  final bool checked;
  final VoidCallback onTap;
  final Color? leadingSwatch;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 54,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  if (leadingSwatch != null) ...[
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: leadingSwatch,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: const Color(0x335C3C2A)),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        color: palette.isDark ? const Color(0xFFDCDCDC) : const Color(0xFF333333),
                      ),
                    ),
                  ),
                  if (checked)
                    Image(
                      image: SmartisanAssets.imageProvider(
                        'folder_selected',
                        isDark: false,
                        scale: 3.0,
                      ),
                      width: 26,
                      height: 26,
                    ),
                ],
              ),
            ),
          ),
        ),
        if (showDivider)
          Container(
            height: 0.6,
            margin: const EdgeInsets.only(left: 16),
            color: palette.isDark ? const Color(0xFF2D2B2D) : const Color(0xFFEAEAEA),
          ),
      ],
    );
  }
}
