-- Macro: build-order executor, supply, unit production, follow-up tech.
local W = WAI
local P = {}
W.Production = P

local STEP_STALL = 100   -- skip a build-order step stuck this long (seconds)

function P.init(agent)
  agent.step = 1
  agent.stepSince = 0
  agent.blocked = {}     -- tid -> time until which training it is not tried
  agent.saving = false
end

local function blocked(agent, tid) return (agent.blocked[tid] or 0) > W.time end
local function block(agent, tid, secs) agent.blocked[tid] = W.time + secs end

local function trainAt(agent, tid)
  local T, O = W.Tracker, W.Orc
  local btype = O.TRAINER[tid]
  if btype == nil or blocked(agent, tid) then return false end
  if not T.canAfford(agent, tid) or not T.hasFood(agent, tid) then return false end
  local bs = T.list(agent, btype)
  local maxQ = (agent.prof.apm >= 200) and 2 or 1
  for i = 1, #bs do
    local b = bs[i]
    if T.queueLen(agent, b) < maxQ then
      if not W.Human.act(agent, 1) then return false end
      if IssueImmediateOrderById(b, tid) then
        T.pushQueue(agent, b, tid)
        return true
      end
      block(agent, tid, 30)   -- missing requirement / wrong data: back off
      return false
    end
  end
  return false
end

local function heroCount(agent) return #agent.heroes + W.Tracker.queued(agent, W.Orc.BM)
  + W.Tracker.queued(agent, W.Orc.FS) + W.Tracker.queued(agent, W.Orc.SH) + W.Tracker.queued(agent, W.Orc.TC)
end

-- Returns true when the step is satisfied.
local function runStep(agent, s)
  local T, B, O = W.Tracker, W.Build, W.Orc
  if s.build then
    if O.NEEDS_T2[s.build] and T.tier(agent) < 2 then return false end
    return B.ensure(agent, s.build, s.n or 1)
  elseif s.hero then
    if heroCount(agent) >= (s.n or 1) then return true end
    if (s.n or 1) >= 2 and T.tier(agent) < 2 then return false end
    if T.count(agent, O.ALTAR) == 0 then return false end
    trainAt(agent, s.hero)
    return heroCount(agent) >= (s.n or 1)
  elseif s.upgrade then
    if agent.upgrading or T.count(agent, s.upgrade) > 0 then return true end
    return B.upgradeHall(agent, s.upgrade)
  elseif s.research then
    if (agent.researched[s.research] or 0) > 0 or T.queued(agent, s.research) > 0 then return true end
    local btype = O.TRAINER[s.research]
    if btype == nil or T.count(agent, btype) == 0 then return false end
    return trainAt(agent, s.research)
  end
  return true
end

local function stepCost(s)
  return W.Orc.COST[s.build or s.hero or s.upgrade or s.research]
end

local function buildOrder(agent)
  local steps = agent.persona.steps
  agent.saving = false
  agent.savingGold = false
  for _ = 1, 2 do
    local s = steps[agent.step]
    if s == nil then return end
    if W.Tracker.foodUsed(agent) < (s.food or 0) then return end
    if runStep(agent, s) then
      agent.step = agent.step + 1
      agent.stepSince = W.time
    else
      -- waiting for money is normal: hold units/peons to afford the step
      -- and don't count it as stalled. Only a step that is affordable yet
      -- keeps failing (no build site, missing requirement) gets skipped.
      local c = stepCost(s)
      agent.saving = c ~= nil and not W.Tracker.canAfford(agent, s.build or s.hero or s.upgrade or s.research)
      agent.savingGold = agent.saving and W.Tracker.gold(agent) < c[1]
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
  local T, O, B = W.Tracker, W.Orc, W.Build
  local cap = T.foodCap(agent)
  if cap >= 100 then return end
  if T.constructingCount(agent, O.BURROW) + B.jobsFor(agent, O.BURROW) > 0 then return end
  local producers = T.count(agent, O.BARRACKS) + T.count(agent, O.BEAST) + T.count(agent, O.LODGE) + 1
  local margin = agent.prof.supplyMargin + 2 * producers
  if cap - T.foodUsed(agent) <= margin then B.start(agent, O.BURROW) end
