import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/smartisan_assets.dart';
import '../theme/smartisan_theme.dart';

OverlayEntry? _activeToastEntry;
Timer? _activeToastTimer;

void showSmartisanToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(milliseconds: 2000),
}) {
  _activeToastTimer?.cancel();
  _activeToastEntry?.remove();
  _activeToastEntry = null;

  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  late OverlayEntry entry;
  void dismiss() {
    _activeToastTimer?.cancel();
    if (_activeToastEntry == entry) {
      _activeToastEntry = null;
    }
    if (entry.mounted) {
      entry.remove();
    }
  }

  entry = OverlayEntry(
    builder: (ctx) => _SmartisanToastOverlay(
      message: message,
      actionLabel: actionLabel,
      onAction: onAction == null
          ? null
          : () {
              dismiss();
              onAction();
            },
    ),
  );

  _activeToastEntry = entry;
  overlay.insert(entry);
  _activeToastTimer = Timer(duration, dismiss);
}

class _SmartisanToastOverlay extends StatefulWidget {
  const _SmartisanToastOverlay({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_SmartisanToastOverlay> createState() => _SmartisanToastOverlayState();
}

class _SmartisanToastOverlayState extends State<_SmartisanToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final bottom = (viewInsets > 0 ? viewInsets + 24.0 : bottomInset + 64.0);
    final curved = CurvedAnimation(parent: _ctrl, curve: SmartisanMotion.decelerateQuint);

    return Positioned(
      left: 24,
      right: 24,
      bottom: bottom,
      child: IgnorePointer(
        ignoring: widget.onAction == null,
        child: Center(
          child: FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.25),
                end: Offset.zero,
              ).animate(curved),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 320),
                  padding: EdgeInsets.fromLTRB(
                    18,
                    11,
                    widget.actionLabel != null ? 10 : 18,
                    11,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xEB2A282A), Color(0xF21A191A)],
                    ),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.10),
                      width: 0.6,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          widget.message,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xE6FFFFFF),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                      if (widget.actionLabel != null && widget.onAction != null) ...[
                        const SizedBox(width: 12),
                        Container(
                          width: 0.7,
                          height: 14,
                          color: Colors.white.withValues(alpha: 0.18),
                        ),
                        const SizedBox(width: 4),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            widget.onAction!();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            child: Text(
                              widget.actionLabel!,
                              style: const TextStyle(
                                color: Color(0xFF7CA7FF),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool?> showSmartisanDialog({
  required BuildContext context,
  required bool isDark,
  required String title,
  String? message,
  String cancelText = '取消',
  String confirmText = '确定',
  bool destructive = false,
  bool singleButton = false,
}) {
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'smartisan_dialog',
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.60 : 0.36),
    transitionDuration: SmartisanMotion.popupEnter,
    pageBuilder: (ctx, _, __) {
      final cardBg = isDark ? const Color(0xFF262426) : const Color(0xFFFAFAFA);
      final titleColor = isDark ? const Color(0xFFE2E2E2) : const Color(0xFF333333);
      final msgColor = isDark ? const Color(0xFFA6A6A6) : const Color(0xFF666666);
      final divider = isDark ? const Color(0xFF363436) : const Color(0xFFE6E6E6);
      final cancelColor = isDark ? const Color(0xFF9C9C9C) : const Color(0x99000000);
      final confirmColor = destructive
          ? (isDark ? const Color(0xFFFF665B) : const Color(0xFFCC3E39))
          : (isDark ? const Color(0xFF6B9DFF) : const Color(0xFF3965CC));

      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 312),
            child: Material(
              color: Colors.transparent,
              child: Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? const Color(0xFF3A383A) : const Color(0x14000000),
                    width: 0.7,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        22,
                        22,
                        22,
                        message == null ? 20 : 18,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: titleColor,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                          if (message != null && message.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              message,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: msgColor,
                                fontSize: 14,
                                height: 1.55,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Container(height: 0.6, color: divider),
                    SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          if (!singleButton) ...[
                            Expanded(
                              child: _SmartisanDialogButton(
                                label: cancelText,
                                color: cancelColor,
                                fontWeight: FontWeight.w500,
                                isDark: isDark,
                                onTap: () => Navigator.of(ctx).pop(false),
                              ),
                            ),
                            Container(width: 0.6, color: divider),
                          ],
                          Expanded(
                            child: _SmartisanDialogButton(
                              label: confirmText,
                              color: confirmColor,
                              fontWeight: FontWeight.w600,
                              isDark: isDark,
                              onTap: () => Navigator.of(ctx).pop(true),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: SmartisanMotion.decelerateQuint);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.93, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

Future<String?> showSmartisanInputDialog({
  required BuildContext context,
  required bool isDark,
  required String title,
  String initialValue = '',
  String hintText = '',
  String cancelText = '取消',
  String confirmText = '确定',
  bool obscureText = false,
}) {
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'smartisan_input_dialog',
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.60 : 0.36),
    transitionDuration: SmartisanMotion.popupEnter,
    pageBuilder: (ctx, _, __) => _SmartisanInputDialogBody(
      isDark: isDark,
      title: title,
      initialValue: initialValue,
      hintText: hintText,
      cancelText: cancelText,
      confirmText: confirmText,
      obscureText: obscureText,
    ),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: SmartisanMotion.decelerateQuint);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.93, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _SmartisanInputDialogBody extends StatefulWidget {
  const _SmartisanInputDialogBody({
    required this.isDark,
    required this.title,
    required this.initialValue,
    required this.hintText,
    required this.cancelText,
    required this.confirmText,
    required this.obscureText,
  });

  final bool isDark;
  final String title;
  final String initialValue;
  final String hintText;
  final String cancelText;
  final String confirmText;
  final bool obscureText;

  @override
  State<_SmartisanInputDialogBody> createState() => _SmartisanInputDialogBodyState();
}

class _SmartisanInputDialogBodyState extends State<_SmartisanInputDialogBody> {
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

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final cardBg = isDark ? const Color(0xFF262426) : const Color(0xFFFAFAFA);
    final titleColor = isDark ? const Color(0xFFE2E2E2) : const Color(0xFF333333);
    final inputBg = isDark ? const Color(0xFF1A181A) : const Color(0xFFF0F0F0);
    final inputBorder = isDark ? const Color(0xFF3A383A) : const Color(0xFFE0E0E0);
    final divider = isDark ? const Color(0xFF363436) : const Color(0xFFE6E6E6);
    final cancelColor = isDark ? const Color(0xFF9C9C9C) : const Color(0x99000000);
    final confirmColor = isDark ? const Color(0xFF6B9DFF) : const Color(0xFF3965CC);

    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 316),
            child: Material(
              color: Colors.transparent,
              child: Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? const Color(0xFF3A383A) : const Color(0x14000000),
                    width: 0.7,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.50 : 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: titleColor,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                            decoration: BoxDecoration(
                              color: inputBg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: inputBorder, width: 0.7),
                            ),
                            child: TextField(
                              controller: _ctrl,
                              autofocus: true,
                              obscureText: widget.obscureText,
                              style: TextStyle(
                                color: titleColor,
                                fontSize: 15,
                              ),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(vertical: 9),
                                hintText: widget.hintText,
                                hintStyle: TextStyle(
                                  color: isDark
                                      ? const Color(0xFF6B6B6B)
                                      : const Color(0x55000000),
                                  fontSize: 14.5,
                                ),
                              ),
                              onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(height: 0.6, color: divider),
                    SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          Expanded(
                            child: _SmartisanDialogButton(
                              label: widget.cancelText,
                              color: cancelColor,
                              fontWeight: FontWeight.w500,
                              isDark: isDark,
                              onTap: () => Navigator.of(context).pop(),
                            ),
                          ),
                          Container(width: 0.6, color: divider),
                          Expanded(
                            child: _SmartisanDialogButton(
                              label: widget.confirmText,
                              color: confirmColor,
                              fontWeight: FontWeight.w600,
                              isDark: isDark,
                              onTap: () => Navigator.of(context).pop(_ctrl.text.trim()),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SmartisanSheetAction<T> {
  const SmartisanSheetAction({
    required this.label,
    required this.value,
    this.subtitle,
    this.destructive = false,
    this.checked = false,
  });

  final String label;
  final T value;
  final String? subtitle;
  final bool destructive;
  final bool checked;
}

Future<T?> showSmartisanActionSheet<T>({
  required BuildContext context,
  required bool isDark,
  required String title,
  required List<SmartisanSheetAction<T>> actions,
  bool showCancel = true,
}) {
  return showModalBottomSheet<T>(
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
    builder: (ctx) {
      final bg = isDark ? const Color(0xFF1C1A1C) : const Color(0xFFF7F7F7);
      final rowBg = isDark ? const Color(0xFF232123) : Colors.white;
      final divider = isDark ? const Color(0xFF302E30) : const Color(0x14000000);
      final titleColor = isDark ? const Color(0xFFA0A0A0) : const Color(0xFF666666);
      final textColor = isDark ? const Color(0xFFDCDCDC) : const Color(0xFF333333);
      final subColor = isDark ? const Color(0xFF828282) : const Color(0xFF888888);
      final redColor = isDark ? const Color(0xFFFF665B) : const Color(0xFFCC3E39);

      return Container(
        decoration: BoxDecoration(
          color: bg,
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
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 52),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(ctx).pop(),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Image(
                            image: SmartisanAssets.imageProvider(
                              'dialog_close',
                              isDark: isDark,
                              scale: 3.0,
                            ),
                            width: 24,
                            height: 24,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(height: 0.7, color: divider),
              Container(
                color: rowBg,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      _SmartisanSheetRow(
                        isDark: isDark,
                        label: actions[i].label,
                        subtitle: actions[i].subtitle,
                        checked: actions[i].checked,
                        textColor: actions[i].destructive ? redColor : textColor,
                        subtitleColor: subColor,
                        onTap: () => Navigator.of(ctx).pop(actions[i].value),
                      ),
                      if (i < actions.length - 1)
                        Container(
                          height: 0.6,
                          margin: const EdgeInsets.symmetric(horizontal: 16),
                          color: divider,
                        ),
                    ],
                  ],
                ),
              ),
              if (showCancel) ...[
                const SizedBox(height: 8),
                Container(
                  color: rowBg,
                  child: _SmartisanSheetRow(
                    isDark: isDark,
                    label: '取消',
                    textColor: isDark ? const Color(0xFF9A9A9A) : const Color(0xFF666666),
                    subtitleColor: subColor,
                    centered: true,
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _SmartisanSheetRow extends StatefulWidget {
  const _SmartisanSheetRow({
    required this.isDark,
    required this.label,
    required this.textColor,
    required this.subtitleColor,
    required this.onTap,
    this.subtitle,
    this.checked = false,
    this.centered = false,
  });

  final bool isDark;
  final String label;
  final String? subtitle;
  final Color textColor;
  final Color subtitleColor;
  final bool checked;
  final bool centered;
  final VoidCallback onTap;

  @override
  State<_SmartisanSheetRow> createState() => _SmartisanSheetRowState();
}

class _SmartisanSheetRowState extends State<_SmartisanSheetRow> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final pressedBg = widget.isDark ? const Color(0xFF2E2C2E) : const Color(0xFFF0F0F0);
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
        height: 52,
        color: _down ? pressedBg : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: widget.centered ? Alignment.center : Alignment.centerLeft,
        child: widget.centered
            ? Text(
                widget.label,
                style: TextStyle(
                  color: widget.textColor,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w500,
                ),
              )
            : Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.label,
                      style: TextStyle(
                        color: widget.textColor,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (widget.subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        widget.subtitle!,
                        style: TextStyle(
                          color: widget.subtitleColor,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  if (widget.checked)
                    Image(
                      image: SmartisanAssets.imageProvider(
                        'folder_selected',
                        isDark: false,
                        scale: 3.0,
                      ),
                      width: 24,
                      height: 24,
                    ),
                ],
              ),
      ),
    );
  }
}

class _SmartisanDialogButton extends StatefulWidget {
  const _SmartisanDialogButton({
    required this.label,
    required this.color,
    required this.fontWeight,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final Color color;
  final FontWeight fontWeight;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_SmartisanDialogButton> createState() => _SmartisanDialogButtonState();
}

class _SmartisanDialogButtonState extends State<_SmartisanDialogButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: Container(
        alignment: Alignment.center,
        color: _down
            ? (widget.isDark ? const Color(0xFF312F31) : const Color(0xFFEFEFEF))
            : Colors.transparent,
        child: Text(
          widget.label,
          style: TextStyle(
            color: widget.color,
            fontSize: 15.5,
            fontWeight: widget.fontWeight,
          ),
        ),
      ),
    );
  }
}

class SmartisanSwitch extends StatelessWidget {
  const SmartisanSwitch({
    super.key,
    required this.value,
    required this.isDark,
    required this.onChanged,
  });

  final bool value;
  final bool isDark;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final trackColor = value
        ? (isDark ? const Color(0xFF4A7FE5) : const Color(0xFF4E82EA))
        : (isDark ? const Color(0xFF3A383A) : const Color(0xFFD6D6D6));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onChanged(!value);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: SmartisanMotion.decelerateQuint,
        width: 46,
        height: 26,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: trackColor,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: value
                ? const Color(0xFF3E6ED2)
                : (isDark ? const Color(0xFF484648) : const Color(0xFFC5C5C5)),
            width: 0.7,
          ),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 180),
          curve: SmartisanMotion.decelerateQuint,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 20.6,
            height: 20.6,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.20),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SmartisanMenuOption<T> {
  const SmartisanMenuOption({
    required this.label,
    required this.value,
    this.destructive = false,
  });

  final String label;
  final T value;
  final bool destructive;
}

Future<T?> showSmartisanMenuDialog<T>({
  required BuildContext context,
  required bool isDark,
  required String title,
  required List<SmartisanMenuOption<T>> options,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.56 : 0.42),
    sheetAnimationStyle: const AnimationStyle(
      duration: SmartisanMotion.bottomSheet,
      reverseDuration: SmartisanMotion.bottomSheet,
      curve: SmartisanMotion.decelerateExpo,
      reverseCurve: SmartisanMotion.decelerateQuint,
    ),
    builder: (ctx) {
      final bodyBg = isDark ? const Color(0xFF1F1D1F) : const Color(0xFFF5F5F5);
      final titleColor = isDark ? const Color(0xFFD0D0D0) : const Color(0x9A000000);

      final bottomInset = MediaQuery.paddingOf(ctx).bottom;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: double.infinity,
            height: 4,
            child: Image(
              image: AssetImage(SmartisanAssets.path('sheet_title_shadow', isDark: isDark)),
              fit: BoxFit.fill,
            ),
          ),
          Container(
            width: double.infinity,
            height: 48,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF262426) : const Color(0xFFFCFCFC),
              image: DecorationImage(
                image: AssetImage(SmartisanAssets.path('sheet_title_bg', isDark: isDark)),
                fit: BoxFit.fill,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 74),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 14.0,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: _SmartisanSmallCancelBtn(
                    isDark: isDark,
                    label: '取消',
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: double.infinity,
            height: 1,
            child: Image(
              image: AssetImage(SmartisanAssets.path('sheet_title_line', isDark: isDark)),
              fit: BoxFit.fill,
            ),
          ),
          Container(
            width: double.infinity,
            color: bodyBg,
            padding: EdgeInsets.fromLTRB(18, 24, 18, 24 + bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0) const SizedBox(height: 18),
                  _SmartisanMenuShadowButton(
                    isDark: isDark,
                    label: options[i].label,
                    destructive: options[i].destructive,
                    onTap: () => Navigator.of(ctx).pop(options[i].value),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _SmartisanSmallCancelBtn extends StatefulWidget {
  const _SmartisanSmallCancelBtn({
    required this.isDark,
    required this.label,
    required this.onTap,
  });

  final bool isDark;
  final String label;
  final VoidCallback onTap;

  @override
  State<_SmartisanSmallCancelBtn> createState() => _SmartisanSmallCancelBtnState();
}

class _SmartisanSmallCancelBtnState extends State<_SmartisanSmallCancelBtn> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final grad = widget.isDark
        ? (_down
            ? const [Color(0xFF2B292B), Color(0xFF232123)]
            : const [Color(0xFF333133), Color(0xFF2A282A)])
        : (_down
            ? const [Color(0xFFEBEBEB), Color(0xFFE2E2E2)]
            : const [Color(0xFFFEFEFE), Color(0xFFF3F3F3)]);
    final borderColor = widget.isDark ? const Color(0xFF454245) : const Color(0xFFD8D8D8);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: Container(
        width: 58,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: grad,
          ),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: borderColor, width: 0.8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: widget.isDark ? 0.25 : 0.05),
              blurRadius: 2,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Text(
          widget.label,
          style: TextStyle(
            color: widget.isDark ? const Color(0xFFD2D2D2) : const Color(0xFF555555),
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _SmartisanMenuShadowButton extends StatefulWidget {
  const _SmartisanMenuShadowButton({
    required this.isDark,
    required this.label,
    required this.destructive,
    required this.onTap,
  });

  final bool isDark;
  final String label;
  final bool destructive;
  final VoidCallback onTap;

  @override
  State<_SmartisanMenuShadowButton> createState() => _SmartisanMenuShadowButtonState();
}

class _SmartisanMenuShadowButtonState extends State<_SmartisanMenuShadowButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final List<Color> grad;
    final Color border;
    if (widget.destructive) {
      grad = _down
          ? const [Color(0xFFC43934), Color(0xFFB3312C)]
          : const [Color(0xFFDE4B45), Color(0xFFCB3B35)];
      border = const Color(0xFFA82C28);
    } else if (widget.isDark) {
      grad = _down
          ? const [Color(0xFF3E3C3E), Color(0xFF353335)]
          : const [Color(0xFF4B494B), Color(0xFF403E40)];
      border = const Color(0xFF575557);
    } else {
      grad = _down
          ? const [Color(0xFFA6A8AC), Color(0xFF9C9EA2)]
          : const [Color(0xFFC1C2C6), Color(0xFFB3B4B8)];
      border = const Color(0xFFA0A2A6);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: Container(
        width: double.infinity,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: grad,
          ),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: border, width: 0.8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: widget.isDark ? 0.32 : 0.12),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          widget.label,
          maxLines: 1,
          softWrap: false,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18.0,
            fontWeight: FontWeight.w500,
            shadows: [
              Shadow(
                color: Color(0x2B000000),
                offset: Offset(0, -0.6),
                blurRadius: 0.5,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SmartisanLongButton extends StatefulWidget {
  const SmartisanLongButton({
    super.key,
    required this.label,
    required this.isDark,
    required this.onTap,
    this.primary = true,
    this.enabled = true,
  });

  final String label;
  final bool isDark;
  final VoidCallback onTap;
  final bool primary;
  final bool enabled;

  @override
  State<SmartisanLongButton> createState() => _SmartisanLongButtonState();
}

class _SmartisanLongButtonState extends State<SmartisanLongButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final List<Color> gradColors;
    final Color borderColor;
    final Color textColor;

    if (widget.primary) {
      gradColors = _down
          ? [const Color(0xFF3963C7), const Color(0xFF3055B2)]
          : [const Color(0xFF5A87EC), const Color(0xFF4674DF)];
      borderColor = const Color(0xFF3963C7);
      textColor = Colors.white;
    } else {
      gradColors = widget.isDark
          ? (_down
              ? [const Color(0xFF282628), const Color(0xFF222022)]
              : [const Color(0xFF2E2C2E), const Color(0xFF272527)])
          : (_down
              ? [const Color(0xFFEDEDED), const Color(0xFFE5E5E5)]
              : [const Color(0xFFFFFFFF), const Color(0xFFF6F6F6)]);
      borderColor = widget.isDark ? const Color(0xFF3F3D3F) : const Color(0xFFD5D5D5);
      textColor = widget.isDark ? const Color(0xFFD6D6D6) : const Color(0xFF454A5C);
    }

    return Opacity(
      opacity: widget.enabled ? 1.0 : 0.45,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: widget.enabled ? () => setState(() => _down = false) : null,
        onTapUp: widget.enabled
            ? (_) {
                setState(() => _down = false);
                HapticFeedback.lightImpact();
                widget.onTap();
              }
            : null,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: gradColors,
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: borderColor, width: 0.7),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: widget.isDark ? 0.25 : 0.07),
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Text(
            widget.label,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              color: textColor,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
