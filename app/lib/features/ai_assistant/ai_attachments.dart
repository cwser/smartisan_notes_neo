import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:share_plus/share_plus.dart';

import '../../widgets/smartisan_dialogs.dart';
import 'ai_files.dart';

const _images = ['jpeg', 'jpg', 'png', 'webp', 'heic', 'heif'];
const maxChatAttachments = 6;

class ChatAttachment {
  const ChatAttachment(this.name, {this.text, this.jpeg});
  final String name;
  final String? text;
  final Uint8List? jpeg;

  static Future<ChatAttachment> read(XFile file) async {
    if (await file.length() > aiFileMaxBytes) throw const FormatException('文件不能超过 12 MB');
    final bytes = await file.readAsBytes();
    final name = file.name;
    if (!_images.contains(name.split('.').last.toLowerCase())) {
      return ChatAttachment(name, text: await extractAiText(name, bytes));
    }
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (w, h) {
        if (w <= 1600 && h <= 1600) return ui.TargetImageSize(width: w, height: h);
        return w > h
            ? const ui.TargetImageSize(width: 1600)
            : const ui.TargetImageSize(height: 1600);
      },
    );
    try {
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final w = image.width, h = image.height;
      final ByteData? data;
      try {
        data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      } finally {
        image.dispose();
      }
      if (data == null) throw const FormatException('图片解码失败');
      return ChatAttachment(name, jpeg: await _encode(data, w, h));
    } finally {
      codec.dispose();
    }
  }

  static Future<Uint8List> _encode(ByteData data, int w, int h) => Isolate.run(() {
    final image = img.Image.fromBytes(
      width: w,
      height: h,
      bytes: data.buffer,
      bytesOffset: data.offsetInBytes,
      numChannels: 4,
    );
    final white = img.fill(
      img.Image(width: w, height: h),
      color: img.ColorRgb8(255, 255, 255),
    );
    return img.encodeJpg(img.compositeImage(white, image), quality: 86);
  });

  Widget icon(double size) => jpeg == null
      ? Icon(Icons.description_outlined, size: size)
      : ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.memory(
            jpeg!,
            height: size,
            width: size,
            fit: BoxFit.cover,
            cacheWidth: (size * 3).ceil(),
          ),
        );
}

Future<List<ChatAttachment>> pickChatAttachments(
  BuildContext context,
  bool dark,
  int remaining,
) async {
  final mobile = Platform.isAndroid || Platform.isIOS;
  final type = await showSmartisanActionSheet<String>(
    context: context,
    isDark: dark,
    title: '添加附件',
    actions: [
      if (mobile) const SmartisanSheetAction(label: '拍摄照片', value: 'camera'),
      const SmartisanSheetAction(label: '从相册选取', value: 'photos'),
      const SmartisanSheetAction(
        label: '选择文件',
        subtitle: 'PDF · Word · Excel · PowerPoint · TXT · CSV · Markdown',
        value: 'files',
      ),
    ],
  );
  if (type == null || !context.mounted) return [];
  final List<XFile> picks;
  if (type == 'camera') {
    final shot = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      maxHeight: 1600,
    );
    picks = [if (shot != null) shot];
  } else if (type == 'photos' && mobile) {
    picks = await ImagePicker().pickMultiImage(maxWidth: 1600, maxHeight: 1600);
  } else {
    picks = await openFiles(
      acceptedTypeGroups: [
        XTypeGroup(
          label: type == 'photos' ? 'Images' : 'Documents',
          extensions: [..._images, if (type != 'photos') ...aiTextExtensions],
          uniformTypeIdentifiers: [type == 'photos' ? 'public.image' : 'public.data'],
        ),
      ],
    );
  }
  if (picks.length > remaining) throw const FormatException('每次最多添加 6 个附件');
  final out = <ChatAttachment>[];
  for (final file in picks) {
    out.add(await ChatAttachment.read(file));
  }
  return out;
}

Map<String, dynamic> chatPayload(List<Map<String, String>> messages, List<ChatAttachment> files) {
  final images = [
    for (final file in files)
      if (file.jpeg != null) base64Encode(file.jpeg!),
  ];
  if (images.isEmpty) return {'messages': messages};
  return {
    'messages': [
      ...messages.take(messages.length - 1),
      {...messages.last, 'images': images},
    ],
  };
}

Future<void> exportChatAnswer(
  BuildContext context,
  String answer,
  bool dark, {
  String title = '导出回答',
}) async {
  final format = await showSmartisanActionSheet<AiExportFormat>(
    context: context,
    isDark: dark,
    title: title,
    actions: [
      for (final f in AiExportFormat.values)
        SmartisanSheetAction(label: '${f.label}  ·  .${f.extension}', value: f),
    ],
  );
  if (format == null || !context.mounted) return;
  final name = answer.split('\n').first.replaceAll(RegExp(r'[^\w\u4e00-\u9fff -]'), '').trim();
  final stem = name.isEmpty ? 'Notes' : name.substring(0, name.length.clamp(0, 42));
  final filename = '$stem.${format.extension}';
  final box = context.findRenderObject()! as RenderBox;
  final origin = box.localToGlobal(Offset.zero) & box.size;
  String? path;
  if (!Platform.isAndroid && !Platform.isIOS) {
    path = (await getSaveLocation(suggestedName: filename))?.path;
    if (path == null || !context.mounted) return;
  }
  final bytes = await exportAiDocument(answer, format);
  if (!context.mounted) return;
  if (path != null) {
    await File(path).writeAsBytes(bytes, flush: true);
    if (context.mounted) showSmartisanToast(context, '文件已保存');
  } else {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: format.mimeType, name: filename)],
        fileNameOverrides: [filename],
        sharePositionOrigin: origin,
      ),
    );
  }
}
