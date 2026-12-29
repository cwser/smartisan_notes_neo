import 'package:flutter/widgets.dart';

class NinePatchSpec {
  const NinePatchSpec({
    required this.width,
    required this.height,
    required this.centerSlice,
    required this.padding,
    this.scale = 3.0,
  });

  final int width;
  final int height;
  final Rect centerSlice;
  final EdgeInsets padding;
  final double scale;

  Rect logicalSlice([double? overrideScale]) {
    final s = overrideScale ?? scale;
    final l = centerSlice.left <= 0 ? 1.0 : centerSlice.left;
    final t = centerSlice.top <= 0 ? 1.0 : centerSlice.top;
    final r = centerSlice.right >= width ? (width - 1.0) : centerSlice.right;
    final b = centerSlice.bottom >= height ? (height - 1.0) : centerSlice.bottom;
    return Rect.fromLTRB(l / s, t / s, r / s, b / s);
  }

  EdgeInsets logicalPadding([double? overrideScale]) {
    final s = overrideScale ?? scale;
    return EdgeInsets.fromLTRB(
      padding.left / s,
      padding.top / s,
      padding.right / s,
      padding.bottom / s,
    );
  }

  double get minLogicalWidth => (width - centerSlice.width) / scale;
  double get minLogicalHeight => (height - centerSlice.height) / scale;
}

