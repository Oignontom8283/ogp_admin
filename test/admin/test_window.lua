return function(T, Mock, root, coreRoot)
    local A = require("setup")(Mock, root, coreRoot)
    local ALL = { "ogp_admin.open", "ogp_core.ranks", "ogp_core.config", "ogp_core.jobs", "ogp_core.database", "ogp_core.logs", "ogp_core.mod.view", "ogp_core.mod.ban",
        "ogp_core.mod.unban", "ogp_core.mod.warn", "ogp_core.mod.kick", "ogp_core.mod.mute", "ogp_core.tickets", "ogp_core.rules", "ogp_core.world", "ogp_core.server",
        "ogp_core.players", "ogp_core.economy", "ogp_core.jobs.assign", "ogp_core.spam", "ogp_core.announce" }

    local function texts(panel, out)
        out = out or {}
        if panel.GetText then
            local ok, t = pcall(panel.GetText, panel)
            if ok and type(t) == "string" and t ~= "" then out[#out + 1] = t end
        end
        if panel.GetLabel then out[#out + 1] = tostring(panel:GetLabel()) .. " " .. tostring(panel:GetValue()) end
        if panel.GetRows and panel.ComponentName == "Table" then
            for _, row in ipairs(panel:GetRows()) do
                for _, v in pairs(row) do if type(v) == "string" or type(v) == "number" then out[#out + 1] = tostring(v) end end
            end
        end
        for _, child in ipairs(panel.GetChildren and panel:GetChildren() or {}) do texts(child, out) end
        return out
    end
    local function all(panel) return table.concat(texts(panel), "|") end

    local function find(panel, name, out)
        out = out or {}
        if panel.ComponentName == name then out[#out + 1] = panel end
        for _, child in ipairs(panel.GetChildren and panel:GetChildren() or {}) do find(child, name, out) end
        return out
    end
    local function button(panel, text)
        for _, b in ipairs(find(panel, "Button")) do if b:GetText() == text then return b end end
    end

    local function dialogs(client)
        local out = {}
        for _, w in ipairs(client.env.OGP.UI.Windows.List()) do
            if string.find(w:GetId() or "", "ogp_ui.dialog.", 1, true) and w:IsOpen() then out[#out + 1] = w end
        end
        return out
    end

    -- A window open on a section, with the answers of the server in.
    local function opened(opts)
        local world, server, env = A.server()
        local client, alice = A.join(world, server, "alice", { permissions = (opts and opts.permissions) or ALL })
        local window = client.env.OGP.Admin.GetWindow()
        window:Open()
        world:Flush()
        return world, server, env, client, window
    end
    local function show(world, client, id)
        client.env.OGP.Admin.Show(id)
        world:Flush()
        client:Frame()
        return client.env.OGP.Admin.GetWindow()
    end

    T.test("the window exists only for a player who may open it, and goes when they no longer may", function()
        local world, server, env = A.server()
        local client, alice = A.join(world, server, "alice")
        T.eq(client.env.OGP.Admin.GetWindow(), nil)
        env.OGP.Permissions.Grant(alice, "ogp_admin.open")
        world:Flush()
        T.truthy(client.env.OGP.Admin.GetWindow())
        env.OGP.Permissions.Unset(alice, "ogp_admin.open")
        world:Flush()
        T.eq(client.env.OGP.Admin.GetWindow(), nil)
    end)

    T.test("the sections listed are those the player may use, in order", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = { "ogp_admin.open" } })
        local names = {}
        for _, def in ipairs(client.env.OGP.Admin.ListedSections()) do names[#names + 1] = def.id end
        T.eq(table.concat(names, ","), "dashboard,players", "nothing else without a permission")
        local _, _, _, full = opened()
        names = {}
        for _, def in ipairs(full.env.OGP.Admin.ListedSections()) do names[#names + 1] = def.id end
        T.eq(table.concat(names, ","), "dashboard,players,moderation,tickets,logs,ranks,jobs,world,server")
    end)

    T.test("every section opens and shows what the server answers, without error", function()
        local world, server, env, client, window = opened()
        env.OGP.Ranks.Create("mod", { name = "Moderator", permissions = { "ogp_rp.*", "-ogp_rp.admin" } })
        env.OGP.Jobs.Register("worker", { name = "Worker", salary = 10 })
        local _, bob, pb = A.join(world, server, "bob")
        env.OGP.Tickets.Open(bob, "I am stuck")
        env.OGP.Mod.Warn(pb.id, { reason = "be nice", actor = nil })
        env.OGP.Log.Flush(true)
        world:Flush()
        local expected = {
            dashboard = { "The server", "Tickets waiting", "ticket.open" },
            players = { "alice", "bob", "Choose a player." },
            moderation = { "Lift the chosen", "Ban a player..." },
            tickets = { "bob", "I am stuck", "Choose a ticket." },
            logs = { "Category (mod.*", "events", "What is recorded", "ticket.open" },
            ranks = { "New rank", "Moderator", "ogp_core.ranks" },
            jobs = { "Worker  (worker, from an addon", "New job" },
            world = { "ai_disabled", "gravity", "Clean up the map", "What there is the most" },
            server = { "ogp_core", "ogp_admin", "Tick" },
        }
        for _, def in ipairs(client.env.OGP.Admin.ListedSections()) do
            local w = show(world, client, def.id)
            local shown = all(w)
            T.falsy(string.find(shown, "failed to open", 1, true), def.id .. " opens: " .. shown)
            for _, word in ipairs(expected[def.id] or {}) do T.contains(shown, word, def.id) end
        end
        T.falsy(string.find(client:Text(), "rror", 1, true), client:Text())
        T.falsy(string.find(server:Text(), "failed", 1, true), server:Text())
    end)

    T.test("the player chosen in the list shows their sheet, with the buttons their permissions allow", function()
        local world, server, env, client, window = opened()
        local _, bob, pb = A.join(world, server, "bob")
        world:Flush()
        local w = show(world, client, "players")
        local table_ = find(w, "Table")[1]
        table_:SetValue(pb.id)
        world:Flush()
        client:Frame()
        local shown = all(w)
        T.contains(shown, "SteamID64")
        T.contains(shown, pb.id)
        T.contains(shown, "Sanctions")
        for _, b in ipairs({ "Warn", "Kick", "Ban", "Mute", "Gag", "Go to", "Bring", "Freeze", "Heal", "Slay" }) do T.truthy(button(w, b), b) end
        -- someone who may only warn
        local world2, _, _, small = opened({ permissions = { "ogp_admin.open", "ogp_core.mod.warn" } })
        local w2 = show(world2, small, "players")
        T.eq(#find(w2, "Table"), 1)
    end)

    T.test("banning from the sheet asks for the length and the reason, then bans", function()
        local world, server, env, client, window = opened()
        local _, bob, pb = A.join(world, server, "bob")
        world:Flush()
        local w = show(world, client, "players")
        find(w, "Table")[1]:SetValue(pb.id)
        world:Flush()
        client:Frame()
        button(w, "Ban"):DoClick()
        local open = dialogs(client)
        T.eq(#open, 1)
        local inputs = find(open[1], "TextEntry")
        inputs[1]:Type("2h")
        inputs[2]:Type("griefing")
        button(open[1], "Ban"):DoClick()
        world:Flush()
        local ban = env.OGP.Mod.GetBan(pb.id)
        T.truthy(ban)
        T.eq(ban.reason, "griefing")
        T.eq(#dialogs(client), 0, "the dialog is gone")
    end)

    T.test("a command that asks for a code shows what will happen, and runs it when the player agrees", function()
        local world, server, env, client, window = opened()
        for i = 1, 5 do A.join(world, server, "p" .. i) end
        client.env.OGP.Admin.Run("slay @a")
        world:Flush()
        local open = dialogs(client)
        T.eq(#open, 1)
        T.contains(all(open[1]), "This reaches 6 players.")
        button(open[1], "Yes, do it"):DoClick()
        world:Flush()
        T.contains(client.notifications[#client.notifications].text, "slew")
    end)

    T.test("ranks: a rank is created, deleted after a confirmation", function()
        local world, server, env, client, window = opened()
        local w = show(world, client, "ranks")
        local inputs = find(w, "TextEntry")
        inputs[1]:Type("helper")
        inputs[2]:Type("Helper")
        button(w, "Create"):DoClick()
        world:Flush()
        T.truthy(env.OGP.Ranks.Get("helper"))
        client:Frame()
        w = client.env.OGP.Admin.GetWindow()
        button(w, "Delete this rank"):DoClick()
        T.eq(#dialogs(client), 1)
        button(dialogs(client)[1], "Delete"):DoClick()
        world:Flush()
        T.eq(env.OGP.Ranks.Get("helper"), nil)
    end)

    T.test("tickets: choose one, read it, answer it", function()
        local world, server, env, client, window = opened()
        local bobClient, bob = A.join(world, server, "bob")
        env.OGP.Tickets.Open(bob, "my car vanished")
        world:Flush()
        local w = show(world, client, "tickets")
        find(w, "Table")[1]:SetValue(1)
        world:Flush()
        client:Frame()
        T.contains(all(w), "my car vanished")
        local input = find(w, "TextEntry")[1]
        input:Type("what car?")
        button(w, "Answer"):DoClick()
        world:Flush()
        T.eq(env.OGP.Tickets.Get(1).status, "claimed")
        T.contains(bobClient:Text(), "[Ticket #1] alice: what car?")
    end)

    T.test("a section follows the changes the server tells, and stops when the player goes elsewhere", function()
        local world, server, env, client, window = opened()
        local w = show(world, client, "ranks")
        T.falsy(string.find(all(w), "Helpers", 1, true))
        env.OGP.Ranks.Create("helper", { name = "Helpers" })
        world:Flush()
        client:Frame()
        T.contains(all(client.env.OGP.Admin.GetWindow()), "Helpers")
        show(world, client, "dashboard")
        env.OGP.Ranks.Create("other", { name = "Other" })
        world:Flush()
        T.falsy(string.find(client:Text(), "rror", 1, true))
    end)

    T.test("an addon adds a section, a page to the sheet of a player and a card to the dashboard", function()
        local world, server, env = A.server()
        env.OGP.Permissions.Register("demo.view", {})
        env.OGP.Admin.AddCapability("demo", "demo.view")
        env.OGP.Admin.AddQuery("demo.mine", { permission = "demo.view", run = function(ply, a) return { rows = { { id = 1, name = "thing of " .. a.id } } } end })
        env.OGP.Admin.AddPlayerPage("demo", { title = "Demo page", query = "demo.mine" })
        env.OGP.Admin.AddCard("demo", { permission = "demo.view", run = function() return "42 things" end })
        local client, alice = A.join(world, server, "alice", { permissions = { "ogp_admin.open", "demo.view" } })
        local Admin = client.env.OGP.Admin
        Admin.Section("demo", { title = "Demo", order = 5, can = "demo", build = function(ui) return ui.Label{ "hello from demo" } end })
        Admin.PlayerPage("demo", { title = "Demo page", columns = { { id = "name", title = "Name" } } })
        Admin.Card("demo", { title = "Demo card", build = function(ui, data) return ui.Label{ data } end })
        Admin.GetWindow():Open()
        client.env.OGP.Admin.state.can.demo = true
        world:Flush()
        local names = {}
        for _, def in ipairs(Admin.ListedSections()) do names[#names + 1] = def.id end
        T.eq(names[1], "demo")
        local w = show(world, client, "demo")
        T.contains(all(w), "hello from demo")
        w = show(world, client, "dashboard")
        T.contains(all(w), "42 things")
        w = show(world, client, "players")
        find(w, "Table")[1]:SetValue(alice:SteamID64())
        world:Flush()
        client:Frame()
        T.contains(all(w), "thing of " .. alice:SteamID64())
        local titles = {}
        for _, tabs in ipairs(find(w, "Tabs")) do for _, t in ipairs(tabs._tabs) do titles[#titles + 1] = t.title end end
        T.contains(table.concat(titles, "|"), "Demo page")
    end)

    T.test("a section that breaks says so instead of leaving the window empty", function()
        local world, server, env, client = opened()
        client.env.OGP.Admin.Section("broken", { title = "Broken", build = function() error("oops") end })
        client.env.OGP.Admin.state.can.x = true
        local w = show(world, client, "broken")
        T.contains(all(w), "failed to open")
    end)

    T.test("an action's outcome is shown as a notification", function()
        local world, server, env = A.server()
        local client = A.join(world, server, "alice", { permissions = ALL })
        client.env.OGP.Admin.Act("rank.create", { id = "mod" })
        world:Flush()
        T.eq(client.notifications[#client.notifications].text, "Done.")
        client.env.OGP.Admin.Act("rank.create", { id = "mod" })
        world:Flush()
        T.contains(client.notifications[#client.notifications].text, "already exists")
    end)
end
