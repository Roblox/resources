# Getting started with Studio2D

This guide takes you from a source download to a small map you can walk around.
For everyday editing, use the [editor guide](../docs/studio2d-guide.md).
Check the [preview limitations](../docs/studio2d-guide.md#limitations) before using an existing game.

## What you need

- Roblox Studio, signed in to an account that can edit your place and upload images
  for its owner. Start with a new place or a saved copy.
- [Python](https://www.python.org/downloads/) 3.10 or newer.
- [Rokit](https://github.com/rojo-rbx/rokit#installation), which installs this
  repository's pinned Roblox development tools.
- A PNG sprite sheet you have permission to publish. No paid art service or AI
  subscription is needed; artwork is not bundled with the plugin.

The instructions below use macOS. Windows requires an explicit plugin path and
has not been tested.

## Install and activate

1. Download this repository's **main** branch with **Code → Download ZIP** and
   extract it, or clone it:

   ```sh
   git clone <repository URL> studio2d-starter
   cd studio2d-starter
   ```

   If you downloaded a ZIP, open a terminal in its
   extracted root—the folder containing `rokit.toml` and this repository's README.

2. Open Studio once and use **Plugins Folder** to locate its local plugin directory.
   On macOS the default is `~/Documents/Roblox/Plugins/`. It must exist before installation.

3. From the repository root, run:

   ```sh
   rokit install
   python3 studio2d/tools/build.py
   python3 studio2d/tools/dev.py install
   ```

   The build produces `Studio2D.rbxm` in `studio2d/dist/`.
   The installer backs up any previous copy. Python and the
   build tools are needed only to build/install from source, not during editing.

   If Studio uses another directory, replace the last command with:

   ```sh
   python3 studio2d/tools/dev.py install --plugin-path "/path/to/Plugins/Studio2D.rbxm"
   ```

4. In Studio's **Beta Features**, enable **CreateAssetAsync Luau API** for PNG
   publishing. Save your place, quit Studio, and reopen it. Then click **Studio2D**
   in the Plugins toolbar.

   Installing a file does not reload an already-running plugin. Avoid **Save and
   Reload Plugin**: that saves the old in-memory copy over the installed file.

## Make your first map

1. Open the map-name menu and choose **New map…**. Try a top-down map with 32 × 24
   cells and a cell size of 16 pixels. Use **Use this map at game start** to select
   the map that Play opens.
2. Accept **Make this a Studio2D game?** when offered. Setup adds the runtime and
   two startup scripts and turns off default Roblox avatars. Allow Script Injection
   if Studio asks. It does not add quests, combat, or other game rules.
3. In the Library, click **Import** and select your PNG. Choose **Tiles** for a
   regular grid or **Objects** for individual props. Check the grid or cut rectangles;
   correct them here before importing. Collision can stay **None** for this first test.
4. Check the upload creator and click **Import**. The plugin publishes the required
   image parts, checks them, and adds the art to the Library. Keep the original PNG
   for future reimport. Asset Manager is an optional fallback, not a required step.
5. Choose a tile and paint on a tile layer, or choose an object and use **Place** to
   add a copy. Use **V** to select and move placed objects. **Import** adds Library
   art; it does not automatically place an entire scene.
6. Click **Walk**, or press **P**, for an editor movement preview. Press **P** again
   to return. Then use Studio **Play** to test the game runtime. Without player art,
   a simple marker represents the player; configure a character later by selecting
   **Player** at the top of **Characters**.
7. Stop Play and save the place normally. Your maps and Library are saved inside
   it; there is no separate map export step.

You now have a map using your own imported art. Continue with
[collision and depth](../docs/studio2d-guide.md#collision-and-depth),
[characters and travel](../docs/studio2d-guide.md#characters-behavior-and-travel),
or [game scripting](../docs/studio2d-tilemap-api.md). Keep your game's scripts in
their own repository, as described in
[game repositories](../docs/studio2d-guide.md#game-repositories).

## Import more than one file

Pick related PNGs and metadata together, or use a ZIP to preserve their relative
paths. Aseprite input is a JSON export plus its page PNGs, not a native `.aseprite`
file. An optional `kit.json` can describe tiles, objects, and animation explicitly;
see the [artwork format](../docs/studio2d-art-prompts.md).

**Edit cuts…** reopens an imported page's cut workspace. **Reimport…** replaces
source art from files and reviews its changes. They are different operations; you
do not need to re-upload an unchanged page just to correct a cut.

## Updating and troubleshooting

For a cloned checkout, update a clean `main` with `git pull --ff-only`, then repeat
the build, installation, and Studio restart. For a ZIP download, build from the
newly extracted source. Preserve your source art and saved places separately.

If changes do not appear, run `python3 studio2d/tools/dev.py doctor` from the same
checkout. It checks the installed file against that build; it cannot inspect the
running Studio plugin by itself. Use the same `--plugin-path` if you installed to
a custom directory. The [support guide](../docs/studio2d-guide.md#troubleshooting)
covers upload, setup, and existing-project problems.
