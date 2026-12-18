import unittest

import lint


class PinnedLintStandard(unittest.TestCase):
    def test_preserves_all_definitions(self):
        before = "base: luau\nname: roblox\nglobals:\n  game: {}\nstructs:\n  CFrame: {}\nlua_versions:\n- luau\nlast_selene_version: 0.31.0\n"
        self.assertEqual(lint.compatible_standard(before), before.replace("lua_versions:\n- luau\n", ""))

    def test_older_standard_is_unchanged(self):
        source = "base: luau\nglobals:\n  game: {}\n"
        self.assertEqual(lint.compatible_standard(source), source)

    def test_refuses_different_language_contract(self):
        for source in ("base: luau\nlua_versions:\n- lua51\n", "base: lua51\nlua_versions:\n- luau\n"):
            with self.assertRaises(ValueError):
                lint.compatible_standard(source)


if __name__ == "__main__":
    unittest.main()