class SmartisanAssets {
  static const Map<String, String> _lightPaths = {
    'bg_slide_recycle': 'assets/smartisan/light/bg_slide_recycle.png',
    'btn_ai': 'assets/smartisan/light/btn_ai.png',
    'btn_back': 'assets/smartisan/light/btn_back.png',
    'btn_create': 'assets/smartisan/light/btn_create.png',
    'btn_delete': 'assets/smartisan/light/btn_delete.png',
    'btn_pic': 'assets/smartisan/light/btn_pic.png',
    'btn_restore': 'assets/smartisan/light/btn_restore.png',
    'btn_save': 'assets/smartisan/light/btn_save.png',
    'btn_save_pic': 'assets/smartisan/light/btn_save_pic.png',
    'btn_settings': 'assets/smartisan/light/btn_settings.png',
    'btn_share': 'assets/smartisan/light/btn_share.png',
    'btn_slide_delete': 'assets/smartisan/light/btn_slide_delete.png',
    'btn_slide_delete_complete': 'assets/smartisan/light/btn_slide_delete_complete.png',
    'btn_slide_delete_press': 'assets/smartisan/light/btn_slide_delete_press.png',
    'btn_slide_restore': 'assets/smartisan/light/btn_slide_restore.png',
    'btn_sort_down': 'assets/smartisan/light/btn_sort_down.png',
    'btn_sort_up': 'assets/smartisan/light/btn_sort_up.png',
    'clip_normal': 'assets/smartisan/light/clip_normal.png',
    'clip_up': 'assets/smartisan/light/clip_up.png',
    'detail_img_bg': 'assets/smartisan/light/detail_img_bg.png',
    'detail_img_move': 'assets/smartisan/light/detail_img_move.png',
    'detail_star_checked': 'assets/smartisan/light/detail_star_checked.png',
    'detail_star_unchecked': 'assets/smartisan/light/detail_star_unchecked.png',
    'dslv_item_shadow': 'assets/smartisan/light/dslv_item_shadow.png',
    'folder_all': 'assets/smartisan/light/folder_all.png',
    'folder_arrow': 'assets/smartisan/light/folder_arrow.png',
    'folder_btn': 'assets/smartisan/light/folder_btn.png',
    'folder_btn_press': 'assets/smartisan/light/folder_btn_press.png',
    'folder_doc': 'assets/smartisan/light/folder_doc.png',
    'folder_fav': 'assets/smartisan/light/folder_fav.png',
    'folder_popup_bg': 'assets/smartisan/light/folder_popup_bg.png',
    'folder_rename': 'assets/smartisan/light/folder_rename.png',
    'folder_selected': 'assets/smartisan/light/folder_selected.png',
    'folder_trash': 'assets/smartisan/light/folder_trash.png',
    'group_bottom': 'assets/smartisan/light/group_bottom.png',
    'group_mid': 'assets/smartisan/light/group_mid.png',
    'group_single': 'assets/smartisan/light/group_single.png',
    'group_top': 'assets/smartisan/light/group_top.png',
    'header_btn': 'assets/smartisan/light/header_btn.png',
    'header_btn_press': 'assets/smartisan/light/header_btn_press.png',
    'header_shadow': 'assets/smartisan/light/header_shadow.png',
    'icon_mode_md': 'assets/smartisan/light/icon_mode_md.png',
    'icon_mode_rtf': 'assets/smartisan/light/icon_mode_rtf.png',
    'icon_top_checked': 'assets/smartisan/light/icon_top_checked.png',
    'icon_top_normal': 'assets/smartisan/light/icon_top_normal.png',
    'img_btn_caption': 'assets/smartisan/light/img_btn_caption.png',
    'img_btn_delete': 'assets/smartisan/light/img_btn_delete.png',
    'img_btn_preview': 'assets/smartisan/light/img_btn_preview.png',
    'list_arrow': 'assets/smartisan/light/list_arrow.png',
    'list_img_icon': 'assets/smartisan/light/list_img_icon.png',
    'list_item_bg': 'assets/smartisan/light/list_item_bg.png',
    'list_item_bg_down': 'assets/smartisan/light/list_item_bg_down.png',
    'md_btn_center': 'assets/smartisan/light/md_btn_center.png',
    'md_btn_left': 'assets/smartisan/light/md_btn_left.png',
    'md_btn_pressed': 'assets/smartisan/light/md_btn_pressed.png',
    'md_btn_right': 'assets/smartisan/light/md_btn_right.png',
    'mode_arrow': 'assets/smartisan/light/mode_arrow.png',
    'note_bg': 'assets/smartisan/light/note_bg.png',
    'note_empty': 'assets/smartisan/light/note_empty.png',
    'notes_launcher': 'assets/smartisan/light/notes_launcher.png',
    'paper_classic_footer': 'assets/smartisan/light/paper_classic_footer.png',
    'paper_classic_header': 'assets/smartisan/light/paper_classic_header.png',
    'paper_classic_item': 'assets/smartisan/light/paper_classic_item.png',
    'paper_light_footer': 'assets/smartisan/light/paper_light_footer.png',
    'paper_light_header': 'assets/smartisan/light/paper_light_header.png',
    'paper_light_item': 'assets/smartisan/light/paper_light_item.png',
    'paper_vintage_footer': 'assets/smartisan/light/paper_vintage_footer.png',
    'paper_vintage_header': 'assets/smartisan/light/paper_vintage_header.png',
    'paper_vintage_item': 'assets/smartisan/light/paper_vintage_item.png',
    'paper_warm_footer': 'assets/smartisan/light/paper_warm_footer.png',
    'paper_warm_header': 'assets/smartisan/light/paper_warm_header.png',
    'paper_warm_item': 'assets/smartisan/light/paper_warm_item.png',
    'popup_window_bg': 'assets/smartisan/light/popup_window_bg.png',
    'pull_sync_01': 'assets/smartisan/light/pull_sync_01.png',
    'pull_sync_10': 'assets/smartisan/light/pull_sync_10.png',
    'pull_sync_20': 'assets/smartisan/light/pull_sync_20.png',
    'pull_sync_30': 'assets/smartisan/light/pull_sync_30.png',
    'pull_sync_40': 'assets/smartisan/light/pull_sync_40.png',
    'pull_sync_50': 'assets/smartisan/light/pull_sync_50.png',
    'quote_sign': 'assets/smartisan/light/quote_sign.png',
    'quote_sign_dark': 'assets/smartisan/light/quote_sign_dark.png',
    'rtf_b': 'assets/smartisan/light/rtf_b.png',
    'rtf_b_active': 'assets/smartisan/light/rtf_b_active.png',
    'rtf_center': 'assets/smartisan/light/rtf_center.png',
    'rtf_center_active': 'assets/smartisan/light/rtf_center_active.png',
    'rtf_h': 'assets/smartisan/light/rtf_h.png',
    'rtf_h_active': 'assets/smartisan/light/rtf_h_active.png',
    'rtf_list': 'assets/smartisan/light/rtf_list.png',
    'rtf_list_active': 'assets/smartisan/light/rtf_list_active.png',
    'rtf_quote': 'assets/smartisan/light/rtf_quote.png',
    'rtf_quote_active': 'assets/smartisan/light/rtf_quote_active.png',
    'rtf_todo': 'assets/smartisan/light/rtf_todo.png',
    'rtf_todo_active': 'assets/smartisan/light/rtf_todo_active.png',
    'search_clear': 'assets/smartisan/light/search_clear.png',
    'search_field': 'assets/smartisan/light/search_field.png',
    'search_icon': 'assets/smartisan/light/search_icon.png',
    'setting_btn_back': 'assets/smartisan/light/setting_btn_back.png',
    'setting_item_arrow': 'assets/smartisan/light/setting_item_arrow.png',
    'setting_titlebar': 'assets/smartisan/light/setting_titlebar.png',
    'setting_titlebar_shadow': 'assets/smartisan/light/setting_titlebar_shadow.png',
    'settings_bg': 'assets/smartisan/light/settings_bg.png',
    'slide_sep': 'assets/smartisan/light/slide_sep.png',
    'star_fav': 'assets/smartisan/light/star_fav.png',
    'star_normal': 'assets/smartisan/light/star_normal.png',
    'status_bar_bg': 'assets/smartisan/light/status_bar_bg.png',
    'title_bar_bg': 'assets/smartisan/light/title_bar_bg.png',
    'todo_checked': 'assets/smartisan/light/todo_checked.png',
    'todo_unchecked': 'assets/smartisan/light/todo_unchecked.png',
    'weibo_bg': 'assets/smartisan/light/weibo_bg.png',
    'weibo_bg_dark': 'assets/smartisan/light/weibo_bg_dark.png',
    'weibo_bg_nosig': 'assets/smartisan/light/weibo_bg_nosig.png',
    'weibo_bg_nosig_dark': 'assets/smartisan/light/weibo_bg_nosig_dark.png',
  };

