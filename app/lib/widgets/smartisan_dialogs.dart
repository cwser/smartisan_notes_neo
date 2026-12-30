import '../l10n/strings.dart';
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
  const _SmartisanToastOverlay({required this.message, this.actionLabel, this.onAction});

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
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 160))
      ..forward();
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
                  padding: EdgeInsets.fromLTRB(18, 11, widget.actionLabel != null ? 10 : 18, 11),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xEB2A282A), Color(0xF21A191A)],
                    ),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.10), width: 0.6),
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
                          context.tr(widget.message),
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
                              context.tr(widget.actionLabel!),
                              style: const TextStyle(
                                color: Color(0xFF6B9DFF),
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

Future<bool> confirmNoteDeletion(
  BuildContext context, {
  required bool isDark,
  bool permanent = false,
}) async {
  if (permanent) {
    return await showSmartisanDialog(
          context: context,
          isDark: isDark,
          title: '永久删除这条便签？',
          message: '删除后将无法恢复。',
          confirmText: '永久删除',
          destructive: true,
          waitForDismissal: true,
        ) ==
        true;
  }
  final route = ModalBottomSheetRoute<bool>(
    isDismissible: true,
    enableDrag: true,
    useSafeArea: true,
    isScrollControlled: true,
    modalBarrierColor: const Color(0x99000000),
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    backgroundColor: isDark ? const Color(0xff242326) : const Color(0xffededed),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (ctx) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              constraints: const BoxConstraints(minHeight: 48),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: .5,
                    color: isDark ? Colors.white12 : const Color(0xffd7d7d7),
                  ),
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 52, vertical: 10),
                    child: Text(
                      ctx.tr('确认删除此条便签？'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white70 : const Color(0xff606060),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 3),
                      child: IconButton(
                        tooltip: ctx.tr('关闭'),
                        onPressed: () => Navigator.pop(ctx, false),
                        icon: Image.asset(
                          'assets/ios/icon_navbar_close.png',
                          height: 30,
                          width: 30,
                          color: isDark ? Colors.white54 : const Color(0xff858585),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 21.5, 18, 24),
              child: SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ButtonStyle(
                    shape: const WidgetStatePropertyAll(
                      RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8))),
                    ),
                    minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(vertical: 9, horizontal: 12),
                    ),
                    foregroundColor: const WidgetStatePropertyAll(Colors.white),
                    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                    backgroundBuilder: (_, states, child) => DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xffd42b21), width: .6),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: states.contains(WidgetState.pressed)
                              ? const [Color(0xffc3473d), Color(0xffd44c42)]
                              : const [Color(0xffe86c60), Color(0xffdf584d)],
                        ),
                      ),
                      child: Center(child: child),
                    ),
                  ),
                  child: Text(
                    ctx.tr('确认删除'),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  final result = await Navigator.of(context).push(route);
  await route.completed;
  return result == true;
}

Future<T?> showSmartisanPopup<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool waitForDismissal = false,
}) async {
  final route = RawDialogRoute<T>(
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: .5),
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (ctx, _, _) => builder(ctx),
    transitionBuilder: (_, animation, _, child) {
      final progress = animation.drive(CurveTween(curve: Curves.easeOut));
      return FadeTransition(
        opacity: progress,
        child: ScaleTransition(
          scale: Tween<double>(
            begin: animation.status == AnimationStatus.reverse ? .9 : 1.1,
            end: 1,
          ).animate(progress),
          child: child,
        ),
      );
    },
  );
  final result = await Navigator.of(context, rootNavigator: true).push(route);
  if (waitForDismissal) await route.completed;
  return result;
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
  bool waitForDismissal = false,
}) => showSmartisanPopup<bool>(
  context: context,
  waitForDismissal: waitForDismissal,
  builder: (ctx) => SmartisanDialogFrame(
    isDark: isDark,
    title: title,
    cancelText: singleButton ? null : cancelText,
    confirmText: confirmText,
    destructive: destructive,
    onCancel: () => Navigator.of(ctx).pop(false),
    onConfirm: () => Navigator.of(ctx).pop(true),
    child: message == null || message.isEmpty
        ? null
        : Text(
            ctx.tr(message),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isDark ? const Color(0xFFBCBCBC) : const Color(0xFF666666),
              fontSize: 15,
              height: 1.45,
            ),
          ),
  ),
);

