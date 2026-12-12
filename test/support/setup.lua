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

    -- An action sent the way the window sends it; returns the answer of the server { ok, message, lines }.
    function A.act(world, client, action, args)
        local got
        client.env.OGP.Admin.Act(action, args, function(r) got = r end)
        world:Flush()
        return got
    end

    -- A question asked the way the window asks it; returns { ok, data | message }.
    function A.query(world, client, name, args)
        local got
        client.env.OGP.Admin.Query(name, args, function(r) got = r end)
        world:Flush()
        return got
    end

    -- A command of OGP run from the window: the result of the action.
    function A.run(world, client, line) return A.act(world, client, "command.run", { line = line }) end

    return A
end
