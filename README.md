# OGP Admin

The administration of an OGP server, in game. It is a window of the context menu (hold C), with five tabs:

| Tab | What it does |
|---|---|
| Ranks | Create, rename and delete ranks; set what a rank inherits, its immunity and its permissions |
| Players | Give a connected player a rank, or permissions of their own |
| Permissions | Every permission the addons of the server know, with what it is for |
| Settings | The configuration files of every addon, setting by setting, and the database |
| Jobs | Create, change and delete jobs |

Every change is made by the server, which checks the permission it needs first. A change shows at once in every open window.

## Database

OGP keeps the data of players (and later the logs) in a database: the game's SQLite (`sv.db`) by default, or MySQL.

To use MySQL:

1. Put the module **mysqloo** in `garrysmod/lua/bin/` (github.com/FredyH/MySQLOO, Releases). If it is missing, the server log
   names the exact file this server needs (it depends on Windows or Linux, 32 or 64 bits).
2. In the Settings tab, fill in `ogp_core/database`: host, port, database, user, password. The password is never shown again,
   nor written in the log.
3. In the Database section, press **Move everything to MySQL**. Everything is copied, then the server uses MySQL, without a
   restart; it starts on it from then on.

**Move everything to SQLite** goes back the same way. Neither side is ever emptied: a MySQL database shared by several servers
keeps the data of the others.

## Installation

1. Install **OGP Core** (0.16 or later) and **OGP UI**.
2. Put the `ogp_admin` folder in `garrysmod/addons/` on the server.

Clients download what they need from the server.

## Who sees what

| Permission | What it gives |
|---|---|
| `ogp_admin.open` | The window. Without it, the icon is not there. |
| `ogp_core.ranks` | Changes in the Ranks and Players tabs |
| `ogp_core.config` | Changes in the Settings tab |
| `ogp_core.jobs` | Changes in the Jobs tab |
| `ogp_core.database` | The Database section of the Settings tab |

A player can only change the rank or permissions of a player whose immunity is not higher than their own.

The host of a game played alone or shared has every permission. On a dedicated server, give yourself a first rank while the server is off,
with two files:

`garrysmod/data/ogp/ranks/owner.json`:

```json
{ "format": 1, "name": "Owner", "immunity": 100, "permissions": [ "*" ] }
```

`garrysmod/data/ogp/players/<your SteamID64>.json`:

```json
{ "format": 1, "data": { "ogp_core.rank": "owner" } }
```

Start the server: you have every permission, and the rest is done from the window. The second file is read at start and moved into
the database (it is kept in `garrysmod/data/ogp/players/imported/`).

## Ranks

- **everyone** is the rank of the players who have no other. It cannot be deleted or renamed: only its permissions change.
- A rank inherits the permissions of another rank, and every rank ends with those of everyone.
- `ogp_bluerp.*` gives every permission whose name starts with `ogp_bluerp.`, and `*` gives them all.
- `-ogp_bluerp.admin` refuses a permission. Within one rank, a refusal wins over a permission.
- What a rank says comes before what it inherits, and a player's own permissions come before those of their rank: the first one
  that says something about a permission decides.

Ranks are saved in `garrysmod/data/ogp/ranks/`, one file per rank.

## Jobs

The jobs made in the window are saved in `garrysmod/data/ogp/jobs/` and can be deleted. The jobs that an addon makes can be changed, and
"Back to the addon's values" undoes the changes; they cannot be deleted.

## For addon makers

An addon adds a tab of its own. The server side gives what the tab shows and the actions it may run:

```lua
-- server
OGP.Admin.AddState("my_addon", function(ply) return { count = 3 } end)
OGP.Admin.AddAction("my_addon.reset", {
    permission = "my_addon.manage",
    run = function(ply, args) return true end,  -- or false, "why"
})
```

```lua
-- client
OGP.Admin.AddTab("my_addon", {
    title = "My addon",
    build = function(ui, state, act)
        return {
            ui.Label{ "Count: " .. tostring(state.extra.my_addon and state.extra.my_addon.count) },
            ui.Button{ "Reset", on_click = function() act("my_addon.reset", {}) end },
        }
    end,
})
```

`build` runs each time the server sends a new state. `act(action, args)` asks the server, and the player sees the answer as a notification.
The server refuses an action when the player lacks its permission, and accepts 10 actions a second from a player at most.

| Hook | When |
|---|---|
| `OGP.Admin.Loaded` | OGP Admin is loaded (server and client) |
| `OGP.Admin.StateUpdated(state)` | On the client, after a new state |
