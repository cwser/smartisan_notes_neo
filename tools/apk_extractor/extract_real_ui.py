#!/usr/bin/env python3
import collections
import io
import json
import struct
import subprocess
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
APK_PATH = ROOT.parent / "锤子便签 - v4.3.2.apk"
ASSETS_OUT = ROOT / "app" / "assets" / "smartisan"
LIGHT_OUT = ASSETS_OUT / "light"
DARK_OUT = ASSETS_OUT / "dark"
TRASH_OUT = ASSETS_OUT / "trash_anim"
DART_OUT = ROOT / "app" / "lib" / "theme" / "smartisan_assets.dart"


def read_string_pool(data: bytes, off: int):
    _, hsize, size, scount, _, flags, sstart, _ = struct.unpack_from("<HHIIIIII", data, off)
    utf8 = bool(flags & (1 << 8))
    offs = struct.unpack_from(f"<{scount}I", data, off + hsize)
    base = off + sstart
    out = []
    for o in offs:
        p = base + o
        if utf8:
            b = data[p]
            p += 1
            if b & 0x80:
                p += 1
            b = data[p]
            p += 1
            if b & 0x80:
                ln = ((b & 0x7F) << 8) | data[p]
                p += 1
            else:
                ln = b
            out.append(data[p : p + ln].decode("utf-8", "replace"))
        else:
            u = struct.unpack_from("<H", data, p)[0]
            p += 2
            if u & 0x8000:
                u = ((u & 0x7FFF) << 16) | struct.unpack_from("<H", data, p)[0]
                p += 2
            out.append(data[p : p + u * 2].decode("utf-16-le", "replace"))
    return out, off + size


def parse_arsc_files(rdata: bytes):
    _, rhsize, _, _ = struct.unpack_from("<HHII", rdata, 0)
    gstrings, pos = read_string_pool(rdata, rhsize)
    files = collections.defaultdict(list)
    while pos < len(rdata):
        ct, hs, sz = struct.unpack_from("<HHI", rdata, pos)
        if ct == 0x0200:
            ts_off, _, ks_off, _ = struct.unpack_from("<IIII", rdata, pos + 268)
            tstrings, _ = read_string_pool(rdata, pos + ts_off)
            kstrings, _ = read_string_pool(rdata, pos + ks_off)
            cpos, end = pos + hs, pos + sz
            while cpos < end:
                t, ths, tsz = struct.unpack_from("<HHI", rdata, cpos)
                if t == 0x0201:
                    tid = rdata[cpos + 8]
                    ecount = struct.unpack_from("<I", rdata, cpos + 12)[0]
                    estart = struct.unpack_from("<I", rdata, cpos + 16)[0]
                    tname = tstrings[tid - 1] if 0 < tid <= len(tstrings) else ""
                    eoffs = struct.unpack_from(f"<{ecount}I", rdata, cpos + ths)
                    ebase = cpos + estart
                    for eo in eoffs:
                        if eo == 0xFFFFFFFF:
                            continue
                        esize, eflags, kidx = struct.unpack_from("<HHI", rdata, ebase + eo)
                        if (eflags & 1) != 0 or kidx >= len(kstrings):
                            continue
                        _, _, dtype, dval = struct.unpack_from("<HBBI", rdata, ebase + eo + esize)
                        if tname in ("drawable", "raw", "mipmap") and dtype == 0x03 and dval < len(gstrings):
                            files[(tname, kstrings[kidx])].append(gstrings[dval])
                cpos += tsz
            break
        pos += sz
    return files


