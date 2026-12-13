# OGP Admin

The administration of an OGP server, in game. It is a window that F2 opens and closes, only for players who have the permission
`ogp_admin.open`. A menu on the left lists the sections the player may use:

| Section | What it does |
|---|---|
| Dashboard | Players, tickets, warnings and sanctions at a glance, and what addons add |
| Players | The list (with the players who left), and a sheet for each: summary, rank and rights, sanctions, logs, and the pages addons add (OGP RP adds the job and the money). Kick, ban, mute, warn, heal, teleport… from the sheet |
| Moderation | The active bans, the warnings and the mutes, and who gave them |
| Tickets | The reports of the players: read, answer, close |
| Logs | Search the logs by category, player and time; statistics; which categories are kept |
| Ranks and rights | Create, rename and delete ranks; what a rank inherits, its immunity, its permissions; every permission the addons know |
| What addons add | OGP RP adds a Jobs section (create, change and delete jobs) and a Shop section; OGP Inventory a page in the sheet |
| World | The server rules (what players may do) and the map |
| Server | Settings of every addon, the database (SQLite or MySQL), the addons, the performance and the anti-spam |

Everything is done by the server, which checks the permission it needs first: a section a player has no right to is not in their menu.
A command typed in the console or the chat does the same as the window, and what the window does is logged in the category `admin.action`.
A dangerous action (changing the map, moving the database) asks to confirm with a 4-digit code.

## Database

OGP keeps the data of players and the logs in a database: the game's SQLite (`sv.db`) by default, or MySQL.

To use MySQL:

1. Put the module **mysqloo** in `garrysmod/lua/bin/` (github.com/FredyH/MySQLOO, Releases). If it is missing, the server log
   names the exact file this server needs (it depends on Windows or Linux, 32 or 64 bits).
2. In Server → Settings, fill in `ogp_core/database`: host, port, database, user, password. The password is never shown again,
   nor written in the log.
3. In Server → Database, press **Move everything to MySQL**. Everything is copied, then the server uses MySQL, without a
   restart; it starts on it from then on.

**Move everything to SQLite** goes back the same way. Neither side is ever emptied: a MySQL database shared by several servers
keeps the data of the others.

## Installation

1. Install **OGP Core** (0.25 or later) and **OGP UI** (0.2 or later).
2. Put the `ogp_admin` folder in `garrysmod/addons/` on the server.

Clients download what they need from the server.

## Who sees what

| Permission | What it gives |
|---|---|
| `ogp_admin.open` | The window. Without it, F2 does not open it. |
| `ogp_core.players` | The Players section |
| `ogp_core.mod.view`, `.warn`, `.kick`, `.mute`, `.ban`, `.unban` | The Moderation section, and each sanction |
| `ogp_core.tickets` | The Tickets section |
| `ogp_core.logs` | The Logs section and the logs of a player |
| `ogp_core.ranks` | Ranks and rights |
| `ogp_rp.jobs`, `ogp_rp.jobs.assign`, `ogp_rp.economy` | OGP RP's Jobs section, and the job and money pages of a player (when OGP RP is installed) |
| `ogp_core.rules`, `ogp_core.world` | The World section |
| `ogp_core.config`, `ogp_core.database`, `ogp_core.server`, `ogp_core.spam` | The pages of the Server section |

A player can only act on a player whose immunity is not higher than their own.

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

## For addon makers

OGP Admin never touches the game by itself: it asks the server a **query** (to read) or runs an **action** (to change). An addon adds
its own, and a section that shows them.

```lua
-- server
OGP.Admin.AddCapability("my_addon", "my_addon.manage")       -- the window tells the client what the player may do
OGP.Admin.AddQuery("my_addon.list", {
    permission = "my_addon.manage",
    run = function(ply, args, reply) return { rows = { { id = 1, name = "thing" } } } end, -- or false, "why"; reply(...) to answer later
})
OGP.Admin.AddAction("my_addon.reset", {
    permission = "my_addon.manage",
    run = function(ply, args) return true end,   -- or false, "why"
})
OGP.Admin.Changed("my_addon")                      -- tells the open windows to ask again what watches "my_addon"
```

```lua
-- client
OGP.Admin.Section("my_addon", { title = "My addon", order = 60, can = "my_addon", build = function(ui, view)
    local s = ui.State({ rows = {} })
    local function load() view.Query("my_addon.list", {}, function(d) s.rows:Set(d.rows) end) end
    view.Watch({ "my_addon" }, load)
    load()
    return ui.VBox{
        ui.Table{ columns = { { id = "name", title = "Name" } }, rows = s.rows },
        ui.Button{ "Reset", on_click = function() view.Act("my_addon.reset", {}) end },
    }
end })
```

- `view.Query(name, args, fn)`, `view.Act(name, args, fn)` (the outcome is shown as a notification), `view.Run(line, fn)` (runs a command
  line as a command of the core), `view.Watch(topics, fn)`, `view.Every(seconds, fn)`. A section's view is disposed when another opens.
- What an addon knows of each player, in the list and the summary: on the server `OGP.Admin.AddPlayerField("job", function(player) return "medic" end)`
  (a text or a number), on the client `OGP.Admin.PlayerField("job", { title = "Job", order = 30, column = 2 })` (`column`: a width, to add a column to the list).
- A page in the sheet of a player: on the server `OGP.Admin.AddPlayerPage("id", { title, query, permission })` (the query gets `{ id }`, the
  SteamID64), on the client `OGP.Admin.PlayerPage("id", { title, columns })`, or `{ title, build = function(ui, view, p) … end }` to draw it
  yourself (`p` is the sheet).
- A card on the dashboard: on the server `OGP.Admin.AddCard("id", { permission, run = function(ply) return "text" end })`, on the client
  `OGP.Admin.Card("id", { title, build = function(ui, data) … end })`.
- The server accepts 40 queries and 10 actions a second from a player, and refuses an answer larger than 60 kB (ask by pages).

| Hook | When |
|---|---|
| `OGP.Admin.Loaded` | OGP Admin is loaded (server and client) |