Future<String?> showSmartisanInputDialog({
  required BuildContext context,
  required bool isDark,
  required String title,
  String initialValue = '',
  String hintText = '',
  String cancelText = '取消',
  String confirmText = '确定',
  bool obscureText = false,
}) async {
  final input = TextEditingController(text: initialValue);
  try {
    return await showSmartisanPopup<String>(
      context: context,
      waitForDismissal: true,
      builder: (ctx) {
        void submit() => Navigator.pop(ctx, input.text.trim());
        return SmartisanDialogFrame(
          isDark: isDark,
          title: title,
          cancelText: cancelText,
          confirmText: confirmText,
          onCancel: () => Navigator.pop(ctx),
          onConfirm: submit,
          child: SmartisanDialogInput(
            isDark: isDark,
            controller: input,
            obscureText: obscureText,
            hintText: hintText,
            onSubmitted: submit,
          ),
        );
      },
    );
  } finally {
    input.dispose();
  }
}

DecorationImage _dialogImage(bool dark, String name, {Rect? slice}) => DecorationImage(
  image: ExactAssetImage('assets/ios/${dark ? "dark_" : ""}$name.png', scale: 3),
  centerSlice: slice ?? const Rect.fromLTWH(12, 18, 1, 1),
  fit: BoxFit.fill,
);

class SmartisanDialogInput extends StatelessWidget {
  const SmartisanDialogInput({
    super.key,
    required this.isDark,
    required this.controller,
    required this.hintText,
    required this.onSubmitted,
    this.obscureText = false,
    this.readOnly = false,
    this.onChanged,
  });

  final bool isDark;
  final TextEditingController controller;
  final String hintText;
  final VoidCallback onSubmitted;
  final bool obscureText;
  final bool readOnly;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final fg = isDark ? Colors.white : const Color(0xFF424242);
    return Container(
      height: 36,
      decoration: BoxDecoration(image: _dialogImage(isDark, 'alarm_pop_label_edit_bg')),
      child: TextField(
        controller: controller,
        autofocus: true,
        readOnly: readOnly,
        obscureText: obscureText,
        style: TextStyle(fontSize: 15, color: fg),
        textAlignVertical: TextAlignVertical.center,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          border: InputBorder.none,
          isCollapsed: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 4),
          hintText: context.tr(hintText),
          hintStyle: TextStyle(color: fg.withValues(alpha: .5), fontSize: 14),
        ),
        onChanged: onChanged,
        onSubmitted: (_) => onSubmitted(),
      ),
    );
  }
}

class SmartisanDialogFrame extends StatelessWidget {
  const SmartisanDialogFrame({
    super.key,
    required this.isDark,
    required this.title,
    required this.confirmText,
    required this.onConfirm,
    required this.onCancel,
    this.cancelText = '取消',
    this.destructive = false,
    this.child,
  });

  final bool isDark;
  final String title;
  final String? cancelText;
  final String confirmText;
  final bool destructive;
  final VoidCallback? onConfirm;
  final VoidCallback? onCancel;
  final Widget? child;

