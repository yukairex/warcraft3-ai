-- Micro: what happens once units are in a fight. Every action is paid from
-- the APM budget and needs the camera on the fight; each technique is gated
-- by the profile's skill so easy AIs mostly a-move and hard ones play clean.
local W = WAI
local M = {}
W.Micro = M

local FOCUS_EVERY = 1.4
local SPELL_EVERY = 0.5

local id = FourCC
local AB = {
  WW = id('AOwk'), MI = id('AOmi'), BS = id('AOww'),
  WOLF = id('AOsf'), CL = id('AOcl'),
  HW = id('AOhw'), HEX = id('AOhx'), WARD = id('AOsw'), VOODOO = id('AOvd'),
  SHOCK = id('AOsh'), STOMP = id('AOws'),
  ENSNARE = id('Aens'),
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

  if tid == O.BM then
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

function M.fight(agent, force, enemies)
  local H = W.Human
  local fx, fy = W.centroid(force)
  if fx == nil then return end
  -- everything below needs the camera on the fight
  if not H.look(agent, fx, fy, 0) then return end
  local ex, ey = W.centroid(enemies)

  -- heroes: potion, step back when low, spells
  if W.time >= (agent.spellAt or 0) then
    agent.spellAt = W.time + SPELL_EVERY
    local hs = W.Hero.alive(agent)
    for i = 1, #hs do
      local h = hs[i]
      if h ~= agent.harassHero then
        if W.Hero.drink(agent, h) then
        elseif W.hpPct(h) < 0.25 and H.skill(agent, "microSkill") and H.act(agent, 1) then
          local bx, by = W.toward(GetUnitX(h), GetUnitY(h), ex, ey, -500)
          IssuePointOrder(h, "move", bx, by)
        elseif H.skill(agent, "microSkill") and agent.apmTokens >= 2 then
          if heroSpells(agent, h, force, enemies) then H.act(agent, 2) end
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
    if not W.isHero(u) and not agent.pulled[hid] and W.hpPct(u) < 0.22
        and H.skill(agent, "retreatWounded") and H.act(agent, 1) then
      local bx, by = W.toward(GetUnitX(u), GetUnitY(u), ex, ey, -550)
      IssuePointOrder(u, "move", bx, by)
      agent.pulled[hid] = W.time
    end
  end

  -- focus fire
  if W.time >= (agent.focusAt or 0) then
    agent.focusAt = W.time + FOCUS_EVERY
    local tgt = agent.focus
    if not W.alive(tgt) or not IsUnitVisible(tgt, agent.p) or W.chance(0.3) then
      tgt = pickFocus(enemies, fx, fy)
    end
    agent.focus = tgt
    if tgt and H.skill(agent, "focusFire") and H.act(agent, 2) then
      for i = 1, #force do
        local u = force[i]
        if not agent.pulled[GetHandleId(u)] and u ~= agent.harassHero then
          local ranged = IsUnitType(u, UNIT_TYPE_RANGED_ATTACKER)
          if ranged or W.udist(u, tgt) < 450 then IssueTargetOrder(u, "attack", tgt) end
        end
      end
    elseif tgt == nil then
      W.Army.order(agent, force, "attack", ex, ey)
    end
  end

  -- idle units in a fight attack-move into it (a human's a-click)
  for i = 1, #force do
    local u = force[i]
    if GetUnitCurrentOrder(u) == 0 and not agent.pulled[GetHandleId(u)] then
      W.Army.order(agent, force, "attack", ex, ey)
      break
    end
  end

  -- pulled units rejoin once nothing is on them
  for i = 1, #force do
    local u = force[i]
    local hid = GetHandleId(u)
    if agent.pulled[hid] and W.time - agent.pulled[hid] > 5 then agent.pulled[hid] = nil end
  end
end

-- Retreat micro: blademaster wind walks out, heroes drink.
function M.escape(agent, force)
  local hs = W.Hero.alive(agent)
  for i = 1, #hs do
    local h = hs[i]
    W.Hero.drink(agent, h)
    if GetUnitTypeId(h) == W.Orc.BM and W.hpPct(h) < 0.5 and M.canCast(h, AB.WW)
        and W.Human.skill(agent, "microSkill") and W.Human.act(agent, 1) then
      IssueImmediateOrder(h, "windwalk")
      IssuePointOrder(h, "move", agent.baseX, agent.baseY)
    end
  end
end
