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
    this.onVerify,
    this.onBiometricTap,
    this.showBiometricKey = false,
  });

  final AppController controller;
  final SmartisanPinMode mode;
  final String? title;
  final Future<bool> Function(String pin)? onVerify;
  final Future<bool> Function()? onBiometricTap;
  final bool showBiometricKey;

  @override
  State<SmartisanPinPage> createState() => _SmartisanPinPageState();
}

class _SmartisanPinPageState extends State<SmartisanPinPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shakeCtrl;

  String _input = '';
  String? _firstNewPin;
  int _step = 0;
  bool _errorState = false;
  String? _errorText;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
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
        return '开启私密密码';
      case SmartisanPinMode.verify:
        return '输入私密密码';
      case SmartisanPinMode.change:
        return '修改私密密码';
    }
  }

  String get _promptText {
    if (_errorText != null) return _errorText!;
    switch (widget.mode) {
      case SmartisanPinMode.verify:
        return '请输入 4 位数字密码';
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

  Future<void> _handleComplete(String pin) async {
    setState(() => _busy = true);
    try {
      switch (widget.mode) {
        case SmartisanPinMode.verify:
          final ok = widget.onVerify != null ? await widget.onVerify!(pin) : true;
          if (!mounted) return;
          if (ok) {
            Navigator.of(context).pop(pin);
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
              Navigator.of(context).pop(pin);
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
      hintText: '输入原私密密码',
      obscureText: true,
    );
    if (pass == null || pass.isEmpty || !mounted) return;
    final ok = widget.onVerify != null ? await widget.onVerify!(pass) : true;
    if (!mounted) return;
    if (ok) {
      if (widget.mode == SmartisanPinMode.change && _step == 0) {
        setState(() {
          _step = 1;
          _input = '';
          _errorText = null;
        });
      } else {
        Navigator.of(context).pop(pass);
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

        return Scaffold(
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
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _promptText,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: _errorText != null
                              ? p.warningRed
                              : (isDark ? const Color(0xFFB8B8B8) : const Color(0xFF666666)),
                        ),
                      ),
                      const SizedBox(height: 28),
                      AnimatedBuilder(
                        animation: _shakeCtrl,
                        builder: (ctx, child) {
                          final dx = math.sin(_shakeCtrl.value * math.pi * 6) *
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
                                    color: _errorState
                                        ? p.warningRed
                                        : const Color(0xFF363436),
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
                              '使用字符密码',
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
                  child: isDark
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.45),
                              ],
                            ),
                          ),
                        )
                      : Image(
                          image: AssetImage(SmartisanAssets.path('keypad_shadow', isDark: false)),
                          fit: BoxFit.fill,
                        ),
                ),
                Container(
                  color: isDark ? const Color(0xFF1A181A) : const Color(0xFFFAFAFA),
                  padding: EdgeInsets.only(bottom: bottomInset),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildKeyRow(['1', '2', '3'], isDark),
                      _buildKeyDivider(isDark),
                      _buildKeyRow(['4', '5', '6'], isDark),
                      _buildKeyDivider(isDark),
                      _buildKeyRow(['7', '8', '9'], isDark),
                      _buildKeyDivider(isDark),
                      SizedBox(
                        height: 62,
                        child: Row(
                          children: [
                            Expanded(
                              child: widget.showBiometricKey &&
                                      widget.onBiometricTap != null &&
                                      _input.isEmpty
                                  ? _PinActionKey(
                                      isDark: isDark,
                                      icon: Icons.fingerprint_rounded,
                                      onTap: () async {
                                        final ok = await widget.onBiometricTap!();
                                        if (ok && ctx.mounted) {
                                          Navigator.of(ctx).pop('__biometric__');
                                        }
                                      },
                                    )
                                  : _PinActionKey(
                                      isDark: isDark,
                                      label: '清空',
                                      enabled: _input.isNotEmpty,
                                      onTap: _onClear,
                                    ),
                            ),
                            _buildVertDivider(isDark),
                            Expanded(
                              child: _PinDigitKey(
                                digit: '0',
                                isDark: isDark,
                                onTap: () => _onDigit('0'),
                              ),
                            ),
                            _buildVertDivider(isDark),
                            Expanded(
                              child: _PinActionKey(
                                isDark: isDark,
                                icon: Icons.backspace_outlined,
                                enabled: _input.isNotEmpty,
                                onTap: _onBackspace,
                              ),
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
      },
    );
  }

  Widget _buildKeyDivider(bool isDark) {
    return Container(
      height: 0.6,
      color: isDark ? const Color(0xFF2B292B) : const Color(0xFFE5E5E5),
    );
  }

  Widget _buildVertDivider(bool isDark) {
    return Container(
      width: 0.6,
      color: isDark ? const Color(0xFF2B292B) : const Color(0xFFE5E5E5),
    );
  }

  Widget _buildKeyRow(List<String> digits, bool isDark) {
    return SizedBox(
      height: 62,
      child: Row(
        children: [
          for (var i = 0; i < digits.length; i++) ...[
            if (i > 0) _buildVertDivider(isDark),
            Expanded(
              child: _PinDigitKey(
                digit: digits[i],
                isDark: isDark,
                onTap: () => _onDigit(digits[i]),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PinDigitKey extends StatefulWidget {
  const _PinDigitKey({
    required this.digit,
    required this.isDark,
    required this.onTap,
  });

  final String digit;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_PinDigitKey> createState() => _PinDigitKeyState();
}

class _PinDigitKeyState extends State<_PinDigitKey> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final bg = _down
        ? (widget.isDark ? const Color(0xFF292729) : const Color(0xFFE8E8E8))
        : Colors.transparent;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      child: Container(
        color: bg,
        alignment: Alignment.center,
        child: Text(
          widget.digit,
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w400,
            color: widget.isDark ? const Color(0xFFE0E0E0) : const Color(0xFF333333),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class _PinActionKey extends StatefulWidget {
  const _PinActionKey({
    required this.isDark,
    required this.onTap,
    this.label,
    this.icon,
    this.enabled = true,
  });

  final bool isDark;
  final VoidCallback onTap;
  final String? label;
  final IconData? icon;
  final bool enabled;

  @override
  State<_PinActionKey> createState() => _PinActionKeyState();
}

class _PinActionKeyState extends State<_PinActionKey> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final bg = _down
        ? (widget.isDark ? const Color(0xFF292729) : const Color(0xFFE8E8E8))
        : (widget.isDark ? const Color(0xFF161416) : const Color(0xFFF3F3F3));
    final fg = (widget.isDark ? const Color(0xFFB4B4B4) : const Color(0xFF555555))
        .withValues(alpha: widget.enabled ? 1.0 : 0.35);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: widget.enabled ? () => setState(() => _down = false) : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _down = false);
              widget.onTap();
            }
          : null,
      child: Container(
        color: bg,
        alignment: Alignment.center,
        child: widget.icon != null
            ? Icon(widget.icon, size: 22, color: fg)
            : Text(
                widget.label ?? '',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: fg),
              ),
      ),
    );
  }
}
