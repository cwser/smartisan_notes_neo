import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import '../theme/smartisan_assets.dart';
import '../theme/smartisan_theme.dart';

class SmartisanSearchField extends StatefulWidget {
  const SmartisanSearchField({
    super.key,
    required this.isDark,
    required this.hintText,
    required this.onChanged,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.showCancel = true,
    this.padding = const EdgeInsets.symmetric(vertical: 3),
  });

  final bool isDark;
  final String hintText;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool showCancel;
  final EdgeInsetsGeometry padding;

  @override
  State<SmartisanSearchField> createState() => _SmartisanSearchFieldState();
}

class _SmartisanSearchFieldState extends State<SmartisanSearchField> {
  TextEditingController? _ownedController;
  FocusNode? _ownedFocus;
  TextEditingController get controller =>
      widget.controller ?? (_ownedController ??= TextEditingController());
  FocusNode get focusNode => widget.focusNode ?? (_ownedFocus ??= FocusNode());

  @override
  void dispose() {
    _ownedFocus?.dispose();
    _ownedController?.dispose();
    super.dispose();
  }

  void _clear() {
    controller.clear();
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final color = isDark
        ? SmartisanPalette.resolve(isDark: true).listTitle
        : const Color(0xFF865E44);
    return RepaintBoundary(
      child: Padding(
        padding: widget.padding,
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 37,
                padding: const EdgeInsets.only(left: 39, right: 14),
                decoration: BoxDecoration(
                  image: DecorationImage(
                    image: SmartisanAssets.imageProvider('search_field', isDark: isDark),
                    centerSlice: const Rect.fromLTRB(42, 16, 389, 21),
                    fit: BoxFit.fill,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: controller,
                        focusNode: focusNode,
                        autofocus: widget.autofocus,
                        onChanged: widget.onChanged,
                        textInputAction: TextInputAction.search,
                        cursorColor: color,
                        onTapOutside: (_) => focusNode.unfocus(),
                        onSubmitted: (_) => focusNode.unfocus(),
                        style: TextStyle(color: color, fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          hintText: widget.hintText,
                          hintStyle: TextStyle(
                            color: isDark ? const Color(0xFF555255) : const Color(0x75865E44),
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller,
                      builder: (ctx, val, _) {
                        if (val.text.isEmpty) return const SizedBox.shrink();
                        return TextFieldTapRegion(
                          child: GestureDetector(
                            key: const ValueKey('search_clear'),
                            onTap: _clear,
                            child: Image(
                              image: SmartisanAssets.imageProvider(
                                'search_clear',
                                isDark: isDark,
                                scale: 3.0,
                              ),
                              width: 30,
                              height: 30,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            if (widget.showCancel)
              ListenableBuilder(
                listenable: Listenable.merge([controller, focusNode]),
                builder: (context, _) => AnimatedSize(
                  duration: SmartisanMotion.navTransit,
                  curve: SmartisanMotion.decelerateQuint,
                  alignment: Alignment.centerRight,
                  child: focusNode.hasFocus || controller.text.isNotEmpty
                      ? Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: TextFieldTapRegion(
                            child: _SearchCancelBtn(
                              isDark: isDark,
                              onTap: () {
                                _clear();
                                focusNode.unfocus();
                              },
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SearchCancelBtn extends StatefulWidget {
  const _SearchCancelBtn({required this.isDark, required this.onTap});

  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_SearchCancelBtn> createState() => _SearchCancelBtnState();
}

class _SearchCancelBtnState extends State<_SearchCancelBtn> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final grad = widget.isDark
        ? (_down
              ? const [Color(0xFF282628), Color(0xFF211F21)]
              : const [Color(0xFF333133), Color(0xFF2A282A)])
        : (_down
              ? const [Color(0xFFE5D4B7), Color(0xFFDDC8A6)]
              : const [Color(0xFFFAF3E3), Color(0xFFEEE0C7)]);
    final border = widget.isDark ? const Color(0xFF454245) : const Color(0xFFCBB696);
    final fg = widget.isDark ? const Color(0xFFCFCFCF) : const Color(0xFF6B4C35);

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
        width: 52,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: grad,
          ),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: border, width: 0.7),
        ),
        child: Text(
          context.tr('取消'),
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: fg),
        ),
      ),
    );
  }
}
