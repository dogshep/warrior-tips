-- Warrior Tips: live tips during combat.
--
-- What Forever lets addons read in combat (from /wtips probe, 2026-11-27):
--   readable: spell usability (Execute, Overpower...), target classification,
--             the spell id of our own casts (UNIT_SPELLCAST_SUCCEEDED)
--   secret:   rage, health, cooldowns, auras (Battle Shout comes back nil)
-- So cooldowns and Battle Shout are tracked from a clean read just before
-- combat restrictions switch on plus our own casts, and rage capping is shown
-- by a display-only indicator driven by a color curve (the game fills in the
-- color from the secret value; our code never sees the number).

local _, WT = ...

local REACTIVE = { "Overpower", "Revenge" }
local REACTIVE_PREV = { Overpower = "prevOverpower", Revenge = "prevRevenge" }   -- fight-table keys, built once
local PULL_COOLDOWNS = { "Death Wish", "Blood Fury" }       -- announced on a boss pull and when back mid fight
local BACK_TIP_ID = { ["Death Wish"] = "backDeath Wish", ["Blood Fury"] = "backBlood Fury" }
local EXEC_COOLDOWNS = { "Recklessness", "Death Wish" }     -- suggested at the start of the Execute phase
local TICK = 0.25
WT.TICK = TICK
local BIG_COOLDOWNS = WT.BIG_COOLDOWNS
local SHOUT_DEFAULT = 120

local ticker
local shout = { expires = nil, duration = nil }   -- Battle Shout tracker

-- Clean look at cooldowns and Battle Shout. Runs whenever values are readable:
-- just before restrictions turn on, out of combat, and after combat.
local function sync()
  for name in pairs(WT.CD_BASE) do WT.SyncCooldown(name) end
  local left = WT.ShoutLeft()
  if left ~= nil then
    shout.expires = GetTime() + left
    local id = WT.spells["Battle Shout"]
    if id and left > 0 then
      local dur = WT.ReadField("duration", C_UnitAuras.GetPlayerAuraBySpellID, id)
      if dur and dur > 0 then shout.duration = dur end
    end
  end
end

local function isReady(name)
  return WT.Knows(name) and WT.CooldownLeftTracked(name) == 0
end

