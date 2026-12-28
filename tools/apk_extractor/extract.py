#!/usr/bin/env python3
"""
Extract exact Smartisan Notes v4.3.2 design tokens (colors, dimens, animations)
and sample signature texture assets from the local reference APK.
"""
import collections
import io
import json
import os
import struct
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
APK_PATH = ROOT.parent / "锤子便签 - v4.3.2.apk"
DOCS_OUT = ROOT / "docs" / "design-tokens.json"
ASSETS_OUT = ROOT / "app" / "assets" / "smartisan"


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


def parse_arsc(rdata: bytes):
    _, rhsize, _, _ = struct.unpack_from("<HHII", rdata, 0)
    gstrings, pos = read_string_pool(rdata, rhsize)
    colors, dimens, ints = {}, {}, {}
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
                        k = kstrings[kidx]
                        _, _, dtype, dval = struct.unpack_from("<HBBI", rdata, ebase + eo + esize)
                        if tname == "color" and dtype in (0x1C, 0x1D, 0x1E, 0x1F):
                            colors.setdefault(k, f"#{dval:08X}")
                        elif tname == "dimen" and dtype == 0x05:
                            mantissa = dval >> 8
                            if mantissa >= (1 << 23):
                                mantissa -= 1 << 24
                            radix = (dval >> 4) & 0x3
                            val = mantissa / (1 << [0, 7, 15, 23][radix])
                            units = ["px", "dp", "sp", "pt", "in", "mm"]
                            u = units[dval & 0xF] if (dval & 0xF) < len(units) else "px"
                            dimens.setdefault(k, f"{val:.1f}{u}")
                        elif tname == "integer" and dtype == 0x10:
                            ints.setdefault(k, dval)
                        elif tname in ("drawable", "raw", "mipmap") and dtype == 0x03 and dval < len(gstrings):
                            files[(tname, k)].append(gstrings[dval])
                cpos += tsz
            break
        pos += sz
    return colors, dimens, ints, files


