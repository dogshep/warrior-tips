-- Offline smoke test for addon/WarriorTips with a mocked WoW Forever API.
-- Run: lua5.1 tests/run.lua [secret]
-- "secret" mirrors what /wtips probe found on Forever: in combat rage, health and
-- cooldowns are secret, auras come back nil, own cast spell ids stay readable.
local SECRET_MODE = arg[1] == "secret"
local SECRET = setmetatable({}, { __lt = function() error("compared a secret") end, __le = function() error("compared a secret") end,
  __eq = function() error("compared a secret") end, __index = function() error("indexed a secret") end })
local now, inCombat, timers, printed, shown = 1000, false, {}, {}, {}
local state = { rage = 20, targetHp = 1, cdStart = {}, shoutExp = 1000 + 100 }
local CD = { [102] = 180, [103] = 1800, [105] = 6, [106] = 10 }
local indicatorShown = 0
local function hide(v) if SECRET_MODE and inCombat then return SECRET end return v end

_G.issecretvalue = function(v) return v == SECRET end
GetTime = function() return now end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
strsplit = function(sep, s) local out = {} for w in s:gmatch("[^" .. sep .. "]+") do out[#out + 1] = w end return unpack(out) end
strlower, strtrim = string.lower, function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
Enum = { PowerType = { Rage = 1 }, AddOnRestrictionState = { Activating = 1 }, LuaCurveType = { Step = 1 },
  DamageMeterSessionType = { Current = 1 }, DamageMeterType = { DamageDone = 0 } }
SOUNDKIT = { RAID_WARNING = 1 }; PlaySound = function() end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end }
SlashCmdList = {}
local TOC_VERSION = io.open("WarriorTips/WarriorTips.toc"):read("*a"):match("## Version: (%S+)")
C_AddOns = { GetAddOnMetadata = function(name, field) if name == "WarriorTips" and field == "Version" then return TOC_VERSION end end }
local IDS = { Execute = 101, ["Death Wish"] = 102, Recklessness = 103, ["Battle Shout"] = 104, Bloodthirst = 105, Whirlwind = 106, ["Heroic Strike"] = 107,
  ["Sunder Armor"] = 108, ["Demoralizing Shout"] = 109, ["Thunder Clap"] = 110, Overpower = 111 }
local NAMES = {}; for k, v in pairs(IDS) do NAMES[v] = k end; NAMES[6603] = "Auto Attack"
C_Spell = {
  GetSpellInfo = function(n) return IDS[n] and { spellID = IDS[n], name = n } end,
  GetSpellName = function(id) return NAMES[id] end,
  GetSpellTexture = function(id) return 1000 + id end,
  GetSpellCooldown = function(id)
    local start = state.cdStart[id] or 0
    if start > 0 and now >= start + CD[id] then start = 0 end
    return { startTime = hide(start), duration = hide(start > 0 and CD[id] or 0) }
  end,
  IsSpellUsable = function(id)
    if id == 101 then return state.targetHp < 0.2, false end
    if id == 111 then return state.opUsable or false, false end
    return true, false
  end,
}
C_UnitAuras = { GetPlayerAuraBySpellID = function(id)
  if SECRET_MODE and inCombat then return nil end   -- Forever returns nil for a hidden aura
  if id == 104 and state.shoutExp > now then return { expirationTime = state.shoutExp, duration = 120 } end
end }
-- Target debuffs from anyone. Forever hides them in combat (secret mode); readable mode sees them.
state.targetAuras = {}
C_UnitAuras.GetAuraDataBySpellName = function(unit, name, filter)
  if SECRET_MODE and inCombat then return nil end
  local a = state.targetAuras[name]
  if unit == "target" and filter == "HARMFUL" and a and a.expirationTime > now then return a end
end
C_Secrets = { ShouldSpellAuraBeSecret = function() return SECRET_MODE and inCombat end, HasSecretRestrictions = function() return true end,
  ShouldAurasBeSecret = function() return SECRET_MODE and inCombat end }
CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
C_CurveUtil = { CreateColorCurve = function()
  local c = { points = {} }
  function c:SetType() end
  function c:AddPoint(x, col) self.points[#self.points + 1] = { x = x, col = col } end
  return c
end }
UnitPowerPercent = function(_, _, _, curve)
  local pct, col = state.rage / 100, nil
  for _, p in ipairs(curve.points) do if pct >= p.x then col = p.col end end
  if SECRET_MODE and inCombat then
    return { GetRGBA = function() return SECRET, SECRET, SECRET, col.a == 1 and SECRET or SECRET end, _alpha = col.a }
  end
  return { GetRGBA = function() return col.r, col.g, col.b, col.a end }
end
C_DamageMeter = { IsDamageMeterAvailable = function() return true, "" end,
  GetCombatSessionSourceFromType = function()
    if inCombat then return SECRET end
    return { totalAmount = 60000, combatSpells = { { spellID = 105, totalAmount = 20000 }, { spellID = 6603, totalAmount = 25000 },
      { spellID = 106, totalAmount = 9000 }, { spellID = 101, totalAmount = 6000 } } }
  end }
C_Timer = {
  After = function(d, fn) timers[#timers + 1] = { at = now + d, fn = fn } end,
  NewTicker = function(d, fn) local t = { at = now + d, fn = fn, every = d }; timers[#timers + 1] = t; t.Cancel = function() t.dead = true end; return t end,
}
C_Spell.IsSpellInRange = function() return state.inRange end
IsInInstance = function() return state.instanceType ~= nil, state.instanceType or "none" end
UnitPower = function() return hide(state.rage) end
UnitHealth = function(u) return SECRET end
UnitExists = function() return true end
UnitCanAttack = function() return true end
UnitLevel = function(u) return u == "player" and 60 or -1 end
UnitClassification = function() return "worldboss" end
UnitClass = function() return "Warrior", "WARRIOR" end
UnitGUID = function() return "Player-1" end
UnitAffectingCombat = function() return inCombat end
state.form = 3   -- Berserker Stance
GetShapeshiftForm = function() return state.form end
GetBuildInfo = function() return "1.60.1", "70938", "", 16001 end

local frames = {}
local function newObj()
  local o = {}
  return setmetatable(o, { __index = function(t, k) return function(self, ...)
    if k == "SetText" then self._text = ...; elseif k == "Show" and self._text then shown[#shown + 1] = { t = now, text = self._text } end
    if k == "CreateFontString" or k == "CreateTexture" then local c = newObj(); self._child = c; return c end
  end end })
end
local panelLines = {}
CreateFrame = function(kind, name)
  local f = newObj()
  if kind == "ScrollingMessageFrame" then f.AddMessage = function(_, m) panelLines[#panelLines + 1] = m:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end end
  f.RegisterEvent = function(self, e) local ev = rawget(self, "events") or {}; rawset(self, "events", ev); ev[e] = true end
  f.RegisterUnitEvent = f.RegisterEvent
  f.UnregisterEvent = function(self, e) local ev = rawget(self, "events"); if ev then ev[e] = nil end end
  f.SetScript = function(self, s, fn) self[s] = fn end
  -- Tip text lives in the font string, record it when the frame shows.
  f.CreateFontString = function(self) local fs = newObj(); fs.SetText = function(s, t) rawset(self, "_text", t) end
    -- Secret colors may be passed to SetTextColor; count them (the rage indicator).
    fs.SetTextColor = function(_, r) if r == SECRET then indicatorShown = indicatorShown + 1 end end
    return fs end
  f.Show = function(self)
    rawset(self, "_shown", true)
    local t = rawget(self, "_text")
    -- Slash command replies show on the tip text too ("Warrior Tips: ..."); they are not tips.
    if t and not t:find("^Warrior Tips: ") then shown[#shown + 1] = { t = now, text = t } end
  end
  -- The report card window is not a tip: keep it out of the tips list.
  if name == "WarriorTipsReport" or name == "WarriorTipsCopy" then f.Show = function(self) rawset(self, "_shown", true) end end
  f.Hide = function(self) rawset(self, "_shown", false) end
  f.IsShown = function(self) return rawget(self, "_shown") == true end
  f.SetChecked = function(self, v) rawset(self, "_checked", v) end
  f.GetChecked = function(self) return rawget(self, "_checked") end
  f.Click = function(self) local h = rawget(self, "OnClick"); if h then rawset(self, "_checked", not rawget(self, "_checked")); h(self) end end
  rawset(f, "_name", name)
  frames[#frames + 1] = f
  return f
end
UIParent = newObj()

local ns = {}
for _, file in ipairs({ "Core.lua", "Probe.lua", "Tips.lua", "Report.lua", "Options.lua" }) do
  assert(loadfile("WarriorTips/" .. file))("WarriorTips", ns)
end
assert(TOC_VERSION and ns.version == TOC_VERSION, "version comes from the toc: " .. tostring(ns.version))
local function fire(e, ...) for _, f in ipairs(frames) do local ev, h = rawget(f, "events"), rawget(f, "OnEvent"); if ev and ev[e] and h then h(f, e, ...) end end end
local function advance(sec)
  local stop = now + sec
  while true do
    table.sort(timers, function(a, b) return a.at < b.at end)
    local t = timers[1]
    if not t or t.at > stop then break end
    table.remove(timers, 1)
    now = t.at
    if not t.dead then t.fn(); if t.every then t.at = now + t.every; timers[#timers + 1] = t end end
  end
  now = stop
end

local function cast(name)
  local id = IDS[name]
  if CD[id] then state.cdStart[id] = now end
  if name == "Battle Shout" then state.shoutExp = now + 120 end
  if name == "Sunder Armor" or name == "Demoralizing Shout" or name == "Thunder Clap" then
    local a = state.targetAuras[name]
    local n = a and a.expirationTime > now and a.applications or 0
    state.targetAuras[name] = { expirationTime = now + 30, duration = 30, applications = name == "Sunder Armor" and math.min(5, n + 1) or 0 }
  end
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-" .. now, id)
end
-- Fight for `sec` seconds pressing Bloodthirst every 10s (too slow on purpose).
local function fight(sec)
  local stop = now + sec
  while now < stop do
    if (state.cdStart[105] or 0) + 10 <= now then cast("Bloodthirst") end
    if state.targetHp < 0.2 and math.floor(now) % 3 == 0 then cast("Execute") end
    if math.floor(now) % 2 == 0 then cast("Heroic Strike") end   -- filler: the player is busy, not idle
    advance(1)
  end
end

fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD")
advance(3)
ns.debug = true
SlashCmdList.WARRIORTIPS("probe")
-- Pull: restriction activates, combat starts, encounter starts.
fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
inCombat = true
fire("PLAYER_REGEN_DISABLED")
fire("ENCOUNTER_START")
local pull = now
fight(2); cast("Death Wish")                             -- Death Wish on pull
fight(3)
state.rage = 95; fight(5); state.rage = 30              -- rage cap (indicator in secret mode)
fight(85)                                               -- shout expires 100s after login
fight(10); cast("Battle Shout")                         -- recast late
fight(85)                                               -- Death Wish back ~180s after the pull
state.targetHp = 0.15; fight(15)                        -- execute phase
inCombat = false
fire("PLAYER_REGEN_ENABLED")
advance(3)

print("== tips shown (" .. (SECRET_MODE and "secret" or "readable") .. " mode)")
for _, s in ipairs(shown) do print(("  +%3ds  %s"):format(s.t - pull, s.text)) end
print("== rage indicator colored from a secret value " .. indicatorShown .. " times")
print("== chat")
for _, m in ipairs(printed) do print("  " .. m) end
-- Assertions: the tips that fired, in order, and the lines of the report card.
local expectTips = { "Boss pull: Death Wish ready" }
if not SECRET_MODE then expectTips[#expectTips + 1] = "Rage capped: queue Heroic Strike (Cleave on packs)" end
for _, t in ipairs({ "Battle Shout drops in 5s", "Battle Shout is down: recast it", "Death Wish is ready again", "Execute phase: Recklessness + Death Wish ready, then Execute" }) do
  expectTips[#expectTips + 1] = t
end
local gotTips = {}
for _, s in ipairs(shown) do gotTips[#gotTips + 1] = s.text end
assert(table.concat(gotTips, "\n") == table.concat(expectTips, "\n"), "tips shown:\n" .. table.concat(gotTips, "\n"))
assert((indicatorShown > 0) == (SECRET_MODE and true or false), "rage indicator count: " .. indicatorShown)
-- The report card is a window now: its lines live in WT.lastReport.
local function sawChat(text)
  local r = ns.lastReport
  if not r then return false end
  for _, m in ipairs(r.lines) do if m:find(text, 1, true) then return true end end
  for _, m in ipairs(r.advice) do if m:find(text, 1, true) then return true end end
  return false
end
for _, line in ipairs({
  "Boss fight 3:25, 292 DPS.", "Execute phase 15s: 5 Executes.", "Death Wish used.",
  "Bloodthirst: 21 casts, about 32 possible.", "Recklessness was ready on this boss and not used.",
}) do assert(sawChat(line), "report line missing: " .. line) end
local errors = 0
for _, m in ipairs(printed) do if m:find("error") and not m:find("^Warrior Tips:   ") then errors = errors + 1 end end
for _, m in ipairs(ns.debugLog) do if m:find("error") then print("  log: " .. m); errors = errors + 1 end end
if errors > 0 then print("FAILED: " .. errors .. " errors"); os.exit(1) end

SlashCmdList.WARRIORTIPS("report show")
assert(ns.lastReport and #ns.lastReport.lines > 0, "report card not kept")
assert(ns.copyText:find("Melee range", 1, true) and ns.copyText:find("probe results", 1, true), "probe copy text: " .. tostring(ns.copyText))
SlashCmdList.WARRIORTIPS("probe show")
assert(ns.db.lastProbeText and ns.db.lastProbeText:find("Melee range", 1, true), "last probe text saved")
assert(ns.copyText == ns.db.lastProbeText, "probe show reopens the saved text")
print("== probe copy window ok")
print("== report card window ok")
for _, l in ipairs(ns.lastReport.lines) do print("  card: " .. l) end for i, a in ipairs(ns.lastReport.advice) do print("  card " .. i .. ". " .. a) end

-- Style commands: size and colors apply without errors.
for _, c in ipairs({ "size 26", "color red", "ragecolor 00ff88", "color nope", "size 99", "status" }) do
  SlashCmdList.WARRIORTIPS(c)
end
assert(ns.db.fontSize == 40 and ns.db.color[1] == 1 and ns.db.color[2] == 0.25 and math.abs(ns.db.rageColor[3] - 136 / 255) < 1e-6, "style settings")
print("== style commands ok")

-- Debug mode: a short trash fight still gets the full card.
SlashCmdList.WARRIORTIPS("debug on")
local before = #printed
UnitLevel = function() return 60 end
UnitClassification = function() return "normal" end
inCombat = true
fire("PLAYER_REGEN_DISABLED")
fight(8)
inCombat = false
fire("PLAYER_REGEN_ENABLED")
advance(3)
print("== debug report on an 8s trash fight")
local sawDebug = false
-- Nothing goes to chat on its own (chat lines from an addon taint the chat history on Forever).
assert(#printed == before, "the addon printed to chat during or after a fight: " .. tostring(printed[before + 1]))
for _, l in ipairs(ns.debugLog) do print("  " .. l); if l:find("%[debug%] casts:") then sawDebug = true end end
assert(sawDebug, "debug report missing from the debug log")
SlashCmdList.WARRIORTIPS("log")
assert(ns.copyText:find("[debug] casts:", 1, true), "/wtips log does not show the debug log")

-- Options window: opens from /wtips, every control works, slash changes repaint it.
SlashCmdList.WARRIORTIPS("")
local checks, clicked = 0, 0
for _, f in ipairs(frames) do
  if rawget(f, "OnClick") and rawget(f, "_checked") ~= nil then checks = checks + 1 end
end
assert(checks >= 10, "options checkboxes: " .. checks)
-- Click every checkbox and button once (twice for checkboxes, to restore them).
local before = { enabled = ns.db.enabled, report = ns.db.report }
for _, f in ipairs(frames) do
  local h = rawget(f, "OnClick")
  if h and rawget(f, "_checked") ~= nil then f:Click(); f:Click(); clicked = clicked + 1 end
end
assert(ns.db.enabled == before.enabled, "checkbox round trip")
SlashCmdList.WARRIORTIPS("report all")
print(("== options window ok (%d checkboxes clicked, report=%s)"):format(clicked, ns.db.report))
SlashCmdList.WARRIORTIPS("")

-- The card: summary first, at most 3 numbered things to fix.
assert(#ns.lastReport.advice <= 3, "card advice capped at 3")

-- Get in melee: opt in, red line only after a second out of range in combat.
local function meleeShown() local n = 0; for _, s in ipairs(shown) do if s.text == "Get in melee" then n = n + 1 end end; return n end
state.inRange = false
SlashCmdList.WARRIORTIPS("debug off")
inCombat = true
fire("PLAYER_REGEN_DISABLED")
advance(3)
assert(meleeShown() == 0, "melee line is off by default")
SlashCmdList.WARRIORTIPS("tip melee on")
advance(0.5)
assert(meleeShown() == 0, "melee line waits a second")
advance(3)
assert(meleeShown() > 0, "melee line shows out of range")
inCombat = false
fire("PLAYER_REGEN_ENABLED")
advance(3)
state.inRange = nil
print("== melee range line ok")
-- Sizes: the melee line and the dots have their own size, clamped, and a size change previews the part.
local shownBefore = meleeShown()
for _, c in ipairs({ "meleesize 30", "dotsize 50", "status" }) do SlashCmdList.WARRIORTIPS(c) end
assert(ns.db.meleeSize == 30 and ns.db.dotSize == 50, "part sizes: " .. ns.db.meleeSize .. ", " .. ns.db.dotSize)
assert(meleeShown() > shownBefore, "melee size change previews the line")
SlashCmdList.WARRIORTIPS("meleesize 999"); SlashCmdList.WARRIORTIPS("dotsize 1")
assert(ns.db.meleeSize == 60 and ns.db.dotSize == 16, "part sizes clamp")
SlashCmdList.WARRIORTIPS("meleesize 18"); SlashCmdList.WARRIORTIPS("dotsize 27")
advance(5)
print("== melee line and dot sizes ok")
-- In combat but barely casting: one honest line, no cooldown-efficiency nagging.
inCombat = true
fire("PLAYER_REGEN_DISABLED")
cast("Whirlwind")
advance(60)
inCombat = false
fire("PLAYER_REGEN_ENABLED")
advance(3)
assert(ns.lastReport.advice[1] and ns.lastReport.advice[1]:find("not casting", 1, true), "idle card: " .. tostring(ns.lastReport.advice[1]))
for _, a in ipairs(ns.lastReport.advice) do assert(not a:find("possible", 1, true), "no cooldown nagging on an idle fight") end
print("== idle fight card ok")

-- Battlegrounds and arenas: no card, unless debug mode is on.
SlashCmdList.WARRIORTIPS("debug off")
SlashCmdList.WARRIORTIPS("report all")
state.instanceType = "pvp"
local lastCard = ns.lastReport
inCombat = true
fire("PLAYER_REGEN_DISABLED")
fight(20)
inCombat = false
fire("PLAYER_REGEN_ENABLED")
advance(3)
assert(ns.lastReport == lastCard, "no report card in a battleground")
SlashCmdList.WARRIORTIPS("debug on")
inCombat = true
fire("PLAYER_REGEN_DISABLED")
fight(20)
inCombat = false
fire("PLAYER_REGEN_ENABLED")
advance(3)
assert(ns.lastReport ~= lastCard, "debug mode still shows the card in a battleground")
state.instanceType = nil
print("== pvp card skip ok")

-- Hidden spell ids (PvP): casts still count as activity, but no cast-count advice.
SlashCmdList.WARRIORTIPS("debug off")
SlashCmdList.WARRIORTIPS("report all")
inCombat = true
fire("PLAYER_REGEN_DISABLED")
for _ = 1, 20 do fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", SECRET); advance(2) end
inCombat = false
fire("PLAYER_REGEN_ENABLED")
advance(3)
for _, a in ipairs(ns.lastReport.advice) do
  assert(not a:find("not casting", 1, true) and not a:find("possible", 1, true), "hidden casts judged: " .. a)
end
local noted = false
for _, l in ipairs(ns.lastReport.lines) do if l:find("No readable casts", 1, true) then noted = true end end
assert(noted, "hidden-cast note missing")
print("== hidden casts card ok")

-- Boss debuffs: one dot each for Sunder Armor, Demoralizing Shout and Thunder Clap, all shown at once.
SlashCmdList.WARRIORTIPS("report boss")
UnitLevel = function(u) return u == "player" and 60 or -1 end
UnitClassification = function() return "worldboss" end
for _, k in ipairs({ "sunder", "demo", "thunder" }) do SlashCmdList.WARRIORTIPS("tip " .. k .. " on") end
state.targetHp = 1
-- "S soon 2 | D down | T -": what each dot shows (- = hidden).
local function dots()
  local out = {}
  for i, l in ipairs({ "S", "D", "T" }) do
    local st, n = ns.DotState(i)
    out[i] = l .. " " .. (st or "-") .. ((i == 1 and n and n > 0) and (" " .. n) or "")
  end
  return table.concat(out, " | ")
end
local function debuffFight(script)
  local from = #shown + 1
  inCombat = true
  fire("PLAYER_REGEN_DISABLED")
  fire("ENCOUNTER_START")
  script()
  inCombat = false
  fire("PLAYER_REGEN_ENABLED")
  advance(3)
  local got = {}
  for i = from, #shown do got[#got + 1] = shown[i].text end
  return table.concat(got, "\n")
end
local function has(text, s) return text:find(s, 1, true) ~= nil end
local function expectDots(want, why) local d = dots(); assert(d == want, why .. ": dots " .. d .. ", want " .. want) end
advance(120)
local got = debuffFight(function()
  fight(1); expectDots("S down | D down | T down", "pull, nothing applied")
  cast("Sunder Armor"); fight(1); cast("Sunder Armor"); fight(1)
  expectDots("S soon 2 | D down | T down", "2 Sunders")
  cast("Demoralizing Shout"); cast("Thunder Clap")
  for _ = 1, 3 do fight(1); cast("Sunder Armor") end
  fight(1); expectDots("S - | D - | T -", "all up, 5 Sunders: dots hide")
  fight(25); expectDots("S soon 5 | D soon | T soon", "all about to drop")
  fight(6); expectDots("S down | D down | T down", "all fell off")
  fight(10)
end)
assert(not has(got, "Sunder") and not has(got, "Thunder") and not has(got, "Demoralizing"), "debuffs still shown as text:\n" .. got)
expectDots("S - | D - | T -", "dots hide after combat")
local upLine = false
for _, l in ipairs(ns.lastReport.lines) do if l:find("Sunder Armor up", 1, true) then upLine = true end end
assert(upLine, "report card has no Sunder Armor uptime line")
for _, l in ipairs(ns.lastReport.lines) do if l:find(" up ", 1, true) then print("  card: " .. l) end end
print("== boss debuff dots ok")

if not SECRET_MODE then
  -- Another warrior keeps 5 Sunders up: the live aura shows it, so the Sunder dot hides.
  advance(120)
  debuffFight(function()
    for _ = 1, 4 do state.targetAuras["Sunder Armor"] = { expirationTime = now + 30, duration = 30, applications = 5 }; advance(5) end
    expectDots("S - | D down | T down", "another warrior's Sunders")
  end)
  print("== another warrior's Sunders seen live ok")
  -- A rogue's Expose Armor covers Sunder; a druid's Demoralizing Roar covers Demo Shout.
  state.targetAuras = {}
  debuffFight(function()
    for _ = 1, 4 do
      state.targetAuras["Expose Armor"] = { expirationTime = now + 30, duration = 30, applications = 0 }
      state.targetAuras["Demoralizing Roar"] = { expirationTime = now + 30, duration = 30, applications = 0 }
      fight(6)
    end
    expectDots("S - | D - | T down", "Expose Armor and Demoralizing Roar")
  end)
  local covered = false
  for _, l in ipairs(ns.lastReport.lines) do if l:find("(Expose Armor counted)", 1, true) then covered = true end end
  assert(covered, "report card does not say Expose Armor counted")
  print("== Expose Armor / Demoralizing Roar count ok")
end
-- Debug mode: the dots show on a normal mob too; without debug they stay hidden there.
UnitLevel = function() return 60 end
UnitClassification = function() return "normal" end
state.targetAuras = {}
debuffFight(function() fight(5); expectDots("S - | D - | T -", "trash without debug") end)
SlashCmdList.WARRIORTIPS("debug on")
debuffFight(function() fight(5); expectDots("S down | D down | T down", "trash in debug mode") end)
SlashCmdList.WARRIORTIPS("debug off")
UnitLevel = function(u) return u == "player" and 60 or -1 end
UnitClassification = function() return "worldboss" end
print("== debuff dots on any mob in debug mode ok")
-- One tip off: only its dot hides. All off: no dots.
SlashCmdList.WARRIORTIPS("tip demo off")
debuffFight(function() fight(5); expectDots("S down | D - | T down", "demo off") end)
for _, k in ipairs({ "sunder", "thunder" }) do SlashCmdList.WARRIORTIPS("tip " .. k .. " off") end
debuffFight(function() fight(5); expectDots("S - | D - | T -", "all off") end)
print("== debuff dot settings ok")

-- The report card window remembers where it was dragged.
local reportWin
for _, f in ipairs(frames) do if rawget(f, "_name") == "WarriorTipsReport" then reportWin = f end end
assert(reportWin and rawget(reportWin, "OnDragStop"), "report window has no drag handler")
reportWin.GetPoint = function() return "TOPLEFT", UIParent, "BOTTOMLEFT", 120, 640 end
reportWin.OnDragStop(reportWin)
local rp = ns.db.reportPoint
assert(rp and rp[1] == "TOPLEFT" and rp[2] == "BOTTOMLEFT" and rp[3] == 120 and rp[4] == 640, "report position not saved")
print("== report card position saved ok")

-- Overpower dot: lights for 5s after the target dodges, in any stance.
local OP = ns.OP_DOT
local function opDot() local st, n = ns.DotState(OP); return (st or "-") .. (n and (" " .. n) or "") end
local function expectOp(want, why) assert(opDot() == want, why .. ": overpower dot " .. opDot() .. ", want " .. want) end
local function dodge() fire("UNIT_COMBAT", "target", "DODGE", "", 0, 1) end
UnitLevel = function() return 60 end
UnitClassification = function() return "normal" end
inCombat = true
fire("PLAYER_REGEN_DISABLED")
dodge(); advance(1)
expectOp("-", "off by default")
inCombat = false; fire("PLAYER_REGEN_ENABLED"); advance(3)
SlashCmdList.WARRIORTIPS("tip overpower on")
inCombat = true
fire("PLAYER_REGEN_DISABLED")
advance(1); expectOp("-", "no dodge yet")
fire("UNIT_COMBAT", "target", "WOUND", "", 100, 1); advance(0.5); expectOp("-", "a hit is not a dodge")
dodge(); advance(0.3); expectOp("up 5", "dodge in Berserker Stance")
advance(3.5); expectOp("soon 2", "window closing")
advance(1.5); expectOp("-", "window over")
dodge(); advance(1); cast("Overpower"); advance(0.3); expectOp("-", "Overpower cast clears it")
advance(5)
dodge(); advance(1); fire("PLAYER_TARGET_CHANGED"); advance(0.3); expectOp("-", "target change clears it")
state.form = 1
dodge(); advance(0.3); expectOp("-", "Battle Stance: the game says not usable")
state.opUsable = true; advance(0.3); expectOp("up", "Battle Stance: the game says usable")
state.opUsable = false; state.form = 3
inCombat = false; fire("PLAYER_REGEN_ENABLED"); advance(3)
expectOp("-", "hidden after combat")
dodge(); advance(1); expectOp("-", "dodges are not watched out of combat")
-- The probe reports whether dodge events are readable.
SlashCmdList.WARRIORTIPS("probe")
inCombat = true
fire("PLAYER_REGEN_DISABLED")
advance(4); dodge(); advance(2)
inCombat = false; fire("PLAYER_REGEN_ENABLED"); advance(3)
assert(ns.copyText:find("Target dodge events (UNIT_COMBAT): readable", 1, true), "probe dodge line: " .. ns.copyText)
assert(ns.copyText:find("Overpower usable outside Battle Stance: not seen", 1, true), "probe overpower line")
assert(ns.copyText:find("Stance (GetShapeshiftForm): readable", 1, true), "probe stance line")
SlashCmdList.WARRIORTIPS("tip overpower off")
print("== overpower dot ok")

-- The addon never writes to chat (that taints the chat history on Forever).
assert(#printed == 0, "chat lines: " .. tostring(printed[1]))
local panelBefore = #panelLines
SlashCmdList.WARRIORTIPS("status"); advance(0.1)
local statusText = table.concat(panelLines, "\n", panelBefore + 1)
assert(statusText:find("tips on, report card", 1, true) and statusText:find("sunder: off", 1, true), "status not in the message panel: " .. statusText)
SlashCmdList.WARRIORTIPS("help"); advance(0.1)
assert(table.concat(panelLines, "\n"):find("/wtips log", 1, true), "help not in the message panel")
SlashCmdList.WARRIORTIPS("sound on"); advance(0.1)
assert(panelLines[#panelLines] == "Warrior Tips: sound on", "one-line reply not in the message panel: " .. tostring(panelLines[#panelLines]))
assert(#printed == 0, "a slash reply went to chat")
SlashCmdList.WARRIORTIPS("chattest"); advance(0.1)
assert(panelLines[#panelLines]:find("no chat tab named WarriorTips", 1, true) and #printed == 0, "chattest without a tab")
print("== no chat output ok")
