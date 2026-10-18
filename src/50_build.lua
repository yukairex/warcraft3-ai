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
  agent.builders = {}      -- structure handle id -> constructing peon
  agent.blacklist = {}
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
    if W.dist(x, y, j.x, j.y) < half + (W.Orc.SIZE[j.tid] or 96) + 32 then return false end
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

function B.findSite(agent, tid)
  local half = W.Orc.SIZE[tid] or 96
  local c = agent.buildCands
  for i = 1, #c do
    if siteFree(agent, c[i].x, c[i].y, half) then return c[i].x, c[i].y end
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
  local c = W.Orc.COST[tid]
  if c then
    agent.reservedGold = agent.reservedGold + sign * c[1]
    agent.reservedLumber = agent.reservedLumber + sign * c[2]
  end
end

-- Try to start one structure. Returns true if a peon was sent.
function B.start(agent, tid)
  local T, H = W.Tracker, W.Human
  if not T.canAfford(agent, tid) then return false end
  local x, y = B.findSite(agent, tid)
  if x == nil then
    W.log(agent, "no site for " .. GetObjectName(tid))
    return false
  end
  local peon = W.Economy.takeBuilder(agent, x, y)
  if peon == nil then return false end
  if not H.look(agent, x, y, 2) then
    W.Economy.release(agent, peon)
    return false
  end
  if not IssueBuildOrderById(peon, tid, x, y) then
    agent.blacklist[#agent.blacklist + 1] = { x = x, y = y }
    W.Economy.release(agent, peon)
    return false
  end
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
    -- orc peons stay and construct; they keep the "build" role until the
    -- structure finishes so the idle check won't pull them away
    agent.builders[GetHandleId(s)] = j.peon
  end
end

function B.onConstructEnd(agent, s)
  local h = GetHandleId(s)
  local peon = agent.builders[h]
  if peon then
    agent.builders[h] = nil
    if W.alive(peon) then W.Economy.release(agent, peon) end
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
      W.log(agent, "build job dropped: " .. GetObjectName(j.tid))
    else
      keep[#keep + 1] = j
    end
  end
  agent.buildJobs = keep
end

-- Hall tier upgrade (great hall -> stronghold -> fortress).
function B.upgradeHall(agent, tid)
  local T = W.Tracker
  if agent.upgrading or not T.canAfford(agent, tid) then return false end
  local halls = T.halls(agent)
  if #halls == 0 then return false end
  if not W.Human.act(agent, 1) then return false end
  if IssueImmediateOrderById(halls[1], tid) then
    agent.upgrading = true  -- the event confirms it a moment later
    W.log(agent, "upgrade " .. GetObjectName(tid))
    return true
  end
  return false
end

-- Expansion hall: a ring of spots around the mine, nearest to our base first.
function B.findHallSite(agent, m)
  local half = W.Orc.SIZE[W.Orc.HALL]
  local best, bd = nil, 1e12
  for r = 480, 640, 32 do
    for k = 0, 31 do
      local a = k * math.pi / 16
      local x, y = m.x + r * math.cos(a), m.y + r * math.sin(a)
      x, y = math.floor(x / 32 + 0.5) * 32, math.floor(y / 32 + 0.5) * 32
      local d = W.dist(x, y, agent.baseX, agent.baseY) + r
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
  local T, H, O = W.Tracker, W.Human, W.Orc
  if not T.canAfford(agent, O.HALL) then return false end
  local x, y = B.findHallSite(agent, m)
  if x == nil then return false end
  local peon = W.Economy.takeBuilder(agent, x, y)
  if peon == nil then return false end
  if not H.act(agent, 2) or not IssueBuildOrderById(peon, O.HALL, x, y) then
    W.Economy.release(agent, peon)
    return false
  end
  agent.buildJobs[#agent.buildJobs + 1] = { tid = O.HALL, peon = peon, x = x, y = y, t = W.time }
  reserve(agent, O.HALL, 1)
  W.log(agent, "expanding")
  return true
end
