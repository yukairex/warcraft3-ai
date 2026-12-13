-- Tracks what the agent owns and has in production, plus what it has seen
-- of the enemy. Own state comes from enumeration + unit events; enemy state
-- only from units that are visible at the time (no maphack).
local W = WAI
local T = {}
W.Tracker = T

local function newTrig(agent, ev, fn)
  local t = CreateTrigger()
  TriggerRegisterPlayerUnitEvent(t, agent.p, ev, nil)
  TriggerAddAction(t, function() W.safe(agent, "event", fn) end)
end

-- Per-building production queue as an array of type ids (our own bookkeeping
-- of what we queued; the engine only tells us when things start/finish).
local function queueOf(agent, b)
  local h = GetHandleId(b)
  local q = agent.queues[h]
  if q == nil then q = {}; agent.queues[h] = q end
  return q
end

local function removeFirst(arr, v)
  for i = 1, #arr do
    if arr[i] == v then table.remove(arr, i); return true end
  end
  return false
end

-- Queue entries are {tid=, t=issued}; entries never confirmed by an engine
-- event (order silently dropped) expire so a building can't stay "busy".
local QUEUE_TTL = 150

local function dequeue(q, tid)
  for i = 1, #q do
    if q[i].tid == tid then table.remove(q, i); return true end
  end
  return false
end

