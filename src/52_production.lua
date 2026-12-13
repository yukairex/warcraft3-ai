-- Macro: build-order executor, supply, unit production, follow-up tech.
local W = WAI
local P = {}
W.Production = P

local STEP_STALL = 100   -- skip a build-order step stuck this long (seconds)

function P.init(agent)
  agent.step = 1
  agent.stepSince = 0
  agent.blocked = {}     -- tid -> time until which training it is not tried
  agent.expansionRetry = {}
  agent.saving = false
  agent.foodLimit = 50
end

local function blocked(agent, tid) return (agent.blocked[tid] or 0) > W.time end
local function block(agent, tid, secs) agent.blocked[tid] = W.time + secs end

local function trainAt(agent, tid)
  local T, O = W.Tracker, agent.raceData
  local btype = O.TRAINER[tid]
  if btype == nil or blocked(agent, tid) then return false end
  local prerequisite = O.PREREQUISITE[tid]
  if prerequisite and T.count(agent, prerequisite) == 0 then return false end
  if not T.canAfford(agent, tid) or not T.hasFood(agent, tid) then return false end
  local bs = T.list(agent, btype)
  local maxQ = (agent.prof.apm >= 200 and agent.foodLimit > 80) and 2 or 1
  for i = 1, #bs do
    local b = bs[i]
    if T.queueLen(agent, b) < maxQ then
      if not W.Human.act(agent, 1) then return false end
      if IssueImmediateOrderById(b, tid) then
        T.pushQueue(agent, b, tid)
        if tid == agent.persona.openingUnit then agent.openingUnitOrdered = tid end
        return true
      end
      block(agent, tid, 30)   -- missing requirement / wrong data: back off
      return false
    end
  end
  return false
end

-- Heroes owned (alive or dead) plus new heroes in training. A queued
-- revive is the same hero again, so a type we already own isn't counted twice.
local function heroCount(agent)
  local n = #agent.heroes
  for _, tid in ipairs(agent.raceData.HEROES) do
    local q = W.Tracker.queued(agent, tid)
    if q > 0 then
      for i = 1, #agent.heroes do
        if GetUnitTypeId(agent.heroes[i]) == tid then q = q - 1 end
      end
      n = n + math.max(0, q)
    end
  end
  return n
end

local function canSpendAndReserve(agent, buy, reserveGold, reserveLumber)
  local T = W.Tracker
  return T.gold(agent) - agent.reservedGold >= buy[1] + reserveGold
    and T.lumber(agent) - agent.reservedLumber >= buy[2] + reserveLumber
end

-- Returns true when the step is satisfied.
local function runStep(agent, s, tid)
  local T, B, O = W.Tracker, W.Build, agent.raceData
  if s.build then
    return B.ensure(agent, s.build, s.n or 1)
  elseif s.hero then
    local heroReady = heroCount(agent) >= (s.n or 1)
    if not heroReady and T.count(agent, O.ALTAR) > 0 and trainAt(agent, tid) then
      heroReady = heroCount(agent) >= (s.n or 1)
      agent.stepSince = W.time
    end
    if not s.support then return heroReady end
    local supportReady = B.have(agent, s.support) > 0
    local heroCost = O.COST[tid]
    if not supportReady and (heroReady or canSpendAndReserve(agent, O.COST[s.support], heroCost[1], heroCost[2]))
        and B.start(agent, s.support) then
      supportReady = true
      agent.stepSince = W.time
    end
    return heroReady and supportReady, heroReady and s.support or tid
  elseif s.upgrade then
    if agent.upgrading or T.count(agent, s.upgrade) > 0 then return true end
    return B.upgradeHall(agent, s.upgrade)
  elseif s.research then
    if (agent.researched[s.research] or 0) + T.queued(agent, s.research) >= (s.level or 1) then return true end
    local btype = O.TRAINER[s.research]
    if btype == nil or T.count(agent, btype) == 0 then return false end
    return trainAt(agent, s.research)
  end
  return true
end