  Widget _button(
    BuildContext context,
    String label,
    VoidCallback? onPressed, {
    bool primary = false,
  }) {
    final fg = primary || isDark ? Colors.white : const Color(0xff666666);
    return Expanded(
      child: TextButton(
        onPressed: onPressed,
        style: ButtonStyle(
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          backgroundBuilder: (_, states, child) {
            final pressed = states.contains(WidgetState.pressed);
            final key = primary
                ? (pressed ? 'highlight_press' : 'highlight')
                : (pressed ? 'press' : 'normal');
            final red = destructive && primary;
            final image = red
                ? _dialogImage(
                    isDark,
                    'btn_red_bg_${pressed ? "p" : "n"}',
                    slice: const Rect.fromLTWH(24, 22, 1, 1),
                  )
                : _dialogImage(isDark, 'alarm_pop_button_$key');
            return Opacity(
              opacity: onPressed == null ? .5 : 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    top: red ? -4 : 0,
                    bottom: red ? -4 : 0,
                    left: red ? 2 : 0,
                    right: red ? 2 : 0,
                    child: DecoratedBox(decoration: BoxDecoration(image: image)),
                  ),
                  Center(child: child),
                ],
              ),
            );
          },
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              context.tr(label),
              style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: MediaQuery.viewInsetsOf(context),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            clipBehavior: Clip.none,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 470),
              child: Material(
                type: MaterialType.transparency,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      top: -61,
                      bottom: -61,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            image: _dialogImage(
                              isDark,
                              'alarm_pop_bg',
                              slice: const Rect.fromLTWH(60, 111, 1, 1),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 48),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 48,
                            child: Center(
                              child: Text(
                                context.tr(title),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isDark ? Colors.white : const Color(0xFF424242),
                                  fontSize: 17,
                                  height: 1.15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          ConstrainedBox(
                            constraints: BoxConstraints(minHeight: child == null ? 8 : 96),
                            child: child == null
                                ? null
                                : Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 12,
                                    ),
                                    child: Center(child: child),
                                  ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: SizedBox(
                              height: 36,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (cancelText != null) ...[
                                    _button(context, cancelText!, onCancel),
                                    const SizedBox(width: 4),
                                  ],
                                  _button(context, confirmText, onConfirm, primary: true),
                                ],
                              ),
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
    this.translate = true,
  });

  final String label;
  final T value;
  final String? subtitle;
  final bool destructive;
  final bool checked;
  final bool translate;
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
                        context.tr(title),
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
              Flexible(
                child: SingleChildScrollView(
                  child: Container(
                    color: rowBg,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < actions.length; i++) ...[
                          _SmartisanSheetRow(
                            isDark: isDark,
                            label: actions[i].label,
                            translate: actions[i].translate,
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
    this.translate = true,
    this.centered = false,
  });

  final bool isDark;
  final String label;
  final String? subtitle;
  final Color textColor;
  final Color subtitleColor;
  final bool checked;
  final bool translate;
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
        constraints: const BoxConstraints(minHeight: 52),
        color: _down ? pressedBg : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        alignment: widget.centered ? Alignment.center : Alignment.centerLeft,
        child: widget.centered
            ? Text(
                widget.translate ? context.tr(widget.label) : widget.label,
                style: TextStyle(
                  color: widget.textColor,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w500,
                ),
              )
            : Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.translate ? context.tr(widget.label) : widget.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: widget.textColor,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (widget.subtitle != null)
                          Text(
                            context.tr(widget.subtitle!),
                            style: TextStyle(color: widget.subtitleColor, fontSize: 13),
                          ),
                      ],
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
  const SmartisanMenuOption({required this.label, required this.value, this.destructive = false});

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
                    context.tr(title),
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
          Flexible(
            child: ColoredBox(
              color: bodyBg,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + bottomInset),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < options.length; i++) ...[
                      if (i > 0) const SizedBox(height: 2),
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
            ),
          ),
        ],
      );
    },
  );
}

class _SmartisanSmallCancelBtn extends StatefulWidget {
  const _SmartisanSmallCancelBtn({required this.isDark, required this.label, required this.onTap});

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
          context.tr(widget.label),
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
    final name = widget.destructive
        ? (_down ? 'btn_menu_red_p' : 'btn_menu_red_n')
        : (_down ? 'pop_btn_long_pressed' : 'pop_btn_long');
    final textColor = widget.destructive || widget.isDark ? Colors.white : const Color(0xCC000000);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: SizedBox(
        width: double.infinity,
        height: 64,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Both 3x assets have a 48 pt face at y=9…57. The regular image
            // includes 10 more points of transparent shadow below the face.
            Positioned(
              left: 0,
              right: 0,
              top: (64 - 66) / 2,
              height: widget.destructive ? 66 : 76,
              child: Image(
                image: ExactAssetImage(
                  'assets/ios/${widget.isDark ? "dark_" : ""}$name.png',
                  scale: 3,
                ),
                fit: BoxFit.fill,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                centerSlice: widget.destructive
                    ? const Rect.fromLTRB(24, 20, 354, 46)
                    : const Rect.fromLTRB(28, 20, 324, 52),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                context.tr(widget.label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: textColor,
                  fontSize: 17,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0,
                  height: 1.2,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
          ],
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
            context.tr(widget.label),
            maxLines: 1,
            softWrap: false,
            style: TextStyle(color: textColor, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}
