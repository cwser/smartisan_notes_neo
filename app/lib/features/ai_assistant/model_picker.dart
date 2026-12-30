import 'package:flutter/material.dart';

import '../../l10n/strings.dart';
import '../../widgets/smartisan_search_field.dart';

Future<String?> showAiModelPicker(
  BuildContext context, {
  required bool isDark,
  required List<String> models,
  required String currentModel,
}) {
  var query = '';
  final color = isDark ? const Color(0xFFEDEDED) : const Color(0xFF333333);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 620),
    backgroundColor: isDark ? const Color(0xFF272527) : const Color(0xFFF7F7F7),
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (ctx, bounds) {
            final compact = bounds.maxHeight < 280;
            return SizedBox(
              width: double.infinity,
              height: bounds.maxHeight * (compact ? 1 : .82),
              child: StatefulBuilder(
                builder: (ctx, update) {
                  final visible = models.where((id) => id.toLowerCase().contains(query)).toList();
                  final close = IconButton(
                    tooltip: ctx.tr('关闭'),
                    icon: Icon(Icons.close, color: color),
                    onPressed: () => Navigator.pop(ctx),
                  );
                  final search = SmartisanSearchField(
                    isDark: isDark,
                    padding: EdgeInsets.zero,
                    hintText: ctx.tr('搜索模型'),
                    onChanged: (v) => update(() => query = v.toLowerCase().trim()),
                  );
                  return Column(
                    children: [
                      if (!compact)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  ctx.english
                                      ? 'Choose model · ${visible.length}'
                                      : '选择模型 · ${visible.length}',
                                  style: TextStyle(
                                    color: color,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              close,
                            ],
                          ),
                        ),
                      Padding(
                        key: const ValueKey("model-search"),
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                        child: Row(
                          children: [
                            Expanded(child: search),
                            if (compact) close,
                          ],
                        ),
                      ),
                      Expanded(
                        child: visible.isEmpty
                            ? Center(
                                child: Text(ctx.tr('没有匹配的模型'), style: TextStyle(color: color)),
                              )
                            : ListView.builder(
                                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                                itemCount: visible.length,
                                itemBuilder: (ctx, index) => ListTile(
                                  title: Text(
                                    visible[index],
                                    style: TextStyle(fontSize: 14, color: color),
                                  ),
                                  trailing: visible[index] == currentModel
                                      ? const Icon(Icons.check, color: Color(0xFF3965CC))
                                      : null,
                                  onTap: () => Navigator.pop(ctx, visible[index]),
                                ),
                              ),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    ),
  );
}
