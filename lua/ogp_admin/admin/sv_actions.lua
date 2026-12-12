-- What the window can do. Nearly everything is a command of OGP Core run for the player (command.run): the same permission, immunity,
-- confirmation code and log as when they type it in the chat. The few actions that are not commands (ranks, jobs, settings) call the
-- functions of the core, after the permission they need is checked:
--   ranks and the players' ranks and permissions   ogp_core.ranks (and the immunity of the player acted on)
--   configuration files                            ogp_core.config
--   jobs                                           ogp_core.jobs
--   the database                                   ogp_core.database

local Admin = OGP.Admin
local Permissions, Ranks, Jobs = OGP.Permissions, OGP.Ranks, OGP.Jobs

local function str(v) return type(v) == "string" and v or nil end

-- Any command ---------------------------------------------------------------------------------------------------------------------

-- { line = "ban 76561198000000001 7d cheating" }. The answer holds the lines the command wrote, and the code to type when it asks to confirm.
Admin.AddAction("command.run", { async = true,
    log = function(a) return "/" .. tostring(a.line) end,
    run = function(ply, a, done)
        local line = str(a.line)
        if not line or line == "" then return done(false, "nothing to run") end
        local lines = {}
        local ok, why = OGP.Commands.Exec.RunLine(ply, line, function(text) lines[#lines + 1] = text end, "interface")
        if not ok then return done(false, why) end
        -- a command that asks for a code: the window shows it and sends it back
        local code
        for _, text in ipairs(lines) do code = code or string.match(text, "ogp_confirm (%d%d%d%d)") end
        if code then return done(true, lines[1], { lines = lines, confirm = code }) end
        -- the answer of a command that waits for the database comes a moment later
        timer.Simple(0.05, function()
            done(true, lines[#lines] or "Done.", { lines = lines })
        end)
    end })

-- Ranks --------------------------------------------------------------------------------------------------------------------------

local RANKS, CONFIG, JOBS, DATABASE = "ogp_core.ranks", "ogp_core.config", "ogp_core.jobs", "ogp_core.database"

local function target(ply, id)
    local player = type(id) == "string" and OGP.Players.Get(id)
    if not player then return nil, "that player is not connected" end
    if not Permissions.CanTarget(ply, player:GetEntity()) then return nil, "their immunity is above yours" end
    return player
end

local function onPlayer(fn)
    return function(ply, args)
        local player, why = target(ply, args.player)
        if not player then return false, why end
        return fn(player, args)
    end
end

Admin.AddAction("rank.create", { permission = RANKS, run = function(_, a) return Ranks.Create(str(a.id), { name = str(a.name) ~= "" and a.name or nil }) end })
Admin.AddAction("rank.delete", { permission = RANKS, run = function(_, a) return Ranks.Delete(str(a.id)) end })
Admin.AddAction("rank.edit", { permission = RANKS, run = function(_, a)
    local changes = {}
    if a.name ~= nil then changes.name = a.name end
    if a.immunity ~= nil then changes.immunity = tonumber(a.immunity) end
    if a.inherits ~= nil then changes.inherits = (a.inherits == "" or a.inherits == "everyone") and false or a.inherits end
    return Ranks.Edit(str(a.id), changes)
end })
Admin.AddAction("rank.allow", { permission = RANKS, run = function(_, a) return Ranks.Allow(str(a.id), str(a.permission)) end })
Admin.AddAction("rank.refuse", { permission = RANKS, run = function(_, a) return Ranks.Refuse(str(a.id), str(a.permission)) end })
Admin.AddAction("rank.unset", { permission = RANKS, run = function(_, a) return Ranks.Unset(str(a.id), str(a.permission)) end })

Admin.AddAction("player.rank", { permission = RANKS, run = onPlayer(function(player, a) return Permissions.SetRank(player, str(a.rank)) end) })
Admin.AddAction("player.grant", { permission = RANKS, run = onPlayer(function(player, a) return Permissions.Grant(player, str(a.permission)) end) })
Admin.AddAction("player.refuse", { permission = RANKS, run = onPlayer(function(player, a) return Permissions.Refuse(player, str(a.permission)) end) })
Admin.AddAction("player.unset", { permission = RANKS, run = onPlayer(function(player, a) return Permissions.Unset(player, str(a.permission)) end) })

-- Settings ------------------------------------------------------------------------------------------------------------------------

local function isSecret(file, key)
    local cfg = OGP.Config.Get(str(file) or "")
    for _, s in ipairs(cfg and cfg.List() or {}) do
        if s.key == key then return s.secret == true end
    end
    return false
end

Admin.AddAction("config.set", { permission = CONFIG, run = function(_, a)
    local cfg = OGP.Config.Get(str(a.file) or "")
    if not cfg then return false, "no configuration file '" .. tostring(a.file) .. "'" end
    local ok, done, why = pcall(cfg.SetFromText, str(a.key), tostring(a.value))
    if not ok then return false, "no setting '" .. tostring(a.key) .. "'" end
    return done, why
end, log = function(a) -- a password never reaches the log
    if isSecret(a.file, a.key) then return tostring(a.file) .. " " .. tostring(a.key) .. " = (hidden)" end
end })

-- The window asks for a code of its own before it sends this (the command of the console is not available from the window).
Admin.AddAction("database.switch", { permission = DATABASE, run = function(_, a) return OGP.DB.Switch(str(a.driver)) end })

-- Jobs -----------------------------------------------------------------------------------------------------------------------------

Admin.AddAction("job.create", { permission = JOBS, run = function(_, a) return Jobs.Create(str(a.id), type(a.def) == "table" and a.def or {}) end })
Admin.AddAction("job.set", { permission = JOBS, run = function(_, a)
    if type(a.changes) ~= "table" then return false, "nothing to change" end
    return Jobs.Set(str(a.id), a.changes)
end })
Admin.AddAction("job.reset", { permission = JOBS, run = function(_, a) return Jobs.Reset(str(a.id)) end })
Admin.AddAction("job.delete", { permission = JOBS, run = function(_, a) return Jobs.Delete(str(a.id)) end })
