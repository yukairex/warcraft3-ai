-- Building placement and build jobs.
-- A job reserves its cost until the engine reports CONSTRUCT_START; jobs that
-- don't start in time are dropped and their spot is blacklisted.
local W = WAI
local B = {}
W.Build = B

local JOB_TIMEOUT = 45  -- an expansion walk can be long

local function segDist(px, py, ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay
  local len2 = dx * dx + dy * dy
  local t = 0
  if len2 > 0 then t = W.clamp(((px - ax) * dx + (py - ay) * dy) / len2, 0, 1) end
  return W.dist(px, py, ax + t * dx, ay + t * dy)
end

local function buildable(x, y, half)
  local step = 32
  local s = -half + 16
  while s <= half - 16 do
    local t = -half + 16
    while t <= half - 16 do
      if IsTerrainPathable(x + s, y + t, PATHING_TYPE_BUILDABILITY) then return false end
      t = t + step
    end
    s = s + step
  end
  return true
end

local function destructablesIn(x, y, half)
  local n = 0
  local r = Rect(x - half, y - half, x + half, y + half)
  EnumDestructablesInRect(r, nil, function()
    if GetDestructableLife(GetEnumDestructable()) > 0 then n = n + 1 end
  end)
  RemoveRect(r)
  return n
end

-- Candidate grid around the main hall, nearest-first from a point pushed
-- away from the gold mine (so the base grows behind the hall, like players do).
function B.init(agent)
  agent.buildJobs = {}
  agent.expansionBuilds = {}
  agent.builders = {}      -- structure handle id -> constructing peon
  agent.buildHelpers = {}
  agent.blacklist = {}
  agent.buildRetryAt = {}
  agent.reservedGold, agent.reservedLumber = 0, 0
  local hx, hy, mx, my = agent.baseX, agent.baseY, agent.mineX, agent.mineY
  local cx, cy = W.toward(hx, hy, mx, my, -320)
  local cands = {}
  local gx = -1344
  while gx <= 1344 do
    local gy = -1344
    while gy <= 1344 do
      local x, y = hx + gx, hy + gy
      local dh = W.dist(x, y, hx, hy)
      if dh >= 320 and dh <= 1400 then
        cands[#cands + 1] = { x = x, y = y, k = W.dist(x, y, cx, cy) + W.randf(0, 90) }
      end
      gy = gy + 64
    end
    gx = gx + 64
  end
  table.sort(cands, function(a, b) return a.k < b.k end)
  agent.buildCands = cands
end

local function siteFree(agent, x, y, half)
  if W.dist(x, y, agent.mineX, agent.mineY) < 420 + half then return false end
  if segDist(x, y, agent.baseX, agent.baseY, agent.mineX, agent.mineY) < half + 220 then return false end
  for i = 1, #agent.blacklist do
    local b = agent.blacklist[i]
    if W.dist(x, y, b.x, b.y) < 48 then return false end
  end
  for i = 1, #agent.buildJobs do
    local j = agent.buildJobs[i]
    if W.dist(x, y, j.x, j.y) < half + (agent.raceData.SIZE[j.tid] or 96) + 32 then return false end
  end
  if not buildable(x, y, half) then return false end
  -- own units walk out of the way; anything else, or a structure closer
  -- than a walking gap, blocks the site
  local near = W.unitsInRange(x, y, half + 200)
  for i = 1, #near do
    local u = near[i]
    local d = W.dist(x, y, GetUnitX(u), GetUnitY(u))
    if W.isStructure(u) then
      if d < half + 180 then return false end
    elseif d < half + 64 and GetOwningPlayer(u) ~= agent.p then
      return false
    end
  end
  if destructablesIn(x, y, half + 16) > 0 then return false end
  return true
end

function B.findSite(agent, tid, origin)
  local half = agent.raceData.SIZE[tid] or 96
  if origin then
    local hx, hy = GetUnitX(origin), GetUnitY(origin)
    local mine = W.World.nearestMine(hx, hy)
    for r = 320, 512, 64 do
      for k = 0, 11 do
        local a = k * math.pi / 6
        local x, y = hx + r * math.cos(a), hy + r * math.sin(a)
        if (not mine or segDist(x, y, hx, hy, mine.x, mine.y) > half + 180)
            and siteFree(agent, x, y, half) then return x, y end
      end
    end
    return nil, nil
  end
  local c = agent.buildCands
  for i = 1, #c do
    local x, y = c[i].x, c[i].y
    if (agent.raceData ~= W.Undead or tid == W.Undead.HALL or IsPointBlighted(x, y))
        and siteFree(agent, x, y, half) then return x, y end
  end
  return nil, nil
end

function B.jobsFor(agent, tid)
  local n = 0
  for i = 1, #agent.buildJobs do
    if agent.buildJobs[i].tid == tid then n = n + 1 end
  end
  return n
end

-- Completed + under construction + walking-to-site.
function B.have(agent, tid)
  local T = W.Tracker
  return T.count(agent, tid) + T.constructingCount(agent, tid) + B.jobsFor(agent, tid)
end

local function reserve(agent, tid, sign)
  local c = agent.raceData.COST[tid]
  if c then
    agent.reservedGold = agent.reservedGold + sign * c[1]
    agent.reservedLumber = agent.reservedLumber + sign * c[2]
  end
end

-- Try to start one structure. Returns true if a peon was sent.
function B.start(agent, tid, origin)
  local T, H = W.Tracker, W.Human
  local human = agent.raceData == W.Alliance
  if human and W.time < (agent.buildRetryAt[tid] or 0) then return false end
  if not T.canAfford(agent, tid) then return false end
  local x, y = B.findSite(agent, tid, origin)
  if x == nil then
    if human then agent.buildRetryAt[tid] = W.time + 4 end
    W.log(agent, "no site for " .. GetObjectName(tid))
    return false
  end
  local peon = W.Economy.findBuilder(agent, x, y)
  if peon == nil then return false end
  if not H.look(agent, x, y, 2) then
    return false
  end
  if not IssueBuildOrderById(peon, tid, x, y) then
    agent.blacklist[#agent.blacklist + 1] = { x = x, y = y }
    if human then agent.buildRetryAt[tid] = W.time + 1 end
    return false
  end
  W.Economy.markBuilder(agent, peon)
  agent.buildJobs[#agent.buildJobs + 1] = { tid = tid, peon = peon, x = x, y = y, t = W.time }
  reserve(agent, tid, 1)
  W.log(agent, "build " .. GetObjectName(tid))
  return true
end

function B.ensure(agent, tid, n)
  if B.have(agent, tid) >= n then return true end
  B.start(agent, tid)
  return false
end

function B.onConstructStart(agent, s)
  local tid = GetUnitTypeId(s)
  local best, bi = nil, nil
  for i = 1, #agent.buildJobs do
    local j = agent.buildJobs[i]
    if j.tid == tid then
      local d = W.dist(j.x, j.y, GetUnitX(s), GetUnitY(s))
      if best == nil or d < best then best, bi = d, i end
    end
  end
  if bi then
    local j = table.remove(agent.buildJobs, bi)
    reserve(agent, tid, -1)
    if j.expansion then
      agent.expansionBuilds[GetHandleId(s)] = true
      W.log(agent, "expansion construction started")
    end
    -- orc peons stay and construct; they keep the "build" role until the
    -- structure finishes so the idle check won't pull them away
    if agent.raceData.RELEASE_BUILDER then
      W.Economy.release(agent, j.peon)
    elseif not agent.raceData.CONSUMES_BUILDER then
      agent.builders[GetHandleId(s)] = j.peon
    end
  end
end

function B.onConstructEnd(agent, s, finished)
  local h = GetHandleId(s)
  if agent.expansionBuilds[h] then
    agent.expansionBuilds[h] = nil
    W.log(agent, finished and "expansion construction completed" or "expansion lost before completion")
  end
  local peon = agent.builders[h]
  if peon then
    agent.builders[h] = nil
    if W.alive(peon) then W.Economy.release(agent, peon) end
  end
  local helpers = agent.buildHelpers[h]
  if helpers then
    agent.buildHelpers[h] = nil
    for _, u in ipairs(helpers) do
      if W.alive(u) then W.Economy.release(agent, u) end
    end
  end
end

function B.tick(agent)
  local keep = {}
  for i = 1, #agent.buildJobs do
    local j = agent.buildJobs[i]
    if not W.alive(j.peon) or W.time - j.t > JOB_TIMEOUT then
      reserve(agent, j.tid, -1)
      agent.blacklist[#agent.blacklist + 1] = { x = j.x, y = j.y }
      if W.alive(j.peon) then W.Economy.release(agent, j.peon) end
      local reason = W.alive(j.peon) and "timed out before construction" or "builder lost"
      W.log(agent, "build job dropped: " .. GetObjectName(j.tid) .. " (" .. reason .. ")")
    else
      keep[#keep + 1] = j
    end
  end
  agent.buildJobs = keep
  if agent.raceData == W.Alliance and agent.persona.expandTier == 1 then
    for _, s in ipairs(agent.constructing) do
      local id = GetHandleId(s)
      if GetUnitTypeId(s) == W.Alliance.HALL and W.alive(s)
          and W.Tracker.gold(agent) - agent.reservedGold >= 80
          and W.Economy.countRole(agent, "lumber") >= 5 then
        local helpers = agent.buildHelpers[id] or {}
        if #helpers < 2 then
          local u = W.Economy.findBuilder(agent, GetUnitX(s), GetUnitY(s))
          if u and W.Human.act(agent, 1) and IssueTargetOrder(u, "smart", s) then
            W.Economy.markBuilder(agent, u)
            helpers[#helpers + 1] = u
            agent.buildHelpers[id] = helpers
          end
        end
      end
    end
  end
end

-- Hall tier upgrade (great hall -> stronghold -> fortress).
function B.upgradeHall(agent, tid)
  local T = W.Tracker
  if agent.upgrading or not T.canAfford(agent, tid) then return false end
  local race = agent.raceData
  local halls = T.list(agent, tid == race.FORT and race.STRONG or race.HALL)
  if #halls == 0 then return false end
  if not W.Human.act(agent, 1) then return false end
  local hall = race == W.Alliance and W.nearest(halls, agent.baseX, agent.baseY) or halls[1]
  if IssueImmediateOrderById(hall, tid) then
    agent.upgrading, agent.upgradingHall = true, hall
    W.log(agent, "upgrade " .. GetObjectName(tid))
    return true
  end
  return false
end

-- Expansion hall: a ring of spots around the mine, nearest to our base first.
function B.findHallSite(agent, m)
  local half = agent.raceData.SIZE[agent.raceData.HALL]
  local best, bd = nil, 1e12
  local wider = agent.raceData == W.Alliance or agent.raceData == W.Orc
  for r = wider and 640 or 480, wider and 864 or 640, 32 do
    for k = 0, 31 do
      local a = k * math.pi / 16
      local x, y = m.x + r * math.cos(a), m.y + r * math.sin(a)
      x, y = math.floor(x / 32 + 0.5) * 32, math.floor(y / 32 + 0.5) * 32
      local d = W.dist(x, y, agent.baseX, agent.baseY) + r
      if wider then d = d + 2 * math.abs(r - 768) end
      if d < bd and buildable(x, y, half) and destructablesIn(x, y, half + 16) == 0 then
        local ok = true
        local near = W.unitsInRange(x, y, half + 120)
        for i = 1, #near do
          if near[i] ~= m.u and (W.isStructure(near[i]) or GetOwningPlayer(near[i]) ~= agent.p) then ok = false end
        end
        for i = 1, #agent.blacklist do
          if W.dist(x, y, agent.blacklist[i].x, agent.blacklist[i].y) < 48 then ok = false end
        end
        if ok then best, bd = { x = x, y = y }, d end
      end
    end
  end
  if best then return best.x, best.y end
  return nil, nil
end

function B.startHall(agent, m)
  local T, H, O = W.Tracker, W.Human, agent.raceData
  if not T.canAfford(agent, O.HALL) then return false end
  local x, y = B.findHallSite(agent, m)
  if x == nil then return false, "no site" end
  local peon = W.Economy.findBuilder(agent, x, y)
  if peon == nil then return false end
  if not H.act(agent, 2) then return false end
  if not IssueBuildOrderById(peon, O.HALL, x, y) then
    agent.blacklist[#agent.blacklist + 1] = { x = x, y = y }
    return false, "site rejected"
  end
  W.Economy.markBuilder(agent, peon)
  agent.buildJobs[#agent.buildJobs + 1] = { tid = O.HALL, peon = peon, x = x, y = y, t = W.time, expansion = true }
  reserve(agent, O.HALL, 1)
  W.log(agent, "expanding")
  return true
end

function B.hauntMine(agent, m)
  local tid = agent.raceData.MINE
  if not W.Tracker.canAfford(agent, tid) then return false end
  local worker = W.Economy.findBuilder(agent, m.x, m.y)
  if not worker or not W.Human.act(agent, 2) then return false end
  -- Haunting is a build order on the mine; try the mine as target, then its spot.
  if not IssueTargetOrderById(worker, tid, m.u)
      and not IssueBuildOrderById(worker, tid, m.x, m.y) then return false, "no site" end
  W.Economy.markBuilder(agent, worker)
  agent.buildJobs[#agent.buildJobs + 1] = { tid = tid, peon = worker, x = m.x, y = m.y, t = W.time, expansion = true }
  reserve(agent, tid, 1)
  W.log(agent, "haunting expansion mine")
  return true
end
