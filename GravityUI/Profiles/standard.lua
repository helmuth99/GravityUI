-------------------------------------------------------------------------------
-- GravityUI Standard - the shipped starting setup
--
-- Used by "Fresh start" in the setup wizard and by "Reset module" (each
-- module goes back to these values, positions and on / off state included).
-- Either point to a community profile (retail / forever = its key) or paste
-- an export string (string / foreverString). A pasted string wins.
-------------------------------------------------------------------------------
local _, GUI = ...

GUI.Profiles:RegisterStandard({
    version = "1.0",
    retail  = "cronix_dk",        -- Profiles\cronix_dk\profile.lua
    forever = "cronix_forever",   -- Profiles\cronix_forever\profile.lua
    -- string = "!GUI2!...",
    -- foreverString = "!GUI2!...",
})
