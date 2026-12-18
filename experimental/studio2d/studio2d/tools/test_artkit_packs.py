import json
import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent / "artkit"))
import aseprite  # noqa: E402
import packs  # noqa: E402

# An optional local art pack; its tests skip when it is absent.
TEMPLE = Path(__file__).resolve().parents[2] / "local" / "packs" / "temple"


def ase_string(text):
    raw = text.encode()
    return struct.pack("<H", len(raw)) + raw


def chunk(kind, body):
    return struct.pack("<IH", len(body) + 6, kind) + body


def layer(name, opacity=255, visible=True):
    return chunk(0x2004, struct.pack("<HHHHHHB3s", 1 if visible else 0, 0, 0, 0, 0, 0, opacity, b"") + ase_string(name))


def cel(index, x, y, pixels=None, link=None):
    head = struct.pack("<HhhBHh5s", index, x, y, 255, 1 if link is not None else 2, 0, b"")
    if link is not None:
        return chunk(0x2005, head + struct.pack("<H", link))
    h, w = pixels.shape[:2]
    return chunk(0x2005, head + struct.pack("<HH", w, h) + zlib.compress(pixels.tobytes()))


def write_ase(path, width, height, frames):
    """frames: [(duration, [chunk bytes])]."""
    body = b""
    for duration, chunks in frames:
        data = b"".join(chunks)
        body += struct.pack("<IHHH2sI", 16 + len(data), 0xF1FA, len(chunks), duration, b"", len(chunks)) + data
    header = struct.pack("<IHHHHHIH", 128 + len(body), 0xA5E0, len(frames), width, height, 32, 1, 100)
    path.write_bytes(header + b"\0" * (128 - len(header)) + body)


def block(w, h, colour):
    pixels = np.zeros((h, w, 4), np.uint8)
    pixels[:, :] = colour
    return pixels


class AsepriteTests(unittest.TestCase):
    def setUp(self):
        self.path = Path(tempfile.mkdtemp()) / "Cultist9_Walk_left.aseprite"
        shadow, body = block(8, 2, (0, 0, 0, 255)), block(4, 6, (200, 40, 40, 255))
        write_ase(self.path, 16, 16, [
            (120, [layer("shadow", opacity=128), layer("body"), cel(0, 4, 12, shadow), cel(1, 6, 6, body)]),
            (80, [cel(0, 0, 0, link=0), cel(1, 7, 6, body)]),
        ])

    def test_frames_durations_and_layers(self):
        sprite = aseprite.read(self.path)
        self.assertEqual((sprite.width, sprite.height, sprite.durations), (16, 16, [120, 80]))
        self.assertEqual([layer["name"] for layer in sprite.layers], ["shadow", "body"])
        first, second = aseprite.frame(sprite, 0), aseprite.frame(sprite, 1)
        self.assertEqual(tuple(first[8, 6]), (200, 40, 40, 255), "the body draws over the shadow")
        self.assertEqual(first[13, 4, 3], 128, "layer opacity scales the shadow")
        self.assertEqual(second[13, 4, 3], 128, "a linked cel repeats the frame it links to")
        self.assertEqual(tuple(second[8, 10]), (200, 40, 40, 255), "the body moved one pixel right")

    def test_the_palette_is_kept(self):
        palette = chunk(0x2019, struct.pack("<III8s", 2, 0, 1, b"") + struct.pack("<HBBBB", 0, 10, 20, 30, 255)
                        + struct.pack("<HBBBB", 1, 40, 50, 60, 128) + ase_string("glow"))
        path = Path(tempfile.mkdtemp()) / "palette.aseprite"
        write_ase(path, 8, 8, [(100, [palette, layer("body"), cel(0, 0, 0, block(2, 2, (10, 20, 30, 255)))])])
        self.assertEqual(aseprite.read(path).palette, {0: (10, 20, 30, 255), 1: (40, 50, 60, 128)})

    def test_hit_slices_give_collision_rectangles(self):
        hit = chunk(0x2022, struct.pack("<III", 1, 2, 0) + ase_string("barrel.hit")
                    + struct.pack("<IiiII", 0, 3, 10, 10, 5) + struct.pack("<ii", 5, 4))
        label = chunk(0x2022, struct.pack("<III", 1, 0, 0) + ase_string("barrel") + struct.pack("<IiiII", 0, 0, 0, 16, 16))
        path = Path(tempfile.mkdtemp()) / "barrel.aseprite"
        write_ase(path, 16, 16, [(100, [layer("body"), cel(0, 0, 0, block(16, 16, (90, 60, 30, 255))), hit, label])])
        sprite = aseprite.read(path)
        self.assertEqual(sprite.slices[0]["pivot"], (5, 4), "a slice keeps its pivot")
        self.assertEqual(aseprite.hits(sprite), {"barrel": [3, 10, 10, 5]}, "only .hit slices are collision")

    def test_a_shadow_layer_can_be_left_out(self):
        plain = aseprite.frame(aseprite.read(self.path), 0, skip={"shadow"})
        self.assertEqual(plain[13, 4, 3], 0)
        self.assertEqual(plain[8, 6, 3], 255)

    def test_names_give_character_state_and_facing(self):
        self.assertEqual(packs.character_name(self.path), ("Cultist9", "walk", "left"))
        self.assertEqual(packs.character_name(Path("Discoverer1_bends_over.aseprite")), ("Discoverer1", "bends_over", "front"))
        self.assertEqual(packs.variant_group("Bones_shadow1_12"), "Bones_shadow1")
        self.assertEqual(packs.variant_group("Bones_shadow2_4-1"), "Bones_shadow2")


