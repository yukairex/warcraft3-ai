-- Economy: peon production, gold/lumber split, builders, battle stations.
local W = WAI
local E = {}
W.Economy = E

local GOLD_PER_MINE = 5
local RESUME_HARVEST = 852017
local HARVEST_AGAIN = 852019
local AUTO_HARVEST_GOLD = 852021
local AUTO_HARVEST_LUMBER = 852022
local MINE_TYPE = FourCC('ngol')

local function watchMiningOrders(agent)
  local harvest, smart = OrderId("harvest"), OrderId("smart")
  local t = CreateTrigger()
  TriggerRegisterPlayerUnitEvent(t, agent.p, EVENT_PLAYER_UNIT_ISSUED_TARGET_ORDER, nil)
  TriggerAddAction(t, function()
    local u = GetTriggerUnit()
    if GetUnitTypeId(u) ~= agent.raceData.WORKER then return end
    local order = GetIssuedOrderId()
    if order ~= harvest and order ~= smart and order ~= RESUME_HARVEST
        and order ~= HARVEST_AGAIN and order ~= AUTO_HARVEST_GOLD then return end
    local target = GetOrderTargetUnit()
    local id = GetHandleId(u)
    if target and GetUnitTypeId(target) == (agent.raceData.MINE or MINE_TYPE) then
      agent.miningTarget[id] = target
      if target ~= agent.peonMine[id] then
        agent.nextIdleCheck = math.min(agent.nextIdleCheck, W.time + 0.25)
      end
    elseif GetOrderTargetDestructable() then
      agent.miningTarget[id] = nil
    end
  end)
end

local function lumberTrees(agent, radius)
  return W.filter(W.World.treesNear(agent.baseX, agent.baseY, radius), function(t)
    return W.dist(GetDestructableX(t.d), GetDestructableY(t.d), agent.mineX, agent.mineY) > 480
  end)
end

function E.init(agent)
  agent.role = {}          -- peon handle id -> "gold" | "lumber" | "build"
  agent.peonMine = {}      -- peon handle id -> mine unit it was sent to
  agent.miningTarget = {}  -- mine seen in an issued harvest order
  agent.lumberTarget = {}  -- tree most recently assigned to this peon
  agent.trees = lumberTrees(agent, 1600)
  agent.nextIdleCheck = 0
  agent.burrowed = false
  agent.workerRallies = {}
  agent.levies = {}
  agent.workerRedirectAt = {}
  watchMiningOrders(agent)
end

local function roleOf(agent, u) return agent.role[GetHandleId(u)] end
local function setRole(agent, u, role, mine, tree)
  local id = GetHandleId(u)
  agent.role[id] = role
  agent.peonMine[id] = mine
  agent.miningTarget[id] = mine
  agent.lumberTarget[id] = tree
end

function E.peons(agent)
  return W.Tracker.list(agent, agent.raceData.WORKER)
end

function E.countRole(agent, r)
  local ps, n = E.peons(agent), 0
  if r == "lumber" and agent.raceData.WOOD_WORKER then ps = W.Tracker.list(agent, agent.raceData.WOOD_WORKER) end
  for i = 1, #ps do if roleOf(agent, ps[i]) == r then n = n + 1 end end
  return n
end

