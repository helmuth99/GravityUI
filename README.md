# GravityUI

Modern, modular complete UI for World of Warcraft (Retail, Season 3).
Development build — installed in-game as `GravityUI` (folder `Interface\AddOns\GravityUI`, replaces GravityUI v1), slash command `/gui` (also `/gravityui`).

## Structure

| Folder | Purpose |
|---|---|
| `Core/` | Init, DB/profiles, theme, events, combat queue, media, pixel styling, modules, import/export, movers, slash, boot |
| `Widgets/` | Themed controls (button, toggle, slider, dropdown, color swatch, edit boxes), window & scroll area, layout builder |
| `Options/` | Options window + one page per area |
| `Modules/` | Feature modules (one folder each), listed in `Modules/Modules.xml` |
| `Media/` | Logo, own statusbar/shadow/glow textures, fonts, sounds |
| `Profiles/` | Predefined installable profiles |

## Rules

- Never write fields or methods onto Blizzard frames (taint). Per-frame state lives in weak tables (`GUI.Utils.FrameData`).
- Use `hooksecurefunc` / `HookScript` for Blizzard frames, never replace their functions.
- Protected changes go through `GUI:RunOOC(fn, key)`.
- Every design color comes from `GUI.Theme` and is bound via `GUI.Theme:Bind(obj, fn, tag)`.
- Disabled modules create no frames and register no events.

## Dev workflow

`G:\World of Warcraft\_retail_\Interface\AddOns\GravityUI` is a junction to this repository — edit, then `/reload`.
