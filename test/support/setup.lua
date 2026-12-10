-- A server with the core, OGP UI and OGP Admin, and players who join.
--   local world, server, env = A.server()
--   local client, ply, player = A.join(world, server, "alice", { rank = "admin" | permissions = { "ogp_admin.open", ... } })
--   A.act(world, client, "rank.create", { id = "mod" }) -> the result the client got { ok, message }

return function(Mock, root, coreRoot)
    local uiRoot = (string.gsub(coreRoot, "ogp_core$", "ogp_ui"))
    local A = {}

    function A.server()
        local world = Mock.NewWorld(coreRoot)
        world:AddAddon(uiRoot, "ogp_ui")
        world:AddAddon(root, "ogp_admin")
        local server = world:NewServer()
        server:Boot()
        return world, server, server.env
    end

    function A.join(world, server, name, opts)
        opts = opts or {}
        local client = world:NewClient(name)
        local ply = client.localPlayer
        server:Run("PlayerInitialSpawn", ply)
        for _, perm in ipairs(opts.permissions or {}) do server.env.OGP.Permissions.Grant(ply, perm) end
        client:Boot()
        world:Flush()
        local results = {}
        client.results = results
        return client, ply, server.env.OGP.Players.GetByEntity(ply)
    end

    -- An action sent the way the window sends it; returns the answer of the server.
    function A.act(world, client, action, args)
        local got
        local receivers = client.receivers
        local previous = receivers["ogp_admin_result"]
        receivers["ogp_admin_result"] = function(len)
            got = client.env.util.JSONToTable(client.env.net.ReadString())
        end
        client.env.OGP.Admin.Act(action, args)
        world:Flush()
        receivers["ogp_admin_result"] = previous
        return got
    end

    return A
end
