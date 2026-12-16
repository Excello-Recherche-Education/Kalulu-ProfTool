# Kalulu Prof Tool

The language-pack editor for [Kalulu](https://github.com/Excello-Recherche-Education/Kalulu-Frontend),
the open-source app that teaches children to read with the grapheme-phoneme method,
developed by [Excello Recherche & Éducation](https://github.com/Excello-Recherche-Education).

A language pack is everything Kalulu needs to teach reading in one language edition:
its grapheme-phoneme pairs, words, syllables, sentences, the lessons that introduce
them, letter tracings, Look & Learn images and videos, and the recordings of every
sound. The Prof Tool is where the team builds and checks them.

It used to live inside the Kalulu-Frontend project. It is now a project of its own;
its history came with it.

## Layout

```
Kalulu-ProfTool/
├── project/              the Godot project — open project/project.godot
│   ├── booklets/         the booklet generator, copied from kalulu-booklets/ (res://booklets/)
│   └── fonts/            submodule: Kalulu-Fonts, every Kalulu font (res://fonts/)
├── kalulu-frontend/      submodule: the Kalulu game, pinned to one commit
├── kalulu-booklets/      submodule: the reading booklets' generator, pinned to one commit
├── shared-files.txt      what the Prof Tool takes from the game
└── tools/
    ├── setup.sh          one-shot setup for a fresh clone
    ├── sync-shared.sh    copy the shared files from kalulu-frontend/ and kalulu-booklets/
    ├── apply-capitals.sh set a pack's share in capitals and draw them, headless
    └── apply_capitals.gd the Godot script apply-capitals.sh runs
```

`tools/apply-capitals.sh <pack folder or language.db> <N> <M>` does what the
Booklets screen's *Apply* does, without opening the Prof Tool: it upgrades the
pack's `language.db` to the Prof Tool's schema version if it is older, sets the
share in capitals to N in M, and draws that share of the syllables, words and
sentences at random, replacing every capital set before. It edits the database
in place and runs the Godot 4.8 binary named by `$GODOT`.

The Prof Tool reads and writes the same packs the game plays, so it uses the
game's own code for that: the pack reader (`Database`), its file naming, the
minigame names, plus the Kalulu theme. Those files are listed in
`shared-files.txt` and copied from `kalulu-frontend/` into `project/` **at the same
paths**, so that nothing in either project needs to know about the other.

The copies are committed, so a clone opens straight away. **Never edit them under
`project/`**: change them in Kalulu-Frontend, then bump the submodule here and sync:

```bash
git -C kalulu-frontend fetch && git -C kalulu-frontend checkout <commit>
tools/sync-shared.sh
git add kalulu-frontend project && git commit
```

`tools/sync-shared.sh --check` changes nothing and fails if `project/` has drifted
from the pinned commit.

**The reading booklets' generator comes the same way**, from
[Kalulu-Booklets](https://github.com/Excello-Recherche-Education/Kalulu-Booklets):
its `project/booklets/` folder is copied whole into `project/booklets/`
(`res://booklets/` in both projects), and `tools/sync-shared.sh` removes here what
was removed there. The Booklets screen hands it what it is editing,
`BookletData.to_booklet_pack()`, so the Prof Tool prints exactly what
Kalulu-Booklets' command line and release print: the Booklets screen shows the
selected chapter's pages as they print, redrawn as it is edited, and *Build
booklets…* writes the language's PDFs into a folder from what is on screen,
saved or not. Change the generator in
Kalulu-Booklets, then bump `kalulu-booklets` here and sync, as above.
`kalulu-booklets/` carries the language packs as a submodule of its own (~1.3 GB):
the Prof Tool never needs them, so clone without `--recurse-submodules` and let
`tools/setup.sh` check out the submodules, one level only.

The fonts are not among the shared files. `project/fonts/` is the
[Kalulu-Fonts](https://github.com/Excello-Recherche-Education/Kalulu-Fonts)
repository, which the game mounts too, at the same `res://fonts/`: the `.import`
files committed there are the same for both projects only because the path is
the same, so keep it. A font is changed in Kalulu-Fonts, then this submodule's
pointer moves here. The fonts are under the SIL Open Font License, not this
repository's license; the export presets ship their `OFL.txt` and `LICENSE.md`
with them.

## Getting started

```bash
git clone git@github.com:Excello-Recherche-Education/Kalulu-ProfTool.git
cd Kalulu-ProfTool && tools/setup.sh
```

Then open `project/project.godot` with **Godot 4.8**.

The [godot-sqlite](https://github.com/2shady4u/godot-sqlite) binaries are not in
this repository (nor in Kalulu-Frontend): they are about 320 MB. `tools/setup.sh`
copies them from a Kalulu-Frontend checkout that has them — set `KALULU_FRONTEND`
to its path, or keep it beside this repository. Otherwise install godot-sqlite 4.7
into `project/addons/godot-sqlite/bin` yourself.

## Exporting

Three presets, in `project/export_presets.cfg`: `macOS ProfTool`, `Windows ProfTool`
and `Linux ProfTool`. Always pass an absolute `--path`, create the output folder first,
and check that the artifact exists — Godot's exit code is 0 even when an export fails,
including when the folder is missing:

```bash
mkdir -p build/Linux
godot --headless --path "$PWD/project" --export-release "Linux ProfTool" "$PWD/build/Linux/Prof_Tool-Linux.zip"
```

The macOS build is signed with Excello's **Developer ID** certificate at export
(`codesign/codesign=3`, Xcode `codesign`, the certificate's fingerprint as
`codesign/identity`), then notarized by Apple and the ticket stapled to the app, so
a downloaded copy opens on any Mac without a trip to Privacy & Security. Exporting
the macOS preset therefore needs that certificate and its private key in the
keychain; without them, export the other two presets, or switch `codesign/codesign`
to `1` (ad hoc) for a build you only run yourself.

Releases are on this repository's
[Releases page](https://github.com/Excello-Recherche-Education/Kalulu-ProfTool/releases),
tagged `prof_tool/<version>`, with one zip per platform:
`Prof_Tool-Linux-<version>.zip`, `Prof_Tool-Windows-<version>.zip` and
`Prof_Tool-macOS-<version>.zip`.

## License

[Creative Commons Attribution-ShareAlike 4.0 International](LICENSE), like Kalulu.