end

-- Pick the composition entry furthest below its share and train it.
local function produce(agent)
  -- a due build step or a dead hero gets the gold before more units
  if agent.saving or W.Hero.wantsRevive(agent) then return end
  local T, O = W.Tracker, W.Orc
  local comp = agent.persona.comp
  local order = {}
  for i = 1, #comp do
    local tid, w = comp[i][1], comp[i][2]
    -- only units we can make right now take part in the ratio
    if T.count(agent, O.TRAINER[tid]) > 0 and not blocked(agent, tid) then
      local have = T.count(agent, tid) + T.queued(agent, tid)
      order[#order + 1] = { tid = tid, k = have / w }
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
    if not T.canAfford(agent, tid) then return end
    if trainAt(agent, tid) then return end
  end
end

-- Expansion target: nearest free mine that is on our side of the map.
function P.expansionMine(agent)
  local best, bd = nil, 1e12
  for i = 1, #W.World.mines do
    local m = W.World.mines[i]
    if W.alive(m.u) and m.u ~= agent.mine then
      local dMe = W.dist(m.x, m.y, agent.baseX, agent.baseY)
      local dEn = W.dist(m.x, m.y, agent.enemyX, agent.enemyY)
      local taken = false
      for k = 1, #agent.enemyBuildings do
        local e = agent.enemyBuildings[k]
        if W.dist(m.x, m.y, e.x, e.y) < 1000 then taken = true end
      end
      for k = 1, #agent.units do
        local u = agent.units[k]
        if W.isStructure(u) and W.dist(m.x, m.y, GetUnitX(u), GetUnitY(u)) < 900 then taken = true end
      end
      if not taken and dMe < dEn and dMe < bd then best, bd = m, dMe end
    end
  end
  return best
end

-- Creep camp guarding a mine, if any is still alive.
function P.guard(m)
  for i = 1, #W.World.camps do
    local c = W.World.camps[i]
    if not c.cleared and W.dist(c.x, c.y, m.x, m.y) < 1000 then return c end
  end
  return nil
end

local function expand(agent)
  local T, B, O = W.Tracker, W.Build, W.Orc
  if B.jobsFor(agent, O.HALL) > 0 or T.constructingCount(agent, O.HALL) > 0 then return end
  if #W.Economy.workMines(agent) >= 2 then return end
  if T.tier(agent) < 2 or W.time < 540 then return end
  if T.lumber(agent) < 400 and W.time < 900 then return end
  local m = P.expansionMine(agent)
  agent.expandMine = m
  if m == nil or P.guard(m) then return end   -- army clears the camp first
  B.startHall(agent, m)
end

-- After the scripted opening: expand, extra production when floating.
local function followUp(agent)
  local T, B, O = W.Tracker, W.Build, W.Orc
  -- never play without a hero, whatever happened to the build order
  if heroCount(agent) == 0 and T.count(agent, O.ALTAR) > 0 then
    local first = nil
    for i = 1, #agent.persona.steps do
      if agent.persona.steps[i].hero then first = agent.persona.steps[i].hero; break end
    end
    if first then trainAt(agent, first) end
  end
  if agent.step <= #agent.persona.steps then return end
  expand(agent)
  if T.gold(agent) > 700 and B.have(agent, O.BARRACKS) < 2 then B.start(agent, O.BARRACKS) end
  if T.tier(agent) >= 2 and T.gold(agent) > 900 and B.have(agent, O.BEAST) < 2 then
    B.start(agent, O.BEAST)
  end
end

function P.tick(agent)
  if not W.Human.macroAllowed(agent) then return end
  buildOrder(agent)
  supply(agent)
  produce(agent)
  followUp(agent)
end
