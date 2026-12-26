# Gloaming Combat Text

Scrolling combat text for the **Hour of Twilight** project (3.3.5a client, Interface 30300).
Same job as Mik's Scrolling Battle Text, written from scratch. HoT's custom systems are first-class event sources instead of afterthoughts.

## Install

1. Download `Gloaming-<version>.zip` from [Releases](https://github.com/Dawnforger/gloaming/releases/latest).
2. Extract it into your client's `Interface/AddOns/` folder, so you end up with `Interface/AddOns/Gloaming/Gloaming.toc`.
3. Restart the client and type `/gloam` in game.

To build the zip yourself, run `./package.sh`. It writes to `dist/`.

## What it shows

| Area | Default content |
|---|---|
| `outgoing` | your melee, spells, DoTs, heals, misses, pet damage |
| `incoming` | damage and heals you take, avoids, environmental |
| `notify` | buffs/debuffs, combat enter/leave, XP, honor, rep, money, skill ups, interrupts, dispels |
| `crits` | static "pop" area: killing blows, low health/mana, resource alerts, sticky events |
| `twilight` | Hour of Twilight systems (server messages, custom resources, mapped spells) |

Hits of one spell landing within 0.3 s combine into one line. An AoE like Howling Blast or Cone of Cold shows as `10000 (10 Hits, 3 Crits, AVG 1000)`. The average and the crit merging can each be turned off on the General tab or with `/gloam merge avg off` and `/gloam merge crits off`. Crits pop in larger. Damage is coloured by spell school, including custom schools HoT registers. Vehicles count as you.

## Options window

`/gloam` opens the options window (also under Interface → AddOns → Gloaming). Its tabs are **General**, **Events**, **Areas**, **Twilight** and **Stats**.

### Stats (per character, saved in `GloamingStats`)

- **Best hit for each attack**: one record per attack name, so every rank of a spell shares it. It stores the amount, whether it was a crit, the target and the date. Pet attacks get their own "Pet: …" records. You can reset one row or all of them.
- **Best 10s DPS**: your highest damage over any rolling 10-second window, divided by 10, with the date and zone. The tab also shows your current 10s DPS live.
- **Lifetime damage** and hit count since tracking started.
- When you beat an existing record, "New best!" pops in the `crits` area. You can turn that off on the Stats tab.

`/gloam stats` jumps straight to the tab. `/gloam reset` clears settings only, never your records.

## Commands (`/gloam`)

```
unlock / lock            drag scroll areas
test                     sample text in every area
list                     every event type, state and area
event <KEY> on|off       toggle one event type
route <KEY> <area>       move an event type to another area
color <KEY> rrggbb
style <area> up|down|arcleft|arcright|static
area add|remove <name>   custom scroll areas
size <n>  blizzard on|off
merge <sec> | avg on|off | crits on|off   AoE combining  toggle on|off  reset
sniff                    discovery mode (see below)
spell <id> <KEY>|clear   route a spell ID to an event type
resource add <idx> <name> | remove <name> | list
wire <message>           feed a wire message locally, for testing
```

## Hour of Twilight integration

### 1. Discover what the server sends: `/gloam sniff`

Turn it on and play. It prints to chat:
- every `CHAT_MSG_ADDON` message (prefix, body, channel, sender)
- changes on power indices your class doesn't use (repurposed or custom resources)
- each spell ID that touches you, once per sub-event

Use that output to fill in the three hooks below.

### 2. Server addon messages (wire protocol)

Messages on prefix `HOT` or `HOTSBT` are read as `key=value` pairs separated by `;`. By default they're accepted only as a whisper from yourself or the server. Party, raid and guild messages are ignored so other players can't spoof text.

```
e=KEY;a=25;n=Insanity;c=1;col=9f7fff;i=Spell_Shadow_Twilight;ar=twilight   show an event
t=Hour of Twilight!;c=1;col=ff40ff                                          raw text
def=INSANITY;ar=twilight;col=9f7fff;f=+{a} {n};l=Insanity gained;m=1        declare a type
```

| key | meaning |
|---|---|
| `e` | event key (unknown keys are auto-created in the `twilight` area) |
| `a` `n` `w` | amount, name, who |
| `c` `st` | crit, sticky (`1`) |
| `col` `i` `ar` `s` | hex colour, icon (bare name or full path), area, school mask |
| `def` `f` `l` `m` `sc` | declare a type: key, format (`{a}` `{n}` `{s}`), label, merge, school colours |

Because the server can `def` new types at login, adding a new HoT system needs no addon update. Users can still re-route, recolour or disable each type with `/gloam`.

Server side, Eluna-style example. Check the call against your core's API:

```lua
-- on login: declare the type once
player:SendAddonMessage("HOT", "def=INSANITY;ar=twilight;col=9f7fff;f=+{a} {n};l=Insanity", 7, player)
-- when it happens
player:SendAddonMessage("HOT", "e=INSANITY;a=" .. gained .. ";n=Insanity", 7, player)
```

If HoT already has its own addon-message format, register a parser instead:

```lua
Gloaming:RegisterMessageHandler("HOTSYS", function(msg, channel, sender)
    local kind, value = msg:match("^(%w+):(%d+)$")
    Gloaming:Emit("TWILIGHT_GAIN", { amount = tonumber(value), name = kind })
end)
```

### 3. Custom resources

`/gloam resource add 4 Insanity` polls `UnitPower("player", 4)` ten times a second and shows gains (and losses if enabled) in the `twilight` area. Edit `GloamingDB.hot.resources` for `loss`, `min`, `alert` (threshold pop) and `color`.

### 4. Spell map

`/gloam spell 12345 TWILIGHT_PROC` moves a custom spell's combat-log events out of the normal areas and into its own type.

## Lua API (for HoT modules / other addons)

```lua
Gloaming:RegisterEventType(key, { area=, color={r,g,b}, fmt="+{a} {n}", label=, merge=, icon= })
Gloaming:Emit(key, { amount=, name=, who=, icon=, crit=, school=, color=, area=, text= })
Gloaming:RegisterSchool(mask, name, r, g, b)
Gloaming:RegisterPowerName(index, name)
Gloaming:MapSpell(spellId, key)
Gloaming:RegisterMessageHandler(prefix, fn)
Gloaming:AddEmitHook(fn)      -- fn(key, data) -> nil | false (swallow) | newKey, newData
Gloaming:AddCombatHook(fn)    -- raw CLEU args; return true to swallow
Gloaming:On(event, fn)        -- game events + GLOAMING_DB_READY / GLOAMING_READY
```

## Files

`Core.lua` defaults, saved vars, dispatch · `Events.lua` event types, schools, merge and format · `Display.lua` scroll areas and animator · `Parser.lua` 3.3.5 combat log · `Sources.lua` XP, rep, honor, money, warnings · `HoT.lua` Hour of Twilight bridge · `Stats.lua` personal records · `Config.lua` slash commands · `Options.lua` options window

Offline tests: `luajit tests/harness.lua Gloaming`

## License

MIT. See [LICENSE](LICENSE).
