import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../animations/smartisan_transitions.dart';
import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/smartisan_pin_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    this.openAiConfigDirectly = false,
  });

  final AppController controller;
  final bool openAiConfigDirectly;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  void initState() {
    super.initState();
    if (widget.openAiConfigDirectly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _push(_AiConfigPage(controller: widget.controller));
      });
    }
  }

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
                            title: '外观与背景',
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
    ('修改时间-倒序排序', 'updated_desc'),
    ('修改时间-正序排序', 'updated_asc'),
    ('创建时间-倒序排序', 'created_desc'),
    ('创建时间-正序排序', 'created_asc'),
    ('手动拖拽排序', 'manual'),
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

  @override
  void initState() {
    super.initState();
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
        final activeStyle = c.showShareFooter ? c.shareFooterStyle : 'none';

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
                      Padding(
                        padding: const EdgeInsets.only(left: 6, bottom: 10),
                        child: Text(
                          '以图片形式分享时的底部落款',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? p.timeText : const Color(0xFF767A82),
                          ),
                        ),
                      ),
                      _FooterPreviewCard(
                        isDark: isDark,
                        senderAssetKey: 'footer_sender_smartisan',
                        selected: activeStyle == 'smartisan',
                        onTap: () => c.setShareFooter(show: true, style: 'smartisan'),
                      ),
                      const SizedBox(height: 12),
                      _FooterPreviewCard(
                        isDark: isDark,
                        senderAssetKey: 'footer_sender_some',
                        selected: activeStyle == 'some',
                        onTap: () => c.setShareFooter(show: true, style: 'some'),
                      ),
                      const SizedBox(height: 16),
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          _SettingsCheckRow(
                            palette: p,
                            title: '不显示页脚',
                            checked: activeStyle == 'none',
                            onTap: () => c.setShareFooter(show: false, style: 'none'),
                          ),
                          _SettingsCheckRow(
                            palette: p,
                            title: '自定义页脚落款',
                            checked: activeStyle == 'custom',
                            showDivider: false,
                            onTap: () => c.setShareFooter(show: true, style: 'custom'),
                          ),
                        ],
                      ),
                      if (activeStyle == 'custom') ...[
                        const SizedBox(height: 14),
                        _SmartisanSettingsGroup(
                          isDark: isDark,
                          children: [
                            _SettingsInputRow(
                              palette: p,
                              label: '落款文字',
                              controller: _ctrl,
                              hintText: '由锤子便签发送',
                              showDivider: false,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SmartisanLongButton(
                          label: '保存自定义落款',
                          isDark: isDark,
                          onTap: () async {
                            final text = _ctrl.text.trim().isEmpty
                                ? '由锤子便签发送'
                                : _ctrl.text.trim();
                            await c.setShareFooter(text: text, show: true, style: 'custom');
                            if (ctx.mounted) showSmartisanToast(ctx, '已保存落款文字');
                          },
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

class _FooterPreviewCard extends StatelessWidget {
  const _FooterPreviewCard({
    required this.isDark,
    required this.senderAssetKey,
    required this.selected,
    required this.onTap,
  });

  final bool isDark;
  final String senderAssetKey;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        height: 110,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1F1E20) : const Color(0xFFFCFBF6),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? const Color(0xFF4D80E8)
                : (isDark ? const Color(0xFF333133) : const Color(0xFFDFD9CE)),
            width: selected ? 1.4 : 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 42),
                child: CustomPaint(
                  painter: _MiniNotchedFramePainter(
                    color: isDark ? const Color(0xFF3E3B3E) : const Color(0xFFDCD3C4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          height: 4,
                          width: 110,
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF3A373A) : const Color(0xFFE7E0D3),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Container(
                          height: 4,
                          width: 170,
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF323032) : const Color(0xFFEEE8DC),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 22,
              bottom: 14,
              child: Image(
                image: SmartisanAssets.imageProvider(senderAssetKey, isDark: false, scale: 3.0),
                height: 17,
                fit: BoxFit.contain,
                color: isDark ? const Color(0xFFA09A92) : null,
              ),
            ),
            if (selected)
              Positioned(
                right: 12,
                bottom: 10,
                child: Image(
                  image: SmartisanAssets.imageProvider('footer_switch', isDark: false, scale: 3.0),
                  width: 24,
                  height: 24,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MiniNotchedFramePainter extends CustomPainter {
  const _MiniNotchedFramePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;
    const n = 3.5;
    final outer = Rect.fromLTWH(n, n, size.width - n * 2, size.height - n * 2);
    canvas.drawRect(outer, paint);
    canvas.drawRect(outer.deflate(2.5), paint);
    canvas.drawRect(const Rect.fromLTWH(0, 0, n, n), paint);
    canvas.drawRect(Rect.fromLTWH(size.width - n, 0, n, n), paint);
    canvas.drawRect(Rect.fromLTWH(0, size.height - n, n, n), paint);
    canvas.drawRect(Rect.fromLTWH(size.width - n, size.height - n, n, n), paint);
  }

  @override
  bool shouldRepaint(covariant _MiniNotchedFramePainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

class _VaultPasswordPage extends StatefulWidget {
  const _VaultPasswordPage({required this.controller});

  final AppController controller;

  @override
  State<_VaultPasswordPage> createState() => _VaultPasswordPageState();
}

class _VaultPasswordPageState extends State<_VaultPasswordPage> {
  bool _hasPassword = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    final configured = await RustCore.instance.hasVaultPassphrase();
    if (!mounted) return;
    setState(() {
      _hasPassword = configured;
      _loading = false;
    });
  }

  Future<void> _setupPassword() async {
    final pin = await Navigator.of(context).push<String>(
      SmartisanPaperRoute<String>(
        builder: (_) => SmartisanPinPage(
          controller: widget.controller,
          mode: SmartisanPinMode.setup,
          title: '开启私密密码',
        ),
      ),
    );
    if (pin == null || pin.isEmpty || !mounted) return;
    await RustCore.instance.setVaultPassphrase(pin);
    widget.controller.setSessionVaultPassphrase(pin);
    if (!mounted) return;
    setState(() => _hasPassword = true);
    showSmartisanToast(context, '私密密码已开启');
  }

  Future<void> _changePassword() async {
    final pin = await Navigator.of(context).push<String>(
      SmartisanPaperRoute<String>(
        builder: (_) => SmartisanPinPage(
          controller: widget.controller,
          mode: SmartisanPinMode.change,
          title: '修改私密密码',
          onVerify: (candidate) => RustCore.instance.verifyVaultPassphrase(candidate),
        ),
      ),
    );
    if (pin == null || pin.isEmpty || !mounted) return;
    await RustCore.instance.setVaultPassphrase(pin);
    widget.controller.setSessionVaultPassphrase(pin);
    if (!mounted) return;
    showSmartisanToast(context, '私密密码已修改');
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
                  child: _loading
                      ? const SizedBox.shrink()
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                          children: [
                            _SmartisanSettingsGroup(
                              isDark: isDark,
                              children: [
                                if (!_hasPassword)
                                  _SettingsNavRow(
                                    palette: p,
                                    title: '开启私密密码',
                                    showDivider: false,
                                    onTap: _setupPassword,
                                  )
                                else
                                  _SettingsNavRow(
                                    palette: p,
                                    title: '修改私密密码',
                                    showDivider: false,
                                    onTap: _changePassword,
                                  ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 12, 10, 0),
                              child: Text(
                                _hasPassword
                                    ? '私密密码已启用。可在任意便签右上角菜单中选择「私密加密此便签」以 Argon2id + ChaCha20-Poly1305 端到端加密保护。'
                                    : '开启 4 位数字密码后，可对重要便签进行本地端到端加密保护，支持系统生物识别快速解锁。',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.55,
                                  color: isDark ? p.timeText : const Color(0xFF888C94),
                                ),
                              ),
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
                  title: '外观与背景',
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
                            fontWeight: FontWeight.w600,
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
                      const SizedBox(height: 30),
                      Padding(
                        padding: const EdgeInsets.only(left: 6, bottom: 10),
                        child: Text(
                          '写作背景色（不同背景色设置仅在浅色外观生效）',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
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
                  title: '坚果云同步',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          SizedBox(
                            height: 54,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '启用坚果云 WebDAV 同步',
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        color: isDark
                                            ? const Color(0xFFDCDCDC)
                                            : const Color(0xFF333333),
                                      ),
                                    ),
                                  ),
                                  SmartisanSwitch(
                                    value: _enabled,
                                    isDark: isDark,
                                    onChanged: (v) async {
                                      setState(() => _enabled = v);
                                      await c.saveSyncConfig(_current());
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          _SettingsInputRow(
                            palette: p,
                            label: '服务器',
                            controller: _urlCtrl,
                            hintText: 'https://dav.jianguoyun.com/dav/SmartisanNotes/',
                          ),
                          _SettingsInputRow(
                            palette: p,
                            label: '账号',
                            controller: _userCtrl,
                            hintText: '输入坚果云注册邮箱',
                          ),
                          _SettingsInputRow(
                            palette: p,
                            label: '密码',
                            controller: _passCtrl,
                            obscureText: true,
                            hintText: '输入坚果云应用专用密码',
                            showDivider: false,
                          ),
                        ],
                      ),
                      if (_statusMsg != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                          child: Text(
                            _statusMsg!,
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark ? const Color(0xFFA8A8A8) : const Color(0xFF666666),
                            ),
                          ),
                        ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: SmartisanLongButton(
                              label: '保存并测试',
                              isDark: isDark,
                              primary: false,
                              enabled: !_busy,
                              onTap: () async {
                                setState(() {
                                  _busy = true;
                                  _statusMsg = '正在测试 WebDAV 连接…';
                                });
                                final cfg = _current();
                                await c.saveSyncConfig(cfg);
                                try {
                                  final msg = await c.testSyncConnection(cfg);
                                  if (mounted) setState(() => _statusMsg = msg);
                                  if (ctx.mounted) showSmartisanToast(ctx, '连接成功');
                                } catch (e) {
                                  if (mounted) setState(() => _statusMsg = '连接失败：$e');
                                } finally {
                                  if (mounted) setState(() => _busy = false);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SmartisanLongButton(
                              label: '立即同步',
                              isDark: isDark,
                              primary: true,
                              enabled: !_busy,
                              onTap: () async {
                                setState(() {
                                  _busy = true;
                                  _statusMsg = '正在与坚果云同步…';
                                });
                                await c.saveSyncConfig(_current());
                                try {
                                  final r = await c.triggerSync(silent: false);
                                  if (mounted && r != null) {
                                    final msg = r.skippedNoChange
                                        ? '已是最新'
                                        : '同步完成：上传 ${r.pushed} · 拉取 ${r.pulled}';
                                    setState(() => _statusMsg = msg);
                                    if (ctx.mounted) showSmartisanToast(ctx, msg);
                                  }
                                } catch (e) {
                                  if (mounted) setState(() => _statusMsg = '同步失败：$e');
                                } finally {
                                  if (mounted) setState(() => _busy = false);
                                }
                              },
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
  static const _presets = [
    ('deepseek', 'DeepSeek'),
    ('openai', 'OpenAI'),
    ('claude', 'Claude'),
    ('gemini', 'Gemini'),
    ('ollama', '本地 Ollama'),
  ];

  late String _kind;
  late String _selectedPreset;
  late TextEditingController _nameCtrl;
  late TextEditingController _baseCtrl;
  late TextEditingController _keyCtrl;
  late TextEditingController _modelCtrl;

  @override
  void initState() {
    super.initState();
    final ai = widget.controller.activeAiProfile;
    _kind = ai.kind;
    _selectedPreset = _detectPreset(ai.baseUrl, ai.kind);
    _nameCtrl = TextEditingController(text: ai.name);
    _baseCtrl = TextEditingController(text: ai.baseUrl);
    _keyCtrl = TextEditingController(text: ai.apiKey);
    _modelCtrl = TextEditingController(text: ai.chatModel);
  }

  String _detectPreset(String url, String kind) {
    if (url.contains('deepseek')) return 'deepseek';
    if (url.contains('openai')) return 'openai';
    if (kind == 'anthropic' || url.contains('anthropic')) return 'claude';
    if (kind == 'gemini' || url.contains('googleapis')) return 'gemini';
    if (url.contains('127.0.0.1') || url.contains('localhost')) return 'ollama';
    return 'deepseek';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _baseCtrl.dispose();
    _keyCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedPreset = id;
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
                  title: 'AI 写作接口',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 6, bottom: 10),
                        child: Text(
                          '服务商预设',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? p.timeText : const Color(0xFF767A82),
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final item in _presets)
                            _SmartisanOptionPill(
                              label: item.$2,
                              selected: _selectedPreset == item.$1,
                              isDark: isDark,
                              onTap: () => _applyPreset(item.$1),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          _SettingsInputRow(
                            palette: p,
                            label: 'Base URL',
                            controller: _baseCtrl,
                            hintText: 'https://api.deepseek.com/v1',
                          ),
                          _SettingsInputRow(
                            palette: p,
                            label: 'API Key',
                            controller: _keyCtrl,
                            obscureText: true,
                            hintText: '填入您的专属 API Key',
                          ),
                          _SettingsInputRow(
                            palette: p,
                            label: '模型',
                            controller: _modelCtrl,
                            hintText: 'deepseek-chat',
                            showDivider: false,
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      SmartisanLongButton(
                        label: '保存配置',
                        isDark: isDark,
                        onTap: () async {
                          final prof = AiProfileModel(
                            id: 'default',
                            name: _nameCtrl.text.trim().isEmpty ? '自定义' : _nameCtrl.text.trim(),
                            kind: _kind,
                            baseUrl: _baseCtrl.text.trim(),
                            apiKey: _keyCtrl.text.trim(),
                            chatModel: _modelCtrl.text.trim(),
                            embeddingModel: '',
                            temperature: 0.7,
                            maxTokens: 2048,
                          );
                          await c.saveAiProfiles([prof], prof.id);
                          if (ctx.mounted) showSmartisanToast(ctx, '已保存 AI 接口配置');
                        },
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

class _SmartisanOptionPill extends StatelessWidget {
  const _SmartisanOptionPill({
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? const Color(0xFF4E7FE8)
        : (isDark ? const Color(0xFF222022) : Colors.white);
    final fg = selected
        ? Colors.white
        : (isDark ? const Color(0xFFCFCFCF) : const Color(0xFF454A5C));
    final border = selected
        ? const Color(0xFF3E6ED2)
        : (isDark ? const Color(0xFF343234) : const Color(0xFFDADADA));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: border, width: 0.7),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 13, color: fg, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }
}

class _SettingsInputRow extends StatelessWidget {
  const _SettingsInputRow({
    required this.palette,
    required this.label,
    required this.controller,
    required this.hintText,
    this.obscureText = false,
    this.showDivider = true,
  });

  final SmartisanPalette palette;
  final String label;
  final TextEditingController controller;
  final String hintText;
  final bool obscureText;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final isDark = palette.isDark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 52,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                SizedBox(
                  width: 78,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      color: isDark ? const Color(0xFFDCDCDC) : const Color(0xFF333333),
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: controller,
                    obscureText: obscureText,
                    style: TextStyle(
                      fontSize: 14.5,
                      color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF333333),
                    ),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      hintText: hintText,
                      hintStyle: TextStyle(
                        fontSize: 14,
                        color: isDark ? const Color(0xFF646464) : const Color(0xFFB4B4B4),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Container(
            height: 0.6,
            margin: const EdgeInsets.only(left: 16),
            color: isDark ? const Color(0xFF2D2B2D) : const Color(0xFFEAEAEA),
          ),
      ],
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
