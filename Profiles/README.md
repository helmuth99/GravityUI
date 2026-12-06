# Community Profiles

Profiles in this folder ship with GravityUI and show up in
**/gui2 → Profiles & Sharing → Community Profiles** (the tab only appears when at
least one profile is registered). Players import them as a *new* profile with one
click. Their own profiles are never overwritten, and the active profile is backed up
before the switch. There is no way to submit or share profiles from inside the addon:
new profiles come in through our Discord.

## Adding a profile

1. **Export it in the game.** On the character with the finished setup, open
   `/gui2` → *Profiles & Sharing* → *Import / Export*, choose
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
   | `addons` | Other addons the profile expects: `{ "Details", { name = "Plater", optional = true } }` |
   | `resolution`, `uiScale` | The setup the profile was made for, e.g. `"2560x1440"`, `0.64` |
   | `string` | The export string `"!GUI2!..."`. If it is empty, the entry shows as *Coming soon* and cannot be imported. |

5. **Register the file.** Add one line to `Profiles\Profiles.xml`:
   `<Script file="<key>\profile.lua"/>`. The TOC already loads `Profiles\Profiles.xml`
   before the options pages, so nothing has to be added there.

## API (Core/Profiles.lua)

- `GUI.Profiles:RegisterCommunityProfile(def)`
- `GUI.Profiles:GetCommunityProfiles()` / `:HasCommunityProfiles()` / `:IsCommunityAvailable(def)`
- `GUI.Profiles:ImportCommunityProfile(key, { name, activate, spec })`: always
  imports as a new profile. `spec` assigns the profile to a specialization (this
  enables per-spec profiles), and the active profile is backed up before it switches.
- `GUI.Profiles:ImportProfileString(name, str, opts)`: the general import, with
  backups of anything it overwrites.

## Placeholder

`cronix_dk` is a placeholder. Its images were generated from the GravityUI logo and
text. Replace them and fill in `string` once the real profile has been exported in
the game.
