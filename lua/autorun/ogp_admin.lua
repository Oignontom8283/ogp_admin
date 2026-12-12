-- OGP Admin loader.
--
-- The administration of an OGP server, in game: a window that F2 opens and closes, only for players who have the permission
-- ogp_admin.open, with a dashboard, the players, moderation, tickets, the logs, ranks and rights, jobs and economy, the world and the
-- server. It only uses what the core offers (its API and its commands). Install it on
-- the server only: clients download what they need.

if SERVER then AddCSLuaFile() end

-- The game runs autorun files in the order of their names: this one comes before ogp_core's, so it waits for the core.
local function start()
    OGP.Addon.Declare({
        id = "ogp_admin",
        name = "OGP Admin",
        description = "The administration of the server in game: players, moderation, tickets, logs, ranks, jobs, world and server.",
        version = "0.4.0",
        requires = { ogp_core = ">=0.22", ogp_ui = ">=0.2" },
    })

    OGP.Admin = OGP.Admin or {}

    local FOLDER = "ogp_admin/"
    local MODULES = { "admin" }

    local function loadFile(path)
        local prefix = string.sub(string.match(path, "[^/]+$"), 1, 3)
        if prefix == "sv_" then
            if SERVER then include(path) end
        elseif prefix == "cl_" then
            if SERVER then AddCSLuaFile(path) end
            if CLIENT then include(path) end
        else
            if SERVER then AddCSLuaFile(path) end
            include(path)
        end
    end

    for _, module in ipairs(MODULES) do
        local folder = FOLDER .. module .. "/"
        if SERVER then AddCSLuaFile(folder .. "module.lua") end
        for _, name in ipairs(include(folder .. "module.lua")) do
            loadFile(folder .. name)
        end
    end
    hook.Run("OGP.Admin.Loaded")
end

if OGP and OGP.CoreLoaded then
    start()
else
    hook.Add("OGP.CoreLoaded", "OGP.Admin", start)
end