local function readyList(names)
  local out = {}
  for _, n in ipairs(names) do if isReady(n) then out[#out + 1] = n end end
  return out
end

local function targetWorthIt()
  if not UnitExists("target") or not WT.Read(UnitCanAttack, "player", "target") then return false end
  if WT.TargetIsBoss() then return true end
  local cls = WT.Read(UnitClassification, "target")
  return cls == "elite" or cls == "rareelite"
end

local function bossPull(f)
  if f.bossAnnounced then return end
  f.bossAnnounced, f.boss = true, true
  f.readyAtPull = {}
  for _, n in ipairs(BIG_COOLDOWNS) do f.readyAtPull[n] = isReady(n) end
  local ready = readyList(PULL_COOLDOWNS)
  if #ready > 0 then
    WT.Tip("cooldowns", "Boss pull: " .. table.concat(ready, " + ") .. " ready", 60)
  end
end

local function shoutLeft(f)
  local live = WT.ShoutLeft()
  if live ~= nil then
    shout.expires = GetTime() + live
    f.shoutSource = "live"
    return live
  end
  if shout.expires then
    f.shoutSource = f.shoutSource or "tracked from pull + casts"
    return math.max(0, shout.expires - GetTime())
  end
  f.shoutSource = "unknown"
  return nil
end

---------------------------------------------------------------------------
-- Rage indicator: a second line under the tips. When rage is secret its color
-- comes from UnitPowerPercent with a step color curve that is transparent
-- below the cap and gold at or above it.
---------------------------------------------------------------------------
local rageLabel, rageHolder, rageCurve, rageCurveCap, rageCurveColor, previewUntil = nil, nil, nil, nil, nil, 0

local function rageRGB()
  local c = WT.db and WT.db.rageColor or { 1, 0.82, 0.3 }
  return c[1], c[2], c[3]
end

local function rageIndicator()
  if rageLabel then return rageLabel end
  -- Its own frame: the tip frame hides between tips, this line must not.
  local holder = CreateFrame("Frame", "WarriorTipsRageFrame", UIParent)
  rageHolder = holder
  holder:SetSize(300, 20)
  holder:SetPoint("TOP", _G.WarriorTipsFrame, "BOTTOM", 0, -2)
  rageLabel = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  rageLabel:SetPoint("CENTER")
  rageLabel:SetText("Rage capped: Heroic Strike")
  local r, g, b = rageRGB()
  rageLabel:SetTextColor(r, g, b, 0)
  return rageLabel
end

function WT.StyleRage(font, size)
  local label = rageIndicator()
  pcall(label.SetFont, label, font, size, "OUTLINE")
  rageHolder:SetSize(math.max(300, size * 22), size + 6)
end

-- Show the rage line at full color for a few seconds (after a style change).
function WT.PreviewRage(sec)
  local label = rageIndicator()
  local r, g, b = rageRGB()
  label:SetTextColor(r, g, b, 1)
  previewUntil = GetTime() + sec
  C_Timer.After(sec, function()
    if GetTime() >= previewUntil and not WT.fight then label:SetTextColor(r, g, b, 0) end
  end)
end

-- Cached per cap and color table: every color change stores a new table, so
-- comparing the table itself is enough and nothing is allocated per tick.
local function curveForCap(cap)
  local color = WT.db and WT.db.rageColor
  if rageCurve and rageCurveCap == cap and rageCurveColor == color then return rageCurve end
  local r, g, b = rageRGB()
  if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
  local ok, curve = pcall(C_CurveUtil.CreateColorCurve)
  if not ok or not curve then return nil end
  pcall(curve.SetType, curve, Enum.LuaCurveType.Step)
  curve:AddPoint(0, CreateColor(r, g, b, 0))
  curve:AddPoint(cap / 100, CreateColor(r, g, b, 1))
  rageCurve, rageCurveCap, rageCurveColor = curve, cap, color
  return curve
end

local function hideRage()
  if rageLabel then local r, g, b = rageRGB(); rageLabel:SetTextColor(r, g, b, 0) end
end

-- Returns true if the display-only indicator is in use (rage is secret).
local function updateRageIndicator()
  local db = WT.db
  if not db.enabled or not db.tips.rage then hideRage(); return false end
  local label = rageIndicator()
  local curve = curveForCap(db.rageCap)
  if not label or not curve then return false end
  local ok, color = pcall(UnitPowerPercent, "player", Enum.PowerType.Rage, false, curve)
  if not ok or color == nil then hideRage(); return false end
  local okRGBA = pcall(function() label:SetTextColor(color:GetRGBA()) end)
  if not okRGBA then hideRage(); return false end
  return true
end

---------------------------------------------------------------------------
-- Melee range: a red line above the tips while we are in combat, have an
-- attackable target and a melee ability says the target is out of range.
-- IsSpellInRange is not secret-flagged for these; if it ever is, nothing shows.
---------------------------------------------------------------------------
-- Real melee-range attacks first; Heroic Strike (on next swing) is the last resort.
local MELEE_SPELLS = { "Bloodthirst", "Mortal Strike", "Overpower", "Heroic Strike" }
local meleeLabel, outSince

function WT.MeleeSpell()
  for _, n in ipairs(MELEE_SPELLS) do
    if WT.spells[n] then return WT.spells[n], n end
  end
end

local function meleeIndicator()
  if meleeLabel then return meleeLabel end
  meleeLabel = UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  meleeLabel:SetPoint("BOTTOM", _G.WarriorTipsFrame, "TOP", 0, 4)
  meleeLabel:SetTextColor(1, 0.15, 0.15)
  meleeLabel:SetText("Get in melee")
  meleeLabel:Hide()
  return meleeLabel
end

function WT.StyleMelee(font, size)
  pcall(meleeIndicator().SetFont, meleeLabel, font, size, "OUTLINE")
end

local function hideMelee()
  outSince = nil
  if meleeLabel then meleeLabel:Hide() end
end

-- What the range check says now: "noSpell", "noTarget", or the IsSpellInRange
-- result (true, false, or nil when unreadable).
local function meleeRange()
  local id = WT.MeleeSpell()
  if not id then return "noSpell" end
  if not UnitExists("target") or not WT.Read(UnitCanAttack, "player", "target") then return "noTarget" end
  return WT.Read(C_Spell.IsSpellInRange, id, "target")
end

local function updateMelee(inRange)
  local db = WT.db
  if not db.enabled or not db.tips.melee then hideMelee(); return false end
  if inRange == false then
    outSince = outSince or GetTime()
    -- A second out of range, so a step back or a hop does not flash the line.
    if GetTime() - outSince >= 1 then meleeIndicator():Show(); return true end
  else
    hideMelee()
  end
  return false
end

---------------------------------------------------------------------------
-- Boss debuffs: Sunder Armor (5 stacks), Demoralizing Shout, Thunder Clap.
-- Target auras are expected to be secret in combat like our own buffs, so
-- they are tracked from our own casts on the boss: each Sunder adds a stack
-- and every cast restarts the timer. A dodged or parried cast still counts,
-- and another warrior's debuffs are invisible this way. When the target's
-- auras are readable (no restrictions, or a later Forever patch), the live
-- aura is used instead, which also sees other players' debuffs.
---------------------------------------------------------------------------
local DEBUFFS = {
  { name = "Sunder Armor", key = "sunder", dur = 30, maxStacks = 5, warn = 5 },
  { name = "Demoralizing Shout", key = "demo", dur = 30, warn = 3 },
  { name = "Thunder Clap", key = "thunder", dur = 30, warn = 3 },
}
WT.DEBUFFS = DEBUFFS
local DEBUFF_BY_NAME = {}
for _, d in ipairs(DEBUFFS) do
  DEBUFF_BY_NAME[d.name] = d
  -- Tip ids and fixed messages, built once (the tick runs 4 times a second).
  d.idSoon, d.idDown, d.idMissing, d.idStacks = d.key .. "Soon", d.key .. "Down", d.key .. "Missing", d.key .. "Stacks"
  d.msgDown = d.name .. " fell off the boss: recast it"
  d.msgMissing = d.maxStacks and ("Sunder Armor the boss: 0 of %d"):format(d.maxStacks) or (d.name .. " is not on the boss")
end

-- Thunder Clap lasts 10s at rank 1 and 4s more per rank (ranks at 6, 18, 28, 38, 48, 58).
local TC_RANK_LEVELS = { 58, 48, 38, 28, 18 }
local function debuffDuration(d, st)
  if st.liveDur then return st.liveDur end
  if d.name ~= "Thunder Clap" then return d.dur end
  local lvl = WT.Read(UnitLevel, "player") or 60
  for i, l in ipairs(TC_RANK_LEVELS) do
    if lvl >= l then return 10 + 4 * (#TC_RANK_LEVELS + 1 - i) end
  end
  return 10
end

-- Can target auras be read right now? Checked once per tick.
local function aurasReadable()
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName) then return false end
  if not C_Secrets then return true end
  return WT.Read(C_Secrets.ShouldAurasBeSecret) == false
end

-- Live read of a debuff on the target from anyone: seconds left, stacks, duration. nil if hidden.
local function liveDebuff(d)
  local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "target", d.name, "HARMFUL")
  if not ok or WT.IsSecret(aura) then return nil end
  if aura == nil then return 0, 0 end
  local exp, n, dur = aura.expirationTime, aura.applications, aura.duration
  if WT.IsSecret(exp) or WT.IsSecret(n) or not exp then return nil end
  if WT.IsSecret(dur) then dur = nil end
  return math.max(0, exp - GetTime()), math.max(n or 1, 1), dur