-- Mines we can work: any live mine with one of our completed halls next to it.
local function workMines(agent)
  local out = {}
  local mineType = agent.raceData.MINE
  if mineType then
    for _, u in ipairs(W.Tracker.list(agent, mineType)) do
      out[#out + 1] = { u = u, x = GetUnitX(u), y = GetUnitY(u) }
    end
    return out
  end
  local halls = W.Tracker.halls(agent)
  for i = 1, #W.World.mines do
    local m = W.World.mines[i]
    if W.alive(m.u) and GetResourceAmount(m.u) > 0 then
      for k = 1, #halls do
        if W.dist(m.x, m.y, GetUnitX(halls[k]), GetUnitY(halls[k])) < 900 then
          out[#out + 1] = m
          break
        end
      end
    end
  end
  return out
end
E.workMines = workMines

local function goldAt(agent, m, except)
  local ps, n = E.peons(agent), 0
  for i = 1, #ps do
    local h = GetHandleId(ps[i])
    if ps[i] ~= except and agent.role[h] == "gold" and agent.peonMine[h] == m.u then n = n + 1 end
  end
  return n
end

local function pickTree(agent, k)
  local alive = {}
  for i = 1, #agent.trees do
    local t = agent.trees[i]
    if GetDestructableLife(t.d) > 0 then
      alive[#alive + 1] = t.d
      if #alive >= 8 then break end
    end
  end
  if #alive == 0 then
    agent.trees = lumberTrees(agent, 3000)
    return nil
  end
  return alive[(k % #alive) + 1]
end

local function goldSlots(agent, mines)
  local workers = W.Tracker.count(agent, agent.raceData.WORKER) - E.countRole(agent, "build")
  local lumberMin = agent.raceData.WOOD_WORKER and 0 or math.min(3, math.max(0, workers - 4))
  return math.min(#mines * GOLD_PER_MINE, workers - lumberMin)
end

-- Nearest mine that still has a free slot, keeping existing miners assigned.
local function sendGold(agent, u, mines)
  local alreadyMining = roleOf(agent, u) == "gold"
  local otherMiners = E.countRole(agent, "gold") - (alreadyMining and 1 or 0)
  if otherMiners >= goldSlots(agent, mines) then return false end
  local best, bd = nil, 1e12
  for i = 1, #mines do
    local mine = mines[i]
    if goldAt(agent, mine, u) < GOLD_PER_MINE then
      if mine.u == agent.peonMine[GetHandleId(u)] then best = mine; break end
      local d = W.dist(GetUnitX(u), GetUnitY(u), mine.x, mine.y)
      if d < bd then best, bd = mine, d end
    end
  end
  local order = agent.raceData.MINE and "smart" or "harvest"
  if best and IssueTargetOrder(u, order, best.u) then
    setRole(agent, u, "gold", best.u)
    return true
  end
  return false
end

local function sendLumber(agent, u)
  for attempt = 0, 3 do
    local t = pickTree(agent, E.countRole(agent, "lumber") + attempt)
    if t == nil then return false end
    local order = agent.raceData == W.NightElf and "smart" or "harvest"
    if IssueTargetOrder(u, order, t) then
      setRole(agent, u, "lumber", nil, t)
      return true
    end
  end
  return false
end

function E.isWoodWorker(agent, u)
  return GetUnitTypeId(u) == agent.raceData.WOOD_WORKER and roleOf(agent, u) == "lumber"
end

local function assignGhouls(agent)
  local U = agent.raceData
  if not U.WOOD_WORKER or W.time < (agent.nextGhoulCheck or 0) then return end
  agent.nextGhoulCheck = W.time + 2
  local assigned = E.countRole(agent, "lumber")
  for _, ghoul in ipairs(W.Tracker.list(agent, U.WOOD_WORKER)) do
    local tree = agent.lumberTarget[GetHandleId(ghoul)]
    if E.isWoodWorker(agent, ghoul) then
      if (GetUnitCurrentOrder(ghoul) == 0 or not tree or GetDestructableLife(tree) <= 0)
          and W.Human.act(agent, 1) then sendLumber(agent, ghoul) end
    elseif assigned < U.WOOD_TARGET and W.Human.act(agent, 1) and sendLumber(agent, ghoul) then
      assigned = assigned + 1
      agent.pulled[GetHandleId(ghoul)] = nil
    end
  end
end

-- Idle peons are put back to work. How often the AI notices idle workers is
-- part of the difficulty profile (a classic human leak).
local function assignIdle(agent)
  if W.time < agent.nextIdleCheck then return end
  agent.nextIdleCheck = W.time + agent.prof.idleCheck
  if agent.burrowed then return end
  local ps = E.peons(agent)
  local mines = workMines(agent)
  local human = agent.raceData == W.Alliance
  local workable = {}
  for i = 1, #mines do workable[mines[i].u] = true end
  for i = 1, #ps do
    local u = ps[i]
    local id = GetHandleId(u)
    local r = roleOf(agent, u)
    if r == nil and agent.raceData.MINE and (IsUnitLoaded(u) or IsUnitHidden(u)) then
      for _, mine in ipairs(mines) do
        if W.udist(u, mine.u) <= 350 and goldAt(agent, mine) < GOLD_PER_MINE then
          setRole(agent, u, "gold", mine.u)
          r = "gold"
          break
        end
      end
    end
    if r == "gold" and not workable[agent.peonMine[id]] then
      setRole(agent, u, nil)
      r = nil
    end
    if r ~= "build" and not IsUnitLoaded(u) and not IsUnitHidden(u) then
      local order = GetUnitCurrentOrder(u)
      local mine, tree = agent.miningTarget[id], agent.lumberTarget[id]
      local mining = order == AUTO_HARVEST_GOLD
        or (mine ~= nil and order ~= 0 and order ~= AUTO_HARVEST_LUMBER)
      local wrongMine = mining and (r ~= "gold" or (mine and mine ~= agent.peonMine[id]))
      local lostTree = r == "lumber" and (not tree or GetDestructableLife(tree) <= 0)
      local due = not human or W.time >= (agent.workerRedirectAt[id] or 0)
      if due and (r == nil or order == 0 or wrongMine or lostTree or (r == "gold" and order == AUTO_HARVEST_LUMBER)) then
        if (human and agent.apmTokens < 2) or not W.Human.act(agent, 1) then
          agent.nextIdleCheck = math.min(agent.nextIdleCheck, W.time + 1)
          return
        end
        if human then agent.workerRedirectAt[id] = W.time + 5 end
        local sent = r ~= "lumber" and sendGold(agent, u, mines)
        if not sent then
          if not agent.raceData.WOOD_WORKER and sendLumber(agent, u) then
            if wrongMine and r then W.log(agent, "redirected a peon from gold to lumber") end
          elseif (mining or (r == nil and order ~= 0)) and IssueImmediateOrder(u, "stop") then
            agent.miningTarget[id] = nil
          end
        end
      end
    end
  end
  -- rebalance: a mine with too many (builder came back, mine ran out) or a
  -- new mine with free slots while peons chop wood
  for i = 1, #mines do
    if goldAt(agent, mines[i]) > GOLD_PER_MINE then
      for k = 1, #ps do
        local h = GetHandleId(ps[k])
        if agent.role[h] == "gold" and agent.peonMine[h] == mines[i].u
            and not IsUnitLoaded(ps[k]) and not IsUnitHidden(ps[k]) then
          if W.Human.act(agent, 1) then
            if agent.raceData.WOOD_WORKER then
              IssueImmediateOrder(ps[k], "stop")
              E.release(agent, ps[k])
            else
              sendLumber(agent, ps[k])
            end
          end
          break
        end
      end
    end
  end
  if E.countRole(agent, "gold") < goldSlots(agent, mines) then
    for k = 1, #ps do
      if roleOf(agent, ps[k]) == "lumber" then
        if W.Human.act(agent, 1) then sendGold(agent, ps[k], mines) end
        break
      end
    end
  end
end

local function trainPeons(agent)
  local T, O = W.Tracker, agent.raceData
  -- a due build-order step that we can't afford in gold beats another peon;
  -- when only lumber is short, more peons are how we get it
  if (agent.upgrading and O ~= W.Alliance) or agent.savingGold then return end
  local want = agent.persona.peons + 5 * math.max(0, #workMines(agent) - 1)
  local have = T.count(agent, O.WORKER) + T.queued(agent, O.WORKER) + T.count(agent, O.MILITIA)
  if have >= want then return end
  local halls = T.halls(agent)
  for i = 1, #halls do
    local h = halls[i]
    local maxQ = (agent.prof.apm >= 200 and agent.foodLimit > 80) and 2 or 1
    if h ~= agent.upgradingHall and T.queueLen(agent, h) < maxQ
        and T.canAfford(agent, O.WORKER) and T.hasFood(agent, O.WORKER) then
      if not W.Human.act(agent, 1) then return end
      if IssueImmediateOrderById(h, O.WORKER) then T.pushQueue(agent, h, O.WORKER) end
      return
    end
  end
end

-- Builder choice: nearest lumber peon (cheapest to pull off work), else gold.
function E.findBuilder(agent, x, y)
  local ps = E.peons(agent)
  local best, bd = nil, 1e12
  for pass = 1, 2 do
    local want = (pass == 1) and "lumber" or "gold"
    for i = 1, #ps do
      local u = ps[i]
      if roleOf(agent, u) == want and not IsUnitLoaded(u) and not IsUnitHidden(u) then
        local d = W.dist(x, y, GetUnitX(u), GetUnitY(u))
        if d < bd then best, bd = u, d end
      end
    end
    if best then break end
  end
  if best == nil then
    -- nobody has a role yet (very start): any peon
    for i = 1, #ps do
      if roleOf(agent, ps[i]) ~= "build" and not IsUnitLoaded(ps[i]) and not IsUnitHidden(ps[i]) then
        best = ps[i]
        break
      end
    end
  end
  return best
end

function E.markBuilder(agent, u) setRole(agent, u, "build") end

function E.onTrained(agent)
  agent.nextIdleCheck = math.min(agent.nextIdleCheck, W.time + 0.25)
end

function E.release(agent, u)
  setRole(agent, u, nil)
  E.onTrained(agent)
end

function E.onDeath(agent, u)
  local tid = GetUnitTypeId(u)
  if tid == agent.raceData.WORKER or tid == agent.raceData.MILITIA or tid == agent.raceData.WOOD_WORKER then
    agent.levies[GetHandleId(u)] = nil
    agent.workerRedirectAt[GetHandleId(u)] = nil
    setRole(agent, u, nil)
  end
end

local function helpCreep(agent)
  local H, camp = W.Alliance, agent.camp
  local hall = agent.hall
  local alive = agent.mode == "creep" and camp and not camp.cleared
    and not agent.inCombat and W.alive(hall) and W.dist(camp.x, camp.y, agent.baseX, agent.baseY) <= 2850
  for _, u in ipairs(W.Tracker.list(agent, H.MILITIA)) do
    local levy = agent.levies[GetHandleId(u)]
    if levy then
      if alive and levy.camp == camp then
        if not levy.sent and W.Human.act(agent, 1) then levy.sent = IssuePointOrder(u, "attack", camp.x, camp.y) end
      elseif levy.sent and W.Human.act(agent, 1) then
        if IssuePointOrder(u, "move", agent.baseX, agent.baseY) then levy.sent = false end
      end
    end
  end
  for _, u in ipairs(E.peons(agent)) do
    local id = GetHandleId(u)
    local levy = agent.levies[id]
    if levy and (levy.sent or W.time >= levy.expires) then
      agent.levies[id] = nil
      E.release(agent, u)
    end
  end
  if not alive or agent.persona.expandTier ~= 1 or W.time > 335 or agent.lastMilitiaCamp == camp then return end
  local lumber = E.countRole(agent, "lumber")
  if lumber < 4 then return end
  local sent = 0
  for _, u in ipairs(E.peons(agent)) do
    local id = GetHandleId(u)
    if roleOf(agent, u) == "lumber" and not agent.levies[id] and W.udist(u, hall) < 1050
        and W.Human.act(agent, 1) and IssueTargetOrder(u, "militiaconvert", hall) then
      agent.levies[id] = { camp = camp, expires = W.time + 13 }
      setRole(agent, u, "build")
      sent = sent + 1
      if sent >= math.min(3, lumber - 3) then break end
    end
  end
  if sent > 0 then agent.lastMilitiaCamp = camp end
end

-- Battle stations: peons hide in burrows when the base is raided and
-- nothing can defend it; stand down once it's clear.
function E.battleStations(agent, on)
  if agent.raceData ~= W.Orc then return end
  if on == agent.burrowed then return end
  local burrows = W.Tracker.list(agent, W.Orc.BURROW)
  if #burrows == 0 then return end
  if not W.Human.look(agent, agent.baseX, agent.baseY, 2) then return end
  for i = 1, #burrows do
    IssueImmediateOrder(burrows[i], on and "battlestations" or "standdown")
  end
  agent.burrowed = on
  if not on then agent.nextIdleCheck = W.time + 1 end
  W.log(agent, on and "battle stations!" or "stand down")
end

function E.tick(agent)
  local halls = W.Tracker.halls(agent)
  for i = 1, #halls do
    local hall = halls[i]
    local id = GetHandleId(hall)
    if agent.workerRallies[id] ~= GetUnitTypeId(hall) then
      local x, y = GetUnitX(hall), GetUnitY(hall)
      local mine = W.World.nearestMine(x, y)
      if mine then x, y = W.toward(x, y, mine.x, mine.y, -240) end
      if IssuePointOrder(hall, "setrally", x, y) then
        agent.workerRallies[id] = GetUnitTypeId(hall)
      end
    end
  end
  -- Finished Trees usually entangle the nearby mine automatically. Retry if
  -- the mine was unentangled when the Tree finished or the old mine was lost.
  if agent.raceData == W.NightElf and W.time >= (agent.nextEntangleCheck or 0) then
    agent.nextEntangleCheck = W.time + 8
    local usable = workMines(agent)
    for _, hall in ipairs(halls) do
      local mine, distance = W.World.nearestMine(GetUnitX(hall), GetUnitY(hall))
      if mine and distance < 900 and W.alive(mine.u) and not IsUnitHidden(mine.u)
          and GetResourceAmount(mine.u) > 0 and not agent.upgrading then
        local owned = false
        for _, m in ipairs(usable) do
          if W.dist(m.x, m.y, mine.x, mine.y) < 128 then owned = true; break end
        end
        if not owned and W.Human.act(agent, 1) then IssueTargetOrder(hall, "entangle", mine.u) end
      end
    end
  end
  if agent.raceData == W.Alliance then helpCreep(agent) end
  assignGhouls(agent)
  if W.Human.macroAllowed(agent) then trainPeons(agent) end
  assignIdle(agent)
end
