-- Micro: what happens once units are in a fight. Every action is paid from
-- the APM budget and needs the camera on the fight; each technique is gated
-- by the profile's skill so easy AIs mostly a-move and hard ones play clean.
local W = WAI
local M = {}
W.Micro = M

local FOCUS_EVERY = 1.4
local SPELL_EVERY = 0.5
local ATTACK_ORDER, WHIRLWIND_ORDER, VOODOO_ORDER = OrderId("attack"), OrderId("whirlwind"), OrderId("voodoo")

local id = FourCC
local AB = {
  WW = id('AOwk'), MI = id('AOmi'), BS = id('AOww'),
  WOLF = id('AOsf'), CL = id('AOcl'),
  HW = id('AOhw'), HEX = id('AOhx'), WARD = id('AOsw'), VOODOO = id('AOvd'),
  SHOCK = id('AOsh'), STOMP = id('AOws'),
  ENSNARE = id('Aens'),
  MANA_BURN = id('AEmb'), META = id('AEme'), SEARING = id('AHfa'),
  ROOTS = id('AEer'), TREANTS = id('AEfn'), KNIVES = id('AEfk'), STRIKE = id('AEsh'),
  ELEMENTAL = id('AHwe'), BLIZZARD = id('AHbz'), BOLT = id('AHtb'), CLAP = id('AHtc'),
  AVATAR = id('AHav'), SIPHON = id('AHdr'), BANISH = id('AHbn'), DIVINE = id('AHds'),
  COIL = id('AUdc'), NOVA = id('AUfn'),
}

function M.canCast(u, abil)
  local lvl = GetUnitAbilityLevel(u, abil)
  if lvl <= 0 then return false end
  if BlzGetUnitAbilityCooldownRemaining(u, abil) > 0 then return false end
  return GetUnitState(u, UNIT_STATE_MANA) >= BlzGetUnitAbilityManaCost(u, abil, lvl - 1)
end

local function countNear(units, x, y, r)
  local n = 0
  for i = 1, #units do
    if W.dist(GetUnitX(units[i]), GetUnitY(units[i]), x, y) < r then n = n + 1 end
  end
  return n
end

-- Unit in `units` with the most other units around it (chain lightning, ward).
local function densest(units, r)
  local best, bn = nil, -1
  for i = 1, #units do
    local n = countNear(units, GetUnitX(units[i]), GetUnitY(units[i]), r)
    if n > bn then best, bn = units[i], n end
  end
  return best, bn
end

local function strongest(units)
  local best, bp = nil, -1
  for i = 1, #units do
    local p = W.Tracker.power(units[i])
    if W.isHero(units[i]) then p = p * 2 end
    if p > bp then best, bp = units[i], p end
  end
  return best
end

-- Focus target: cheapest kill weighted by value; low heroes are top priority.
local function pickFocus(enemies, cx, cy)
  local best, bs = nil, 1e12
  for i = 1, #enemies do
    local u = enemies[i]
    if not W.isStructure(u) and W.dist(GetUnitX(u), GetUnitY(u), cx, cy) < 750 then
      local ehp = GetWidgetLife(u) * (1 + 0.06 * math.max(0, BlzGetUnitArmor(u)))
      local s = ehp / math.max(1, W.Tracker.power(u))
      if W.isHero(u) then s = s * (W.hpPct(u) < 0.5 and 0.35 or 0.8) end
      if s < bs then best, bs = u, s end
    end
  end
  return best
end