  static const Map<String, String> _darkPaths = {
    'bg_slide_recycle': 'assets/smartisan/dark/bg_slide_recycle.png',
    'btn_ai': 'assets/smartisan/dark/btn_ai.png',
    'btn_back': 'assets/smartisan/dark/btn_back.png',
    'btn_create': 'assets/smartisan/dark/btn_create.png',
    'btn_pic': 'assets/smartisan/dark/btn_pic.png',
    'btn_restore': 'assets/smartisan/dark/btn_restore.png',
    'btn_save': 'assets/smartisan/dark/btn_save.png',
    'btn_save_pic': 'assets/smartisan/dark/btn_save_pic.png',
    'btn_settings': 'assets/smartisan/dark/btn_settings.png',
    'btn_share': 'assets/smartisan/dark/btn_share.png',
    'btn_slide_delete': 'assets/smartisan/dark/btn_slide_delete.png',
    'btn_slide_delete_complete': 'assets/smartisan/dark/btn_slide_delete_complete.png',
    'btn_slide_delete_press': 'assets/smartisan/dark/btn_slide_delete_press.png',
    'btn_slide_restore': 'assets/smartisan/dark/btn_slide_restore.png',
    'btn_sort_down': 'assets/smartisan/dark/btn_sort_down.png',
    'btn_sort_up': 'assets/smartisan/dark/btn_sort_up.png',
    'clip_normal': 'assets/smartisan/dark/clip_normal.webp',
    'clip_up': 'assets/smartisan/dark/clip_up.webp',
    'detail_img_bg': 'assets/smartisan/dark/detail_img_bg.png',
    'detail_img_move': 'assets/smartisan/dark/detail_img_move.png',
    'detail_star_checked': 'assets/smartisan/dark/detail_star_checked.png',
    'detail_star_unchecked': 'assets/smartisan/dark/detail_star_unchecked.png',
    'folder_all': 'assets/smartisan/dark/folder_all.png',
    'folder_arrow': 'assets/smartisan/dark/folder_arrow.png',
    'folder_btn': 'assets/smartisan/dark/folder_btn.png',
    'folder_btn_press': 'assets/smartisan/dark/folder_btn_press.png',
    'folder_doc': 'assets/smartisan/dark/folder_doc.png',
    'folder_fav': 'assets/smartisan/dark/folder_fav.png',
    'folder_popup_bg': 'assets/smartisan/dark/folder_popup_bg.png',
    'folder_rename': 'assets/smartisan/dark/folder_rename.png',
    'folder_selected': 'assets/smartisan/dark/folder_selected.png',
    'folder_trash': 'assets/smartisan/dark/folder_trash.png',
    'group_bottom': 'assets/smartisan/dark/group_bottom.png',
    'group_mid': 'assets/smartisan/dark/group_mid.png',
    'group_single': 'assets/smartisan/dark/group_single.png',
    'group_top': 'assets/smartisan/dark/group_top.png',
    'icon_mode_md': 'assets/smartisan/dark/icon_mode_md.png',
    'icon_mode_rtf': 'assets/smartisan/dark/icon_mode_rtf.png',
    'icon_top_checked': 'assets/smartisan/dark/icon_top_checked.png',
    'icon_top_normal': 'assets/smartisan/dark/icon_top_normal.png',
    'list_img_icon': 'assets/smartisan/dark/list_img_icon.png',
    'list_item_bg': 'assets/smartisan/dark/list_item_bg.png',
    'list_item_bg_down': 'assets/smartisan/dark/list_item_bg_down.png',
    'md_btn_center': 'assets/smartisan/dark/md_btn_center.png',
    'md_btn_left': 'assets/smartisan/dark/md_btn_left.png',
    'md_btn_pressed': 'assets/smartisan/dark/md_btn_pressed.png',
    'md_btn_right': 'assets/smartisan/dark/md_btn_right.png',
    'mode_arrow': 'assets/smartisan/dark/mode_arrow.png',
    'note_bg': 'assets/smartisan/dark/note_bg.webp',
    'note_empty': 'assets/smartisan/dark/note_empty.webp',
    'paper_classic_footer': 'assets/smartisan/dark/paper_classic_footer.png',
    'paper_classic_header': 'assets/smartisan/dark/paper_classic_header.png',
    'paper_classic_item': 'assets/smartisan/dark/paper_classic_item.png',
    'paper_light_footer': 'assets/smartisan/dark/paper_light_footer.png',
    'paper_light_header': 'assets/smartisan/dark/paper_light_header.png',
    'paper_light_item': 'assets/smartisan/dark/paper_light_item.png',
    'paper_vintage_footer': 'assets/smartisan/dark/paper_vintage_footer.png',
    'paper_vintage_header': 'assets/smartisan/dark/paper_vintage_header.png',
    'paper_vintage_item': 'assets/smartisan/dark/paper_vintage_item.png',
    'paper_warm_footer': 'assets/smartisan/dark/paper_warm_footer.png',
    'paper_warm_header': 'assets/smartisan/dark/paper_warm_header.png',
    'paper_warm_item': 'assets/smartisan/dark/paper_warm_item.png',
    'pull_sync_01': 'assets/smartisan/dark/pull_sync_01.webp',
    'pull_sync_10': 'assets/smartisan/dark/pull_sync_10.png',
    'pull_sync_20': 'assets/smartisan/dark/pull_sync_20.png',
    'pull_sync_30': 'assets/smartisan/dark/pull_sync_30.png',
    'pull_sync_40': 'assets/smartisan/dark/pull_sync_40.png',
    'pull_sync_50': 'assets/smartisan/dark/pull_sync_50.png',
    'rtf_b': 'assets/smartisan/dark/rtf_b.png',
    'rtf_b_active': 'assets/smartisan/dark/rtf_b_active.png',
    'rtf_center': 'assets/smartisan/dark/rtf_center.png',
    'rtf_center_active': 'assets/smartisan/dark/rtf_center_active.png',
    'rtf_h': 'assets/smartisan/dark/rtf_h.png',
    'rtf_h_active': 'assets/smartisan/dark/rtf_h_active.png',
    'rtf_list': 'assets/smartisan/dark/rtf_list.png',
    'rtf_list_active': 'assets/smartisan/dark/rtf_list_active.png',
    'rtf_quote': 'assets/smartisan/dark/rtf_quote.png',
    'rtf_quote_active': 'assets/smartisan/dark/rtf_quote_active.png',
    'rtf_todo': 'assets/smartisan/dark/rtf_todo.png',
    'rtf_todo_active': 'assets/smartisan/dark/rtf_todo_active.png',
    'search_clear': 'assets/smartisan/dark/search_clear.png',
    'search_field': 'assets/smartisan/dark/search_field.png',
    'search_icon': 'assets/smartisan/dark/search_icon.png',
    'setting_btn_back': 'assets/smartisan/dark/setting_btn_back.png',
    'star_fav': 'assets/smartisan/dark/star_fav.webp',
    'star_normal': 'assets/smartisan/dark/star_normal.webp',
    'status_bar_bg': 'assets/smartisan/dark/status_bar_bg.png',
    'title_bar_bg': 'assets/smartisan/dark/title_bar_bg.png',
  };

