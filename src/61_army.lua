-- Army: strategic mode (gather / creep / harass / attack / defend / retreat)
-- and group orders. Fighting itself is in micro.
local W = WAI
local A = {}
W.Army = A

local DECIDE_EVERY = 1.0
local ORDER_REPEAT = 2.5    -- don't re-issue the same group order sooner
local FIGHT_RADIUS = 900
local HOME_RADIUS = 1500

function A.init(agent)
  agent.mode = "gather"
  agent.decideAt = 0
  agent.lastOrder = nil
  agent.threatSince = nil
  agent.threatClearSince = nil
  agent.retreatUntil = 0
  agent.harassHero = nil
  agent.harassEnd = 0
  agent.nextHarass = 150     -- first harass no earlier than 2:30
  agent.camp = nil
  agent.pulled = {}
  agent.rallyX, agent.rallyY = W.toward(agent.baseX, agent.baseY, agent.enemyX, agent.enemyY, 650)
end

function A.onTrained(agent, u)
  -- the rally point does this for free in a real game
  IssuePointOrder(u, "attack", agent.rallyX, agent.rallyY)
  if GetUnitTypeId(u) == W.Orc.SHAMAN then IssueImmediateOrder(u, "bloodluston") end
end

-- Army = combat units (no peons, no structures), heroes included except a
-- hero out harassing.
function A.force(agent)
  local out = {}
  for i = 1, #agent.units do
    local u = agent.units[i]
    if not W.isStructure(u) and GetUnitTypeId(u) ~= W.Orc.PEON and u ~= agent.harassHero
        and not IsUnitLoaded(u) then
      out[#out + 1] = u
    end
  end
  return out
end

local function foodOf(units)
  local f = 0
  for i = 1, #units do f = f + GetUnitFoodUsed(units[i]) end
  return f
end

-- Group order with human cost: box-select + click = 2 actions regardless of
-- size. Identical orders are not repeated within ORDER_REPEAT seconds.
function A.order(agent, units, kind, x, y)
  local lo = agent.lastOrder
  if lo and lo.kind == kind and W.dist(lo.x, lo.y, x, y) < 200 and W.time - lo.t < ORDER_REPEAT then
    return true
  end
  if #units == 0 or not W.Human.act(agent, 2) then return false end
  for i = 1, #units do
    local u = units[i]
    if not agent.pulled[GetHandleId(u)] then IssuePointOrder(u, kind, x, y) end
  end
  agent.lastOrder = { kind = kind, x = x, y = y, t = W.time }
  return true
end

local function enemyNearBase(agent)
  local out = {}
  for i = 1, #agent.enemySeen do
    local u = agent.enemySeen[i]
    if W.dist(GetUnitX(u), GetUnitY(u), agent.baseX, agent.baseY) < HOME_RADIUS then
      out[#out + 1] = u
    end
  end
  return out
end

local function enemiesNear(agent, x, y, r)
  local out = {}
  for i = 1, #agent.enemySeen do
    local u = agent.enemySeen[i]
    if W.dist(GetUnitX(u), GetUnitY(u), x, y) < r then out[#out + 1] = u end
  end
  return out
end
A.enemiesNear = enemiesNear

local function combatOnly(units)
  return W.filter(units, function(u) return W.Tracker.power(u) > 0 and not W.isStructure(u) end)
end

-- Creep camp choice: strong enough with margin, close, not in the enemy's
-- half early on; bigger camps preferred once we can take them.
local function pickCamp(agent, force, fx, fy)
  local myPow = W.Tracker.powerOf(force)
  local best, bs = nil, 1e12
  for i = 1, #W.World.camps do
    local c = W.World.camps[i]
    W.World.refreshCamp(c)
    if not c.cleared then
      local cp = W.Tracker.powerOf(c.units)
      local dHome = W.dist(c.x, c.y, agent.baseX, agent.baseY)
      local dEnemy = W.dist(c.x, c.y, agent.enemyX, agent.enemyY)
      local safe = dEnemy > 2200 or W.time > 720
      -- creeps don't focus or chase, so a small edge is enough
      if safe and myPow >= cp * 1.1 then
        local score = dHome * 0.6 + W.dist(c.x, c.y, fx, fy) * 0.6 - c.level * 35
        if dEnemy < dHome then score = score + 800 end
        local em = agent.expandMine
        if em and W.dist(c.x, c.y, em.x, em.y) < 1000 then score = score - 2500 end
        if score < bs then best, bs = c, score end
      end
    end
  end
  return best
end

local function attackTarget(agent, fx, fy)
  local best, bd = nil, 1e12
  for i = 1, #agent.enemyBuildings do
    local e = agent.enemyBuildings[i]
    local d = W.dist(fx, fy, e.x, e.y)
    if d < bd then best, bd = e, d end
  end
  if best then return best.x, best.y end
  return agent.enemyX, agent.enemyY
end

local function setMode(agent, m, why)
  if agent.mode ~= m then
    agent.mode = m
    agent.lastOrder = nil
    W.log(agent, "mode -> " .. m .. (why and (" (" .. why .. ")") or ""))
  end
end

-- Blademaster harass: wind walk into the enemy base, pick off lumber wisps,
-- leave when hurt or when the army shows up.
local WISP = FourCC('ewsp')
local WW = FourCC('AOwk')

local function harassTick(agent)
  local h = agent.harassHero
  if not W.alive(h) then agent.harassHero = nil; return end
  local hx, hy = GetUnitX(h), GetUnitY(h)
  local near = enemiesNear(agent, hx, hy, 900)
  local threat = W.Tracker.powerOf(combatOnly(near))
  local mana = GetUnitState(h, UNIT_STATE_MANA)
  local done = W.time > agent.harassEnd or W.hpPct(h) < 0.45 or threat > W.Tracker.power(h) * 0.8
  if done then
    if W.Micro.canCast(h, WW) and W.hpPct(h) < 0.6 and W.Human.act(agent, 1) then
      IssueImmediateOrder(h, "windwalk")
    end
    IssuePointOrder(h, "move", agent.rallyX, agent.rallyY)
    W.log(agent, "harass over")
    agent.harassHero = nil
    agent.nextHarass = W.time + 100
    return
  end
  local d = W.dist(hx, hy, agent.enemyX, agent.enemyY)
  if d > 1500 then
    if GetUnitCurrentOrder(h) ~= OrderId("move") then
      if W.Human.act(agent, 1) then IssuePointOrder(h, "move", agent.enemyX, agent.enemyY) end
    end
    return
  end
  if not W.Human.look(agent, hx, hy, 1) then return end
  -- wind walk on the way in so the first hit lands with bonus damage
  if W.Micro.canCast(h, WW) and #near > 0 and mana > 100 then
    IssueImmediateOrder(h, "windwalk")
    return
  end
  local wisps = W.filter(near, function(u) return GetUnitTypeId(u) == WISP end)
  local tgt = nil
  for i = 1, #wisps do
    if tgt == nil or GetWidgetLife(wisps[i]) < GetWidgetLife(tgt) then tgt = wisps[i] end
  end
  if tgt then
    IssueTargetOrder(h, "attack", tgt)
  elseif d > 600 then
    IssuePointOrder(h, "move", agent.enemyX, agent.enemyY)
  end
end

local function maybeStartHarass(agent)
  if not agent.persona.harass or agent.harassHero or W.time < agent.nextHarass then return end
  local h = W.Hero.main(agent)
  if h == nil or GetUnitTypeId(h) ~= W.Orc.BM or GetHeroLevel(h) < 2 then return end
  if GetUnitAbilityLevel(h, WW) == 0 or W.hpPct(h) < 0.8 or W.manaPct(h) < 0.7 then return end
  if W.time > 720 then return end
  agent.harassHero = h
  agent.harassEnd = W.time + 75
  W.log(agent, "BM harass!")
end

function A.decide(agent)
  local force = A.force(agent)
  local fx, fy = W.centroid(force)
  if fx == nil then fx, fy = agent.rallyX, agent.rallyY end
  local hero = W.Hero.main(agent)

  -- 1) home defence, after the reaction delay
  local raid = enemyNearBase(agent)
  local raidCombat = combatOnly(raid)
  if #raidCombat > 0 then
    agent.threatClearSince = nil
    if agent.threatSince == nil then
      agent.threatSince = W.time + W.Human.reactionDelay(agent)
    end
    if W.time >= agent.threatSince then
      local rx, ry = W.centroid(raidCombat)
      local defenders = W.filter(force, function(u)
        return W.dist(GetUnitX(u), GetUnitY(u), agent.baseX, agent.baseY) < 1800
      end)
      local raidPow = W.Tracker.powerOf(raidCombat)
      if W.Tracker.powerOf(defenders) < raidPow * 0.6 and W.Tracker.powerOf(force) < raidPow * 1.2 then
        W.Economy.battleStations(agent, true)
      end
      if #force > 0 and agent.mode ~= "defend" and agent.mode ~= "retreat" then
        setMode(agent, "defend", "base under attack")
        if W.chance(0.3) then W.Chat.react(agent, "defend") end
      end
      agent.targetX, agent.targetY = rx, ry
    end
  else
    agent.threatSince = nil
    if agent.burrowed then
      agent.threatClearSince = agent.threatClearSince or W.time
      if W.time - agent.threatClearSince > 4 then W.Economy.battleStations(agent, false) end
    end
    if agent.mode == "defend" then setMode(agent, "gather", "raid over") end
  end

  -- 2) retreat when losing a fight
  local foes = (#force > 0) and combatOnly(enemiesNear(agent, fx, fy, FIGHT_RADIUS)) or {}
  agent.inCombat = #foes > 0
  if agent.inCombat and agent.mode ~= "retreat" then
    local mine = W.filter(force, function(u) return W.dist(GetUnitX(u), GetUnitY(u), fx, fy) < FIGHT_RADIUS end)
    local myPow, foePow = W.Tracker.powerOf(mine), W.Tracker.powerOf(foes)
    -- at home there is nowhere to retreat to: hold much longer
    local ratio = agent.persona.retreatRatio
    if W.dist(fx, fy, agent.baseX, agent.baseY) < 1400 then ratio = 0.3 end
    if myPow < foePow * ratio then
      setMode(agent, "retreat", string.format("%.0f vs %.0f", myPow, foePow))
      agent.retreatUntil = W.time + 10
      if hero and W.hpPct(hero) < 0.35 and W.udist(hero, agent.hall) > 2500 then
        W.Hero.townPortal(agent, hero)
      end
    end
  end
  if agent.mode == "retreat" then
    if W.time < agent.retreatUntil then return end
    setMode(agent, "gather", "regrouped")
  end
  if agent.mode == "defend" then return end

  -- 3) offence / creeping
  local food = foodOf(force)
  if agent.mode == "attack" then
    if food < agent.persona.attackFood * 0.45 or hero == nil then
      setMode(agent, "gather", "army too small")
    end
    return
  end
  if hero and food >= agent.persona.attackFood and W.hpPct(hero) > 0.6 then
    setMode(agent, "attack", "army " .. food .. " food")
    W.Chat.react(agent, "attack")
    return
  end
  -- a camp we're already fighting is finished unless the retreat check
  -- above pulled us out; a fresh camp needs a healthy hero
  if agent.mode == "creep" and agent.camp and not agent.camp.cleared and hero
      and (agent.inCombat or W.hpPct(hero) > 0.35) then
    return
  end
  if hero and W.hpPct(hero) > 0.55 then
    if agent.mode ~= "creep" or agent.camp == nil or agent.camp.cleared then
      local c = pickCamp(agent, force, fx, fy)
      if c then
        agent.camp = c
        setMode(agent, "creep", "camp lvl " .. c.level)
        return
      end
    end
    if agent.mode == "creep" then return end
  end
  setMode(agent, "gather")
end

function A.tick(agent)
  if W.time >= agent.decideAt then
    agent.decideAt = W.time + DECIDE_EVERY
    maybeStartHarass(agent)
    A.decide(agent)
  end
  if agent.harassHero then harassTick(agent) end

  local force = A.force(agent)
  if #force == 0 then return end
  local fx, fy = W.centroid(force)
  local foes = enemiesNear(agent, fx, fy, FIGHT_RADIUS)

  if agent.mode == "retreat" then
    A.order(agent, force, "move", agent.baseX, agent.baseY)
    W.Micro.escape(agent, force)
    return
  end
  if #foes > 0 or (agent.mode == "creep" and agent.camp and W.dist(fx, fy, agent.camp.x, agent.camp.y) < 700) then
    local targets = foes
    if #targets == 0 and agent.camp then targets = W.filter(agent.camp.units, W.alive) end
    if #targets > 0 then
      W.Micro.fight(agent, force, targets)
      return
    end
  end

  local m = agent.mode
  if m == "defend" then
    A.order(agent, force, "attack", agent.targetX, agent.targetY)
  elseif m == "attack" then
    local tx, ty = attackTarget(agent, fx, fy)
    A.order(agent, force, "attack", tx, ty)
  elseif m == "creep" and agent.camp then
    local c = agent.camp
    W.World.refreshCamp(c)
    if c.cleared then
      local h = W.Hero.main(agent)
      if h and W.Hero.loot(agent, h, c.x, c.y) then return end
      agent.camp = nil
      agent.decideAt = 0
      return
    end
    A.order(agent, force, "attack", c.x, c.y)
  else
    -- gather at the rally point; idle stragglers walk over
    local far = W.filter(force, function(u)
      return W.dist(GetUnitX(u), GetUnitY(u), agent.rallyX, agent.rallyY) > 500
    end)
    if #far > 0 then A.order(agent, far, "attack", agent.rallyX, agent.rallyY) end
  end
end