def parse_nine_patch(png_bytes: bytes):
    if png_bytes[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    pos = 8
    w = h = 0
    np_chunk = None
    while pos < len(png_bytes):
        ln, ctype = struct.unpack_from(">I4s", png_bytes, pos)
        chunk = png_bytes[pos + 8 : pos + 8 + ln]
        pos += 12 + ln
        if ctype == b"IHDR":
            w, h = struct.unpack_from(">II", chunk)
        elif ctype == b"npTc":
            np_chunk = chunk
    if np_chunk is None or len(np_chunk) < 32:
        return None
    num_x = np_chunk[1]
    num_y = np_chunk[2]
    pad_l, pad_r, pad_t, pad_b = struct.unpack_from(">IIII", np_chunk, 12)
    x_divs = struct.unpack_from(f">{num_x}I", np_chunk, 32)
    y_divs = struct.unpack_from(f">{num_y}I", np_chunk, 32 + num_x * 4)
    if len(x_divs) < 2 or len(y_divs) < 2:
        return None
    x0, x1 = int(x_divs[0]), int(x_divs[1])
    y0, y1 = int(y_divs[0]), int(y_divs[1])
    if x1 <= x0 or y1 <= y0 or x1 > w or y1 > h:
        return None
    return {
        "w": w,
        "h": h,
        "l": x0,
        "t": y0,
        "r": x1,
        "b": y1,
        "pl": pad_l,
        "pt": pad_t,
        "pr": pad_r,
        "pb": pad_b,
    }


ASSET_MAP = {
    "title_bar_background": "title_bar_bg",
    "status_bar_bg": "status_bar_bg",
    "header_shadow": "header_shadow",
    "header_btn": "header_btn",
    "header_btn_press": "header_btn_press",
    "note_background": "note_bg",
    "note_more_bg": "settings_bg",
    "list_item_bg": "list_item_bg",
    "list_item_bg_down": "list_item_bg_down",
    "dslv_item_shadow": "dslv_item_shadow",
    "note_empty": "note_empty",
    "note_item_clip_normal": "clip_normal",
    "note_item_clip_up": "clip_up",
    "note_item_star_fav": "star_fav",
    "note_item_star_invalid": "star_normal",
    "icon_detail_star_checked": "detail_star_checked",
    "icon_detail_star_unchecked": "detail_star_unchecked",
    "icon_top_checked": "icon_top_checked",
    "icon_top_normal": "icon_top_normal",
    "btn_settings": "btn_settings",
    "btn_back": "btn_back",
    "btn_create": "btn_create",
    "btn_sort_down": "btn_sort_down",
    "btn_sort_up": "btn_sort_up",
    "btn_delete_notes": "btn_delete",
    "btn_share_notes": "btn_share",
    "btn_pic": "btn_pic",
    "btn_ai": "btn_ai",
    "btn_save_notes": "btn_save",
    "btn_restore": "btn_restore",
    "btn_slide_delete_normal": "btn_slide_delete",
    "btn_slide_delete_pressed": "btn_slide_delete_press",
    "btn_slide_restore": "btn_slide_restore",
    "btn_slide_delete_complete": "btn_slide_delete_complete",
    "bg_slide_recycle": "bg_slide_recycle",
    "icon_slide_seperator_recycle": "slide_sep",
    "notes_base_search_field": "search_field",
    "notes_base_search_bar_left_icon": "search_icon",
    "search_bar_clear_btn": "search_clear",
    "popup_window_bg": "popup_window_bg",
    "folder_pop_up_menu_bg": "folder_popup_bg",
    "folder_title_arrow_normal": "folder_arrow",
    "folder_bottom_button_normal": "folder_btn",
    "folder_bottom_button_pressed": "folder_btn_press",
    "folder_selected": "folder_selected",
    "icon_folder_all": "folder_all",
    "icon_folder_favorite": "folder_fav",
    "icon_folder_document": "folder_doc",
    "icon_folder_trash": "folder_trash",
    "icon_folder_rename": "folder_rename",
    "icon_folder_checked": "folder_checked",
    "icon_folder_unchecked": "folder_unchecked",
    "list_item_image_icon": "list_img_icon",
    "detail_note_image_bg": "detail_img_bg",
    "detail_note_item_image_move": "detail_img_move",
    "item_image_btn_unbrella_delete": "img_btn_delete",
    "item_image_btn_unbrella_edit_detail": "img_btn_caption",
    "item_image_btn_unbrella_download_image": "img_btn_download",
    "item_image_btn_unbrella_preview_image": "img_btn_preview",
    "item_image_btn_unbrella_edit_image": "img_btn_edit",
    "popup_window_mode_bg": "popup_mode_bg",
    "ai_close_icon": "ai_close_icon",
    "ai_input_bg": "ai_input_bg",
    "ai_input_close_ic": "ai_input_close_ic",
    "ai_input_go_icon": "ai_input_go_icon",
    "ai_input_go_icon_disable": "ai_input_go_icon_disable",
    "ai_stop_ic": "ai_stop_ic",
    "ai_result_apply_icon": "ai_result_apply_icon",
    "ai_result_cancel_icon": "ai_result_cancel_icon",
    "ai_result_edit_icon": "ai_result_edit_icon",
    "ai_result_refresh_icon": "ai_result_refresh_icon",
    "ai_result_tone_icon": "ai_result_tone_icon",
    "ai_round_btn_shadow": "ai_round_btn_shadow",
    "icon_ai_feat_free_prompt": "ai_feat_free_prompt",
    "icon_ai_feat_expand": "ai_feat_expand",
    "icon_ai_feat_make_longer": "ai_feat_make_longer",
    "icon_ai_feat_make_shorter": "ai_feat_make_shorter",
    "icon_ai_feat_outline": "ai_feat_outline",
    "icon_ai_feat_brainstorm": "ai_feat_brainstorm",
    "icon_ai_feat_polish": "ai_feat_polish",
    "icon_ai_feat_rectify": "ai_feat_rectify",
    "icon_ai_feat_typesetting": "ai_feat_typesetting",
    "icon_ai_feat_keypoint": "ai_feat_keypoint",
    "icon_ai_feat_ideas": "ai_feat_ideas",
    "icon_ai_feat_ad": "ai_feat_ad",
    "dialog_title_close_icon": "dialog_close",
    "dialog_title_back_icon": "dialog_back",
    "dialog_next": "dialog_next",
    "new_dialog_title_bg": "dialog_title_bg",
    "footer_item_bg_top": "footer_item_bg_top",
    "footer_item_bg_bottom": "footer_item_bg_bottom",
    "footer_smartisan": "footer_smartisan",
    "footer_sender_smartisan": "footer_sender_smartisan",
    "footer_sender_some": "footer_sender_some",
    "footer_switch": "footer_switch",
    "easy_password_dot_empty": "pin_dot_empty",
    "easy_password_dot_full": "pin_dot_full",
    "easy_password_dot_error": "pin_dot_error",
    "password_input_text_bg": "pin_input_bg",
    "sm_keypad_shadow": "keypad_shadow",
    "sm_keyboard_0": "pin_key_0",
    "sm_keyboard_0_highlight": "pin_key_0_press",
    "sm_keyboard_1": "pin_key_1",
    "sm_keyboard_1_highlight": "pin_key_1_press",
    "sm_keyboard_2": "pin_key_2",
    "sm_keyboard_2_highlight": "pin_key_2_press",
    "sm_keyboard_3": "pin_key_3",
    "sm_keyboard_3_highlight": "pin_key_3_press",
    "sm_keyboard_4": "pin_key_4",
    "sm_keyboard_4_highlight": "pin_key_4_press",
    "sm_keyboard_5": "pin_key_5",
    "sm_keyboard_5_highlight": "pin_key_5_press",
    "sm_keyboard_6": "pin_key_6",
    "sm_keyboard_6_highlight": "pin_key_6_press",
    "sm_keyboard_7": "pin_key_7",
    "sm_keyboard_7_highlight": "pin_key_7_press",
    "sm_keyboard_8": "pin_key_8",
    "sm_keyboard_8_highlight": "pin_key_8_press",
    "sm_keyboard_9": "pin_key_9",
    "sm_keyboard_9_highlight": "pin_key_9_press",
    "sm_keyboard_blank": "pin_key_blank",
    "sm_keyboard_blank_highlight": "pin_key_blank_press",
    "sm_keyboard_delete": "pin_key_del",
    "sm_keyboard_delete_highlight": "pin_key_del_press",
    "title_bar_shadow": "title_bar_shadow",
    "mixed_view_light_header_bg": "paper_light_header",
    "mixed_view_light_item_bg": "paper_light_item",
    "mixed_view_light_footer_bg": "paper_light_footer",
    "mixed_view_header_bg": "paper_classic_header",
    "mixed_view_item_bg": "paper_classic_item",
    "mixed_view_footer_bg": "paper_classic_footer",
    "mixed_view_dark_header_bg": "paper_warm_header",
    "mixed_view_dark_item_bg": "paper_warm_item",
    "mixed_view_dark_footer_bg": "paper_warm_footer",
    "mixed_view_darkest_header_bg": "paper_vintage_header",
    "mixed_view_darkest_item_bg": "paper_vintage_item",
    "mixed_view_darkest_footer_bg": "paper_vintage_footer",
    "rtf_header_normal": "rtf_h",
    "rtf_header_active": "rtf_h_active",
    "rtf_bold_normal": "rtf_b",
    "rtf_bold_active": "rtf_b_active",
    "rtf_center_normal": "rtf_center",
    "rtf_center_active": "rtf_center_active",
    "rtf_gtasks_normal": "rtf_todo",
    "rtf_gtasks_active": "rtf_todo_active",
    "rtf_list_normal": "rtf_list",
    "rtf_list_active": "rtf_list_active",
    "rtf_quot_normal": "rtf_quote",
    "rtf_quot_active": "rtf_quote_active",
    "rtf_icon_gtasks": "todo_unchecked",
    "rtf_icon_gtasks_light": "todo_checked",
    "md_bg_normal_left": "md_btn_left",
    "md_bg_normal_center": "md_btn_center",
    "md_bg_normal_right": "md_btn_right",
    "md_bg_pressed": "md_btn_pressed",
    "icon_mode_markdown": "icon_mode_md",
    "icon_mode_rtf": "icon_mode_rtf",
    "icon_mode_normal": "icon_mode_normal",
    "icon_detail_mode_rtf": "icon_detail_mode_rtf",
    "icon_detail_mode_md": "icon_detail_mode_md",
    "icon_detail_mode_arrow_normal": "mode_arrow",
    "detail_all_folder_btn_bg_normal": "detail_folder_all",
    "detail_all_folder_btn_bg_pressed": "detail_folder_all_press",
    "detail_other_folder_btn_bg_normal": "detail_folder_other",
    "detail_other_folder_btn_bg_pressed": "detail_folder_other_press",
    "detail_star_folder_btn_bg_normal": "detail_folder_star",
    "detail_star_folder_btn_bg_pressed": "detail_folder_star_press",
    "bottom_sheet_title_bar_bg": "sheet_title_bg",
    "bottom_sheet_title_bar_upper_shadow": "sheet_title_shadow",
    "bottom_sheet_title_line": "sheet_title_line",
    "standard_btn_normal": "small_btn_normal",
    "standard_btn_pressed": "small_btn_press",
    "long_btn_gray_normal": "long_btn_gray",
    "long_btn_gray_pressed": "long_btn_gray_press",
    "long_btn_highlight_normal": "long_btn_blue",
    "long_btn_highlight_pressed": "long_btn_blue_press",
    "long_btn_red_normal": "long_btn_red",
    "long_btn_red_pressed": "long_btn_red_press",
    "long_btn_shadow_normal": "long_btn_shadow",
    "weibo_background": "weibo_bg",
    "weibo_background_dark": "weibo_bg_dark",
    "weibo_background_nosignature": "weibo_bg_nosig",
    "weibo_background_nosignature_dark": "weibo_bg_nosig_dark",
    "notes_launcher": "notes_launcher",
    **{f"pull_refresh_anim_{i:02d}": f"pull_sync_{i:02d}" for i in range(1, 71)},
    "group_list_top": "group_top",
    "group_list_mid": "group_mid",
    "group_list_bottom": "group_bottom",
    "group_list_single": "group_single",
    "list_arrow": "list_arrow",
    "setting_titlebar": "setting_titlebar",
    "setting_btn_back": "setting_btn_back",
    "setting_titlebar_shadow": "setting_titlebar_shadow",
    "setting_item_arrow": "setting_item_arrow",
    "note_quote_editing_sign": "quote_sign",
    "note_quote_editing_sign_dark": "quote_sign_dark",
    "btn_save_pic": "btn_save_pic",
}


def extract_skin(z: zipfile.ZipFile, out_dir: Path):
    if out_dir.exists():
        for f in out_dir.iterdir():
            if f.is_file():
                f.unlink()
    out_dir.mkdir(parents=True, exist_ok=True)
    fmap = parse_arsc_files(z.read("resources.arsc"))
    names = set(z.namelist())
    paths_out = {}
    patches_out = {}
    for res_name, key in ASSET_MAP.items():
        cands = [
            p for p in fmap.get(("drawable", res_name), [])
            if p in names and (p.endswith(".png") or p.endswith(".webp"))
        ]
        if not cands:
            continue
        best = max(cands, key=lambda p: z.getinfo(p).file_size)
        raw = z.read(best)
        ext = ".webp" if best.endswith(".webp") else ".png"
        out_file = out_dir / f"{key}{ext}"
        out_file.write_bytes(raw)
        rel = f"assets/smartisan/{out_dir.name}/{key}{ext}"
        paths_out[key] = rel
        if ext == ".png":
            np = parse_nine_patch(raw)
            if np:
                patches_out[key] = np
    return paths_out, patches_out, fmap


def update_platform_icons(launcher_png: Path):
    android_res = ROOT / "app" / "android" / "app" / "src" / "main" / "res"
    for folder, sz in {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }.items():
        subprocess.run(
            ["sips", "-z", str(sz), str(sz), str(launcher_png), "--out", str(android_res / folder / "ic_launcher.png")],
            check=True,
            stdout=subprocess.DEVNULL,
        )

    ios_dir = ROOT / "app" / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    for name, sz in {
        "Icon-App-20x20@1x.png": 20, "Icon-App-20x20@2x.png": 40, "Icon-App-20x20@3x.png": 60,
        "Icon-App-29x29@1x.png": 29, "Icon-App-29x29@2x.png": 58, "Icon-App-29x29@3x.png": 87,
        "Icon-App-40x40@1x.png": 40, "Icon-App-40x40@2x.png": 80, "Icon-App-40x40@3x.png": 120,
        "Icon-App-60x60@2x.png": 120, "Icon-App-60x60@3x.png": 180,
        "Icon-App-76x76@1x.png": 76, "Icon-App-76x76@2x.png": 152,
        "Icon-App-83.5x83.5@2x.png": 167, "Icon-App-1024x1024@1x.png": 1024,
    }.items():
        subprocess.run(
            ["sips", "-z", str(sz), str(sz), str(launcher_png), "--out", str(ios_dir / name)],
            check=True,
            stdout=subprocess.DEVNULL,
        )

    mac_dir = ROOT / "app" / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    for sz in (16, 32, 64, 128, 256, 512, 1024):
        subprocess.run(
            ["sips", "-z", str(sz), str(sz), str(launcher_png), "--out", str(mac_dir / f"app_icon_{sz}.png")],
            check=True,
            stdout=subprocess.DEVNULL,
        )


def generate_dart(light_paths, dark_paths, light_patches, dark_patches, trash_frames):
    lines = [
        "import 'package:flutter/widgets.dart';",
        "",
        "class NinePatchSpec {",
        "  const NinePatchSpec({",
        "    required this.width,",
        "    required this.height,",
        "    required this.centerSlice,",
        "    required this.padding,",
        "    this.scale = 3.0,",
        "  });",
        "",
        "  final int width;",
        "  final int height;",
        "  final Rect centerSlice;",
        "  final EdgeInsets padding;",
        "  final double scale;",
        "",
        "  Rect logicalSlice([double? overrideScale]) {",
        "    final s = overrideScale ?? scale;",
        "    var l = centerSlice.left <= 0 ? 1.0 : centerSlice.left;",
        "    var t = centerSlice.top <= 0 ? 1.0 : centerSlice.top;",
        "    var r = centerSlice.right >= width ? (width - 1.0) : centerSlice.right;",
        "    var b = centerSlice.bottom >= height ? (height - 1.0) : centerSlice.bottom;",
        "    if (r <= l) {",
        "      if (l > 1.0) {",
        "        l -= 1.0;",
        "      } else {",
        "        r = (l + 1.0).clamp(1.0, width - 1.0);",
        "      }",
        "    }",
        "    if (b <= t) {",
        "      if (t > 1.0) {",
        "        t -= 1.0;",
        "      } else {",
        "        b = (t + 1.0).clamp(1.0, height - 1.0);",
        "      }",
        "    }",
        "    return Rect.fromLTRB(l / s, t / s, r / s, b / s);",
        "  }",
        "",
        "  EdgeInsets logicalPadding([double? overrideScale]) {",
        "    final s = overrideScale ?? scale;",
        "    return EdgeInsets.fromLTRB(",
        "      padding.left / s,",
        "      padding.top / s,",
        "      padding.right / s,",
        "      padding.bottom / s,",
        "    );",
        "  }",
        "",
        "  double get minLogicalWidth => (width - centerSlice.width) / scale;",
        "  double get minLogicalHeight => (height - centerSlice.height) / scale;",
        "}",
        "",
        "class SmartisanAssets {",
        "  static const Map<String, String> _lightPaths = {",
    ]
    for k, v in sorted(light_paths.items()):
        lines.append(f"    '{k}': '{v}',")
    lines.append("  };")
    lines.append("")
    lines.append("  static const Map<String, String> _darkPaths = {")
    for k, v in sorted(dark_paths.items()):
        lines.append(f"    '{k}': '{v}',")
    lines.append("  };")
    lines.append("")
    lines.append("  static const Map<String, NinePatchSpec> _lightPatches = {")
    for k, np in sorted(light_patches.items()):
        lines.append(
            f"    '{k}': NinePatchSpec(width: {np['w']}, height: {np['h']}, "
            f"centerSlice: Rect.fromLTRB({np['l']}.0, {np['t']}.0, {np['r']}.0, {np['b']}.0), "
            f"padding: EdgeInsets.fromLTRB({np['pl']}.0, {np['pt']}.0, {np['pr']}.0, {np['pb']}.0)),"
        )
    lines.append("  };")
    lines.append("")
    lines.append("  static const Map<String, NinePatchSpec> _darkPatches = {")
    for k, np in sorted(dark_patches.items()):
        lines.append(
            f"    '{k}': NinePatchSpec(width: {np['w']}, height: {np['h']}, "
            f"centerSlice: Rect.fromLTRB({np['l']}.0, {np['t']}.0, {np['r']}.0, {np['b']}.0), "
            f"padding: EdgeInsets.fromLTRB({np['pl']}.0, {np['pt']}.0, {np['pr']}.0, {np['pb']}.0)),"
        )
    lines.append("  };")
    lines.append("")
    lines.append("  static const List<String> trashAnimFrames = [")
    for f in trash_frames:
        lines.append(f"    '{f}',")
    lines.append("  ];")
    lines.append("")
    lines.append("  static const List<String> pullSyncKeys = [")
    for k in sorted(k for k in light_paths if k.startswith("pull_sync_")):
        lines.append(f"    '{k}',")
    lines.append("  ];")
    lines.extend([
        "",
        "  static String path(String key, {required bool isDark}) {",
        "    if (isDark && _darkPaths.containsKey(key)) {",
        "      return _darkPaths[key]!;",
        "    }",
        "    return _lightPaths[key]!;",
        "  }",
        "",
        "  static NinePatchSpec? patch(String key, {required bool isDark}) {",
        "    if (isDark && _darkPatches.containsKey(key)) {",
        "      return _darkPatches[key];",
        "    }",
        "    if (isDark && _darkPaths.containsKey(key)) {",
        "      return null;",
        "    }",
        "    return _lightPatches[key];",
        "  }",
        "",
        "  static DecorationImage ninePatchDecoration(",
        "    String key, {",
        "    required bool isDark,",
        "    double scale = 3.0,",
        "    FilterQuality filterQuality = FilterQuality.medium,",
        "  }) {",
        "    final p = path(key, isDark: isDark);",
        "    final spec = patch(key, isDark: isDark);",
        "    if (spec == null) {",
        "      return DecorationImage(",
        "        image: ExactAssetImage(p, scale: scale),",
        "        fit: BoxFit.fill,",
        "        filterQuality: filterQuality,",
        "      );",
        "    }",
        "    return DecorationImage(",
        "      image: ExactAssetImage(p, scale: scale),",
        "      centerSlice: spec.logicalSlice(scale),",
        "      fit: BoxFit.fill,",
        "      filterQuality: filterQuality,",
        "    );",
        "  }",
        "",
        "  static ImageProvider imageProvider(String key, {required bool isDark, double scale = 3.0}) {",
        "    return ExactAssetImage(path(key, isDark: isDark), scale: scale);",
        "  }",
        "",
        "  static List<ImageProvider> preloadProviders(bool isDark) => [",
        "        AssetImage(path('note_bg', isDark: isDark)),",
        "        AssetImage(path('status_bar_bg', isDark: isDark)),",
        "        imageProvider('list_item_bg', isDark: isDark),",
        "        imageProvider('list_item_bg_down', isDark: isDark),",
        "        imageProvider('clip_normal', isDark: isDark),",
        "        imageProvider('clip_up', isDark: isDark),",
        "        imageProvider('star_fav', isDark: isDark),",
        "        imageProvider('star_normal', isDark: isDark),",
        "        imageProvider('header_btn', isDark: isDark),",
        "        imageProvider('header_btn_press', isDark: isDark),",
        "        imageProvider('search_field', isDark: isDark),",
        "        imageProvider('paper_classic_header', isDark: isDark),",
        "        imageProvider('paper_classic_item', isDark: isDark),",
        "        imageProvider('paper_classic_footer', isDark: isDark),",
        "        imageProvider('detail_folder_all', isDark: isDark),",
        "        imageProvider('icon_detail_mode_rtf', isDark: isDark),",
        "        imageProvider('dslv_item_shadow', isDark: isDark),",
        "      ];",
        "}",
        "",
    ])
    DART_OUT.write_text("\n".join(lines), encoding="utf-8")


def main():
    for old_f in ASSETS_OUT.glob("*.png"):
        old_f.unlink()

    with zipfile.ZipFile(APK_PATH) as z:
        light_paths, light_patches, lmap = extract_skin(z, LIGHT_OUT)
        with zipfile.ZipFile(io.BytesIO(z.read("assets/dark_skin.zip"))) as dz:
            dark_paths, dark_patches, _ = extract_skin(dz, DARK_OUT)

        if TRASH_OUT.exists():
            for f in TRASH_OUT.iterdir():
                if f.is_file():
                    f.unlink()
        TRASH_OUT.mkdir(parents=True, exist_ok=True)
        names = set(z.namelist())
        trash_frames = []
        for i in range(1, 31):
            k = f"title_bar_del_btn_mov_{i:04d}"
            cands = [p for p in lmap.get(("drawable", k), []) if p in names]
            if cands:
                best = max(cands, key=lambda p: z.getinfo(p).file_size)
                fname = f"frame_{i:02d}.png"
                (TRASH_OUT / fname).write_bytes(z.read(best))
                trash_frames.append(f"assets/smartisan/trash_anim/{fname}")

    update_platform_icons(LIGHT_OUT / "notes_launcher.png")
    generate_dart(light_paths, dark_paths, light_patches, dark_patches, trash_frames)
    print(
        f"Generated smartisan_assets.dart: light={len(light_paths)} ({len(light_patches)} 9-patch), "
        f"dark={len(dark_paths)} ({len(dark_patches)} 9-patch), trash_frames={len(trash_frames)}"
    )


if __name__ == "__main__":
    main()
