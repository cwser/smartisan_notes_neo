import '../../widgets/smartisan_resize.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../animations/smartisan_transitions.dart';
import '../../bridge/rust_bridge.dart';
import '../../models/models.dart';
import '../../l10n/strings.dart';
import '../../state/app_controller.dart';
import '../../theme/smartisan_assets.dart';
import '../../theme/smartisan_theme.dart';
import '../../widgets/smartisan_app_bar.dart';
import '../../widgets/smartisan_dialogs.dart';
import '../../widgets/smartisan_pin_page.dart';
import '../ai_assistant/model_picker.dart';
import '../ai_assistant/context_settings.dart';
import '../../widgets/settings_controls.dart';
import '../share_studio/share_sender.dart';
import '../transfer/backup_snapshots_page.dart';
import '../transfer/transfer_page.dart';
import '../workspace/command_palette.dart';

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

  static const _languages = {'system': '跟随系统', 'zh': '简体中文', 'en': 'English'};

  Future<void> _chooseOrientation(bool dark) async {
    final c = widget.controller;
    final choice = await showSmartisanActionSheet<ScreenOrientation>(
      context: context,
      isDark: dark,
      title: '屏幕方向',
      actions: [
        for (final mode in ScreenOrientation.values)
          SmartisanSheetAction(
            label: mode.label,
            value: mode,
            checked: mode == c.screenOrientation,
          ),
      ],
    );
    if (!mounted || choice == null || choice == c.screenOrientation) return;
    try {
      await c.setScreenOrientation(choice);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) showSmartisanToast(context, '无法更改屏幕方向，请重试');
    }
  }

  Future<void> _chooseLanguage(bool dark) async {
    final c = widget.controller;
    final code = await showSmartisanActionSheet<String>(
      context: context,
      isDark: dark,
      title: '语言',
      actions: [
        for (final entry in _languages.entries)
          SmartisanSheetAction(
            label: entry.value,
            value: entry.key,
            checked: (c.locale?.languageCode ?? 'system') == entry.key,
          ),
      ],
    );
    if (code != null && mounted) await c.setLanguage(code);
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
                      SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          SettingsNavRow(
                            palette: p,
                            title: '默认排版模式',
                            status: c.defaultFormatMode.displayName,
                            onTap: () => _push(_FormatModeSettingsPage(controller: c)),
                          ),
                          SettingsNavRow(
                            palette: p,
                            title: '文字大小',
                            status: '${(c.fontScale * 100).round()}%',
                            onTap: () => _push(_FontSizeSettingsPage(controller: c)),
                          ),
                          SettingsNavRow(
                            palette: p,
                            title: '外观与背景',
                            status: c.themePref.displayName,
                            onTap: () => _push(_AppearanceSettingsPage(controller: c)),
                          ),
                          SettingsNavRow(
                            palette: p,
                            title: '语言',
                            status: _languages[c.locale?.languageCode ?? 'system'],
                            onTap: () => _chooseLanguage(isDark),
                          ),
                          SettingsNavRow(
                            palette: p,
                            title: '便签列表排序方式',
                            onTap: () => _push(_SortOrderSettingsPage(controller: c)),
                          ),
                          SettingsNavRow(
                            palette: p,
                            title: '便签分享时的页脚显示',
                            onTap: () => _push(_FooterSettingsPage(controller: c)),
                          ),
                          SettingsNavRow(
                            palette: p,
                            title: '应用加密',
                            showDivider: false,
                            onTap: () => _push(_AppEncryptionSettingsPage(controller: c)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          SettingsNavRow(
                            palette: p,
                            title: 'WebDAV 同步',
                            statusColor: c.syncConfig.enabled
                                ? p.activeSyncColor
                                : p.inactiveSyncColor,
                            status: c.syncConfig.enabled
                                ? _DavService.fromConfig(c.syncConfig).label
                                : '仅本机',
                            onTap: () => _push(_WebDavSyncConfigPage(controller: c)),
                          ),
                          SettingsNavRow(
                            palette: p,
                            title: ctx.english ? 'Import & export' : '导入与导出',
                            onTap: () => _push(TransferPage(controller: c)),
                          ),
                          SettingsNavRow(
                            palette: p,
                            title: '本机快照备份',
                            status: c.autoBackupEnabled ? '自动' : '手动',
                            onTap: () => _push(BackupSnapshotsPage(controller: c)),
                          ),
                          SettingsNavRow(
                            palette: p,
                            title: 'AI 写作接口配置',
                            status: c.hasAiConfigured ? '已配置' : '未配置',
                            showDivider: true,
                            onTap: () => _push(AiConfigPage(controller: c)),
                          ),
                          if (ScreenOrientation.available)
                            SettingsNavRow(
                              palette: p,
                              title: '屏幕方向',
                              status: c.screenOrientation == ScreenOrientation.system
                                  ? '自动'
                                  : c.screenOrientation.label,
                              showDivider: false,
                              onTap: () => _chooseOrientation(isDark),
                            )
                          else
                            SettingsNavRow(
                              palette: p,
                              title: '快捷键一览',
                              showDivider: false,
                              onTap: () => showShortcutsGuideSheet(ctx, p),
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
                      SmartisanSettingsGroup(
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
  static const _options = [('默认', 1.00), ('大', 1.18)];

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;
        final isLarge = c.fontScale >= 1.09;

        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: '文字大小',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          _SettingsCheckRow(
                            palette: p,
                            title: _options[0].$1,
                            checked: !isLarge,
                            showDivider: true,
                            onTap: () async {
                              await c.setFontScale(_options[0].$2);
                              if (mounted) setState(() {});
                            },
                          ),
                          _SettingsCheckRow(
                            palette: p,
                            title: _options[1].$1,
                            checked: isLarge,
                            showDivider: false,
                            onTap: () async {
                              await c.setFontScale(_options[1].$2);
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
                      SmartisanSettingsGroup(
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
  bool _saving = false;

  Future<void> _select({String? style, bool show = true, String? text}) async {
    if (_saving) return;
    _saving = true;
    try {
      await widget.controller.setShareFooter(text: text, show: show, style: style);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '页脚保存失败，请重试');
    } finally {
      _saving = false;
    }
  }

  Future<void> _edit() async {
    final c = widget.controller;
    final p = c.paletteFor(context);
    final text = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 620),
      backgroundColor: p.settingsCardBg,
      builder: (ctx) => _FooterEditor(initial: c.shareFooterText, palette: p),
    );
    if (text == null || !mounted) return;
    if (text.isEmpty) {
      await _select(text: '', show: c.showShareFooter);
    } else {
      await _select(text: text, style: 'custom');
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
                  title: '便签分享时的页脚显示',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _FooterPreviewCard(
                            isDark: isDark,
                            isTop: true,
                            some: false,
                            selected: activeStyle == 'smartisan',
                            onTap: () => _select(style: 'smartisan'),
                          ),
                          _FooterPreviewCard(
                            isDark: isDark,
                            isTop: false,
                            some: true,
                            selected: activeStyle == 'some',
                            onTap: () => _select(style: 'some'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          InkWell(
                            onTap: c.shareFooterText.isEmpty || activeStyle == 'custom'
                                ? _edit
                                : () => _select(style: 'custom'),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(18, 10, 8, 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: SmartisanResize(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            context.tr('自定义页脚'),
                                            style: TextStyle(
                                              fontSize: SmartisanMetrics.settingItemTextSize,
                                              color: isDark ? p.listTitle : const Color(0xCC000000),
                                            ),
                                          ),
                                          if (c.shareFooterText.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              c.shareFooterText,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: isDark
                                                    ? const Color(0xFFAAABA9)
                                                    : const Color(0xFF766859),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                  AnimatedOpacity(
                                    opacity: activeStyle == 'custom' ? 1 : 0,
                                    duration: const Duration(milliseconds: 150),
                                    child: Image(
                                      image: SmartisanAssets.imageProvider(
                                        'folder_selected',
                                        isDark: false,
                                        scale: 3,
                                      ),
                                      width: 26,
                                      height: 26,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: context.tr('编辑页脚'),
                                    icon: Icon(Icons.edit_outlined, size: 20, color: p.actionBlue),
                                    onPressed: _edit,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Divider(height: 1, indent: 16, color: p.dividerDark),
                          _SettingsCheckRow(
                            palette: p,
                            title: '不显示页脚',
                            checked: activeStyle == 'none',
                            showDivider: false,
                            onTap: () => _select(show: false),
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

class _FooterPreviewCard extends StatelessWidget {
  const _FooterPreviewCard({
    required this.isDark,
    required this.isTop,
    required this.some,
    required this.selected,
    required this.onTap,
  });

  final bool isDark;
  final bool isTop;
  final bool some;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final outerHeight = isTop ? 134.0 : 124.0;
    final outerKey = isTop ? 'footer_item_bg_top' : 'footer_item_bg_bottom';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        width: double.infinity,
        height: outerHeight,
        decoration: isDark
            ? BoxDecoration(
                color: const Color(0xFF1F1D1F),
                borderRadius: isTop
                    ? const BorderRadius.vertical(top: Radius.circular(10))
                    : const BorderRadius.vertical(bottom: Radius.circular(10)),
                border: Border.all(color: const Color(0xFF302E30), width: 0.7),
              )
            : BoxDecoration(
                image: SmartisanAssets.ninePatchDecoration(outerKey, isDark: false, scale: 3.0),
              ),
        padding: EdgeInsets.fromLTRB(14, isTop ? 16 : 12, 14, 12),
        child: Stack(
          children: [
            Positioned.fill(
              child: Container(
                height: 98,
                decoration: isDark
                    ? BoxDecoration(
                        color: const Color(0xFF262426),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFF3A373A), width: 0.8),
                      )
                    : BoxDecoration(
                        image: SmartisanAssets.ninePatchDecoration(
                          'footer_smartisan',
                          isDark: false,
                          scale: 3.0,
                        ),
                      ),
                alignment: Alignment.bottomLeft,
                padding: const EdgeInsets.fromLTRB(26, 0, 26, 17),
                child: ShareSender(some: some, isDark: isDark),
              ),
            ),
            if (selected)
              Positioned(
                right: 14,
                bottom: 12,
                child: Image(
                  image: SmartisanAssets.imageProvider('footer_switch', isDark: false, scale: 3.0),
                  width: 22,
                  height: 22,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FooterEditor extends StatefulWidget {
  const _FooterEditor({required this.initial, required this.palette});
  final String initial;
  final SmartisanPalette palette;
  @override
  State<_FooterEditor> createState() => _FooterEditorState();
}

class _FooterEditorState extends State<_FooterEditor> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _canSave =>
      widget.initial.isNotEmpty || AppController.normalizeFooter(_text.text).isNotEmpty;

  void _submit() {
    if (_canSave) Navigator.pop(context, AppController.normalizeFooter(_text.text));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final ink = p.isDark ? p.listTitle : const Color(0xCC000000);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.tr('取消'), style: TextStyle(color: ink)),
                  ),
                  Expanded(
                    child: Text(
                      context.tr('自定义页脚'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: 16),
                    ),
                  ),
                  ValueListenableBuilder(
                    valueListenable: _text,
                    builder: (ctx, _, _) => TextButton(
                      onPressed: _canSave ? _submit : null,
                      style: TextButton.styleFrom(foregroundColor: p.actionBlue),
                      child: Text(ctx.tr('保存')),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _text,
                autofocus: true,
                maxLength: AppController.maxShareFooterLength,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
                onSubmitted: (_) => _submit(),
                style: TextStyle(color: ink, fontSize: 16),
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: context.tr('输入页脚文字'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppEncryptionSettingsPage extends StatefulWidget {
  const _AppEncryptionSettingsPage({required this.controller});

  final AppController controller;

  @override
  State<_AppEncryptionSettingsPage> createState() => _AppEncryptionSettingsPageState();
}

class _AppEncryptionSettingsPageState extends State<_AppEncryptionSettingsPage> {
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

  Future<void> _toggleAppLock(bool nextValue) async {
    final c = widget.controller;
    if (nextValue) {
      if (!_hasPassword) {
        final pin = await Navigator.of(context).push<String>(
          SmartisanPaperRoute<String>(
            builder: (_) =>
                SmartisanPinPage(controller: c, mode: SmartisanPinMode.setup, title: '设置密码'),
          ),
        );
        if (pin == null || pin.isEmpty || !mounted) return;
        await RustCore.instance.setVaultPassphrase(pin);
        c.setSessionVaultPassphrase(pin);
        await c.setAppLockEnabled(true);
        if (!mounted) return;
        setState(() => _hasPassword = true);
        showSmartisanToast(context, '应用启动密码已开启');
      } else {
        await c.setAppLockEnabled(true);
        if (mounted) {
          setState(() {});
          showSmartisanToast(context, '应用启动密码已开启');
        }
      }
    } else {
      final verified = await Navigator.of(context).push<String>(
        SmartisanPaperRoute<String>(
          builder: (_) => SmartisanPinPage(
            controller: c,
            mode: SmartisanPinMode.verify,
            title: '输入密码',
            onVerify: (candidate) => RustCore.instance.verifyVaultPassphrase(candidate),
          ),
        ),
      );
      if (verified == null || verified.isEmpty || !mounted) return;
      await c.setAppLockEnabled(false);
      if (mounted) {
        setState(() {});
        showSmartisanToast(context, '已关闭应用启动密码');
      }
    }
  }

  Future<void> _setupVaultOnly() async {
    final c = widget.controller;
    final pin = await Navigator.of(context).push<String>(
      SmartisanPaperRoute<String>(
        builder: (_) => SmartisanPinPage(controller: c, mode: SmartisanPinMode.setup, title: '设置密码'),
      ),
    );
    if (pin == null || pin.isEmpty || !mounted) return;
    await RustCore.instance.setVaultPassphrase(pin);
    c.setSessionVaultPassphrase(pin);
    if (!mounted) return;
    setState(() => _hasPassword = true);
    showSmartisanToast(context, '密码已设置');
  }

  Future<void> _changePassword() async {
    final c = widget.controller;
    final pin = await Navigator.of(context).push<String>(
      SmartisanPaperRoute<String>(
        builder: (_) => SmartisanPinPage(
          controller: c,
          mode: SmartisanPinMode.change,
          title: '更改密码',
          onVerify: (candidate) => RustCore.instance.verifyVaultPassphrase(candidate),
          onChangeComplete: (oldPin, newPin) => c.changeMasterPassphrase(oldPin, newPin),
        ),
      ),
    );
    if (pin == null || pin.isEmpty || !mounted) return;
    showSmartisanToast(context, '密码已更改，私密便签已重新加密');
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
                  title: '应用加密',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: _loading
                      ? const SizedBox.shrink()
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                          children: [
                            SmartisanSettingsGroup(
                              isDark: isDark,
                              children: [
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      height: 60,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(18, 0, 14, 0),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                context.tr('启用密码'),
                                                style: TextStyle(
                                                  fontSize: SmartisanMetrics.settingItemTextSize,
                                                  color: isDark
                                                      ? const Color(0xFFDCDCDC)
                                                      : const Color(0xFF333333),
                                                ),
                                              ),
                                            ),
                                            SmartisanSwitch(
                                              key: const ValueKey('app_lock_switch'),
                                              value: c.appLockEnabled,
                                              isDark: isDark,
                                              onChanged: _toggleAppLock,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Container(
                                      height: 0.6,
                                      margin: const EdgeInsets.only(left: 18),
                                      color: isDark ? const Color(0xFF2D2B2D) : const Color(0xFFEAEAEA),
                                    ),
                                  ],
                                ),
                                if (_hasPassword)
                                  SettingsNavRow(
                                    palette: p,
                                    title: '更改密码',
                                    showDivider: false,
                                    onTap: _changePassword,
                                  )
                                else
                                  SettingsNavRow(
                                    palette: p,
                                    title: '仅设置单篇私密密码',
                                    showDivider: false,
                                    onTap: _setupVaultOnly,
                                  ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                              child: Text(
                                context.english
                                    ? 'When enabled, a passcode is required at launch and on return. You can also encrypt individual notes through the More menu.'
                                    : '开启「启用密码」后，每次启动或返回锤子便签时均需验证密码。\n无论是否开启应用锁，您都可以通过编辑页的更多操作加密单篇便签。',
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
                          context.tr('外观'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: isDark ? p.timeText : const Color(0xFF767A82),
                          ),
                        ),
                      ),
                      SmartisanSettingsGroup(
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
                          context.tr('写作背景色（不同背景色设置仅在浅色外观生效）'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: isDark ? p.timeText : const Color(0xFF767A82),
                          ),
                        ),
                      ),
                      SmartisanSettingsGroup(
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

enum _DavService {
  nutstore('坚果云', '在坚果云网页的「账户信息 → 安全选项 → 第三方应用管理」生成应用密码，用户名填注册邮箱。'),
  nas(
    'NAS',
    '在 NAS 开启 WebDAV 和 HTTPS，并授权读写共享文件夹。群晖示例 https://nas.example.com:5006/共享文件夹/SmartisanNotes/',
  ),
  custom(
    '其他 WebDAV',
    '请填写有读写权限的专用 HTTPS 目录。Nextcloud 示例 https://域名/remote.php/dav/files/用户名/SmartisanNotes/',
  );

  const _DavService(this.label, this.help);
  final String label;
  final String help;

  static _DavService fromConfig(SyncConfigModel config) {
    if (Uri.tryParse(config.serverUrl)?.host == 'dav.jianguoyun.com') return nutstore;
    return config.nas ? nas : custom;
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
  late bool _automatic;
  late _DavService _service;
  late TextEditingController _urlCtrl;
  late TextEditingController _userCtrl;
  late TextEditingController _passCtrl;
  bool _busy = false;
  String? _statusMsg;
  late (String, String) _identity;

  @override
  void initState() {
    super.initState();
    final cfg = widget.controller.syncConfig;
    _enabled = cfg.enabled;
    _automatic = cfg.automatic;
    _service = _DavService.fromConfig(cfg);
    _urlCtrl = TextEditingController(text: cfg.serverUrl);
    _userCtrl = TextEditingController(text: cfg.username);
    _passCtrl = TextEditingController(text: cfg.password);
    _identity = (cfg.serverUrl.trim(), cfg.username.trim());
    _urlCtrl.addListener(_identityChanged);
    _userCtrl.addListener(_identityChanged);
  }

  void _identityChanged() {
    final identity = (_urlCtrl.text.trim(), _userCtrl.text.trim());
    if (identity == _identity) return;
    _identity = identity;
    if (Uri.tryParse(identity.$1)?.host == 'dav.jianguoyun.com') {
      _service = _DavService.nutstore;
    } else if (_service == _DavService.nutstore) {
      _service = _DavService.custom;
    }
    _passCtrl.clear();
    setState(() => _statusMsg = '服务器或用户名已更改，请重新输入应用专用密码。');
  }

  Future<void> _pickService(bool isDark) async {
    FocusScope.of(context).unfocus();
    final service = await showSmartisanActionSheet<_DavService>(
      context: context,
      isDark: isDark,
      title: '选择同步服务',
      actions: [
        for (final item in _DavService.values)
          SmartisanSheetAction(label: item.label, value: item, checked: item == _service),
      ],
    );
    if (!mounted || service == null || service == _service) return;
    _urlCtrl.text = service == _DavService.nutstore ? SyncConfigModel.nutstoreUrl : '';
    _userCtrl.clear();
    _passCtrl.clear();
    setState(() {
      _service = service;
      _statusMsg = null;
    });
  }

  Future<void> _pickMode(bool isDark) async {
    FocusScope.of(context).unfocus();
    final automatic = await showSmartisanActionSheet<bool>(
      context: context,
      isDark: isDark,
      title: '同步方式',
      actions: [
        SmartisanSheetAction(
          label: '自动同步',
          subtitle: '启动、回到前台或修改便签后同步',
          value: true,
          checked: _automatic,
        ),
        SmartisanSheetAction(
          label: '仅手动同步',
          subtitle: '下拉便签列表或点「立即同步」',
          value: false,
          checked: !_automatic,
        ),
      ],
    );
    if (!mounted || automatic == null || automatic == _automatic) return;
    setState(() {
      _automatic = automatic;
      _statusMsg = '同步方式将在保存后生效。';
    });
  }

  String _status(AppController c) {
    if (c.syncingNotifier.value) return '正在同步便签…';
    final status = c.syncStatus;
    final last = status.lastSyncedAt?.toLocal();
    if (context.english) {
      return [
        if (last == null) 'Never synced' else 'Last sync ${last.toString().substring(0, 16)}',
        if (last != null) '${status.remoteNoteCount} remote',
        if (status.pendingChanges > 0) '${status.pendingChanges} pending',
      ].join(' · ');
    }
    final time = last == null ? '尚未同步' : '上次同步：${last.toString().substring(0, 16)}';
    return [
      time,
      if (last != null) '云端 ${status.remoteNoteCount} 条',
      if (status.pendingChanges > 0) '本机待同步 ${status.pendingChanges} 条',
    ].join(' · ');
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
    password: _passCtrl.text,
    autoSyncIntervalSecs: widget.controller.syncConfig.autoSyncIntervalSecs,
    automatic: _automatic,
    nas: _service == _DavService.nas,
  );

  bool _sameAccount(SyncConfigModel a, SyncConfigModel b) =>
      a.serverUrl == b.serverUrl && a.username == b.username && a.password == b.password;

  Future<void> _toggle(bool enabled) async {
    if (_busy) return;
    final c = widget.controller;
    if (c.syncingNotifier.value) {
      setState(() => _statusMsg = '同步结束后可以更改设置。');
      return;
    }
    if (!enabled) FocusScope.of(context).unfocus();
    final saved = c.syncConfig;
    if (!enabled && !saved.enabled) {
      setState(() {
        _enabled = false;
        _statusMsg = null;
      });
      return;
    }
    if (enabled &&
        (!_sameAccount(_current(), saved) || saved.password.isEmpty || saved.username.isEmpty)) {
      setState(() {
        _enabled = true;
        _statusMsg = '填写 WebDAV 用户名和应用专用密码后，点“保存并测试”启用同步。';
      });
      return;
    }
    setState(() => _busy = true);
    try {
      await c.saveSyncConfig(
        SyncConfigModel(
          enabled: enabled,
          serverUrl: saved.serverUrl,
          username: saved.username,
          password: saved.password,
          autoSyncIntervalSecs: saved.autoSyncIntervalSecs,
          automatic: saved.automatic,
          nas: saved.nas,
        ),
      );
      if (mounted) {
        setState(() {
          _enabled = enabled;
          _automatic = saved.automatic;
          _statusMsg = enabled ? '已启用同步' : '同步已关闭';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _statusMsg = '保存失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run({required bool sync}) async {
    final c = widget.controller;
    final cfg = _current();
    if (_busy || c.syncingNotifier.value || !cfg.enabled) return;
    if (cfg.serverUrl.isEmpty || cfg.username.isEmpty || cfg.password.trim().isEmpty) {
      setState(() => _statusMsg = '请填写服务器、WebDAV 用户名和应用专用密码。');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _statusMsg = sync ? '正在同步…' : '正在测试连接…';
    });
    try {
      if (!sync || !_sameAccount(cfg, c.syncConfig) || !c.syncConfig.enabled) {
        final message = await c.testSyncConnection(cfg);
        if (!mounted || !_sameAccount(cfg, _current())) return;
        await c.saveSyncConfig(cfg);
        if (!mounted) return;
        if (!sync) {
          setState(() => _statusMsg = '$message，设置已保存');
          return;
        }
      } else if (cfg.automatic != c.syncConfig.automatic) {
        await c.saveSyncConfig(cfg);
        if (!mounted) return;
      }
      final report = await c.triggerSync();
      if (!mounted) return;
      setState(() => _statusMsg = report?.summary);
    } catch (error) {
      final message = error is StateError ? error.message : error.toString();
      if (mounted) setState(() => _statusMsg = sync ? '同步失败：$message' : '连接或保存失败：$message');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([c.themeRevision, c.syncingNotifier, c.listRevision]),
      builder: (ctx, _) {
        final p = c.paletteFor(ctx);
        final isDark = p.isDark;
        final busy = _busy || c.syncingNotifier.value;
        final hint = TextStyle(
          fontSize: 13,
          height: 1.5,
          color: isDark ? const Color(0xFFA8A8A8) : const Color(0xFF666666),
        );
        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: isDark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: 'WebDAV 同步',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
                    children: [
                      SmartisanSettingsGroup(
                        isDark: isDark,
                        children: [
                          SizedBox(
                            height: 60,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      context.tr('启用 WebDAV 同步'),
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        color: isDark
                                            ? const Color(0xFFDCDCDC)
                                            : const Color(0xFF333333),
                                      ),
                                    ),
                                  ),
                                  SmartisanSwitch(value: _enabled, isDark: isDark, onChanged: _toggle),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SmartisanResize(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 10, 8, 14),
                              child: Text(
                                context.tr(
                                  !_enabled
                                      ? '便签仅保存在本机。启用后可在坚果云、NAS 或其他 WebDAV 服务器上同步。'
                                      : c.syncConfig.enabled && _sameAccount(_current(), c.syncConfig)
                                      ? _status(c)
                                      : '保存后启用同步。首次同步前，请先备份并升级所有设备。',
                                ),
                                style: hint,
                              ),
                            ),
                          ),
                          SmartisanReveal(
                            key: const ValueKey('webdav_form'),
                            visible: _enabled,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                AbsorbPointer(
                                  absorbing: busy,
                                  child: SmartisanSettingsGroup(
                                    isDark: isDark,
                                    children: [
                                      SettingsNavRow(
                                        palette: p,
                                        title: '同步服务',
                                        status: _service.label,
                                        onTap: () => _pickService(isDark),
                                      ),
                                      SettingsNavRow(
                                        palette: p,
                                        title: '同步方式',
                                        status: _automatic ? '自动同步' : '仅手动同步',
                                        onTap: () => _pickMode(isDark),
                                      ),
                                      _SettingsInputRow(
                                        palette: p,
                                        label: '服务器',
                                        controller: _urlCtrl,
                                        hintText: _service == _DavService.nas
                                            ? 'https://域名:5006/共享文件夹/便签/'
                                            : 'HTTPS 目录地址',
                                      ),
                                      _SettingsInputRow(
                                        palette: p,
                                        label: '用户名',
                                        controller: _userCtrl,
                                        hintText: _service == _DavService.nutstore
                                            ? '坚果云注册邮箱'
                                            : 'WebDAV 用户名',
                                      ),
                                      _SettingsInputRow(
                                        palette: p,
                                        label: '密码',
                                        controller: _passCtrl,
                                        obscureText: true,
                                        showDivider: false,
                                        hintText: _service == _DavService.nutstore
                                            ? '应用专用密码'
                                            : 'WebDAV 密码',
                                      ),
                                    ],
                                  ),
                                ),

                                SmartisanResize(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
                                    child: Text(context.tr(_service.help), style: hint),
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
                                        enabled: !busy,
                                        onTap: () => _run(sync: false),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: SmartisanLongButton(
                                        label: '立即同步',
                                        isDark: isDark,
                                        primary: true,
                                        enabled: !busy,
                                        onTap: () => _run(sync: true),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          SmartisanResize(
                            child: _statusMsg == null
                                ? const SizedBox.shrink()
                                : Padding(
                                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
                                    child: Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        context.tr(_statusMsg!),
                                        style: hint.copyWith(
                                          color: isDark
                                              ? const Color(0xFFE3D1AF)
                                              : const Color(0xFF755538),
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                          SmartisanReveal(
                            visible: _enabled,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                              child: Text(
                                context.tr(
                                  '测试会创建并清理临时文件或目录。同步包含便签、文件夹、图片和删除操作。私密便签只同步加密文字。',
                                ),
                                style: hint,
                              ),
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

class AiConfigPage extends StatefulWidget {
  const AiConfigPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<AiConfigPage> createState() => _AiConfigPageState();
}

class _AiConfigPageState extends State<AiConfigPage> {
  static const _presets = [
    ('硅基流动', 'https://api.siliconflow.cn/v1', 'deepseek-ai/DeepSeek-V4-Flash', 'open_ai_compatible'),
    ('基元律动', 'https://tokenrhythm.studio/v1', 'deepseek-v4-flash', 'open_ai_compatible'),
    ('DeepSeek', 'https://api.deepseek.com/v1', 'deepseek-v4-flash', 'open_ai_compatible'),
    ('OpenAI', 'https://api.openai.com/v1', 'gpt-4o-mini', 'open_ai_compatible'),
    ('Claude', 'https://api.anthropic.com', 'claude-sonnet-4-6', 'anthropic'),
    ('Gemini', 'https://generativelanguage.googleapis.com', 'gemini-2.5-flash', 'gemini'),
    ('本地 Ollama', 'http://127.0.0.1:11434/v1', 'qwen2.5:7b', 'open_ai_compatible'),
    ('自定义兼容接口', '', '', 'open_ai_compatible'),
  ];

  late String _editingProfileId;
  late String _kind;
  late String _address;
  late AiReasoning _reasoning;
  late bool _webSearch;
  late ContextChoice _context;
  late final TextEditingController _baseCtrl, _keyCtrl, _modelCtrl;
  bool _loadingProfile = false;
  bool _isNewProfile = false;
  String _previousModel = '';
  bool _saving = false;
  bool _fetching = false;
  bool get _busy => _saving || _fetching;
  String get _name =>
      _presets.where((p) => p.$2 == _address && p.$4 == _kind).firstOrNull?.$1 ??
      switch (_kind) {
        'anthropic' => 'Claude',
        'gemini' => 'Gemini',
        _ => '自定义兼容接口',
      };

  List<AiReasoning> get _efforts => availableReasoning(_address, _kind, _modelCtrl.text);

  void _loadProfileIntoForm(AiProfileModel ai, {bool isNew = false}) {
    _loadingProfile = true;
    _editingProfileId = ai.id;
    _isNewProfile = isNew;
    _kind = ai.kind;
    _address = ai.baseUrl;
    _reasoning = ai.reasoning;
    _webSearch = ai.webSearch;
    _context = ContextChoice.fromProfile(ai);
    _previousModel = ai.chatModel;
    _baseCtrl.text = ai.baseUrl;
    _keyCtrl.text = ai.apiKey;
    _modelCtrl.text = ai.chatModel;
    if (!_efforts.contains(_reasoning)) _reasoning = AiReasoning.auto;
    _loadingProfile = false;
  }

  @override
  void initState() {
    super.initState();
    final ai = widget.controller.activeAiProfile;
    _baseCtrl = TextEditingController();
    _keyCtrl = TextEditingController();
    _modelCtrl = TextEditingController();
    _loadProfileIntoForm(ai);
    _baseCtrl.addListener(() {
      if (_loadingProfile) return;
      final next = _baseCtrl.text.trim();
      if (_address == next) return;
      _address = next;
      _context = _context.withModel(0);
      _keyCtrl.clear();
      setState(() => _reasoning = AiReasoning.auto);
    });
    _modelCtrl.addListener(() {
      if (_loadingProfile) return;
      setState(() {
        if (_previousModel != _modelCtrl.text.trim()) {
          _previousModel = _modelCtrl.text.trim();
          _context = _context.withModel(0);
        }
        if (!_efforts.contains(_reasoning)) _reasoning = AiReasoning.auto;
      });
    });
  }

  @override
  void dispose() {
    _baseCtrl.dispose();
    _keyCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  void _startNewProfile() {
    HapticFeedback.selectionClick();
    final nextId = 'profile_${DateTime.now().millisecondsSinceEpoch}';
    setState(() {
      _loadProfileIntoForm(
        AiProfileModel(
          id: nextId,
          name: 'DeepSeek',
          kind: 'open_ai_compatible',
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: '',
          chatModel: 'deepseek-v4-flash',
          embeddingModel: '',
          temperature: 0.7,
          maxTokens: 2048,
        ),
        isNew: true,
      );
    });
  }

  Future<void> _deleteCurrentProfile() async {
    final c = widget.controller;
    if (c.aiProfiles.length <= 1 || _busy) return;
    final p = c.paletteFor(context);
    final ok = await showSmartisanDialog(
      context: context,
      isDark: p.isDark,
      title: '删除此 AI 方案？',
      message: '将移除该方案及其保存的密钥，不影响其他方案与便签。',
      confirmText: '删除',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final remaining = c.aiProfiles.where((e) => e.id != _editingProfileId).toList();
    if (remaining.isEmpty) return;
    setState(() => _saving = true);
    try {
      await c.saveAiProfiles(remaining, remaining.first.id);
      if (mounted) {
        setState(() => _loadProfileIntoForm(c.activeAiProfile));
        showSmartisanToast(context, '已删除该 AI 方案');
      }
    } catch (_) {
      if (mounted) showSmartisanToast(context, '删除失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  AiProfileModel? _profile({bool fetching = false}) {
    final url = Uri.tryParse(_address);
    final local = const {'localhost', '127.0.0.1', '::1'}.contains(url?.host);
    if (url == null ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment ||
        (url.scheme != 'https' && !(url.scheme == 'http' && local))) {
      showSmartisanToast(context, '请使用 HTTPS 地址或本机服务地址');
      return null;
    }
    if (fetching && !local && _keyCtrl.text.trim().isEmpty) {
      showSmartisanToast(context, '请先填写 API Key');
      return null;
    }
    if (!fetching && _modelCtrl.text.trim().isEmpty) {
      showSmartisanToast(context, '请填写模型名称或拉取模型');
      return null;
    }
    final existing = widget.controller.aiProfiles
        .where((e) => e.id == _editingProfileId)
        .firstOrNull ??
        widget.controller.activeAiProfile;
    return AiProfileModel(
      id: _editingProfileId,
      name: _name,
      kind: _kind,
      baseUrl: url.toString(),
      apiKey: _keyCtrl.text.trim(),
      chatModel: _modelCtrl.text.trim(),
      embeddingModel: existing.embeddingModel,
      temperature: existing.temperature,
      maxTokens: existing.maxTokens,
      reasoning: _reasoning,
      webSearch: _webSearch,
      contextRounds: _context.rounds,
      contextTokens: _context.tokens,
      modelWindow: _context.limit,
      autoCompress: _context.compress,
    );
  }

  Future<void> _save() async {
    final prof = _profile();
    if (prof == null || _busy) return;
    FocusScope.of(context).unfocus();
    final c = widget.controller;
    setState(() => _saving = true);
    try {
      await c.saveAiProfiles([prof, ...c.aiProfiles.where((p) => p.id != prof.id)], prof.id);
      if (mounted) {
        setState(() => _isNewProfile = false);
        showSmartisanToast(context, c.hasAiConfigured ? '配置已保存' : '密钥已清空，AI 已停用');
      }
    } catch (_) {
      if (mounted) showSmartisanToast(context, '保存失败，请检查系统凭据存储权限');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _fetch() async {
    final prof = _profile(fetching: true);
    if (prof == null || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _fetching = true);
    try {
      final models = await widget.controller.core.listAiModels(prof);
      if (!mounted) return;
      if (models.isEmpty) {
        showSmartisanToast(context, '没有模型可选，请手动填写');
        return;
      }
      final isDark = widget.controller.paletteFor(context).isDark;
      final model = await showAiModelPicker(
        context,
        isDark: isDark,
        models: models.keys.toList(),
        currentModel: prof.chatModel,
      );
      if (mounted && model != null) {
        _modelCtrl.text = model;
        setState(() => _context = _context.withModel(models[model] ?? 0, reset: false));
      }
    } on StateError catch (e) {
      if (mounted) showSmartisanToast(context, e.message);
    } catch (_) {
      if (mounted) showSmartisanToast(context, '模型列表读取失败，请检查接口或手动填写');
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<int>(
      valueListenable: c.themeRevision,
      builder: (ctx, _, __) {
        final p = c.paletteFor(ctx);
        final dark = p.isDark;
        Widget caption(String label) => Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 10),
          child: Text(
            context.tr(label),
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: dark ? const Color(0xFFAAAAAA) : const Color(0xFF666666),
            ),
          ),
        );
        return Scaffold(
          backgroundColor: p.settingsBg,
          body: _SmartisanSettingsBackdrop(
            isDark: dark,
            fallbackColor: p.settingsBg,
            child: Column(
              children: [
                SmartisanSettingsTitleBar(
                  palette: p,
                  title: 'AI 写作接口配置',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: AbsorbPointer(
                    absorbing: _busy,
                    child: ListView(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      children: [
                        if (c.aiProfiles.length > 1 || _isNewProfile) ...[
                          caption('已保存方案（点击切换，不丢失密钥）'),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final saved in c.aiProfiles)
                                SmartisanOptionPill(
                                  label: '${saved.name} · ${saved.chatModel}',
                                  selected: !_isNewProfile && _editingProfileId == saved.id,
                                  isDark: dark,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _loadProfileIntoForm(saved));
                                  },
                                ),
                              if (_isNewProfile)
                                SmartisanOptionPill(
                                  label: '新方案（未保存）',
                                  selected: true,
                                  isDark: dark,
                                  onTap: () {},
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                        ],
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 12, 6, 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  context.tr('服务商预设'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.45,
                                    color: dark ? const Color(0xFFAAAAAA) : const Color(0xFF666666),
                                  ),
                                ),
                              ),
                              if (c.aiProfiles.length > 1 && !_isNewProfile)
                                Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: GestureDetector(
                                    onTap: _deleteCurrentProfile,
                                    child: Text(
                                      context.tr('删除当前方案'),
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: p.warningRed,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                              GestureDetector(
                                onTap: _startNewProfile,
                                child: Text(
                                  '+ ${context.tr("新建方案")}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: p.actionBlue,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final item in _presets)
                              SmartisanOptionPill(
                                label: item.$1,
                                selected: _name == item.$1,
                                isDark: dark,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _kind = item.$4;
                                    _baseCtrl.text = item.$2;
                                    _modelCtrl.text = item.$3;
                                  });
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        SmartisanSettingsGroup(
                          isDark: dark,
                          children: [
                            _SettingsInputRow(
                              palette: p,
                              label: 'Base URL',
                              controller: _baseCtrl,
                              hintText: 'https://…/v1',
                            ),
                            _SettingsInputRow(
                              palette: p,
                              label: 'API Key',
                              controller: _keyCtrl,
                              obscureText: true,
                              hintText: context.tr('填写自己的密钥'),
                            ),
                            _SettingsInputRow(
                              palette: p,
                              label: '模型',
                              controller: _modelCtrl,
                              hintText: context.tr('输入模型 ID 或下方选择'),
                            ),
                            SettingsNavRow(
                              palette: p,
                              title: _fetching ? '正在拉取模型…' : '拉取模型',
                              onTap: _fetch,
                              showDivider: false,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        ReasoningOptions(
                          palette: p,
                          efforts: _efforts,
                          selected: _reasoning,
                          onChanged: (e) => setState(() => _reasoning = e),
                        ),
                        caption('自动使用模型默认值。其他档位仅适用于支持推理的模型，可能增加等待时间和费用。'),
                        ContextSettings(
                          palette: p,
                          value: _context,
                          onChanged: (choice) => setState(() => _context = choice),
                        ),
                        caption('自动压缩会额外调用模型总结早期对话，可能产生费用。'),
                        SmartisanSettingsGroup(
                          isDark: dark,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 46),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        context.tr('联网搜索'),
                                        style: TextStyle(
                                          fontSize: SmartisanMetrics.settingItemTextSize,
                                          color: dark ? p.listTitle : const Color(0xCC000000),
                                        ),
                                      ),
                                    ),
                                    SmartisanSwitch(
                                      isDark: dark,
                                      value: _webSearch,
                                      onChanged: (v) => setState(() => _webSearch = v),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        caption('优先使用服务商官方联网搜索能力（OpenAI、DeepSeek、Claude、Gemini 等），其余接口自动结合实时网页检索补充参考来源。'),
                        caption(
                          '列表对话仅引用你勾选的便签。编辑器优先使用选中文字，未选中时使用当前正文。私密便签不参与，拉取模型不会发送正文。更改地址会清空密钥，本机服务可留空。',
                        ),
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                    child: SmartisanLongButton(
                      label: _saving ? '正在保存…' : '保存配置',
                      isDark: dark,
                      enabled: !_busy,
                      onTap: _save,
                    ),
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
                    context.tr(label),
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
                    autocorrect: false,
                    enableSuggestions: !obscureText,
                    style: TextStyle(
                      fontSize: 14.5,
                      color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF333333),
                    ),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      hintText: context.tr(hintText),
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
    return ColoredBox(color: fallbackColor, child: child);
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
            height: 60,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 16, 0),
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
                      context.tr(title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SmartisanMetrics.settingItemTextSize,
                        color: palette.isDark ? palette.listTitle : const Color(0xCC000000),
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
