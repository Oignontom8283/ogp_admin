return function(T, Mock, root, coreRoot)
    local A = require("setup")(Mock, root, coreRoot)
    local ALL = { "ogp_admin.open", "ogp_core.ranks", "ogp_core.config", "ogp_core.jobs", "ogp_core.logs", "ogp_core.mod.view", "ogp_core.mod.ban",
        "ogp_core.mod.unban", "ogp_core.mod.warn", "ogp_core.tickets", "ogp_core.rules", "ogp_core.world", "ogp_core.server", "ogp_core.players", "ogp_core.economy" }

    local function ids(rows) local out = {} for _, r in ipairs(rows) do out[#out + 1] = r.id end return table.concat(out, ",") end

    -- Access ---------------------------------------------------------------------------------------------------------------------------

    T.test("nobody may use it without ogp_admin.open: the access says so, questions and actions are refused", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice")
        T.eq(client.env.OGP.Admin.state.open, false)
        T.eq(next(client.env.OGP.Admin.state.can), nil, "nothing else is told")
        local r = A.act(world, client, "rank.create", { id = "mod" })
        T.falsy(r.ok)
        T.contains(r.message, "may not use")
        T.eq(env.OGP.Ranks.Get("mod"), nil)
        local q = A.query(world, client, "dashboard", {})
        T.falsy(q.ok)
        T.contains(q.message, "may not use")
        T.eq(client.env.OGP.Admin.GetWindow(), nil)
    end)

    T.test("each question and action needs its own permission, and the access lists what the player may do", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = { "ogp_admin.open" } })
        local state = client.env.OGP.Admin.state
        T.truthy(state.open)
        T.falsy(state.can.ranks)
        T.contains(A.act(world, client, "rank.create", { id = "mod" }).message, "ogp_core.ranks")
        T.contains(A.query(world, client, "ranks.list", {}).message, "ogp_core.ranks")
        T.contains(A.query(world, client, "logs.find", {}).message, "ogp_core.logs")
        T.truthy(A.query(world, client, "dashboard", {}).ok, "the dashboard is for everybody who may open the window")
        T.contains(A.query(world, client, "nonsense", {}).message, "unknown question")
        env.OGP.Permissions.Grant(client.localPlayer, "ogp_core.ranks")
        world:Flush()
        T.truthy(client.env.OGP.Admin.state.can.ranks, "told as soon as it changes")
        T.truthy(A.query(world, client, "ranks.list", {}).ok)
    end)

    T.test("a player given ogp_admin.open gets the window at once, and loses it when it goes", function()
        local world, server, env = A.server()
        local client, alice = A.join(world, server, "alice")
        env.OGP.Ranks.Create("admin", { permissions = { "ogp_admin.*", "ogp_core.*" } })
        env.OGP.Permissions.SetRank(alice, "admin")
        world:Flush()
        T.truthy(client.env.OGP.Admin.state.open)
        T.truthy(client.env.OGP.Admin.state.can.jobs)
        T.truthy(client.env.OGP.Admin.GetWindow())
        env.OGP.Permissions.SetRank(alice, "everyone")
        world:Flush()
        T.eq(client.env.OGP.Admin.state.open, false)
        T.eq(client.env.OGP.Admin.GetWindow(), nil)
    end)

    T.test("F2 opens and closes the window, only for a player who may open it", function()
        local world, server = A.server()
        local client, alice = A.join(world, server, "alice", { permissions = { "ogp_admin.open" } })
        local window = client.env.OGP.Admin.GetWindow()
        T.truthy(window)
        T.falsy(window:IsOpen())
        T.eq(server:Run("ShowTeam", alice), true, "F2 is taken by the window")
        world:Flush()
        T.truthy(client.env.OGP.Admin.GetWindow():IsOpen())
        server:Run("ShowTeam", alice)
        world:Flush()
        T.falsy(client.env.OGP.Admin.GetWindow():IsOpen())
        local other, bob = A.join(world, server, "bob")
        T.eq(server:Run("ShowTeam", bob), nil, "F2 does what it did for a player without the permission")
        world:Flush()
        T.eq(other.env.OGP.Admin.GetWindow(), nil)
    end)

    T.test("too many questions or actions at once are refused; addons add their own", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        T.contains(A.act(world, client, "explode", {}).message, "unknown action")
        local called = 0
        env.OGP.Permissions.Register("demo.manage", {})
        env.OGP.Admin.AddAction("demo.ping", { permission = "demo.manage", run = function() called = called + 1 return true end })
        T.contains(A.act(world, client, "demo.ping", {}).message, "demo.manage")
        env.OGP.Permissions.Grant(client.localPlayer, "demo.manage")
        local last
        for _ = 1, 12 do last = A.act(world, client, "demo.ping", {}) end
        T.contains(last.message, "too many")
        T.truthy(called < 12)
        env.OGP.Admin.AddQuery("demo.things", { permission = "demo.manage", run = function(ply, a) return { rows = { { id = a.n } } } end })
        env.OGP.Admin.AddQuery("demo.later", { run = function(ply, a, reply) env.timer.Simple(0, function() reply({ late = true }) end) end })
        world.time = world.time + 2
        T.eq(A.query(world, client, "demo.things", { n = 7 }).data.rows[1].id, 7)
        T.eq(A.query(world, client, "demo.later", {}).data.late, true, "an answer that comes later")
        env.OGP.Admin.AddQuery("demo.broken", { run = function() error("boom") end })
        T.contains(A.query(world, client, "demo.broken", {}).message, "failed")
    end)

    T.test("an answer too large for the network is refused instead of cut", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        env.OGP.Admin.AddQuery("demo.huge", { run = function() return { text = string.rep("x", 70000) } end })
        T.contains(A.query(world, client, "demo.huge", {}).message, "too large")
    end)

    -- Changes ---------------------------------------------------------------------------------------------------------------------------

    T.test("the open windows are told what changed, once, and only the topics that changed", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        local other = A.join(world, server, "bob")
        local told = {}
        client.env.hook.Add("OGP.Admin.Changed", "test", function(topics) told[#told + 1] = table.concat(topics, ",") end)
        env.OGP.Ranks.Create("mod", {})
        env.OGP.Ranks.Edit("mod", { name = "Moderator" })
        world:Flush()
        T.eq(#told, 1, "the two changes together")
        T.contains(told[1], "ranks")
        T.falsy(string.find(told[1], "jobs", 1, true))
        T.eq(other.env.OGP.Admin.state.open, false, "the one who may not open it is told nothing")
        told = {}
        env.OGP.Jobs.Create("baker", { name = "Baker" })
        world:Flush()
        T.contains(told[1], "jobs")
        told = {}
        A.join(world, server, "carol")
        world:Flush()
        T.contains(told[1], "players")
        told = {}
        env.OGP.Admin.Changed("demo.topic")
        world:Flush()
        T.eq(told[1], "demo.topic")
    end)

    -- Ranks, players, settings, jobs ---------------------------------------------------------------------------------------------------------

    T.test("ranks: create, edit, permissions, delete", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        T.truthy(A.act(world, client, "rank.create", { id = "mod", name = "Moderator" }).ok)
        T.truthy(A.act(world, client, "rank.edit", { id = "mod", immunity = "20", inherits = "everyone" }).ok)
        T.truthy(A.act(world, client, "rank.allow", { id = "mod", permission = "ogp_rp.*" }).ok)
        T.truthy(A.act(world, client, "rank.refuse", { id = "mod", permission = "ogp_rp.admin" }).ok)
        local rank = env.OGP.Ranks.Get("mod")
        T.eq(rank.immunity, 20)
        T.eq(table.concat(rank.permissions, " "), "ogp_rp.* -ogp_rp.admin")
        local list = A.query(world, client, "ranks.list", {}).data.rows
        local seen
        for _, r in ipairs(list) do if r.id == "mod" then seen = r end end
        T.eq(seen.name, "Moderator")
        T.falsy(A.act(world, client, "rank.delete", { id = "everyone" }).ok)
        T.truthy(A.act(world, client, "rank.delete", { id = "mod" }).ok)
        T.truthy(#A.query(world, client, "permissions.list", {}).data.rows > 5)
    end)

    T.test("players: rank and own permissions, within the immunity", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        local _, bob, pb = A.join(world, server, "bob")
        env.OGP.Ranks.Create("boss", { immunity = 90 })
        T.truthy(A.act(world, client, "player.grant", { player = pb.id, permission = "ogp_rp.admin" }).ok)
        T.truthy(env.OGP.Permissions.Allows(bob, "ogp_rp.admin"))
        T.truthy(A.act(world, client, "player.rank", { player = pb.id, rank = "boss" }).ok)
        local r = A.act(world, client, "player.unset", { player = pb.id, permission = "ogp_rp.admin" })
        T.falsy(r.ok)
        T.contains(r.message, "immunity")
        T.falsy(A.act(world, client, "player.rank", { player = "nobody", rank = "boss" }).ok)
    end)

    T.test("settings: any configuration file, checked by its own rules", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        local names = {}
        for _, f in ipairs(A.query(world, client, "config.files", {}).data.rows) do names[#names + 1] = f.name end
        T.contains(table.concat(names, ","), "ogp_core")
        T.contains(A.query(world, client, "config.file", { name = "nope" }).message, "no configuration file")
        local entries = A.query(world, client, "config.file", { name = "ogp_core" }).data.entries
        T.truthy(#entries > 0)
        T.truthy(A.act(world, client, "config.set", { file = "ogp_core", key = "salary_interval", value = "120" }).ok)
        T.eq(env.OGP.Jobs.Config.salary_interval, 120)
        T.falsy(A.act(world, client, "config.set", { file = "ogp_core", key = "salary_interval", value = "1" }).ok, "below the minimum")
        T.falsy(A.act(world, client, "config.set", { file = "ogp_core", key = "nothing", value = "1" }).ok)
        T.falsy(A.act(world, client, "config.set", { file = "nope", key = "x", value = "1" }).ok)
    end)

    T.test("jobs: create, change, delete those of the server owner, reset those of addons", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        env.OGP.Jobs.Register("worker", { name = "Worker", salary = 10 })
        T.truthy(A.act(world, client, "job.create", { id = "baker", def = { name = "Baker" } }).ok)
        T.truthy(A.act(world, client, "job.set", { id = "baker", changes = { salary = 40, weapons = { "weapon_crowbar" } } }).ok)
        T.eq(env.OGP.Jobs.Get("baker").salary, 40)
        T.falsy(A.act(world, client, "job.set", { id = "baker", changes = { salary = -2 } }).ok)
        T.truthy(A.act(world, client, "job.set", { id = "worker", changes = { salary = 15 } }).ok)
        T.falsy(A.act(world, client, "job.delete", { id = "worker" }).ok)
        T.truthy(A.act(world, client, "job.reset", { id = "worker" }).ok)
        T.eq(env.OGP.Jobs.Get("worker").salary, 10)
        T.truthy(A.act(world, client, "job.delete", { id = "baker" }).ok)
        local fromData
        for _, j in ipairs(A.query(world, client, "jobs.list", {}).data.rows) do if j.id == "worker" then fromData = j.fromData end end
        T.eq(fromData, false)
    end)

    -- Commands --------------------------------------------------------------------------------------------------------------------------

    T.test("a command is run for the player, with their permission and their immunity, and what it says comes back", function()
        local world, server, env = A.server()
        local client, alice = A.join(world, server, "alice", { permissions = ALL })
        local _, bob, pb = A.join(world, server, "bob")
        local r = A.run(world, client, "ban " .. pb.id .. " 1h rude")
        T.truthy(r.ok)
        T.truthy(env.OGP.Mod.GetBan(pb.id), "banned")
        T.contains(table.concat(r.lines, " "), "Banned bob")
        local r2 = A.run(world, client, "unban " .. pb.id)
        T.truthy(r2.ok)
        T.eq(env.OGP.Mod.GetBan(pb.id), nil)
        local weak = A.join(world, server, "weak", { permissions = { "ogp_admin.open" } })
        local r3 = A.run(world, weak, "ban " .. pb.id .. " 1h")
        T.contains(r3.lines[1], "You need the permission ogp_core.mod.ban")
        T.falsy(A.run(world, client, "nonsense").ok)
        T.falsy(A.run(world, client, "").ok)
        local noWindow = A.join(world, server, "nobody")
        T.contains(A.run(world, noWindow, "who").message, "may not use")
    end)

    T.test("a command that asks for a code gives it back to the window, and the console-only ones stay in the console", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        for i = 1, 5 do A.join(world, server, "p" .. i) end
        local r = A.run(world, client, "slay @a")
        T.truthy(r.confirm, "a command that reaches many players asks")
        T.truthy(string.match(r.confirm, "^%d%d%d%d$"))
        local done = A.run(world, client, "ogp_confirm " .. r.confirm)
        T.truthy(done.ok)
        local console = A.run(world, client, "db switch mysql")
        T.contains(console.lines[1], "only works from the server console")
    end)

    T.test("everything done from the window is in the logs, and a password never is", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        A.act(world, client, "rank.create", { id = "mod" })
        A.run(world, client, "kick nobody")
        A.act(world, client, "config.set", { file = "ogp_core/database", key = "password", value = "hunter2" })
        env.OGP.Log.Flush(true)
        local rows
        env.OGP.Log.Find({ category = { "admin.action", "admin.command" } }, function(r) rows = r end)
        world:Flush()
        local text = server.env.util.TableToJSON(rows)
        T.contains(text, "rank.create")
        T.contains(text, "admin.command")
        T.falsy(string.find(text, "hunter2", 1, true))
        T.contains(text, "(hidden)")
    end)

    -- The questions ----------------------------------------------------------------------------------------------------------------------

    T.test("the dashboard, the lists of players, and the sheet of a player", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        local _, bob, pb = A.join(world, server, "bob")
        local d = A.query(world, client, "dashboard", {}).data
        T.eq(d.players, 2)
        T.eq(d.version, env.OGP.Version)
        T.eq(d.database, "sqlite")
        T.truthy(d.recent, "the recent events, for who may read the logs")
        local lr = A.query(world, client, "players.list", {})
        T.truthy(lr.ok, tostring(lr.message))
        local list = lr.data
        T.eq(list.total, 2)
        T.eq(list.rows[1].name, "alice")
        T.eq(#A.query(world, client, "players.list", { search = "bo" }).data.rows, 1)
        T.eq(#A.query(world, client, "players.list", { limit = 1 }).data.rows, 1)
        local sheet = A.query(world, client, "players.sheet", { id = pb.id }).data
        T.eq(sheet.name, "bob")
        T.eq(sheet.online, true)
        T.eq(sheet.rank, "everyone")
        T.eq(sheet.warnings, 0)
        T.contains(A.query(world, client, "players.sheet", { id = "abc" }).message, "SteamID64")
        -- away, seen
        server.world:Disconnect(server.world.players[2] and A.join(world, server, "x") or nil)
        local away = A.query(world, client, "players.list", { offline = true }).data
        T.truthy(away.total >= 2)
    end)

    T.test("moderation, tickets and logs are asked a page at a time", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        local _, bob, pb = A.join(world, server, "bob")
        A.run(world, client, "warn " .. pb.id .. " first")
        A.run(world, client, "ban " .. pb.id .. " 1d second")
        local mr = A.query(world, client, "moderation.list", { kind = "ban", active = true })
        T.truthy(mr.ok, tostring(mr.message))
        local mods = mr.data
        T.eq(mods.total, 1)
        T.eq(mods.rows[1].reason, "second")
        T.eq(A.query(world, client, "moderation.list", { player = pb.id }).data.total, 2)
        T.eq(#A.query(world, client, "moderation.list", { player = pb.id, limit = 1 }).data.rows, 1)

        local carol = A.join(world, server, "carol")
        env.OGP.Tickets.Open(carol.localPlayer, "my money is gone")
        local tickets = A.query(world, client, "tickets.list", { status = "active" }).data
        T.eq(tickets.total, 1)
        local shown = A.query(world, client, "tickets.show", { id = tickets.rows[1].id }).data
        T.eq(shown.ticket.player, carol.localPlayer:SteamID64())
        T.eq(shown.messages[1].text, "my money is gone")
        T.contains(A.query(world, client, "tickets.show", { id = 99 }).message, "no such ticket")
        A.run(world, client, "ticketreply 1 give me the time")
        T.eq(A.query(world, client, "tickets.list", { status = "active", mine = true }).data.total, 1)

        env.OGP.Log.Flush(true)
        local logs = A.query(world, client, "logs.find", { category = "mod.*", limit = 10 }).data.rows
        T.eq(#logs, 2)
        T.eq(logs[1].actor_name, "alice")
        local older = A.query(world, client, "logs.find", { category = "mod.*", limit = 10, before = logs[1].id }).data.rows
        T.eq(#older, 1)
        T.truthy(#A.query(world, client, "players.logs", { id = pb.id }).data.rows >= 2)
        local stats = A.query(world, client, "logs.stats", { minutes = 60 }).data
        T.truthy(stats.total >= 2)
        T.truthy(stats.categories[1].count >= 1)
        T.truthy(#A.query(world, client, "logs.categories", {}).data.rows > 10)
    end)

    T.test("the world and the server", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        local rules = A.query(world, client, "world.rules", {}).data.rows
        local gravity
        for _, r in ipairs(rules) do if r.id == "gravity" then gravity = r end end
        T.eq(gravity.type, "float")
        T.truthy(A.run(world, client, "rule set gravity 400").ok)
        T.eq(env.OGP.Rules.Get("gravity"), 400)
        T.eq(A.query(world, client, "world.info", {}).data.players, 2 - 1)
        local addons = A.query(world, client, "server.addons", {}).data
        local found = {}
        for _, a in ipairs(addons.rows) do found[a.id] = a.version end
        T.truthy(found.ogp_core and found.ogp_admin)
        T.truthy(A.query(world, client, "server.performance", {}).data.map)
        T.contains(A.query(world, client, "server.database", {}).message, "ogp_core.database")
    end)

    -- The database ----------------------------------------------------------------------------------------------------------------------------

    T.test("the database: moved by an action behind its permission; a password is never sent nor logged", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = { "ogp_admin.open", "ogp_core.config" } })
        T.contains(A.act(world, client, "database.switch", { driver = "mysql" }).message, "ogp_core.database")

        local admin = A.join(world, server, "bob", { permissions = { "ogp_admin.open", "ogp_core.config", "ogp_core.database" } })
        T.eq(A.query(world, admin, "server.database", {}).data.driver, "sqlite")
        local r = A.act(world, admin, "database.switch", { driver = "sqlite" })
        T.falsy(r.ok)
        T.contains(r.message, "already uses")
        r = A.act(world, admin, "database.switch", { driver = "mysql" })
        T.falsy(r.ok, "no mysqloo here")
        T.contains(r.message, "mysqloo")

        server:ClearOutput()
        T.truthy(A.act(world, admin, "config.set", { file = "ogp_core/database", key = "password", value = "hunter2" }).ok)
        T.eq(env.OGP.DB.Config.password, "hunter2")
        local entry
        for _, e in ipairs(A.query(world, admin, "config.file", { name = "ogp_core/database" }).data.entries) do if e.key == "password" then entry = e end end
        T.eq(entry.secret, true)
        T.eq(entry.value, nil)
        T.eq(entry.shown, "(hidden)")
        T.falsy(string.find(server:Text(), "hunter2", 1, true), "not in the log")
        T.contains(server:Text(), "password = (hidden)")
    end)

    T.test("loaded before the core (the order of the names), it waits for the core", function()
        local uiRoot = (string.gsub(coreRoot, "ogp_core$", "ogp_ui"))
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(uiRoot, "ogp_ui")
        world:AddAddon(root, "ogp_admin")
        local server = world:NewServer()
        server:LoadAutorun("ogp_admin")
        T.eq(server.env.OGP, nil, "nothing yet")
        server:LoadAutorun("ogp_core")
        server:LoadAutorun("ogp_ui")
        T.truthy(server.env.OGP.Admin.Run, "started when the core was loaded")
    end)

    T.test("the owner of a dedicated server gives themselves the first rank with two files, written while the server is off", function()
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon((string.gsub(coreRoot, "ogp_core$", "ogp_ui")), "ogp_ui")
        world:AddAddon(root, "ogp_admin")
        local server = world:NewServer()
        local steamid = "76561198" .. string.format("%09d", #"owner" * 1111 + string.byte("owner", 1))
        server.files["ogp/ranks/owner.json"] = '{ "format": 1, "name": "Owner", "immunity": 100, "permissions": [ "*" ] }'
        server.files["ogp/players/" .. steamid .. ".json"] = '{ "format": 1, "data": { "ogp_core.rank": "owner" } }'
        server:Boot()
        local client = A.join(world, server, "owner")
        T.eq(client.localPlayer:SteamID64(), steamid)
        T.truthy(client.env.OGP.Admin.state.open, "the window is theirs")
        T.truthy(client.env.OGP.Admin.state.can.ranks)
        T.truthy(A.act(world, client, "rank.create", { id = "mod" }).ok)
    end)
end
