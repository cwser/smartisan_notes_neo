import '../l10n/strings.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_controller.dart';
import '../theme/smartisan_assets.dart';
import 'smartisan_app_bar.dart';
import 'smartisan_dialogs.dart';

enum SmartisanPinMode { setup, verify, change }

class SmartisanPinPage extends StatefulWidget {
  const SmartisanPinPage({
    super.key,
    required this.controller,
    required this.mode,
    this.title,
    this.allowBack = true,
    this.onVerify,
    this.onUnlocked,
    this.onChangeComplete,
    this.onBiometricTap,
    this.showBiometricKey = false,
  });

  final AppController controller;
  final SmartisanPinMode mode;
  final String? title;
  final bool allowBack;
  final Future<bool> Function(String pin)? onVerify;
  final ValueChanged<String>? onUnlocked;
  final Future<void> Function(String oldPin, String newPin)? onChangeComplete;
  final Future<bool> Function()? onBiometricTap;
  final bool showBiometricKey;

  @override
  State<SmartisanPinPage> createState() => _SmartisanPinPageState();
}

class _SmartisanPinPageState extends State<SmartisanPinPage> with SingleTickerProviderStateMixin {
  late final AnimationController _shakeCtrl;

  String _input = '';
  String? _verifiedOldPin;
  String? _firstNewPin;
  int _step = 0;
  bool _errorState = false;
  String? _errorText;
  bool _busy = false;
  bool _precachedKeys = false;

