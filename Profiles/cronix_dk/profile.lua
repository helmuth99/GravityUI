-------------------------------------------------------------------------------
-- Community profile: Cronix - Death Knight
-- PLACEHOLDER: the real export string and screenshots follow (see README.md).
-------------------------------------------------------------------------------
local _, GUI = ...

GUI.Profiles:RegisterCommunityProfile({
    key     = "cronix_dk",
    name    = "Cronix - DK",
    author  = "Cronix",
    version = "1",
    updated = "2026-12",

    short = "Clean, centered raid and Mythic+ layout for Death Knights.",
    desc  = "The personal setup of Cronix for his Death Knight: unit frames and resources close to the center, "
        .. "compact action bars and a quiet screen edge. This entry is a preview - the profile itself and real "
        .. "screenshots are added with a later update.",

    class = "DEATHKNIGHT",
    specs = { 250, 251, 252 },          -- Blood, Frost, Unholy
    roles = { "TANK", "DAMAGER" },

    images      = { "screen1", "screen2" },   -- Profiles\cronix_dk\screen1.tga ...
    imageAspect = 2,                           -- images are 1024 x 512

    addons     = {},                    -- e.g. { "Details", { name = "Plater", optional = true } }
    resolution = "2560x1440",
    uiScale    = 0.64,

    -- export string from /gui2 > Profiles & Sharing > Import / Export ("!GUI2!...").
    -- Empty = listed as "Coming soon", import disabled.
    string = nil,
})