class PackTests(unittest.TestCase):
    def test_lockstep_tiles_form_one_clip(self):
        islands = [{"cells": [(0, 0), (1, 0)]}, {"cells": [(5, 0)]}]
        animated = {
            0: [(0, 100), (2, 100)],
            1: [(1, 100), (3, 100)],
            5: [(5, 100), (7, 150)],
        }
        clips = packs.lockstep(animated, 10, islands)
        self.assertEqual([clip["cells"] for clip in clips], [["0:0", "1:0"], ["5:0"]])
        self.assertEqual(clips[0]["shifts"], [[0, 0], [2, 0]])

    def test_a_cell_empty_in_the_first_frame_joins_the_clip_beside_it(self):
        lid = {tile: [(tile, 150), (tile + 2, 150)] for tile in (0, 10, 4, 5, 6)}
        islands = [{"cells": [(0, 1)]}, {"cells": [(4, 0)]}, {"cells": [(6, 0)]}]
        clips = packs.lockstep(lid, 10, islands)
        self.assertEqual([clip["cells"] for clip in clips], [["0:0", "0:1"], ["4:0"], ["5:0"], ["6:0"]],
                         "the lid cell joins its chest; a cell between two clips stays alone")

    def test_touching_empty_cells_move_as_one_run(self):
        chest = {tile: [(tile, 150), (tile + 3, 150)] for tile in (0, 1, 2, 20, 21, 22, 7, 8)}
        islands = [{"cells": [(0, 1), (1, 1), (2, 1)]}]
        clips = packs.lockstep(chest, 20, islands)
        self.assertEqual([clip["cells"] for clip in clips], [["0:0", "1:0", "2:0", "0:1", "1:1", "2:1"], ["7:0", "8:0"]],
                         "three lid cells join one chest; a run beside no clip is one clip")

    def test_frames_are_found_in_the_packs_export(self):
        folder = Path(tempfile.mkdtemp())
        a, b = block(8, 8, (10, 20, 30, 255)), block(8, 8, (40, 50, 60, 255))
        sheet = np.zeros((16, 24, 4), np.uint8)
        sheet[8:16, 16:24], sheet[0:8, 8:16] = a, b
        Image.fromarray(sheet).save(folder / "export.png")
        png, rects = packs.locate([a, b], [folder / "export.png"])
        self.assertEqual(rects, [[16, 8, 8, 8], [8, 0, 8, 8]])
        self.assertIsNone(packs.locate([block(8, 8, (1, 1, 1, 255))], [folder / "export.png"]))

    def test_animation_frames_are_not_sprites(self):
        animated = {0: [(0, 100), (2, 100)], 1: [(1, 100), (3, 100)]}
        self.assertEqual(packs.frame_cells(animated, 4), {(2, 0), (3, 0)})

    def test_effects_and_ground_detail_never_block(self):
        self.assertTrue(packs.decor_sheet("smoke animation") and packs.decor_sheet("ground grass details"))
        self.assertFalse(packs.decor_sheet("house details") or packs.decor_sheet("walls floor"))

    def test_a_copy_laid_out_differently_takes_its_twins_facts(self):
        folder = Path(tempfile.mkdtemp())
        tiled = np.zeros((32, 64, 4), np.uint8)
        tiled[4:32, 0:16] = (90, 60, 30, 255)
        copy = np.zeros((32, 32, 4), np.uint8)
        copy[4:32, 16:32] = (90, 60, 30, 255)
        Image.fromarray(tiled).save(folder / "Wall.png")
        Image.fromarray(copy).save(folder / "copy.png")
        placed = [("map", 0, 0, 0, 0, "Walls"), ("map", 5, 0, 0, 1, "Walls")]
        twins = packs.twin_index(folder / "Wall.png", placed, {})
        sheet = packs.read_sheet(folder, folder / "copy.png", [], {}, twins=twins)
        self.assertEqual(sheet["sources"], [], "the wall is a structure in the Tiled maps, so the copy is too")
        self.assertEqual(sheet["solid"], ["1:0", "1:1"])

    def test_masks_cover_every_cell_and_empty_cells_are_clear(self):
        alpha = np.zeros((16, 48), bool)
        alpha[:, 0:16] = True
        alpha[0:8, 16:32] = True
        mask = packs.mask_hex(alpha)
        self.assertEqual((mask["columns"], mask["rows"]), (3, 1))
        self.assertEqual(mask["hex"], "ffff" + "00ff" + "0000")

    def test_the_kit_key_matches_the_plugins(self):
        self.assertEqual(packs.plugin_key(" Trees_animation "), "trees animation")
        self.assertEqual(packs.plugin_key("Сhest"), "Сhest", "Luau lowercases ASCII only, so the Cyrillic С stays")

    def test_surfaces_come_from_layer_names_and_unnamed_layers_from_their_place(self):
        self.assertTrue(packs.surface_layer("Grass_details3") and packs.surface_layer("Floor_darker_surface"))
        self.assertFalse(packs.surface_layer("walls_under_water") or packs.surface_layer("Fence"))
        pack = Path(tempfile.mkdtemp())
        (pack / "Tiled_files").mkdir()
        layers = "".join(f'<layer name="{name}"><data encoding="csv">0</data></layer>' for name in ("Floor", "Tile Layer 6", "Walls", "Tile Layer 9"))
        (pack / "Tiled_files" / "Room.tmx").write_text(f"<map>{layers}</map>")
        self.assertEqual(packs.surfaces(pack), {("Room", "Floor"), ("Room", "Tile Layer 6")}, "a rug layer under the walls is a surface")

    def test_ground_never_blocks_and_pieces_block_only_on_wall_layers(self):
        folder = Path(tempfile.mkdtemp())
        pixels = np.zeros((32, 32, 4), np.uint8)
        pixels[4:32, 0:16] = (90, 60, 30, 255)
        Image.fromarray(pixels).save(folder / "art.png")
        def kind(layer):
            placed = [("map", 0, 0, 0, 0, layer), ("map", 5, 0, 0, 1, layer)]
            return packs.classify(folder / "art.png", placed, {}, 2, packs.surfaces(folder))[0]["kind"]
        self.assertEqual(kind("Fence"), "structure")
        self.assertEqual(kind("Objects1"), "prop", "a tree drawn in pieces blocks at its base, not at every leaf")
        (folder / "Tiled_files").mkdir()
        (folder / "Tiled_files" / "map.tmx").write_text('<map><layer name="Road"><data encoding="csv">0</data></layer></map>')
        self.assertEqual(kind("Road"), "ground", "a road edge is ground, whatever its soft edges")

    def test_a_solid_block_blocks_only_on_a_wall_layer(self):
        folder = Path(tempfile.mkdtemp())
        pixels = np.zeros((32, 32, 4), np.uint8)
        pixels[:, 0:16] = (90, 90, 100, 255)
        Image.fromarray(pixels).save(folder / "face.png")
        def kind(layer):
            placed = [("map", 0, 0, 0, 0, layer), ("map", 5, 0, 0, 1, layer)]
            return packs.classify(folder / "face.png", placed, {}, 2)[0]["kind"]
        self.assertEqual(kind("Cliff"), "structure", "a brick face or cliff strip on a wall layer blocks")
        self.assertEqual(kind("Tile Layer 2"), "ground", "the same block elsewhere is floor")
        whole = [("map", 0, 0, 0, 0, "Cliff"), ("map", 0, 1, 0, 1, "Cliff")]
        self.assertEqual(packs.classify(folder / "face.png", whole, {}, 2)[0]["kind"], "structure", "placed whole, too")

    def test_an_island_too_large_for_a_sprite_is_terrain(self):
        folder = Path(tempfile.mkdtemp())
        pixels = np.zeros((16 * 17, 16 * 16, 4), np.uint8)
        pixels[4:, :] = (30, 90, 160, 255)
        Image.fromarray(pixels).save(folder / "coast.png")
        self.assertEqual(packs.classify(folder / "coast.png", [], {}, 16)[0]["kind"], "ground")

    def test_playback_defaults_come_from_the_sheet_name(self):
        self.assertEqual(packs.playback("trees animation"), "near")
        self.assertEqual(packs.playback("doors lever chest animation"), "hold")
        self.assertIsNone(packs.playback("water coasts"))

    @unittest.skipUnless(TEMPLE.exists(), "the Ruined Temple pack is not under local/")
    def test_the_temple_characters_match_the_packs_own_export(self):
        export = np.asarray(Image.open(TEMPLE / "PNG" / "Cultist1_Walk.png").convert("RGBA")).astype(int)
        for row, facing in enumerate(["front", "left", "right", "back"]):
            sprite = aseprite.read(TEMPLE / f"ASEPRITE/Characters/Cultists/Cultist1/Walk/Cultist1_Walk_{facing}.aseprite")
            for number in range(len(sprite.durations)):
                drawn = aseprite.frame(sprite, number).astype(int)
                expected = export[row * 32 : (row + 1) * 32, number * 32 : (number + 1) * 32]
                self.assertLessEqual(np.abs(drawn - expected).max(), 1, f"{facing} frame {number}")

    @unittest.skipUnless(TEMPLE.exists(), "the Ruined Temple pack is not under local/")
    def test_the_temple_kit(self):
        out = Path(tempfile.mkdtemp())
        kit = packs.import_pack(TEMPLE, out)
        self.assertEqual(json.loads((out / "kit.json").read_text())["format"], packs.FORMAT)
        people = {character["name"]: character for character in kit["characters"]}
        self.assertTrue({"Cultist1", "Leader", "Discoverer2"} <= set(people))
        walk = people["Cultist2"]["states"]["walk"]
        self.assertEqual(sorted(walk), ["back", "front", "left", "right"])
        front = walk["front"]["variants"]
        self.assertEqual(front["shadow"]["sheet"]["file"], "PNG/Cultist2_Walk.png")
        self.assertEqual(front["plain"]["sheet"]["file"], "PNG/Cultist2_Walk_without_shadow.png")
        self.assertEqual(walk["back"]["variants"]["shadow"]["frames"][0], [0, 96, 32, 32], "the export's fourth row faces away")
        self.assertFalse(any(sheet["key"].startswith("cultist") for sheet in kit["sheets"]), "character sheets are not tile sheets")
        self.assertTrue(all(sheet["size"][0] % 16 == 0 for sheet in kit["sheets"]))

if __name__ == "__main__":
    unittest.main()