local function heroSpells(agent, h, allies, enemies)
  local tid = GetUnitTypeId(h)
  local O = W.Orc
  local hx, hy = GetUnitX(h), GetUnitY(h)
  local near = W.filter(enemies, function(u) return W.udist(u, h) < 700 end)
  if #near == 0 then return false end

  local N = W.NightElf
  local H = W.Alliance
  local U = W.Undead
  if tid == U.DK and M.canCast(h, AB.COIL) then
    local patient, hp = nil, 0.55
    for _, u in ipairs(allies) do
      if u ~= h and IsUnitType(u, UNIT_TYPE_UNDEAD) and not IsUnitType(u, UNIT_TYPE_MECHANICAL)
          and W.udist(h, u) < 650 and W.hpPct(u) < hp then patient, hp = u, W.hpPct(u) end
    end
    if patient then return IssueTargetOrder(h, "deathcoil", patient) end
    local living = W.filter(near, function(u) return not W.isStructure(u) and not IsUnitType(u, UNIT_TYPE_UNDEAD) end)
    local target = pickFocus(living, hx, hy)
    if target and W.udist(h, target) <= 625 and W.hpPct(target) < .45 then return IssueTargetOrder(h, "deathcoil", target) end
  elseif tid == U.LICH and M.canCast(h, AB.NOVA) then
    local target = densest(near, 200)
    if target and W.udist(h, target) <= 600 then return IssueTargetOrder(h, "frostnova", target) end
  elseif tid == H.AM then
    if M.canCast(h, AB.ELEMENTAL) then return IssueImmediateOrder(h, "waterelemental") end
    local target, count = densest(near, 200)
    if count >= 3 and M.canCast(h, AB.BLIZZARD)
        and countNear(allies, GetUnitX(target), GetUnitY(target), 220) == 0 then
      return IssuePointOrder(h, "blizzard", GetUnitX(target), GetUnitY(target))
    end
  elseif tid == H.MK then
    if #near >= 4 and M.canCast(h, AB.AVATAR) then return IssueImmediateOrder(h, "avatar") end
    if countNear(near, hx, hy, 300) >= 3 and M.canCast(h, AB.CLAP) then
      return IssueImmediateOrder(h, "thunderclap")
    end
    local target = pickFocus(near, hx, hy)
    if target and W.udist(h, target) <= 600 and M.canCast(h, AB.BOLT) then
      return IssueTargetOrder(h, "thunderbolt", target)
    end
  elseif tid == H.BLOOD then
    if M.canCast(h, AB.SIPHON) then
      for _, target in ipairs(near) do
        if W.udist(h, target) <= 600 and GetUnitState(target, UNIT_STATE_MANA) >= 60 then
          return IssueTargetOrder(h, "drain", target)
        end
      end
    end
    if M.canCast(h, AB.BANISH) then
      for _, u in ipairs(allies) do
        if u ~= h and W.isHero(u) and W.hpPct(u) < 0.3 and W.udist(h, u) <= 600 then
          return IssueTargetOrder(h, "banish", u)
        end
      end
    end
  elseif tid == H.PALADIN then
    if W.hpPct(h) < 0.35 and M.canCast(h, AB.DIVINE) then return IssueImmediateOrder(h, "divineshield") end
  elseif tid == N.DH then
    if #near >= 3 and M.canCast(h, AB.META) then return IssueImmediateOrder(h, "metamorphosis") end
    if M.canCast(h, AB.MANA_BURN) then
      for _, target in ipairs(near) do
        if W.isHero(target) and GetUnitState(target, UNIT_STATE_MANA) >= 40 and W.udist(h, target) <= 550 then
          return IssueTargetOrder(h, "manaburn", target)
        end
      end
    end
  elseif tid == N.POTM then
    if GetUnitAbilityLevel(h, AB.SEARING) > 0 and agent.searingHero ~= h
        and IssueImmediateOrder(h, "flamingarrowson") then
      agent.searingHero = h
      return true
    end
  elseif tid == N.KEEPER then
    if M.canCast(h, AB.ROOTS) then
      local target = pickFocus(near, hx, hy)
      if target and W.udist(h, target) <= 650 and IssueTargetOrder(h, "entanglingroots", target) then return true end
    end
    if M.canCast(h, AB.TREANTS) then
      local tree = W.World.treesNear(hx, hy, 650)[1]
      if tree then return IssuePointOrder(h, "forceofnature", GetDestructableX(tree.d), GetDestructableY(tree.d)) end
    end
  elseif tid == N.WARDEN then
    if countNear(near, hx, hy, 375) >= 2 and M.canCast(h, AB.KNIVES) then return IssueImmediateOrder(h, "fanofknives") end
    if M.canCast(h, AB.STRIKE) then
      local target = pickFocus(near, hx, hy)
      if target and W.udist(h, target) <= 500 then return IssueTargetOrder(h, "shadowstrike", target) end
    end
  elseif tid == O.BM then
    if M.canCast(h, AB.BS) and countNear(near, hx, hy, 300) >= 3 and W.hpPct(h) > 0.35 then
      return IssueImmediateOrder(h, "whirlwind")
    end
    if M.canCast(h, AB.MI) and W.hpPct(h) < 0.6 then
      return IssueImmediateOrder(h, "mirrorimage")
    end
  elseif tid == O.FS then
    if M.canCast(h, AB.WOLF) then return IssueImmediateOrder(h, "spiritwolf") end
    if M.canCast(h, AB.CL) then
      local heroes = W.filter(near, W.isHero)
      local t = heroes[1] or densest(near, 300)
      if t then return IssueTargetOrder(h, "chainlightning", t) end
    end
  elseif tid == O.SH then
    if M.canCast(h, AB.HW) then
      local hurt, hp = nil, 0.6
      for i = 1, #allies do
        local a = allies[i]
        if W.udist(a, h) < 700 and W.hpPct(a) < hp then hurt, hp = a, W.hpPct(a) end
      end
      if hurt then return IssueTargetOrder(h, "healingwave", hurt) end
    end
    if M.canCast(h, AB.VOODOO) and #near >= 5 and countNear(allies, hx, hy, 500) >= 6 then
      return IssueImmediateOrder(h, "voodoo")
    end
    if M.canCast(h, AB.HEX) then
      local t = strongest(near)
      if t then return IssueTargetOrder(h, "hex", t) end
    end
    if M.canCast(h, AB.WARD) then
      local ex, ey = W.centroid(near)
      local wx, wy = W.toward(hx, hy, ex, ey, 250)
      return IssuePointOrder(h, "ward", wx, wy)
    end
  elseif tid == O.TC then
    if M.canCast(h, AB.STOMP) and countNear(near, hx, hy, 250) >= 3 then
      return IssueImmediateOrder(h, "stomp")
    end
    if M.canCast(h, AB.SHOCK) then
      local t, n = densest(near, 250)
      if t and n >= 2 then return IssuePointOrder(h, "shockwave", GetUnitX(t), GetUnitY(t)) end
    end
  end
  return false