  static const List<String> _keypadAssetKeys = [
    'pin_key_0',
    'pin_key_0_press',
    'pin_key_1',
    'pin_key_1_press',
    'pin_key_2',
    'pin_key_2_press',
    'pin_key_3',
    'pin_key_3_press',
    'pin_key_4',
    'pin_key_4_press',
    'pin_key_5',
    'pin_key_5_press',
    'pin_key_6',
    'pin_key_6_press',
    'pin_key_7',
    'pin_key_7_press',
    'pin_key_8',
    'pin_key_8_press',
    'pin_key_9',
    'pin_key_9_press',
    'pin_key_blank',
    'pin_key_blank_press',
    'pin_key_del',
    'pin_key_del_press',
  ];

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precachedKeys) {
      _precachedKeys = true;
      for (final key in _keypadAssetKeys) {
        precacheImage(AssetImage(SmartisanAssets.path(key, isDark: false)), context);
      }
    }
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    super.dispose();
  }

  String get _pageTitle {
    if (widget.title != null) return widget.title!;
    switch (widget.mode) {
      case SmartisanPinMode.setup:
        return '设置密码';
      case SmartisanPinMode.verify:
        return '输入密码';
      case SmartisanPinMode.change:
        return '更改密码';
    }
  }

  String get _promptText {
    if (_errorText != null) return _errorText!;
    switch (widget.mode) {
      case SmartisanPinMode.verify:
        return '请输入密码';
      case SmartisanPinMode.setup:
        return _step == 0 ? '请输入 4 位数字密码' : '请再次输入以确认密码';
      case SmartisanPinMode.change:
        if (_step == 0) return '请输入当前密码';
        if (_step == 1) return '请输入新的 4 位数字密码';
        return '请再次输入以确认新密码';
    }
  }

  Future<void> _triggerError(String message) async {
    HapticFeedback.heavyImpact();
    setState(() {
      _errorState = true;
      _errorText = message;
    });
    await _shakeCtrl.forward(from: 0);
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;
    setState(() {
      _input = '';
      _errorState = false;
    });
  }

  Future<void> _onDigit(String digit) async {
    if (_busy || _errorState || _input.length >= 4) return;
    HapticFeedback.lightImpact();
    setState(() {
      _errorText = null;
      _input += digit;
    });
    if (_input.length == 4) {
      await Future<void>.delayed(const Duration(milliseconds: 90));
      if (!mounted) return;
      await _handleComplete(_input);
    }
  }

  void _onBackspace() {
    if (_busy || _errorState || _input.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _errorText = null;
      _input = _input.substring(0, _input.length - 1);
    });
  }

  void _onClear() {
    if (_busy || _errorState || _input.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _errorText = null;
      _input = '';
    });
  }

  void _finishVerify(String pin) {
    if (widget.onUnlocked != null) {
      widget.onUnlocked!(pin);
    } else if (mounted) {
      Navigator.of(context).pop(pin);
    }
  }

  Future<void> _handleComplete(String pin) async {
    setState(() => _busy = true);
    try {
      switch (widget.mode) {
        case SmartisanPinMode.verify:
          final ok = widget.onVerify != null ? await widget.onVerify!(pin) : true;
          if (!mounted) return;
          if (ok) {
            _finishVerify(pin);
          } else {
            setState(() => _busy = false);
            await _triggerError('密码错误，请重新输入');
            return;
          }
          break;
        case SmartisanPinMode.setup:
          if (_step == 0) {
            setState(() {
              _firstNewPin = pin;
              _step = 1;
              _input = '';
              _errorText = null;
              _busy = false;
            });
            return;
          } else {
            if (pin == _firstNewPin) {
              Navigator.of(context).pop(pin);
            } else {
              setState(() {
                _firstNewPin = null;
                _step = 0;
                _busy = false;
              });
              await _triggerError('两次输入不一致，请重新设置');
              return;
            }
          }
          break;
        case SmartisanPinMode.change:
          if (_step == 0) {
            final ok = widget.onVerify != null ? await widget.onVerify!(pin) : true;
            if (!mounted) return;
            if (ok) {
              setState(() {
                _verifiedOldPin = pin;
                _step = 1;
                _input = '';
                _errorText = null;
                _busy = false;
              });
              return;
            } else {
              setState(() => _busy = false);
              await _triggerError('当前密码错误，请重试');
              return;
            }
          } else if (_step == 1) {
            setState(() {
              _firstNewPin = pin;
              _step = 2;
              _input = '';
              _errorText = null;
              _busy = false;
            });
            return;
          } else {
            if (pin == _firstNewPin) {
              if (widget.onChangeComplete != null && _verifiedOldPin != null) {
                try {
                  await widget.onChangeComplete!(_verifiedOldPin!, pin);
                } catch (_) {
                  if (!mounted) return;
                  setState(() {
                    _step = 0;
                    _firstNewPin = null;
                    _verifiedOldPin = null;
                  });
                  await _triggerError('修改失败，已保留原密码和便签');
                  return;
                }
              }
              if (mounted) Navigator.of(context).pop(pin);
            } else {
              setState(() {
                _firstNewPin = null;
                _step = 1;
                _busy = false;
              });
              await _triggerError('两次新密码不一致，请重新输入');
              return;
            }
          }
          break;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fallbackAlphanumeric(bool isDark) async {
    final pass = await showSmartisanInputDialog(
      context: context,
      isDark: isDark,
      title: '输入旧版字符密码',
      hintText: context.tr('输入原密码'),
      obscureText: true,
    );
    if (pass == null || pass.isEmpty || !mounted) return;
    final ok = widget.onVerify != null ? await widget.onVerify!(pass) : true;
    if (!mounted) return;
    if (ok) {
      if (widget.mode == SmartisanPinMode.change && _step == 0) {
        setState(() {
          _verifiedOldPin = pass;
          _step = 1;
          _input = '';
          _errorText = null;
        });
      } else {
        _finishVerify(pass);
      }
    } else {
      showSmartisanToast(context, '密码不正确');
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
        final bottomInset = MediaQuery.paddingOf(ctx).bottom;
        final screenW = MediaQuery.sizeOf(ctx).width;
        final keypadW = math.min(screenW, 460.0);
        final keyRowH = ((keypadW / 3.0) * (222.0 / 360.0)).clamp(58.0, 74.0);

        return PopScope(
          canPop: widget.allowBack,
          child: Scaffold(
            backgroundColor: p.settingsBg,
            body: DecoratedBox(
              decoration: isDark
                  ? BoxDecoration(color: p.settingsBg)
                  : BoxDecoration(
                      color: p.settingsBg,
                      image: DecorationImage(
                        image: AssetImage(SmartisanAssets.path('settings_bg', isDark: false)),
                        repeat: ImageRepeat.repeat,
                        filterQuality: FilterQuality.low,
                      ),
                    ),
              child: Column(
                children: [
                  SmartisanSettingsTitleBar(
                    palette: p,
                    title: _pageTitle,
                    onBack: widget.allowBack ? () => Navigator.of(ctx).maybePop() : null,
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          context.tr(_promptText),
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w500,
                            color: _errorText != null
                                ? p.warningRed
                                : (isDark ? const Color(0xFFB8B8B8) : const Color(0xFF666666)),
                          ),
                        ),
                        const SizedBox(height: 26),
                        AnimatedBuilder(
                          animation: _shakeCtrl,
                          builder: (ctx, child) {
                            final dx =
                                math.sin(_shakeCtrl.value * math.pi * 6) *
                                (1.0 - _shakeCtrl.value) *
                                12.0;
                            return Transform.translate(offset: Offset(dx, 0), child: child);
                          },
                          child: Container(
                            width: 248,
                            height: 56,
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            decoration: isDark
                                ? BoxDecoration(
                                    color: const Color(0xFF1F1D1F),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: _errorState ? p.warningRed : const Color(0xFF363436),
                                      width: 0.9,
                                    ),
                                  )
                                : BoxDecoration(
                                    image: SmartisanAssets.ninePatchDecoration(
                                      'pin_input_bg',
                                      isDark: false,
                                      scale: 3.0,
                                    ),
                                  ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: List.generate(4, (i) {
                                final filled = i < _input.length;
                                final key = _errorState
                                    ? 'pin_dot_error'
                                    : (filled ? 'pin_dot_full' : 'pin_dot_empty');
                                return Image(
                                  image: SmartisanAssets.imageProvider(
                                    key,
                                    isDark: isDark,
                                    scale: 3.0,
                                  ),
                                  width: 16,
                                  height: 16,
                                );
                              }),
                            ),
                          ),
                        ),
                        if (widget.mode == SmartisanPinMode.verify ||
                            (widget.mode == SmartisanPinMode.change && _step == 0)) ...[
                          const SizedBox(height: 18),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _fallbackAlphanumeric(isDark),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              child: Text(
                                context.tr('使用字符密码'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: isDark ? const Color(0xFF7A9EE6) : const Color(0xFF4A74D4),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    height: 8,
                    child: Image(
                      image: AssetImage(SmartisanAssets.path('keypad_shadow', isDark: false)),
                      fit: BoxFit.fill,
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    color: const Color(0xFF232323),
                    padding: EdgeInsets.only(bottom: bottomInset),
                    alignment: Alignment.center,
                    child: SizedBox(
                      width: keypadW,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildBitmapRow(['1', '2', '3'], keyRowH),
                          _buildBitmapRow(['4', '5', '6'], keyRowH),
                          _buildBitmapRow(['7', '8', '9'], keyRowH),
                          SizedBox(
                            height: keyRowH,
                            child: Row(
                              children: [
                                Expanded(child: _buildBottomLeftKey(ctx)),
                                Expanded(
                                  child: _SmartisanBitmapPinKey(
                                    key: const ValueKey('pin_key_0'),
                                    normalKey: 'pin_key_0',
                                    pressKey: 'pin_key_0_press',
                                    semanticLabel: '0',
                                    onTap: () => _onDigit('0'),
                                  ),
                                ),
                                Expanded(
                                  child: _SmartisanBitmapPinKey(
                                    key: const ValueKey('pin_key_del'),
                                    normalKey: 'pin_key_del',
                                    pressKey: 'pin_key_del_press',
                                    semanticLabel: context.tr('删除'),
                                    onTap: _onBackspace,
                                    onLongPress: _onClear,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomLeftKey(BuildContext ctx) {
    final canBiometric = widget.showBiometricKey && widget.onBiometricTap != null && _input.isEmpty;
    if (canBiometric) {
      return _SmartisanBitmapPinKey(
        key: const ValueKey('pin_key_biometric'),
        normalKey: 'pin_key_blank',
        pressKey: 'pin_key_blank_press',
        semanticLabel: context.tr('生物识别解锁'),
        onTap: () async {
          final ok = await widget.onBiometricTap!();
          if (ok && ctx.mounted) {
            _finishVerify('__biometric__');
          }
        },
        overlay: const Icon(Icons.fingerprint_rounded, size: 28, color: Color(0xFFDCDCDC)),
      );
    }
    return _SmartisanBitmapPinKey(
      key: const ValueKey('pin_key_blank'),
      normalKey: 'pin_key_blank',
      pressKey: 'pin_key_blank_press',
      semanticLabel: context.tr('清空'),
      enabled: _input.isNotEmpty,
      onTap: _onClear,
      overlay: _input.isNotEmpty
          ? Text(
              context.tr('清空'),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: Color(0xFFD2D2D2)),
            )
          : null,
    );
  }

  Widget _buildBitmapRow(List<String> digits, double rowHeight) {
    return SizedBox(
      height: rowHeight,
      child: Row(
        children: [
          for (final d in digits)
            Expanded(
              child: _SmartisanBitmapPinKey(
                key: ValueKey('pin_key_$d'),
                normalKey: 'pin_key_$d',
                pressKey: 'pin_key_${d}_press',
                semanticLabel: d,
                onTap: () => _onDigit(d),
              ),
            ),
        ],
      ),
    );
  }
}

class _SmartisanBitmapPinKey extends StatefulWidget {
  const _SmartisanBitmapPinKey({
    super.key,
    required this.normalKey,
    required this.pressKey,
    required this.semanticLabel,
    required this.onTap,
    this.onLongPress,
    this.overlay,
    this.enabled = true,
  });

  final String normalKey;
  final String pressKey;
  final String semanticLabel;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget? overlay;
  final bool enabled;

  @override
  State<_SmartisanBitmapPinKey> createState() => _SmartisanBitmapPinKeyState();
}

class _SmartisanBitmapPinKeyState extends State<_SmartisanBitmapPinKey> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final keyName = _down && widget.enabled ? widget.pressKey : widget.normalKey;
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: widget.enabled ? () => setState(() => _down = false) : null,
        onTapUp: widget.enabled
            ? (_) {
                setState(() => _down = false);
                widget.onTap();
              }
            : null,
        onLongPress: widget.enabled && widget.onLongPress != null
            ? () {
                setState(() => _down = false);
                widget.onLongPress!();
              }
            : null,
        child: Stack(
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: [
            Image.asset(
              SmartisanAssets.path(keyName, isDark: false),
              fit: BoxFit.fill,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
            ),
            if (widget.overlay != null) Center(child: widget.overlay!),
          ],
        ),
      ),
    );
  }
}