local function buildOrder(agent)
  local T, O = W.Tracker, agent.raceData
  local steps = agent.persona.steps
  agent.saving = false
  agent.savingGold = false
  agent.savingCost = nil
  for _ = 1, 2 do
    local s = steps[agent.step]
    if s == nil then return end
    if T.foodUsed(agent) < (s.food or 0) or (s.workers and T.count(agent, O.WORKER) < s.workers) then return end
    if s.woodWorkers and W.Economy.countRole(agent, "lumber") < s.woodWorkers then return end
    if s.following and T.count(agent, s.following) + T.queued(agent, s.following) == 0 then return end
    if s.expandBy and W.time < s.expandBy and W.Build.have(agent, O.HALL) < 2 then return end
    local tier = s.tier or ((O.NEEDS_T2[s.build] or (s.hero and s.n == 2)) and 2 or 1)
    if T.tier(agent) < tier then
      agent.stepSince = W.time
      return
    end
    local tid = s.build or (s.hero and ((s.n or 1) == 1 and agent.firstHero or agent.secondHero))
      or s.hero or s.upgrade or s.research
    if s.fallback and tid == agent.firstHero then tid = s.fallback end
    local ready, pending = runStep(agent, s, tid)
    if ready then
      agent.step = agent.step + 1
      agent.stepSince = W.time
    else
      -- waiting for money is normal: hold units/peons to afford the step
      -- and don't count it as stalled. Only a step that is affordable yet
      -- keeps failing (no build site, missing requirement) gets skipped.
      local target = pending or tid
      local c = O.COST[target]
      agent.saving = c ~= nil and not T.canAfford(agent, target)
      agent.savingGold = agent.saving and T.gold(agent) - agent.reservedGold < c[1]
      agent.savingCost = agent.saving and c or nil
      if agent.saving then
        agent.stepSince = W.time
      elseif W.time - agent.stepSince > STEP_STALL then
        W.log(agent, "skipping stalled step " .. agent.step)
        agent.step = agent.step + 1
        agent.stepSince = W.time
      end
      return
    end
  end
end

local function supply(agent)
  local T, O, B = W.Tracker, agent.raceData, W.Build
  local cap = T.foodCap(agent)
  if cap >= agent.foodLimit then return end
  if T.constructingCount(agent, O.SUPPLY) + B.jobsFor(agent, O.SUPPLY) > 0 then return end
  local producers = 1
  for _, tid in ipairs(O.PRODUCTION) do producers = producers + T.count(agent, tid) end
  local margin = O.SUPPLY_BUFFER or (agent.prof.supplyMargin + 2 * producers)
  if cap - T.foodUsed(agent) > margin then return false end
  if T.canAfford(agent, O.SUPPLY) then
    B.start(agent, O.SUPPLY)
    return false
  end
  agent.saving = true
  agent.savingGold = T.gold(agent) - agent.reservedGold < O.COST[O.SUPPLY][1]
  agent.savingCost = O.COST[O.SUPPLY]
  return true
end

local function canReinforceDuringUpgrade(agent, tid, have, limit)
  if not agent.upgrading or have >= limit + 4 then return false end
  if agent.mode == "defend" then return true end
  local nextStep = agent.persona.steps[agent.step]
  local T, O = W.Tracker, agent.raceData
  if not nextStep or not nextStep.support then return false end
  local unit, hero, support = O.COST[tid], O.COST[agent.secondHero or nextStep.hero], O.COST[nextStep.support]
  if T.foodUsed(agent) + unit[3] + hero[3] > math.min(T.foodCap(agent), agent.foodLimit) then return false end
  local reserveGold = hero[1] + support[1]
  if have >= limit + 2 then reserveGold = reserveGold + 2 * unit[1] end
  return canSpendAndReserve(agent, unit, reserveGold, hero[2] + support[2])
end