end

-- The boss we track debuffs on: its GUID, or "boss" when the GUID is hidden.
local function bossKey()
  return WT.Read(UnitGUID, "target") or "boss"
end

-- Debuffs are tracked on boss targets; in debug mode on any attackable target, for testing on trash or dummies.
local function debuffTarget()
  if WT.TargetIsBoss() then return true end
  return WT.debug and UnitExists("target") and WT.Read(UnitCanAttack, "player", "target") and true or false
end

-- Our own cast of a tracked debuff on a tracked target.
local function noteDebuffCast(d, f, now)
  if not debuffTarget() then return end
  local st = f.debuffs[d.name]
  local guid = bossKey()
  if st.guid ~= guid then st.guid, st.stacks, st.expires = guid, 0, 0 end
  local stacks = st.expires > now and st.stacks or 0
  st.stacks = d.maxStacks and math.min(d.maxStacks, stacks + 1) or 1
  st.expires = now + debuffDuration(d, st)
  st.lastCast = now
end

local function debuffTick(f, now)
  if not (f.boss or WT.debug) or not debuffTarget() then return end
  local guid = bossKey()
  local live = aurasReadable()
  local tips = WT.db.tips
  f.debuffTicks = f.debuffTicks + 1
  for i = 1, #DEBUFFS do
    local d = DEBUFFS[i]
    if WT.Knows(d.name) then
      local st = f.debuffs[d.name]
      local left, stacks, dur
      if live then left, stacks, dur = liveDebuff(d) end
      if left ~= nil then
        st.live = true
        if dur and dur > 0 then st.liveDur = dur end
      elseif st.guid == guid and st.expires > now then
        left, stacks = st.expires - now, st.stacks
      else
        left, stacks = 0, 0
      end
      if left > 0 then st.up = st.up + TICK; st.everUp = true end
      if tips[d.key] and now - f.start > 3 then
        if left == 0 then
          if st.everUp then WT.Tip(d.key, d.msgDown, 30, d.idDown)
          elseif now - f.start > 6 then WT.Tip(d.key, d.msgMissing, 45, d.idMissing) end
        elseif left <= d.warn then
          WT.Tip(d.key, ("%s drops in %ds"):format(d.name, math.ceil(left)), 20, d.idSoon)
        elseif d.maxStacks and stacks < d.maxStacks and now - (st.lastCast or 0) > 3 then
          WT.Tip(d.key, ("Sunder Armor: %d of %d, keep stacking"):format(stacks, d.maxStacks), 15, d.idStacks)
        end
      end
    end
  end