end

local function ensnare(agent, force, enemies)
  for i = 1, #enemies do
    local e = enemies[i]
    local fleeingHero = W.isHero(e) and W.hpPct(e) < 0.5
    if fleeingHero or IsUnitType(e, UNIT_TYPE_FLYING) then
      for k = 1, #force do
        local r = force[k]
        if GetUnitTypeId(r) == W.Orc.RAIDER and M.canCast(r, AB.ENSNARE) and W.udist(r, e) < 550 then
          return IssueTargetOrder(r, "ensnare", e)
        end
      end
    end
  end
  return false
end

local function attackTroops(agent, force, enemies)
  local pending, blade = {}, nil
  for _, u in ipairs(force) do
    local id, order = GetHandleId(u), GetUnitCurrentOrder(u)
    if not agent.pulled[id] and W.time >= (agent.combatHold[id] or 0)
        and order ~= WHIRLWIND_ORDER and order ~= VOODOO_ORDER then
      local master = GetUnitTypeId(u) == W.Orc.BM
      local ranged = IsUnitType(u, UNIT_TYPE_RANGED_ATTACKER)
      local reach = master and 1000 or (ranged and 950 or 775)
      local best, score = nil, math.huge
      for _, foe in ipairs(enemies) do
        local d = W.udist(u, foe)
        if d <= reach and (ranged or not IsUnitType(foe, UNIT_TYPE_FLYING))
            and not IsUnitType(foe, UNIT_TYPE_ETHEREAL) then
          local value = d + 180 * W.hpPct(foe) - (W.isHero(foe) and 170 or 0)
          if GetUnitFoodUsed(foe) == 1 then value = value + 375 end
          if value < score then best, score = foe, value end
        end
      end
      local previous = agent.combatTargets[id]
      if best and (not previous or previous.unit ~= best or order ~= ATTACK_ORDER or W.time - previous.at >= 3) then
        local entry = { unit = u, target = best }
        pending[#pending + 1] = entry
        if master then blade = entry end
      end
    end
  end
  if #pending == 0 then return end
  if not W.Human.act(agent, #pending == 1 and 1 or 2) then
    if not blade or not W.Human.act(agent, 1) then return end
    pending = {blade}
  end
  for _, entry in ipairs(pending) do
    if IssueTargetOrder(entry.unit, "attack", entry.target) then
      agent.combatTargets[GetHandleId(entry.unit)] = { unit = entry.target, at = W.time }
    end
  end
end

function M.fight(agent, force, enemies, fx, fy)
  local H = W.Human
  -- everything below needs the camera on the fight
  if not H.look(agent, fx, fy, 0) then return end
  local troops = W.filter(enemies, function(u)
    return W.alive(u) and not W.isStructure(u) and IsUnitVisible(u, agent.p) and not BlzIsUnitInvulnerable(u)
  end)
  if #troops > 0 then enemies = troops end
  local ex, ey = W.centroid(enemies)

  -- heroes: potion, step back when low, spells
  if W.time >= (agent.spellAt or 0) then
    agent.spellAt = W.time + SPELL_EVERY
    for i = 1, #force do
      local h = force[i]
      if W.isHero(h) then
        if W.Hero.drink(agent, h) then
        elseif W.hpPct(h) < 0.25 and H.skill(agent, "microSkill") and H.act(agent, 1) then
          local bx, by = W.toward(GetUnitX(h), GetUnitY(h), ex, ey, -500)
          if IssuePointOrder(h, "move", bx, by) then
            agent.combatHold[GetHandleId(h)] = W.time + 1.5
          end
        elseif H.skill(agent, "microSkill") and agent.apmTokens >= 2 then
          if heroSpells(agent, h, force, enemies) then
            H.act(agent, 2)
            agent.combatHold[GetHandleId(h)] = W.time + 0.75
          end
        end
      end
    end
    if H.skill(agent, "microSkill") and agent.apmTokens >= 2 and ensnare(agent, force, enemies) then
      H.act(agent, 2)
    end
  end

  -- pull badly wounded units out so the enemy loses its target
  for i = 1, #force do
    local u = force[i]
    local hid = GetHandleId(u)
    if W.Army.isArmyMember(agent, u) and not W.isHero(u) and not IsUnitType(u, UNIT_TYPE_MECHANICAL)
        and not agent.pulled[hid] and W.hpPct(u) < 0.22
        and H.skill(agent, "retreatWounded") and H.act(agent, 1) then
      if IssuePointOrder(u, "move", agent.baseX, agent.baseY) then
        agent.pulled[hid] = W.time
        agent.unitOrders[hid] = nil
      end
    end
  end

  if #troops > 0 then
    attackTroops(agent, force, troops)
    return
  end

  -- focus fire
  if W.time >= (agent.focusAt or 0) then
    agent.focusAt = W.time + FOCUS_EVERY
    local tgt = agent.focus
    if not W.alive(tgt) or not IsUnitVisible(tgt, agent.p)
        or W.dist(GetUnitX(tgt), GetUnitY(tgt), fx, fy) > 750 or W.chance(0.3) then
      tgt = pickFocus(enemies, fx, fy)
    end
    agent.focus = tgt
    if tgt and H.skill(agent, "focusFire") and H.act(agent, 2) then
      for i = 1, #force do
        local u = force[i]
        if not agent.pulled[GetHandleId(u)] and u ~= agent.harassHero then
          local reach = IsUnitType(u, UNIT_TYPE_RANGED_ATTACKER)
            and BlzGetUnitWeaponRealField(u, UNIT_WEAPON_RF_ATTACK_RANGE, 0) + 125 or 325
          if W.udist(u, tgt) <= reach then IssueTargetOrder(u, "attack", tgt) end
        end
      end
    elseif tgt == nil then
      W.Army.order(agent, force, "attack", ex, ey)
    end
  end

  local idle = {}
  for i = 1, #force do
    local u = force[i]
    if GetUnitCurrentOrder(u) == 0 and not agent.pulled[GetHandleId(u)] then
      idle[#idle + 1] = u
    end
  end
  W.Army.order(agent, idle, "attack", ex, ey)
end

-- Retreat micro: blademaster wind walks out, heroes drink.
function M.escape(agent, x, y)
  local hs = W.Hero.alive(agent)
  for i = 1, #hs do
    local h = hs[i]
    W.Hero.drink(agent, h)
    if GetUnitTypeId(h) == W.Orc.BM and W.hpPct(h) < 0.6 and M.canCast(h, AB.WW)
        and W.dist(GetUnitX(h), GetUnitY(h), x, y) > 650 then
      local pursuers = W.Army.enemiesNear(agent, GetUnitX(h), GetUnitY(h), 650)
      for _, enemy in ipairs(pursuers) do
        if W.alive(enemy) and W.Tracker.power(enemy) > 5 and W.Human.act(agent, 1) then
          if IssueImmediateOrder(h, "windwalk") then IssuePointOrder(h, "move", x, y) end
          break
        end
      end
    end
  end
end