function T.init(agent)
  agent.units = {}
  agent.byType = {}        -- tid -> array of completed, alive units
  agent.constructing = {}  -- array of structures under construction
  agent.queues = {}        -- building handle id -> array of queued tids
  agent.researched = {}    -- tech id -> level done
  agent.upgrading = false  -- hall tier upgrade in progress
  agent.heroes = {}        -- array of hero units (alive or dead), in order trained
  agent.enemyBuildings = {}
  agent.enemySeen = {}     -- array of currently visible enemy units (refreshed)
  agent.lastEnemyArmy = nil

  newTrig(agent, EVENT_PLAYER_UNIT_CONSTRUCT_START, function()
    agent.constructing[#agent.constructing + 1] = GetConstructingStructure()
    W.Build.onConstructStart(agent, GetConstructingStructure())
  end)
  newTrig(agent, EVENT_PLAYER_UNIT_CONSTRUCT_FINISH, function()
    removeFirst(agent.constructing, GetTriggerUnit())
    W.Build.onConstructEnd(agent, GetTriggerUnit(), true)
  end)
  newTrig(agent, EVENT_PLAYER_UNIT_CONSTRUCT_CANCEL, function()
    removeFirst(agent.constructing, GetCancelledStructure())
    W.Build.onConstructEnd(agent, GetCancelledStructure())
  end)
  newTrig(agent, EVENT_PLAYER_UNIT_UPGRADE_START, function()
    local u, O = GetTriggerUnit(), agent.raceData
    local tid = GetUnitTypeId(u)
    if tid == O.HALL or tid == O.STRONG or tid == O.FORT then
      agent.upgrading, agent.upgradingHall = true, u
    end
  end)
  local function finishUpgrade()
    if GetTriggerUnit() == agent.upgradingHall then agent.upgrading, agent.upgradingHall = false, nil end
  end
  newTrig(agent, EVENT_PLAYER_UNIT_UPGRADE_FINISH, finishUpgrade)
  newTrig(agent, EVENT_PLAYER_UNIT_UPGRADE_CANCEL, finishUpgrade)
  newTrig(agent, EVENT_PLAYER_UNIT_TRAIN_FINISH, function()
    local u = GetTrainedUnit()
    dequeue(queueOf(agent, GetTriggerUnit()), GetUnitTypeId(u))
    if W.isHero(u) then
      agent.heroes[#agent.heroes + 1] = u
      W.Hero.onTrained(agent, u)
    elseif GetUnitTypeId(u) == agent.raceData.WORKER then
      W.Economy.onTrained(agent)
    else
      W.Army.onTrained(agent, u)
    end
  end)
  newTrig(agent, EVENT_PLAYER_UNIT_TRAIN_CANCEL, function()
    dequeue(queueOf(agent, GetTriggerUnit()), GetTrainedUnitType())
  end)
  newTrig(agent, EVENT_PLAYER_UNIT_PICKUP_ITEM, function()
    local u = GetTriggerUnit()
    if W.isHero(u) then W.log(agent, "picked up " .. GetItemName(GetManipulatedItem())) end
  end)
  newTrig(agent, EVENT_PLAYER_UNIT_RESEARCH_FINISH, function()
    local r = GetResearched()
    agent.researched[r] = (agent.researched[r] or 0) + 1
    dequeue(queueOf(agent, GetResearchingUnit()), r)
  end)
  newTrig(agent, EVENT_PLAYER_UNIT_RESEARCH_CANCEL, function()
    dequeue(queueOf(agent, GetResearchingUnit()), GetResearched())
  end)
  -- Revives run through the altar queue too, keyed by hero type.
  newTrig(agent, EVENT_PLAYER_HERO_REVIVE_FINISH, function()
    local h = GetRevivingUnit()
    local altars = T.list(agent, agent.raceData.ALTAR)
    for i = 1, #altars do
      if dequeue(queueOf(agent, altars[i]), GetUnitTypeId(h)) then break end
    end
    W.Hero.onRevived(agent, h)
  end)
  newTrig(agent, EVENT_PLAYER_HERO_REVIVE_CANCEL, function()
    local h = GetRevivingUnit()
    local altars = T.list(agent, agent.raceData.ALTAR)
    for i = 1, #altars do
      if dequeue(queueOf(agent, altars[i]), GetUnitTypeId(h)) then break end
    end
  end)
  newTrig(agent, EVENT_PLAYER_UNIT_DEATH, function()
    local u = GetDyingUnit()
    W.Army.onDeath(agent, u)
    W.Economy.onDeath(agent, u)
    agent.salveUntil[GetHandleId(u)] = nil
    agent.queues[GetHandleId(u)] = nil
    if u == agent.upgradingHall then agent.upgrading, agent.upgradingHall = false, nil end
    removeFirst(agent.constructing, u)
    W.Build.onConstructEnd(agent, u)
    if W.isHero(u) then W.Hero.onDeath(agent, u) end
  end)
end

local function isConstructing(agent, u)
  for i = 1, #agent.constructing do
    if agent.constructing[i] == u then return true end
  end
  return false
end

function T.refresh(agent)
  agent.units = W.filter(W.unitsOf(agent.p), W.alive)
  local by = {}
  for i = 1, #agent.units do
    local u = agent.units[i]
    if not isConstructing(agent, u) then
      local t = GetUnitTypeId(u)
      local arr = by[t]
      if arr == nil then arr = {}; by[t] = arr end
      arr[#arr + 1] = u
    end
  end
  agent.byType = by
  agent.constructing = W.filter(agent.constructing, W.alive)
  T.refreshEnemy(agent)
end

-- Completed, alive units of a type.
function T.count(agent, tid)
  local arr = agent.byType[tid]
  return arr and #arr or 0
end

function T.list(agent, tid)
  return agent.byType[tid] or {}
end

function T.constructingCount(agent, tid)
  local n = 0
  for i = 1, #agent.constructing do
    if GetUnitTypeId(agent.constructing[i]) == tid then n = n + 1 end
  end
  return n
end

-- Queued (incl. currently training) count of a type across all buildings.
function T.queued(agent, tid)
  local n = 0
  for i = 1, #agent.units do
    local q = agent.queues[GetHandleId(agent.units[i])]
    if q then
      for k = 1, #q do if q[k].tid == tid then n = n + 1 end end
    end
  end
  return n
end

function T.queueLen(agent, b)
  local q = agent.queues[GetHandleId(b)]
  if q == nil then return 0 end
  while #q > 0 and W.time - q[1].t > QUEUE_TTL do table.remove(q, 1) end
  return #q
end

function T.pushQueue(agent, b, tid)
  local q = queueOf(agent, b)
  q[#q + 1] = { tid = tid, t = W.time }
end

-- Hall tier: 1 great hall, 2 stronghold, 3 fortress.
function T.tier(agent)
  local O = agent.raceData
  if T.count(agent, O.FORT) > 0 then return 3 end
  if T.count(agent, O.STRONG) > 0 then return 2 end
  return 1
end

function T.halls(agent)
  local O = agent.raceData
  local out = {}
  local ids = { O.HALL, O.STRONG, O.FORT }
  for k = 1, 3 do
    local arr = T.list(agent, ids[k])
    for i = 1, #arr do out[#out + 1] = arr[i] end
  end
  return out
end

function T.gold(agent) return GetPlayerState(agent.p, PLAYER_STATE_RESOURCE_GOLD) end
function T.lumber(agent) return GetPlayerState(agent.p, PLAYER_STATE_RESOURCE_LUMBER) end
function T.foodUsed(agent) return GetPlayerState(agent.p, PLAYER_STATE_RESOURCE_FOOD_USED) end
function T.foodCap(agent) return GetPlayerState(agent.p, PLAYER_STATE_RESOURCE_FOOD_CAP) end

-- Resources minus what is already promised to orders not yet paid for
-- (a peon walking to a build site has not been charged yet).
function T.canAfford(agent, tid)
  local race = agent.raceData
  local c = race.COST[tid]
  if c == nil then return true end
  local further = race.RESEARCH_NEXT and race.RESEARCH_NEXT[tid]
  if further and ((agent.researched[tid] or 0) > 0 or T.queued(agent, tid) > 0) then c = further end
  if race.TRAINER[tid] == race.ALTAR
      and GetPlayerState(agent.p, PLAYER_STATE_RESOURCE_HERO_TOKENS) > 0 then
    return true
  end
  local g = T.gold(agent) - (agent.reservedGold or 0)
  local l = T.lumber(agent) - (agent.reservedLumber or 0)
  return g >= c[1] and l >= c[2]
end

function T.hasFood(agent, tid)
  local c = agent.raceData.COST[tid]
  if c == nil then return true end
  return T.foodUsed(agent) + c[3] <= math.min(T.foodCap(agent), agent.foodLimit or 100)
end

-- Rough fighting value: Lanchester-ish sqrt(hp * dps), heroes boosted for
-- spells. Works for any unit (ours, enemy, creeps) from live stats.
function T.power(u)
  if not W.alive(u) then return 0 end
  if W.isStructure(u) and not BlzGetUnitWeaponBooleanField(u, UNIT_WEAPON_BF_ATTACKS_ENABLED, 0) then
    return 0
  end
  local hp = GetWidgetLife(u)
  local cd = BlzGetUnitAttackCooldown(u, 0)
  local dmg = BlzGetUnitBaseDamage(u, 0) + BlzGetUnitDiceNumber(u, 0) * (BlzGetUnitDiceSides(u, 0) + 1) / 2
  local dps = (cd > 0) and dmg / cd or 0
  local v = math.sqrt(math.max(hp, 1) * math.max(dps, 1))
  if W.isHero(u) then v = v * (1.6 + 0.2 * GetHeroLevel(u)) end  -- spells, items, regen
  return v
end

function T.powerOf(units)
  local s = 0
  for i = 1, #units do s = s + T.power(units[i]) end
  return s
end

-- Enemy memory: buildings we have seen stay remembered until seen dead.
function T.refreshEnemy(agent)
  local seen = {}
  for i = 1, #agent.enemies do
    local us = W.unitsOf(agent.enemies[i])
    for k = 1, #us do
      local u = us[k]
      if W.alive(u) and IsUnitVisible(u, agent.p) and not IsUnitHidden(u) then
        seen[#seen + 1] = u
        if W.isStructure(u) then T.rememberBuilding(agent, u) end
      end
    end
  end
  agent.enemySeen = seen
  agent.enemyBuildings = W.filter(agent.enemyBuildings, function(e)
    -- forget only when we can see the spot and the building is gone
    return W.alive(e.u) or not IsVisibleToPlayer(e.x, e.y, agent.p)
  end)
end

function T.rememberBuilding(agent, u)
  for i = 1, #agent.enemyBuildings do
    if agent.enemyBuildings[i].u == u then return end
  end
  agent.enemyBuildings[#agent.enemyBuildings + 1] = {
    u = u, x = GetUnitX(u), y = GetUnitY(u), tid = GetUnitTypeId(u),
  }
end
