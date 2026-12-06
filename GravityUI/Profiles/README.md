# Community Profiles

Profiles in this folder ship with GravityUI and show up in
**/gui → Profiles & Sharing → Community Profiles** (the tab only appears when at
least one profile is registered). Players import them as a *new* profile with one
click. Their own profiles are never overwritten, and the active profile is backed up
before the switch. There is no way to submit or share profiles from inside the addon:
new profiles come in through our Discord.

## Adding a profile

1. **Export it in the game.** On the character with the finished setup, open
   `/gui` → *Profiles & Sharing* → *Import / Export*, choose
   *Entire profile (all modules)* → *Generate export string*, then copy it (Ctrl+C).
2. **Create the folder** `Profiles\<key>\`. The key is lower case with no spaces,
   e.g. `cronix_dk`.
3. **Screenshots.** Use **TGA** (32-bit, uncompressed or RLE) or BLP. PNG/JPG
   are not reliably loaded from addon folders. Dimensions must be powers of two;
   recommended size is **1024 × 512** (set `imageAspect = 2`), and no image may be
   larger than 1024 px. Name them `screen1.tga`, `screen2.tga`, ... and only use your
   own screenshots. The game has to be **restarted** (not just `/reload`) before it
   sees new image files.
4. **Write `profile.lua`.** Copy `cronix_dk\profile.lua` and fill it in:

   | Field | Meaning |
   |---|---|
   | `key` | Same as the folder name |
   | `name`, `author`, `version`, `updated` | Shown on the card and in the detail view |
   | `short` | One line for the gallery card |
   | `desc` | Long description for the detail view |
   | `class` | Class file name, e.g. `"DEATHKNIGHT"`, `"PRIEST"` (optional) |
   | `specs` | Spec IDs, e.g. `{ 250, 251 }` (optional, shown as tags) |
   | `roles` | `"TANK"`, `"HEALER"`, `"DAMAGER"` (used by the filter) |
   | `images` | File names in the folder without extension; the first one is the card image (or set `thumb`) |
   | `imageAspect` | Width / height of the images (2 for 1024 × 512) |
   | `addons` | Other addons the profile expects: `{ "Details", { name = "NorthernSkyRaidTools", title = "Northern Sky Raid Tools", recommended = true } }`. `name` = addon folder name (status check), `title` = shown name, `recommended` / `optional` = tag |
   | `resolution`, `uiScale` | The setup the profile was made for, e.g. `"2560x1440"`, `0.64` |
   | `clients` | Game versions the profile is for: `{ retail = true }` or `{ forever = true }`. **Without the field: Retail only.** |
   | `string` | The export string `"!GUI2!..."`. If it is empty, the entry shows as *Coming soon* and cannot be imported. |
   | `editMode` | *(optional)* Blizzard Edit Mode layout export string (Edit Mode → Layouts → Share → Copy to Clipboard) |
   | `editModeName` | *(optional)* Name of the imported layout; default is `name` |
   | `bigwigs` | *(optional)* BigWigs profile string (`/bw` → Profiles → Export) |
   | `bigwigsBosses` | *(optional)* BigWigs boss-settings string |
   | `extras` | *(optional)* Strings for other addons, offered as *Copy string*: `{ { title = "Northern Sky Raid Tools", addon = "NorthernSkyRaidTools", string = "...", note = "How to import it there" } }` |

   If any of these optional strings are filled in, the detail view shows an
   **Additional Setups** section:
   - **Edit Mode:** *Import & reload* adds a new **account** layout through
     `C_EditMode`. It picks a free name and never overwrites an existing layout, can
     activate the new layout, only works out of combat, and then **reloads the UI**.
     Blizzard has no way to add a layout without taint in a running session, so the
     reload is what lets the game apply the layout cleanly. *Copy string* is always
     offered as well, for Blizzard's own dialog (Edit Mode → layout dropdown → Import).
   - **BigWigs:** *Import into BigWigs* uses the official `BigWigsAPI.RegisterProfile`
     (or `ImportBossOptions` for boss settings), so BigWigs shows its own confirmation
     dialog. The button is only active while BigWigs is loaded; *Copy string* works
     without it.
   - **Extras:** *Copy string* opens a copy window with an import hint.

5. **Register the file.** Add one line to `Profiles\Profiles.xml`:
   `<Script file="<key>\profile.lua"/>`. The TOC already loads `Profiles\Profiles.xml`
   before the options pages, so nothing has to be added there.

## Game versions (Retail / WoW Forever)

Profiles are tied to the game version they were exported in. GravityUI strings and
Edit Mode layouts from Retail do not fit WoW Forever, and the reverse is also true.
`clients` decides where a profile shows up:

- The gallery only lists profiles for the running client. The tab stays hidden when
  the client has none.
- *Show profiles for other game versions* (in the filter) lists the rest greyed out,
  marked e.g. "Retail profile". These cannot be imported.
- On Forever, cards show only the class and roles (there are no spec IDs there), and
  classes that do not exist in Forever (Death Knight, Monk, Demon Hunter, Evoker) are
  not offered in the class filter.

**A Forever version of a profile is a separate folder**, e.g.
`Profiles\cronix_shaman_forever\`, with `clients = { forever = true }` and its own
strings: the GravityUI export string and the Edit Mode layout (and any addon
strings) all exported **in the Forever client**. Add it to `Profiles.xml` like any
other profile.

## API (Core/Profiles.lua)

- `GUI.Profiles:RegisterCommunityProfile(def)`
- `GUI.Profiles:GetCommunityProfiles()` / `:HasCommunityProfiles()` / `:IsCommunityAvailable(def)`
- `GUI.Profiles:ImportCommunityProfile(key, { name, activate, spec })`: always
  imports as a new profile. `spec` assigns the profile to a specialization (this
  enables per-spec profiles), and the active profile is backed up before it switches.
- `GUI.Profiles:ImportProfileString(name, str, opts)`: the general import, with
  backups of anything it overwrites.

## Example

`cronix_dk` is a complete entry: export string, one banner image (`screen1.tga`,
1024 × 512) and two recommended addons. Real UI screenshots can be added later as
`screen2.tga`, ... (and listed in `images`).

## Converting an image

Any JPG/PNG can be cropped to 2:1 and turned into a 32-bit TGA with
System.Drawing: scale it with high-quality bicubic interpolation to 1024 × 512, then
write a TGA header (type 2, 32 bpp, descriptor 8) followed by the BGRA rows, bottom
row first.