end

local function tick()
  local f = WT.fight
  if not f then return end
  local now = GetTime()

  if not f.bossAnnounced and WT.TargetIsBoss() then bossPull(f) end

  -- Execute phase: Execute turns usable when the target drops under 20%.
  local exec = WT.UsableIgnoringRage("Execute")
  if exec ~= nil then
    if exec and f.prevExec == false and not f.execStartAny then f.execStartAny = now end
    if exec and f.prevExec == false and targetWorthIt() then
      if not f.execStart then f.execStart = now end
      local msg = "Execute phase: Execute is your main button now"
      if f.boss then
        local ready = readyList(EXEC_COOLDOWNS)
        if #ready > 0 then msg = "Execute phase: " .. table.concat(ready, " + ") .. " ready, then Execute" end
      end
      WT.Tip("execute", msg, 30)
    end
    f.prevExec = exec
  end

  -- Big cooldown back mid boss fight.
  if f.boss then
    for _, n in ipairs(PULL_COOLDOWNS) do
      local ready = isReady(n)
      if ready and f.wasReady[n] == false and now - f.start > 10 then
        WT.Tip("cooldowns", n .. " is ready again", 30, BACK_TIP_ID[n])
      end
      f.wasReady[n] = ready
    end
  end

  -- Rage capping: a real tip when rage is readable, else the indicator.
  local rage = WT.Rage()
  if rage ~= nil then
    hideRage()
    f.rageSamples = f.rageSamples + 1
    if rage >= WT.db.rageCap then
      f.rageCapped = f.rageCapped + 1
      f.capSince = f.capSince or now
      if now - f.capSince >= 1.5 then
        WT.Tip("rage", "Rage capped: queue Heroic Strike (Cleave on packs)", 15)
      end
    else
      f.capSince = nil
    end
  else
    if updateRageIndicator() then f.rageIndicator = true end
  end

  -- Melee range: one check per tick, shared by the line and the debug stats.
  if WT.debug or WT.db.tips.melee then
    local range = meleeRange()
    local st = f.meleeStats or { inRange = 0, out = 0, unreadable = 0, noTarget = 0, noSpell = 0 }
    f.meleeStats = st
    if range == "noSpell" then st.noSpell = st.noSpell + 1
    elseif range == "noTarget" then st.noTarget = st.noTarget + 1
    elseif range == true then st.inRange = st.inRange + 1
    elseif range == false then st.out = st.out + 1
    else st.unreadable = st.unreadable + 1 end
    if updateMelee(range) then f.meleeOut = (f.meleeOut or 0) + TICK end
  else
    hideMelee()
  end

  -- Battle Shout missing or about to drop.
  local left = WT.Knows("Battle Shout") and shoutLeft(f) or nil
  if left ~= nil then
    if left == 0 then
      f.shoutMissing = f.shoutMissing + TICK
      if now - f.start > 2 then WT.Tip("shout", "Battle Shout is down: recast it", 45, "shoutDown") end
    elseif left <= 5 then
      WT.Tip("shout", ("Battle Shout drops in %ds"):format(math.ceil(left)), 45, "shoutSoon")
    end
  end

  -- Sunder Armor / Demoralizing Shout / Thunder Clap on the boss.
  debuffTick(f, now)

  -- Reactive abilities (off by default).
  for _, n in ipairs(REACTIVE) do
    local id = WT.spells[n]
    if id then
      local usable = WT.Read(C_Spell.IsSpellUsable, id)
      local key = REACTIVE_PREV[n]
      if usable and f[key] == false then WT.Tip("reactive", n .. "!", 5) end
      if usable ~= nil then f[key] = usable end
    end
  end
