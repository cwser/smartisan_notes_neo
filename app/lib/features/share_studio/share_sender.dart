import 'package:flutter/material.dart';
import '../../l10n/strings.dart';

class ShareSender extends StatelessWidget {
  const ShareSender({super.key, required this.some, required this.isDark, this.height = 12});

  final bool some;
  final bool isDark;
  final double height;

  @override
  Widget build(BuildContext context) {
    final sender = some ? 'some' : 'smartisan';
    final locale = context.english ? '_en' : '';
    return Image.asset(
      'assets/ios/share_sender_$sender$locale.png',
      semanticLabel: context.tr(some ? '由某便签发送' : '由锤子便签发送'),
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      color: isDark ? const Color(0xFF8C8680) : null,
    );
  }
}