  static const Map<String, NinePatchSpec> _lightPatches = {
    'detail_img_bg': NinePatchSpec(width: 270, height: 115, centerSlice: Rect.fromLTRB(145.0, 43.0, 146.0, 44.0), padding: EdgeInsets.fromLTRB(124.0, 22.0, 103.0, 50.0)),
    'dslv_item_shadow': NinePatchSpec(width: 129, height: 109, centerSlice: Rect.fromLTRB(64.0, 51.0, 65.0, 52.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'folder_btn': NinePatchSpec(width: 192, height: 135, centerSlice: Rect.fromLTRB(92.0, 64.0, 100.0, 70.0), padding: EdgeInsets.fromLTRB(24.0, 26.0, 24.0, 25.0)),
    'folder_btn_press': NinePatchSpec(width: 192, height: 135, centerSlice: Rect.fromLTRB(92.0, 64.0, 100.0, 70.0), padding: EdgeInsets.fromLTRB(24.0, 26.0, 24.0, 25.0)),
    'folder_popup_bg': NinePatchSpec(width: 182, height: 82, centerSlice: Rect.fromLTRB(90.0, 31.0, 92.0, 51.0), padding: EdgeInsets.fromLTRB(1.0, 1.0, 1.0, 1.0)),
    'group_bottom': NinePatchSpec(width: 100, height: 180, centerSlice: Rect.fromLTRB(49.0, 1.0, 51.0, 149.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'group_mid': NinePatchSpec(width: 100, height: 180, centerSlice: Rect.fromLTRB(49.0, 1.0, 51.0, 179.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'group_single': NinePatchSpec(width: 100, height: 180, centerSlice: Rect.fromLTRB(49.0, 31.0, 51.0, 149.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'group_top': NinePatchSpec(width: 100, height: 180, centerSlice: Rect.fromLTRB(49.0, 37.0, 51.0, 179.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'header_btn': NinePatchSpec(width: 109, height: 150, centerSlice: Rect.fromLTRB(54.0, 75.0, 55.0, 76.0), padding: EdgeInsets.fromLTRB(54.0, 0.0, 54.0, 0.0)),
    'header_btn_press': NinePatchSpec(width: 109, height: 150, centerSlice: Rect.fromLTRB(54.0, 75.0, 55.0, 76.0), padding: EdgeInsets.fromLTRB(54.0, 0.0, 54.0, 0.0)),
    'list_item_bg': NinePatchSpec(width: 284, height: 226, centerSlice: Rect.fromLTRB(113.0, 88.0, 172.0, 89.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'list_item_bg_down': NinePatchSpec(width: 284, height: 226, centerSlice: Rect.fromLTRB(113.0, 88.0, 172.0, 89.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'md_btn_center': NinePatchSpec(width: 36, height: 128, centerSlice: Rect.fromLTRB(11.0, 9.0, 16.0, 12.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'md_btn_left': NinePatchSpec(width: 36, height: 128, centerSlice: Rect.fromLTRB(11.0, 9.0, 16.0, 12.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'md_btn_pressed': NinePatchSpec(width: 36, height: 128, centerSlice: Rect.fromLTRB(11.0, 9.0, 16.0, 12.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'md_btn_right': NinePatchSpec(width: 36, height: 128, centerSlice: Rect.fromLTRB(11.0, 9.0, 16.0, 12.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'paper_classic_footer': NinePatchSpec(width: 316, height: 144, centerSlice: Rect.fromLTRB(222.0, 63.0, 224.0, 65.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 32.0, 18.0)),
    'paper_classic_header': NinePatchSpec(width: 315, height: 151, centerSlice: Rect.fromLTRB(228.0, 52.0, 230.0, 54.0), padding: EdgeInsets.fromLTRB(115.0, 3.0, 31.0, 0.0)),
    'paper_classic_item': NinePatchSpec(width: 316, height: 126, centerSlice: Rect.fromLTRB(222.0, 45.0, 224.0, 47.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 32.0, 0.0)),
    'paper_light_footer': NinePatchSpec(width: 167, height: 136, centerSlice: Rect.fromLTRB(88.0, 0.0, 155.0, 121.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 31.0, 10.0)),
    'paper_light_header': NinePatchSpec(width: 167, height: 133, centerSlice: Rect.fromLTRB(88.0, 9.0, 155.0, 130.0), padding: EdgeInsets.fromLTRB(112.0, 9.0, 31.0, 0.0)),
    'paper_light_item': NinePatchSpec(width: 167, height: 124, centerSlice: Rect.fromLTRB(88.0, 0.0, 155.0, 121.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 31.0, 0.0)),
    'paper_vintage_footer': NinePatchSpec(width: 712, height: 136, centerSlice: Rect.fromLTRB(88.0, 0.0, 700.0, 121.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 31.0, 10.0)),
    'paper_vintage_header': NinePatchSpec(width: 712, height: 133, centerSlice: Rect.fromLTRB(88.0, 9.0, 700.0, 130.0), padding: EdgeInsets.fromLTRB(112.0, 9.0, 31.0, 0.0)),
    'paper_vintage_item': NinePatchSpec(width: 712, height: 124, centerSlice: Rect.fromLTRB(88.0, 0.0, 700.0, 121.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 31.0, 0.0)),
    'paper_warm_footer': NinePatchSpec(width: 712, height: 136, centerSlice: Rect.fromLTRB(88.0, 0.0, 700.0, 121.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 31.0, 10.0)),
    'paper_warm_header': NinePatchSpec(width: 712, height: 133, centerSlice: Rect.fromLTRB(88.0, 9.0, 700.0, 130.0), padding: EdgeInsets.fromLTRB(113.0, 9.0, 31.0, 0.0)),
    'paper_warm_item': NinePatchSpec(width: 712, height: 124, centerSlice: Rect.fromLTRB(88.0, 0.0, 700.0, 121.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 31.0, 0.0)),
    'popup_window_bg': NinePatchSpec(width: 486, height: 392, centerSlice: Rect.fromLTRB(242.0, 113.0, 245.0, 114.0), padding: EdgeInsets.fromLTRB(72.0, 49.0, 72.0, 80.0)),
    'quote_sign': NinePatchSpec(width: 69, height: 35, centerSlice: Rect.fromLTRB(0.0, 33.0, 69.0, 34.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'quote_sign_dark': NinePatchSpec(width: 69, height: 35, centerSlice: Rect.fromLTRB(0.0, 33.0, 69.0, 34.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_b': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_b_active': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_center': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_center_active': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_h': NinePatchSpec(width: 55, height: 128, centerSlice: Rect.fromLTRB(5.0, 6.0, 6.0, 7.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_h_active': NinePatchSpec(width: 55, height: 128, centerSlice: Rect.fromLTRB(5.0, 6.0, 6.0, 7.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_list': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(1.0, 0.0, 1.0, 0.0)),
    'rtf_list_active': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(1.0, 0.0, 1.0, 0.0)),
    'rtf_quote': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_quote_active': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_todo': NinePatchSpec(width: 55, height: 128, centerSlice: Rect.fromLTRB(5.0, 6.0, 6.0, 7.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_todo_active': NinePatchSpec(width: 55, height: 128, centerSlice: Rect.fromLTRB(5.0, 6.0, 6.0, 7.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'search_field': NinePatchSpec(width: 144, height: 94, centerSlice: Rect.fromLTRB(68.0, 35.0, 76.0, 59.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'weibo_bg': NinePatchSpec(width: 990, height: 398, centerSlice: Rect.fromLTRB(732.0, 120.0, 733.0, 136.0), padding: EdgeInsets.fromLTRB(81.0, 120.0, 81.0, 262.0)),
    'weibo_bg_dark': NinePatchSpec(width: 990, height: 399, centerSlice: Rect.fromLTRB(732.0, 120.0, 733.0, 136.0), padding: EdgeInsets.fromLTRB(81.0, 120.0, 81.0, 263.0)),
    'weibo_bg_nosig': NinePatchSpec(width: 990, height: 398, centerSlice: Rect.fromLTRB(732.0, 120.0, 733.0, 136.0), padding: EdgeInsets.fromLTRB(81.0, 120.0, 81.0, 262.0)),
    'weibo_bg_nosig_dark': NinePatchSpec(width: 990, height: 398, centerSlice: Rect.fromLTRB(732.0, 120.0, 733.0, 136.0), padding: EdgeInsets.fromLTRB(81.0, 120.0, 81.0, 262.0)),
  };

  static const Map<String, NinePatchSpec> _darkPatches = {
    'detail_img_bg': NinePatchSpec(width: 270, height: 115, centerSlice: Rect.fromLTRB(145.0, 43.0, 146.0, 44.0), padding: EdgeInsets.fromLTRB(124.0, 22.0, 103.0, 50.0)),
    'folder_btn': NinePatchSpec(width: 192, height: 135, centerSlice: Rect.fromLTRB(92.0, 64.0, 100.0, 70.0), padding: EdgeInsets.fromLTRB(24.0, 26.0, 24.0, 25.0)),
    'folder_btn_press': NinePatchSpec(width: 192, height: 135, centerSlice: Rect.fromLTRB(92.0, 64.0, 100.0, 70.0), padding: EdgeInsets.fromLTRB(24.0, 26.0, 24.0, 25.0)),
    'folder_popup_bg': NinePatchSpec(width: 182, height: 82, centerSlice: Rect.fromLTRB(90.0, 31.0, 92.0, 51.0), padding: EdgeInsets.fromLTRB(1.0, 1.0, 1.0, 1.0)),
    'group_bottom': NinePatchSpec(width: 100, height: 180, centerSlice: Rect.fromLTRB(49.0, 2.0, 51.0, 150.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'group_mid': NinePatchSpec(width: 100, height: 180, centerSlice: Rect.fromLTRB(49.0, 1.0, 51.0, 179.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'group_single': NinePatchSpec(width: 100, height: 180, centerSlice: Rect.fromLTRB(49.0, 31.0, 51.0, 149.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'group_top': NinePatchSpec(width: 100, height: 180, centerSlice: Rect.fromLTRB(49.0, 37.0, 51.0, 179.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'list_item_bg': NinePatchSpec(width: 284, height: 226, centerSlice: Rect.fromLTRB(113.0, 88.0, 172.0, 89.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'list_item_bg_down': NinePatchSpec(width: 284, height: 226, centerSlice: Rect.fromLTRB(113.0, 88.0, 172.0, 89.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'md_btn_center': NinePatchSpec(width: 36, height: 128, centerSlice: Rect.fromLTRB(11.0, 9.0, 16.0, 12.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'md_btn_left': NinePatchSpec(width: 36, height: 128, centerSlice: Rect.fromLTRB(11.0, 9.0, 16.0, 12.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'md_btn_pressed': NinePatchSpec(width: 36, height: 128, centerSlice: Rect.fromLTRB(11.0, 9.0, 16.0, 12.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'md_btn_right': NinePatchSpec(width: 36, height: 128, centerSlice: Rect.fromLTRB(11.0, 9.0, 16.0, 12.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'paper_classic_footer': NinePatchSpec(width: 316, height: 144, centerSlice: Rect.fromLTRB(222.0, 63.0, 224.0, 65.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 32.0, 18.0)),
    'paper_classic_header': NinePatchSpec(width: 315, height: 151, centerSlice: Rect.fromLTRB(228.0, 52.0, 230.0, 54.0), padding: EdgeInsets.fromLTRB(115.0, 3.0, 31.0, 0.0)),
    'paper_classic_item': NinePatchSpec(width: 316, height: 126, centerSlice: Rect.fromLTRB(222.0, 45.0, 224.0, 47.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 32.0, 0.0)),
    'paper_light_footer': NinePatchSpec(width: 316, height: 144, centerSlice: Rect.fromLTRB(222.0, 63.0, 224.0, 65.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 32.0, 18.0)),
    'paper_light_header': NinePatchSpec(width: 315, height: 151, centerSlice: Rect.fromLTRB(228.0, 52.0, 230.0, 54.0), padding: EdgeInsets.fromLTRB(115.0, 3.0, 31.0, 0.0)),
    'paper_light_item': NinePatchSpec(width: 316, height: 126, centerSlice: Rect.fromLTRB(222.0, 45.0, 224.0, 47.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 32.0, 0.0)),
    'paper_vintage_footer': NinePatchSpec(width: 316, height: 144, centerSlice: Rect.fromLTRB(222.0, 63.0, 224.0, 65.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 32.0, 18.0)),
    'paper_vintage_header': NinePatchSpec(width: 315, height: 151, centerSlice: Rect.fromLTRB(228.0, 52.0, 230.0, 54.0), padding: EdgeInsets.fromLTRB(115.0, 3.0, 31.0, 0.0)),
    'paper_vintage_item': NinePatchSpec(width: 316, height: 126, centerSlice: Rect.fromLTRB(222.0, 45.0, 224.0, 47.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 32.0, 0.0)),
    'paper_warm_footer': NinePatchSpec(width: 316, height: 144, centerSlice: Rect.fromLTRB(222.0, 63.0, 224.0, 65.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 32.0, 18.0)),
    'paper_warm_header': NinePatchSpec(width: 315, height: 151, centerSlice: Rect.fromLTRB(228.0, 52.0, 230.0, 54.0), padding: EdgeInsets.fromLTRB(115.0, 3.0, 31.0, 0.0)),
    'paper_warm_item': NinePatchSpec(width: 316, height: 126, centerSlice: Rect.fromLTRB(222.0, 45.0, 224.0, 47.0), padding: EdgeInsets.fromLTRB(112.0, 0.0, 32.0, 0.0)),
    'rtf_b': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_b_active': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_center': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_center_active': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_h': NinePatchSpec(width: 55, height: 128, centerSlice: Rect.fromLTRB(5.0, 6.0, 6.0, 7.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_h_active': NinePatchSpec(width: 55, height: 128, centerSlice: Rect.fromLTRB(5.0, 6.0, 6.0, 7.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_list': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_list_active': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_quote': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_quote_active': NinePatchSpec(width: 56, height: 128, centerSlice: Rect.fromLTRB(5.0, 5.0, 6.0, 6.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_todo': NinePatchSpec(width: 55, height: 128, centerSlice: Rect.fromLTRB(5.0, 6.0, 6.0, 7.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'rtf_todo_active': NinePatchSpec(width: 55, height: 128, centerSlice: Rect.fromLTRB(5.0, 6.0, 6.0, 7.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
    'search_field': NinePatchSpec(width: 144, height: 94, centerSlice: Rect.fromLTRB(68.0, 35.0, 76.0, 59.0), padding: EdgeInsets.fromLTRB(0.0, 0.0, 0.0, 0.0)),
  };

  static const List<String> trashAnimFrames = [
    'assets/smartisan/trash_anim/frame_01.png',
    'assets/smartisan/trash_anim/frame_06.png',
    'assets/smartisan/trash_anim/frame_09.png',
    'assets/smartisan/trash_anim/frame_10.png',
    'assets/smartisan/trash_anim/frame_13.png',
    'assets/smartisan/trash_anim/frame_16.png',
    'assets/smartisan/trash_anim/frame_19.png',
    'assets/smartisan/trash_anim/frame_21.png',
    'assets/smartisan/trash_anim/frame_23.png',
    'assets/smartisan/trash_anim/frame_25.png',
    'assets/smartisan/trash_anim/frame_26.png',
    'assets/smartisan/trash_anim/frame_27.png',
    'assets/smartisan/trash_anim/frame_28.png',
    'assets/smartisan/trash_anim/frame_29.png',
    'assets/smartisan/trash_anim/frame_30.png',
  ];

  static String path(String key, {required bool isDark}) {
    if (isDark && _darkPaths.containsKey(key)) {
      return _darkPaths[key]!;
    }
    return _lightPaths[key]!;
  }

  static NinePatchSpec? patch(String key, {required bool isDark}) {
    if (isDark && _darkPatches.containsKey(key)) {
      return _darkPatches[key];
    }
    if (isDark && _darkPaths.containsKey(key)) {
      return null;
    }
    return _lightPatches[key];
  }

  static DecorationImage ninePatchDecoration(
    String key, {
    required bool isDark,
    double scale = 3.0,
    FilterQuality filterQuality = FilterQuality.medium,
  }) {
    final p = path(key, isDark: isDark);
    final spec = patch(key, isDark: isDark);
    if (spec == null) {
      return DecorationImage(
        image: ExactAssetImage(p, scale: scale),
        fit: BoxFit.fill,
        filterQuality: filterQuality,
      );
    }
    return DecorationImage(
      image: ExactAssetImage(p, scale: scale),
      centerSlice: spec.logicalSlice(scale),
      fit: BoxFit.fill,
      filterQuality: filterQuality,
    );
  }

  static ImageProvider imageProvider(String key, {required bool isDark, double scale = 3.0}) {
    return ExactAssetImage(path(key, isDark: isDark), scale: scale);
  }

  static List<ImageProvider> preloadProviders(bool isDark) => [
        AssetImage(path('note_bg', isDark: isDark)),
        AssetImage(path('status_bar_bg', isDark: isDark)),
        imageProvider('list_item_bg', isDark: isDark),
        imageProvider('list_item_bg_down', isDark: isDark),
        imageProvider('clip_normal', isDark: isDark),
        imageProvider('clip_up', isDark: isDark),
        imageProvider('star_fav', isDark: isDark),
        imageProvider('star_normal', isDark: isDark),
        imageProvider('header_btn', isDark: isDark),
        imageProvider('header_btn_press', isDark: isDark),
        imageProvider('search_field', isDark: isDark),
        imageProvider('paper_classic_header', isDark: isDark),
        imageProvider('paper_classic_item', isDark: isDark),
        imageProvider('paper_classic_footer', isDark: isDark),
      ];
}