end

local function startFight()
  if WT.fight then return end
  sync()
  WT.fight = {
    start = GetTime(), tips = {}, prevExec = false, rageSamples = 0, rageCapped = 0, shoutMissing = 0,
    casts = {}, castTimes = {}, execCasts = 0, wasReady = {}, pullReady = {},
    debuffs = {}, debuffTicks = 0,
  }
  for _, d in ipairs(DEBUFFS) do WT.fight.debuffs[d.name] = { stacks = 0, expires = 0, up = 0 } end
  for _, n in ipairs(BIG_COOLDOWNS) do
    if WT.Knows(n) then WT.fight.pullReady[n] = WT.CooldownLeftTracked(n) end
  end
  if ticker then ticker:Cancel() end
  ticker = C_Timer.NewTicker(TICK, function()
    local ok, err = pcall(tick)
    if not ok and WT.debug then WT.Print("tick error: " .. tostring(err)) end
  end)
end

local function endFight()
  if ticker then ticker:Cancel(); ticker = nil end
  hideRage()
  hideMelee()
  local f = WT.fight
  WT.fight = nil
  if f then
    f.stop = GetTime()
    C_Timer.After(0.5, sync)
    if WT.OnFightEnd then WT.OnFightEnd(f) end
  end
end

-- Fires just before combat/encounter restrictions are enforced: our last clean look.
WT.On("ADDON_RESTRICTION_STATE_CHANGED", function(_, _, state)
  if Enum.AddOnRestrictionState and state == Enum.AddOnRestrictionState.Activating then sync() end
end)

WT.On("PLAYER_REGEN_DISABLED", startFight)
WT.On("PLAYER_REGEN_ENABLED", endFight)
WT.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(2, sync) end)
WT.On("ENCOUNTER_START", function()
  startFight()
  bossPull(WT.fight)
end)

WT.On("PLAYER_TARGET_CHANGED", function()
  -- A new target already under 20% should still count as a fresh Execute phase.
  if WT.fight then WT.fight.prevExec = false end
end)

-- Our own casts: readable on Forever even in combat.
local nameById = {}
WT.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
  if unit ~= "player" then return end
  if WT.IsSecret(spellID) then
    -- The game hides the spell id in some places (PvP). The cast still happened:
    -- keep its time so the report can tell "busy" from "idle".
    local f = WT.fight
    if f then
      f.hiddenCasts = (f.hiddenCasts or 0) + 1
      f.castTimes[#f.castTimes + 1] = GetTime()
    end
    return
  end
  if nameById.stale ~= false then
    wipe(nameById)
    for n, id in pairs(WT.spells) do nameById[id] = n end
    nameById.stale = false
  end
  local name = nameById[spellID]
  if name == "Battle Shout" then shout.expires = GetTime() + (shout.duration or SHOUT_DEFAULT) end
  if name and WT.CD_BASE[name] then
    WT.NoteCast(name)
    -- Out of combat the real cooldown is readable a moment later.
    if not WT.fight then C_Timer.After(0.2, function() WT.SyncCooldown(name) end) end
  end
  local f = WT.fight
  if f then
    f.casts[spellID] = (f.casts[spellID] or 0) + 1
    f.castTimes[#f.castTimes + 1] = GetTime()
    if name == "Execute" then f.execCasts = f.execCasts + 1 end
    local d = DEBUFF_BY_NAME[name]
    if d then noteDebuffCast(d, f, GetTime()) end
  end
end)
WT.On("SPELLS_CHANGED", function() nameById.stale = true end)
function WT.RageIndicatorWorks()
  local label, curve = rageIndicator(), curveForCap(WT.db.rageCap)
  if not label or not curve then return "no curve API" end
  local ok, err = pcall(function()
    label:SetTextColor(UnitPowerPercent("player", Enum.PowerType.Rage, false, curve):GetRGBA())
  end)
  hideRage()
  return ok and "works" or ("error: " .. tostring(err):sub(1, 60))
end