def sample_png_info(png_bytes: bytes):
    """Parse PNG IHDR dimensions without requiring Pillow."""
    if png_bytes[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    w, h, bd, ct = struct.unpack_from(">IIBB", png_bytes, 16)
    return {"width": w, "height": h, "bit_depth": bd, "color_type": ct}


def main():
    if not APK_PATH.exists():
        print(f"APK not found at {APK_PATH}", file=sys.stderr)
        sys.exit(1)

    DOCS_OUT.parent.mkdir(parents=True, exist_ok=True)
    ASSETS_OUT.mkdir(parents=True, exist_ok=True)

    with zipfile.ZipFile(APK_PATH) as z:
        lc, ld, li, lfiles = parse_arsc(z.read("resources.arsc"))
        with zipfile.ZipFile(io.BytesIO(z.read("assets/dark_skin.zip"))) as dz:
            dc, dd, di, _ = parse_arsc(dz.read("resources.arsc"))

        # Signature assets to extract for personal reference / textures
        extract_targets = {
            ("drawable", "header"): "header_tile.png",
            ("drawable", "header_shadow"): "header_shadow.png",
            ("drawable", "note_item_clip_normal"): "clip_normal.png",
            ("drawable", "note_item_clip_up"): "clip_up.png",
            ("drawable", "note_item_clip_up_dark"): "clip_up_dark.png",
            ("drawable", "note_item_star_fav"): "star_fav.png",
            ("drawable", "note_item_star_invalid"): "star_normal.png",
            ("drawable", "mixed_view_light_header_bg"): "paper_light.png",
            ("drawable", "mixed_view_header_bg"): "paper_classic.png",
            ("drawable", "mixed_view_dark_header_bg"): "paper_warm_dark.png",
            ("drawable", "mixed_view_darkest_header_bg"): "paper_darkest.png",
            ("raw", "time_picker"): "sfx_tick.ogg",
        }

        extracted_meta = {}
        namelist = set(z.namelist())
        for key, out_name in extract_targets.items():
            candidates = [p for p in lfiles.get(key, []) if p in namelist]
            if not candidates:
                continue
            # Pick largest (highest DPI) variant
            best = max(candidates, key=lambda p: z.getinfo(p).file_size)
            raw = z.read(best)
            out_path = ASSETS_OUT / out_name
            out_path.write_bytes(raw)
            info = {"source": best, "bytes": len(raw)}
            if out_name.endswith(".png"):
                png_meta = sample_png_info(raw)
                if png_meta:
                    info.update(png_meta)
            extracted_meta[out_name] = info

        # Curated canonical Smartisan Notes tokens
        tokens = {
            "source_apk": APK_PATH.name,
            "palette": {
                "light": {
                    "window_bg": lc.get("window_bg_color", "#FFF9F5EC"),
                    "paper_classic": "#FFF9F5EC",
                    "paper_light": "#FFFCFBF7",
                    "paper_warm": "#FFF3EBD9",
                    "paper_rag": lc.get("rag_background", "#FFFAF7EF"),
                    "titlebar_bg": lc.get("status_bar_color", "#FF786353"),
                    "titlebar_text_shadow": lc.get("action_bar_text_shadow_color", "#FF453D3B"),
                    "titlebar_text": lc.get("title_bar_app_name_color", "#FFFFFFFF"),
                    "delete_wood_bg": lc.get("delete_note_animation_temp_background_color", "#FF613B24"),
                    "list_title": lc.get("font_list_title", "#FF5C3C2A"),
                    "body_text": lc.get("rft_normal_text_color", "#FF66523D"),
                    "quote_text": lc.get("detail_note_quote_text_color", "#FF9E836C"),
                    "time_text": lc.get("font_time_list", "#705C3C2A"),
                    "folder_text": lc.get("font_folder", "#A85C3C2A"),
                    "cursor": lc.get("cursor_color", "#FFAB8A72"),
                    "selection_bg": lc.get("font_select_color_bg", "#335C3C2A"),
                    "divider": lc.get("list_divider_color", "#14000000"),
                    "markdown_accent": lc.get("markdown_keyboard_btn_color", "#FF95AC3E"),
                    "markdown_accent_pressed": lc.get("markdown_keyboard_btn_pressed_color", "#FF7D9812"),
                    "search_match": lc.get("font_search_match", "#FFE65C53"),
                    "fav_star": lc.get("fav_star_color", "#FFFFDD33"),
                    "pull_refresh_text": lc.get("pull_refresh_text_color", "#FF9A7F6B"),
                    "link_blue": lc.get("commonres_hyperlink_text_color", "#FF5C89F2"),
                    "warning_red": lc.get("state_tip_banner_text_color_err", "#FFCC3E39"),
                    "success_green": lc.get("succeed_text_color", "#FF79AD31"),
                },
                "dark": {
                    "window_bg": dc.get("rag_background", "#FF1C1A1C"),
                    "paper_dark": "#FF1C1A1C",
                    "paper_obsidian": "#FF121112",
                    "surface_elevated": dc.get("commonres_dialog_bg", "#FF272527"),
                    "titlebar_bg": dc.get("status_bar_color", "#FF201E20"),
                    "titlebar_text_shadow": dc.get("action_bar_text_shadow_color", "#FF453D3B"),
                    "titlebar_text": dc.get("title_bar_app_name_color", "#FFCFCFCF"),
                    "delete_wood_bg": "#FF4A2C1A",
                    "list_title": dc.get("font_list_title", "#FFCFCFCF"),
                    "body_text": dc.get("editor_text_color", "#FFCFCFCF"),
                    "quote_text": dc.get("detail_note_quote_text_color", "#FFACACAC"),
                    "time_text": dc.get("font_time_list", "#FF696969"),
                    "folder_text": dc.get("font_folder", "#FF828282"),
                    "cursor": dc.get("detail_note_text_cursor_color", "#FFEDEDED"),
                    "selection_bg": dc.get("font_select_color_bg", "#FF272527"),
                    "divider": dc.get("list_divider_color", "#FF3D3D3D"),
                    "markdown_accent": dc.get("markdown_keyboard_btn_color", "#FF98BF6F"),
                    "markdown_accent_pressed": "#FF7FA854",
                    "search_match": dc.get("font_search_match", "#FFE65C53"),
                    "fav_star": "#FFFFDD33",
                    "pull_refresh_text": dc.get("pull_refresh_text_color", "#FFCFCFCF"),
                    "link_blue": dc.get("commonres_hyperlink_text_color", "#FF4274D6"),
                    "warning_red": dc.get("state_tip_banner_text_color_err", "#FFFF5D52"),
                    "success_green": "#FF79AD31",
                },
            },
            "dimensions": {
                "titlebar_height": ld.get("titlebar_height", "48.0dp"),
                "detail_padding_left": ld.get("detail_notes_text_padding_left", "39.0dp"),
                "detail_padding_right": ld.get("detail_notes_text_padding_right", "18.0dp"),
                "detail_text_size": ld.get("detail_notes_text_size", "16.0sp"),
                "detail_title_size": ld.get("detail_notes_title_size", "18.0sp"),
                "detail_quote_size": ld.get("detail_notes_quote_text_size", "14.0sp"),
                "detail_image_caption_size": ld.get("detail_notes_image_describe_text_size", "15.0sp"),
                "list_title_size": ld.get("list_detail_text_size", "16.5sp"),
                "detail_time_size": ld.get("detail_time_text_size", "10.0dp"),
                "folder_item_min_height": ld.get("folder_item_mini_height", "44.0dp"),
                "folder_item_text_size": ld.get("folder_item_text_size", "15.0sp"),
            },
            "animations_ms": {
                "list_adjust_item": li.get("note_list_adjust_item_animation_duration", 200),
                "page_transit_3d": li.get("transit_duration", 300),
                "bottom_sheet_slide": li.get("bottom_sheet_slide_duration", 150),
                "nav_transition": li.get("config_navAnimTime", 150),
                "long_press_drag": li.get("config_smartkey_long_press_timeout", 300),
                "password_show": li.get("show_password_duration", 200),
                "password_hide": li.get("hide_password_duration", 320),
            },
            "extracted_assets": extracted_meta,
        }

        DOCS_OUT.write_text(json.dumps(tokens, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"Wrote {DOCS_OUT}")
        print(f"Extracted {len(extracted_meta)} signature assets to {ASSETS_OUT}:")
        for k, v in extracted_meta.items():
            print(f"  - {k}: {v}")


if __name__ == "__main__":
    main()