-- Pick the composition entry furthest below its share and train it.
local function produce(agent)
  -- a due build step or a dead hero gets the gold before more units
  if W.Hero.wantsRevive(agent) then return end
  -- Saving for gold holds all units. Saving only for lumber still lets units
  -- that cost no lumber through, as long as the step's gold stays covered.
  local keep = nil
  if agent.saving then
    if agent.savingGold or not agent.savingCost then return end
    keep = agent.savingCost
  end
  local T, O = W.Tracker, agent.raceData
  if O == W.Orc and agent.mode == "assemble" and W.time - (agent.assemblyStarted or W.time) >= 20
      and T.foodUsed(agent) >= 76 then return end
  local comp = agent.persona.comp
  local openingLimit = T.tier(agent) < 2 and agent.persona.openingLimit
  local reserveHeroFood = O == W.Alliance and agent.secondHero and heroCount(agent) < 2
    and (agent.upgrading or T.tier(agent) >= 2)
  local reserveWorkers = 0
  if agent.foodLimit == 80 and (agent.expansionSite or #W.Economy.workMines(agent) >= 2) then
    local workers = T.count(agent, O.WORKER) + T.queued(agent, O.WORKER)
    reserveWorkers = W.clamp(agent.persona.peons + 5 - workers, 0, 5)
  end
  local lumber = T.lumber(agent) - agent.reservedLumber
  local order = {}
  for i = 1, #comp do
    local tid, w = comp[i][1], comp[i][2]
    -- only units we can make right now take part in the ratio
    local prerequisite = O.PREREQUISITE[tid]
    if (not prerequisite or T.count(agent, prerequisite) > 0)
        and lumber >= O.COST[tid][2] and T.count(agent, O.TRAINER[tid]) > 0 and not blocked(agent, tid) then
      local have = T.count(agent, tid) + T.queued(agent, tid)
      if tid == O.WOOD_WORKER then have = math.max(0, have - W.Economy.countRole(agent, "lumber")) end
      local otherForm = O.COUNT_AS and O.COUNT_AS[tid]
      if otherForm then have = have + T.count(agent, otherForm) end
      local reinforcement = openingLimit and tid == agent.persona.openingUnit and have >= openingLimit
      local reserve = agent.persona.transitionLimit or agent.persona.archerLimit
      local capped = reserve and tid == agent.persona.openingUnit and have >= reserve
        and (agent.foodLimit == 50 or (O == W.Alliance and T.count(agent, O.SMITH) > 0))
      local saveCasterSpace = O == W.Alliance and tid == O.RIFLE and agent.foodLimit == 50 and have >= 3
        and T.foodUsed(agent) >= 43 and T.count(agent, O.PRIEST) + T.queued(agent, O.PRIEST) < 2
      local saveStatueSpace = O == W.Undead and tid ~= O.STATUE and agent.foodLimit == 50
        and T.tier(agent) >= 2 and T.foodUsed(agent) + O.COST[tid][3] > 47
        and T.count(agent, O.STATUE) + T.queued(agent, O.STATUE) == 0
      local saveHeroSpace = reserveHeroFood and T.foodUsed(agent) + O.COST[tid][3] > agent.foodLimit - 5
      if not capped and not saveCasterSpace and not saveStatueSpace and not saveHeroSpace
          and T.foodUsed(agent) + O.COST[tid][3] + reserveWorkers <= agent.foodLimit
          and (not reinforcement or canReinforceDuringUpgrade(agent, tid, have, openingLimit)) then
        order[#order + 1] = { tid = tid, k = have / w, reinforcement = reinforcement }
      end
    end
  end
  if #order == 0 then return end
  table.sort(order, function(a, b) return a.k < b.k end)
  -- take the most-wanted unit whose building exists; if it's unaffordable,
  -- save for it instead of buying something cheaper (that starves the comp)
  for i = 1, #order do
    local tid = order[i].tid
    -- an idle building may fill in, but not run more than a round ahead
    if order[i].k > order[1].k + 1.0 then return end
    -- while the step waits on lumber, units that need lumber stand aside
    local skip = keep and O.COST[tid][2] > 0
    if not skip then
      if not T.canAfford(agent, tid) then return end
      if keep and not canSpendAndReserve(agent, O.COST[tid], keep[1], 0) then return end
      if trainAt(agent, tid) then
        if order[i].reinforcement then W.log(agent, "reinforcing during upgrade: " .. GetObjectName(tid)) end
        return
      end
    end
  end
end

-- Expansion target: nearest free mine that is on our side of the map.
function P.expansionMine(agent)
  local best, bd = nil, 1e12
  for i = 1, #W.World.mines do
    local m = W.World.mines[i]
    local eligible = GetResourceAmount(m.u) > 0 and W.time >= (agent.expansionRetry[m.u] or 0)
    if W.alive(m.u) and m.u ~= agent.mine and eligible then
      local dMe = W.dist(m.x, m.y, agent.baseX, agent.baseY)
      local dEn = W.dist(m.x, m.y, agent.enemyX, agent.enemyY)
      local taken = false
      for k = 1, #agent.enemyBuildings do
        local e = agent.enemyBuildings[k]
        if W.dist(m.x, m.y, e.x, e.y) < 1000 then taken = true end
      end
      for k = 1, #agent.units do
        local u = agent.units[k]
        local tid, O = GetUnitTypeId(u), agent.raceData
        local claimsMine = tid == O.HALL or tid == O.STRONG or tid == O.FORT or tid == O.MINE
        if claimsMine and W.dist(m.x, m.y, GetUnitX(u), GetUnitY(u)) < 900 then taken = true end
      end
      local nearby = dMe < dEn or (dMe <= dEn + 384 and dEn > 1400)
      if not taken and nearby and dMe < bd then best, bd = m, dMe end
    end
  end
  return best
end

-- Creep camp guarding a mine, if any is still alive.
function P.guard(m)
  for i = 1, #W.World.camps do
    local c = W.World.camps[i]
    if not c.cleared and W.dist(c.x, c.y, m.x, m.y) < 1000 then
      W.World.refreshCamp(c)
      if not c.cleared then return c end
    end
  end
  return nil
end

local function expand(agent)
  local T, B, O = W.Tracker, W.Build, agent.raceData
  local building = O == W.Undead and O.MINE or O.HALL
  if #W.Economy.workMines(agent) >= 2 then
    if agent.expansionSite then W.log(agent, "second mine ready for workers") end
    agent.expansionSite, agent.expandMine = nil, nil
    return
  end
  if B.jobsFor(agent, building) > 0 or T.constructingCount(agent, building) > 0 then
    agent.expandMine = nil
    return
  end
  agent.expansionSite = nil
  if T.tier(agent) < (agent.persona.expandTier or 2) or W.time < (agent.persona.expandAfter or 480)
      or T.foodUsed(agent) < (agent.persona.expandFood or 32) then return end
  if agent.mode == "defend" or agent.mode == "retreat" then return end
  local m = P.expansionMine(agent)
  if O == W.Orc and m and m ~= agent.expandMine then
    W.log(agent, string.format("expansion target at %.0f, %.0f", m.x, m.y))
  end
  agent.expandMine = m
  if m == nil then return end
  local guard = P.guard(m)
  if guard then return end   -- army clears the camp first
  if W.time < (agent.nextExpansionBuild or 0) then
    agent.saving, agent.savingGold = true, true
    return true
  end
  local started, reason
  if O == W.Undead then started, reason = B.hauntMine(agent, m)
  else started, reason = B.startHall(agent, m) end
  if started then
    agent.expansionSite = m
    return true
  end
  if reason then
    agent.nextExpansionBuild = W.time + 2
    if reason == "no site" then
      agent.expansionRetry[m.u] = W.time + 45
      agent.expandMine = nil
      W.log(agent, "cannot build at expansion site; checking another mine")
    else
      agent.saving, agent.savingGold = true, true
      return true
    end
  end
  local gold = T.gold(agent) - agent.reservedGold
  local readyToBank = (agent.persona.expandTier == 1 and O == W.Alliance) or O == W.Orc
  local bank = readyToBank and 0 or 300
  if gold >= bank and gold < O.COST[building][1]
      and T.lumber(agent) - agent.reservedLumber >= O.COST[building][2] then
    agent.saving = true
    agent.savingGold = true
    return true
  end
end

-- After the scripted opening: expand, extra production when floating.
local function followUp(agent)
  local T, B, O = W.Tracker, W.Build, agent.raceData
  if agent.step <= #agent.persona.steps then return end
  local basic = O.PRODUCTION[1]
  local extra = agent.persona.extraProduction or O.EXTRA_PRODUCTION
  if T.gold(agent) > 700 and B.have(agent, basic) < 2 then B.start(agent, basic) end
  if T.tier(agent) >= 2 and T.gold(agent) > 900 and B.have(agent, extra) < 2 then
    B.start(agent, extra)
  end
end

local function maintainHumanProduction(agent)
  local T, B, H = W.Tracker, W.Build, W.Alliance
  if T.tier(agent) < 2 or T.gold(agent) - agent.reservedGold < 700 then return end
  -- An altar slot or a failed support order must not block a stocked base.
  local support = agent.persona.extraProduction or H.SANCTUM
  if B.have(agent, support) == 0 then return B.start(agent, support) end
  if B.have(agent, H.SMITH) == 0 then return B.start(agent, H.SMITH) end
  if T.gold(agent) - agent.reservedGold >= 1050 and B.have(agent, H.BARRACKS) < 2 then
    return B.start(agent, H.BARRACKS)
  end
end

local function expansionTowers(agent)
  local T, B, H = W.Tracker, W.Build, W.Alliance
  if agent.persona.expandTier ~= 1 or T.gold(agent) < 180 then return end
  for _, hall in ipairs(T.halls(agent)) do
    if W.dist(GetUnitX(hall), GetUnitY(hall), agent.baseX, agent.baseY) > 900 then
      if B.have(agent, H.LUMBER_MILL) == 0 then return B.start(agent, H.LUMBER_MILL) end
      local scouts = T.list(agent, H.SCOUT_TOWER)
      for _, tower in ipairs(scouts) do
        if T.count(agent, H.LUMBER_MILL) > 0 and T.canAfford(agent, H.GUARD_TOWER)
            and W.time >= (agent.nextTowerUpgrade or 0) and W.udist(hall, tower) < 800
            and W.Human.act(agent, 1) then
          agent.nextTowerUpgrade = W.time + 8
          if IssueImmediateOrderById(tower, H.GUARD_TOWER) then return true end
        end
      end
      if B.have(agent, H.SCOUT_TOWER) + B.have(agent, H.GUARD_TOWER) < 2 then
        return B.start(agent, H.SCOUT_TOWER, hall)
      end
    end
  end
end

function P.tick(agent)
  if not W.Human.macroAllowed(agent) then return end
  local T, O = W.Tracker, agent.raceData
  if agent.foodLimit == 50 then
    local mines = #W.Economy.workMines(agent)
    local readyToFight = agent.mode == "defend"
      or (W.time >= 720 and T.gold(agent) >= 900 and T.lumber(agent) >= 220)
    local breakFood = mines >= 2 or (T.foodUsed(agent) >= 45 and readyToFight)
    if O == W.Alliance then
      local banked = T.gold(agent) >= 650 and T.lumber(agent) >= 150 and W.time >= 450
      local timing = T.tier(agent) >= 2 and (banked or W.time >= 660)
      local capped = T.foodUsed(agent) >= 44 or (T.foodCap(agent) >= 40 and T.foodCap(agent) - T.foodUsed(agent) <= 2)
      local oneBaseBank = W.time >= 480 and T.gold(agent) >= 1150 and T.lumber(agent) >= 220
      breakFood = capped and (readyToFight or (mines >= 2 and timing) or oneBaseBank)
    end
    if breakFood then
      agent.foodLimit = 80
      W.log(agent, "breaking 50 food, holding at 80")
    end
  end
  if agent.foodLimit == 80 and T.foodUsed(agent) >= 76 and agent.inCombat and agent.needsMoreSupply then
    local canFundPush = agent.mode == "attack" and #W.Economy.workMines(agent) >= 2
      and T.gold(agent) - agent.reservedGold >= 1200 and T.lumber(agent) - agent.reservedLumber >= 200
    if agent.mode == "defend" or canFundPush then
      agent.foodLimit = 100
      W.log(agent, "breaking 80 food for a major battle")
    end
  end
  -- With a big bank there is nothing left to save for: upkeep costs less
  -- than gold that is never spent.
  if agent.foodLimit == 80 and T.foodUsed(agent) >= 74 and #W.Economy.workMines(agent) >= 2
      and T.gold(agent) - agent.reservedGold >= 2000 and T.lumber(agent) - agent.reservedLumber >= 300 then
    agent.foodLimit = 100
    W.log(agent, "breaking 80 food, gold is piling up")
  end
  -- An available altar and population are enough to start the first hero,
  -- even while the rest of the opening is waiting on a building.
  if T.count(agent, O.ALTAR) > 0 and heroCount(agent) == 0 then
    trainAt(agent, agent.firstHero)
  end
  if O == W.Alliance and agent.secondHeroStep and agent.step > agent.secondHeroStep
      and T.tier(agent) >= 2 and heroCount(agent) == 1 then
    trainAt(agent, agent.secondHero)
  end
  -- Get the first fighting unit out while there is still room for a peon.
  local opening = agent.persona.openingUnit
  if heroCount(agent) > 0
      and T.foodCap(agent) - T.foodUsed(agent) > O.COST[opening][3]
      and T.count(agent, opening) + T.queued(agent, opening) == 0
      and agent.openingUnitOrdered ~= opening then
    trainAt(agent, opening)
  end
  local checkSupply = T.foodCap(agent) >= 20 or agent.step > 2
  if O == W.Alliance and checkSupply and supply(agent) then return end
  if expand(agent) then return end
  if O ~= W.Alliance and checkSupply and supply(agent) then return end
  -- An order to build the shop can be dropped after the opening advances.
  -- Replace it while the army needs salves, even during the hall upgrade.
  if (O.ITEM_SALVE or O.ITEM_REGEN) and (agent.mode == "recover" or agent.mode == "assemble")
      and W.Build.have(agent, O.SHOP) == 0 then
    local hero = W.Hero.main(agent)
    if hero and (W.hpPct(hero) < 0.7 or next(agent.pulled)) and W.Build.start(agent, O.SHOP) then return end
  end
  if O == W.Alliance and expansionTowers(agent) then return end
  buildOrder(agent)
  if O == W.Alliance and maintainHumanProduction(agent) then return end
  produce(agent)
  followUp(agent)
end
