-- Economy: peon production, gold/lumber split, builders, battle stations.
local W = WAI
local E = {}
W.Economy = E

local GOLD_PER_MINE = 5

function E.init(agent)
  agent.role = {}          -- peon handle id -> "gold" | "lumber" | "build"
  agent.peonMine = {}      -- peon handle id -> mine unit it was sent to
  agent.trees = W.World.treesNear(agent.baseX, agent.baseY, 1600)
  agent.nextIdleCheck = 0
  agent.burrowed = false
end

local function roleOf(agent, u) return agent.role[GetHandleId(u)] end
local function setRole(agent, u, r) agent.role[GetHandleId(u)] = r end

function E.peons(agent)
  return W.Tracker.list(agent, W.Orc.PEON)
end

function E.countRole(agent, r)
  local ps, n = E.peons(agent), 0
  for i = 1, #ps do if roleOf(agent, ps[i]) == r then n = n + 1 end end
  return n
end

-- Mines we can work: any live mine with one of our completed halls next to it.
local function workMines(agent)
  local out = {}
  local halls = W.Tracker.halls(agent)
  for i = 1, #W.World.mines do
    local m = W.World.mines[i]
    if W.alive(m.u) then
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

local function goldAt(agent, m)
  local ps, n = E.peons(agent), 0
  for i = 1, #ps do
    local h = GetHandleId(ps[i])
    if agent.role[h] == "gold" and agent.peonMine[h] == m.u then n = n + 1 end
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
    agent.trees = W.World.treesNear(agent.baseX, agent.baseY, 2400)
    return nil
  end
  return alive[(k % #alive) + 1]
end

-- Nearest mine that still has a free slot.
local function sendGold(agent, u)
  local ms = workMines(agent)
  local best, bd = nil, 1e12
  for i = 1, #ms do
    if goldAt(agent, ms[i]) < GOLD_PER_MINE then
      local d = W.dist(GetUnitX(u), GetUnitY(u), ms[i].x, ms[i].y)
      if d < bd then best, bd = ms[i], d end
    end
  end
  if best and IssueTargetOrder(u, "harvest", best.u) then
    setRole(agent, u, "gold")
    agent.peonMine[GetHandleId(u)] = best.u
    return true
  end
  return false
end

local function goldSlots(agent)
  return #workMines(agent) * GOLD_PER_MINE
end

local function sendLumber(agent, u)
  for attempt = 0, 3 do
    local t = pickTree(agent, E.countRole(agent, "lumber") + attempt)
    if t == nil then return false end
    if IssueTargetOrder(u, "harvest", t) then
      setRole(agent, u, "lumber")
      return true
    end
  end
  return false
end

-- Idle peons are put back to work. How often the AI notices idle workers is
-- part of the difficulty profile (a classic human leak).
local function assignIdle(agent)
  if W.time < agent.nextIdleCheck then return end
  agent.nextIdleCheck = W.time + agent.prof.idleCheck
  if agent.burrowed then return end
  local ps = E.peons(agent)
  for i = 1, #ps do
    local u = ps[i]
    local r = roleOf(agent, u)
    -- Peons without a role are put to work too, not only idle ones: in the
    -- real game the starting peons mine on their own and trained peons
    -- follow the hall's rally point into the mine, so they are never idle
    -- and would otherwise never be counted or sent to chop wood.
    if r ~= "build" and (r == nil or GetUnitCurrentOrder(u) == 0) and not IsUnitLoaded(u) then
      if not W.Human.look(agent, agent.baseX, agent.baseY, 1) then return end
      if E.countRole(agent, "gold") < goldSlots(agent) and r ~= "lumber" then
        if not sendGold(agent, u) then sendLumber(agent, u) end
      elseif not sendLumber(agent, u) then
        sendGold(agent, u)
      end
    end
  end
  -- rebalance: a mine with too many (builder came back, mine ran out) or a
  -- new mine with free slots while peons chop wood
  local ms = workMines(agent)
  for i = 1, #ms do
    if goldAt(agent, ms[i]) > GOLD_PER_MINE then
      for k = 1, #ps do
        local h = GetHandleId(ps[k])
        if agent.role[h] == "gold" and agent.peonMine[h] == ms[i].u then
          if W.Human.act(agent, 1) then sendLumber(agent, ps[k]) end
          break
        end
      end
    end
  end
  if E.countRole(agent, "gold") < goldSlots(agent) then
    for k = 1, #ps do
      if roleOf(agent, ps[k]) == "lumber" then
        if W.Human.act(agent, 1) then sendGold(agent, ps[k]) end
        break
      end
    end
  end
end

local function trainPeons(agent)
  local T, O = W.Tracker, W.Orc
  -- a due build-order step that we can't afford in gold beats another peon;
  -- when only lumber is short, more peons are how we get it
  if agent.upgrading or agent.savingGold then return end
  local want = agent.persona.peons + 6 * (#workMines(agent) - 1)
  local have = T.count(agent, O.PEON) + T.queued(agent, O.PEON)
  if have >= want then return end
  local halls = T.halls(agent)
  for i = 1, #halls do
    local h = halls[i]
    local maxQ = (agent.prof.apm >= 200) and 2 or 1
    if T.queueLen(agent, h) < maxQ and T.canAfford(agent, O.PEON) and T.hasFood(agent, O.PEON) then
      if not W.Human.act(agent, 1) then return end
      if IssueImmediateOrderById(h, O.PEON) then T.pushQueue(agent, h, O.PEON) end
      return
    end
  end
end

-- Builder choice: nearest lumber peon (cheapest to pull off work), else gold.
function E.takeBuilder(agent, x, y)
  local ps = E.peons(agent)
  local best, bd = nil, 1e12
  for pass = 1, 2 do
    local want = (pass == 1) and "lumber" or "gold"
    for i = 1, #ps do
      local u = ps[i]
      if roleOf(agent, u) == want and not IsUnitLoaded(u) then
        local d = W.dist(x, y, GetUnitX(u), GetUnitY(u))
        if d < bd then best, bd = u, d end
      end
    end
    if best then break end
  end
  if best == nil then
    -- nobody has a role yet (very start): any peon
    for i = 1, #ps do
      if roleOf(agent, ps[i]) ~= "build" then best = ps[i]; break end
    end
  end
  if best then setRole(agent, best, "build") end
  return best
end

function E.release(agent, u)
  setRole(agent, u, nil)
end

-- Battle stations: peons hide in burrows when the base is raided and
-- nothing can defend it; stand down once it's clear.
function E.battleStations(agent, on)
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
  if W.Human.macroAllowed(agent) then trainPeons(agent) end
  assignIdle(agent)
end
