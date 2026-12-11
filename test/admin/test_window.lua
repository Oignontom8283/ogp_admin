return function(T, Mock, root, coreRoot)
    local A = require("setup")(Mock, root, coreRoot)
    local ALL = { "ogp_admin.open", "ogp_core.ranks", "ogp_core.config", "ogp_core.jobs", "ogp_core.database" }

    local function texts(panel, out)
        out = out or {}
        if panel.GetText then
            local ok, t = pcall(panel.GetText, panel)
            if ok and type(t) == "string" and t ~= "" then out[#out + 1] = t end
        end
        for _, child in ipairs(panel.GetChildren and panel:GetChildren() or {}) do texts(child, out) end
        return out
    end

    T.test("the window exists only for a player who may open it, and goes when they no longer may", function()
        local world, server, env = A.server()
        local client, alice = A.join(world, server, "alice")
        T.eq(client.env.OGP.Admin.GetWindow(), nil)
        env.OGP.Permissions.Grant(alice, "ogp_admin.open")
        env.OGP.Admin.SendState(alice)
        world:Flush()
        T.truthy(client.env.OGP.Admin.GetWindow())
        env.OGP.Permissions.Unset(alice, "ogp_admin.open")
        env.OGP.Admin.SendState(alice)
        world:Flush()
        T.eq(client.env.OGP.Admin.GetWindow(), nil)
    end)

    T.test("F2 opens and closes the window, only for a player who may open it", function()
        local world, server, env = A.server()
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

    T.test("every tab is drawn from the state, without error", function()
        local world, server, env = A.server()
        env.OGP.Ranks.Create("mod", { name = "Moderator", permissions = { "ogp_rp.*", "-ogp_rp.admin" } })
        env.OGP.Jobs.Register("worker", { name = "Worker", salary = 10 })
        local client = A.join(world, server, "alice", { permissions = ALL })
        A.join(world, server, "bob")
        world:Flush()
        local window = client.env.OGP.Admin.GetWindow()
        window:Open()
        client:Frame()
        local all = table.concat(texts(window), "|")
        T.contains(all, "New rank")
        T.contains(all, "Worker  (worker, from an addon)")
        T.contains(all, "Moderator")
        local ui = client.env.OGP.UI
        local state = client.env.OGP.Admin.state
        for _, name in ipairs({ "RanksTab", "PlayersTab", "PermissionsTab", "SettingsTab", "JobsTab" }) do
            local nodes = client.env.OGP.Admin[name](ui, state)
            T.truthy(#nodes > 0, name)
            local panel = ui.Mount(ui.VBox{ nodes })
            T.truthy(panel, name)
            if name == "SettingsTab" then
                local shown = table.concat(texts(panel), "|")
                T.contains(shown, "In use: SQLite (the game's sv.db)")
                T.contains(shown, "Move everything to MySQL")
                T.contains(shown, "(not set)", "the password says whether it is set, never what it is")
            end
        end
        T.falsy(string.find(client:Text(), "rror", 1, true), client:Text())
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
