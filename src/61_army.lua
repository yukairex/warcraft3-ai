-- Army: strategic mode (gather / creep / harass / attack / defend / retreat)
-- and group orders. Fighting itself is in micro.
local W = WAI
local A = {}
W.Army = A

local DECIDE_EVERY = 1.0
local ORDER_REPEAT = 2.5    -- don't re-issue the same group order sooner
local FIGHT_RADIUS = 900
local HOME_RADIUS = 1500
local FORMATION_RADIUS = 925
local ASSEMBLY_RADIUS = 450
local REJOIN_DELAY = 5
local RAID_CLEAR_DELAY = 3
local ACOLYTE = FourCC('uaco')
A.REJOIN_HEALTH = 0.65
local RAID_HOLD = 30     -- seconds the army waits on the home route after a raid

function A.init(agent)
  agent.mode = "gather"
  agent.decideAt = 0
  agent.unitOrders = {}
  agent.combatTargets = {}
  agent.combatHold = {}
  agent.threatSince = nil
  agent.threatClearSince = nil
  agent.retreatUntil = 0
  agent.harassHero = nil
  agent.harassEnd = 0
  agent.nextHarass = 150     -- first harass no earlier than 2:30
  agent.camp = nil
  agent.campRetry = {}
  agent.pulled = {}
  agent.rallyX, agent.rallyY = W.toward(agent.baseX, agent.baseY, agent.enemyX, agent.enemyY, 650)
end

function A.onTrained(agent, u)
  if GetUnitTypeId(u) == W.Orc.SHAMAN then IssueImmediateOrder(u, "bloodluston") end
  if GetUnitTypeId(u) == W.Undead.STATUE then IssueImmediateOrder(u, "replenishlifeon") end
  if agent.raceData == W.Alliance then
    local tid = GetUnitTypeId(u)
    if tid == W.Alliance.PRIEST then IssueImmediateOrder(u, "healon") end
    if tid == W.Alliance.SORCERESS then IssueImmediateOrder(u, "slowon") end
  end
  IssuePointOrder(u, "move", agent.rallyX, agent.rallyY)
end

function A.onDeath(agent, u)
  local id = GetHandleId(u)
  agent.unitOrders[id] = nil
  agent.combatTargets[id], agent.combatHold[id] = nil, nil
  agent.pulled[id] = nil
end

function A.isArmyMember(agent, u)
  return not W.isStructure(u) and GetUnitTypeId(u) ~= agent.raceData.WORKER
    and GetUnitTypeId(u) ~= agent.raceData.MILITIA
    and not W.Economy.isWoodWorker(agent, u)
    and not IsUnitIllusion(u) and not IsUnitType(u, UNIT_TYPE_SUMMONED)
end

-- Army = combat units (no peons, no structures), heroes included except a
-- hero out harassing.
function A.force(agent)
  local out = {}
  for i = 1, #agent.units do
    local u = agent.units[i]
    if not W.isStructure(u) and GetUnitTypeId(u) ~= agent.raceData.WORKER and u ~= agent.harassHero
        and GetUnitTypeId(u) ~= agent.raceData.MILITIA
        and not W.Economy.isWoodWorker(agent, u)
        and (agent.raceData ~= W.Alliance or not IsUnitType(u, UNIT_TYPE_SUMMONED))
        and not IsUnitLoaded(u) then
      out[#out + 1] = u
    end
  end
  return out
end

local function formation(agent, force)
  local hero = nil
  for i = 1, #agent.heroes do
    local h = agent.heroes[i]
    if h ~= agent.harassHero and W.alive(h) and not IsUnitLoaded(h) then
      hero = h
      break
    end
  end
  local x, y = agent.rallyX, agent.rallyY
  if hero then
    x, y = GetUnitX(hero), GetUnitY(hero)
  elseif W.alive(agent.creepLead) and not agent.pulled[GetHandleId(agent.creepLead)] then
    x, y = GetUnitX(agent.creepLead), GetUnitY(agent.creepLead)
  end
  local main, tail = {}, {}
  for i = 1, #force do
    local u = force[i]
    if not agent.pulled[GetHandleId(u)] then
      local group = W.dist(GetUnitX(u), GetUnitY(u), x, y) <= FORMATION_RADIUS and main or tail
      group[#group + 1] = u
    end
  end
  return main, tail, hero, x, y
end

local function foodOf(units)
  local f = 0
  for i = 1, #units do
    if not IsUnitIllusion(units[i]) then f = f + GetUnitFoodUsed(units[i]) end
  end
  return f
end

local function missingAtRally(agent, army, x, y, radius)
  local missing, pulled = 0, 0
  for i = 1, #army do
    local u = army[i]
    local id = GetHandleId(u)
    if A.isArmyMember(agent, u) then
      if agent.pulled[id] then
        pulled, missing = pulled + 1, missing + 1
      elseif W.dist(GetUnitX(u), GetUnitY(u), x, y) > radius then
        missing = missing + 1
      end
    end
  end
  if agent.harassHero and W.alive(agent.harassHero) then missing = missing + 1 end
  return missing, pulled
end

local function stagingRadius(army)
  return W.clamp(ASSEMBLY_RADIUS + (#army - 12) * 14, ASSEMBLY_RADIUS, 650)
end

-- Group order with human cost: box-select + click = 2 actions regardless of
-- size. Identical orders are not repeated within ORDER_REPEAT seconds.
function A.order(agent, units, kind, x, y, includePulled)
  local pending = {}
  local repeatAfter = agent.raceData == W.Alliance and 4 or ORDER_REPEAT
  for i = 1, #units do
    local u = units[i]
    local id = GetHandleId(u)
    local old = agent.unitOrders[id]
    if (includePulled or not agent.pulled[id]) and (not old or old.kind ~= kind
        or W.dist(old.x, old.y, x, y) >= 200 or W.time - old.t >= repeatAfter
        or (GetUnitCurrentOrder(u) == 0 and W.dist(GetUnitX(u), GetUnitY(u), x, y) > 250)) then
      pending[#pending + 1] = u
    end
  end
  local cost = agent.mode == "retreat" and kind == "move" and 1 or 2
  if #pending == 0 or not W.Human.act(agent, cost) then return false end
  local sent = false
  for i = 1, #pending do
    local u = pending[i]
    if IssuePointOrder(u, kind, x, y) then
      local id = GetHandleId(u)
      agent.unitOrders[id] = { kind = kind, x = x, y = y, t = W.time }
      agent.combatTargets[id] = nil
      sent = true
    end
  end
  return sent
end

local function defenceSites(agent)
  local sites = W.Tracker.halls(agent)
  local expansion = agent.expansionSite
  if expansion then
    local race = agent.raceData
    for _, building in ipairs(agent.constructing) do
      local tid = GetUnitTypeId(building)
      if (tid == race.HALL or tid == race.MINE)
          and W.dist(GetUnitX(building), GetUnitY(building), expansion.x, expansion.y) <= 950 then
        sites[#sites + 1] = building
      end
    end
  end
  if agent.raceData == W.Undead then
    for _, mine in ipairs(W.Economy.workMines(agent)) do sites[#sites + 1] = mine.u end
  end
  return sites
end

local function enemyNearBase(agent)
  local out = {}
  local halls = defenceSites(agent)
  for i = 1, #agent.enemySeen do
    local u = agent.enemySeen[i]
    local near = W.dist(GetUnitX(u), GetUnitY(u), agent.baseX, agent.baseY) < HOME_RADIUS
    for _, hall in ipairs(halls) do
      if not near and W.udist(hall, u) < 1100 then near = true; break end
    end
    if near then out[#out + 1] = u end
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

local function threats(units)
  return W.filter(combatOnly(units), function(u)
    local tid = GetUnitTypeId(u)
    return tid ~= W.NightElf.WORKER and tid ~= W.Orc.WORKER and tid ~= W.Alliance.WORKER and tid ~= ACOLYTE
  end)
end

local function battleEnemies(agent, force, x, y)
  return W.filter(agent.enemySeen, function(u)
    if W.dist(GetUnitX(u), GetUnitY(u), x, y) < FIGHT_RADIUS then return true end
    if W.isStructure(u) then return false end
    for _, ally in ipairs(force) do
      if W.udist(ally, u) < 650 then return true end
    end
    return false
  end)
end

local function recoveryRally(agent)
  local rest = W.Hero.recoveryPoint(agent)
  if not W.alive(rest) then return agent.rallyX, agent.rallyY end
  local offset = agent.raceData == W.NightElf and 160 or 225
  return W.toward(GetUnitX(rest), GetUnitY(rest), agent.enemyX, agent.enemyY, offset)
end

local function recoverPulled(agent, force, x, y, hero)
  local fallBack, returning = {}, {}
  local rx, ry = recoveryRally(agent)
  for i = 1, #force do
    local u = force[i]
    local id = GetHandleId(u)
    local pulledAt = agent.pulled[id]
    if pulledAt then
      local ux, uy = GetUnitX(u), GetUnitY(u)
      local d = W.dist(ux, uy, x, y)
      local mx, my = W.toward(ux, uy, x, y, math.min(500, d))
      local safe = #combatOnly(enemiesNear(agent, ux, uy, 650)) == 0
        and #combatOnly(enemiesNear(agent, mx, my, 450)) == 0
      if safe and W.time - pulledAt >= REJOIN_DELAY and W.hpPct(u) >= A.REJOIN_HEALTH then
        if d <= ASSEMBLY_RADIUS and (not hero or W.udist(u, hero) <= FORMATION_RADIUS) then
          agent.pulled[id], agent.unitOrders[id] = nil, nil
          W.log(agent, GetObjectName(GetUnitTypeId(u)) .. " rejoined after healing")
        elseif d > ASSEMBLY_RADIUS then
          returning[#returning + 1] = u
        end
      elseif not safe or W.dist(ux, uy, rx, ry) > (agent.raceData == W.NightElf and 80 or 225) then
        fallBack[#fallBack + 1] = u
      end
    end
  end
  A.order(agent, returning, "move", x, y, true)
  A.order(agent, fallBack, "move", rx, ry, true)
end

local function rejoin(agent, tail, x, y, inFight)
  if #tail == 0 then return end
  local dx, dy = x, y
  if inFight then dx, dy = W.toward(x, y, agent.baseX, agent.baseY, 550) end
  local join, fallBack = {}, {}
  for i = 1, #tail do
    local u = tail[i]
    local ux, uy = GetUnitX(u), GetUnitY(u)
    local mx, my = W.toward(ux, uy, dx, dy, math.min(500, W.dist(ux, uy, dx, dy)))
    local danger = #combatOnly(enemiesNear(agent, ux, uy, 600)) > 0
      or #combatOnly(enemiesNear(agent, mx, my, 450)) > 0
    local group = danger and fallBack or join
    group[#group + 1] = u
  end
  if #fallBack > 0 then A.order(agent, fallBack, "move", agent.baseX, agent.baseY) end
  if #join > 0 then A.order(agent, join, "move", dx, dy) end
end

local function defendTogether(agent, army)
  local x, y = agent.targetX, agent.targetY
  local hall = W.nearest(defenceSites(agent), x, y)
  local hx, hy = agent.baseX, agent.baseY
  if hall then hx, hy = GetUnitX(hall), GetUnitY(hall) end
  local rx, ry = W.toward(x, y, hx, hy, math.min(500, W.dist(x, y, hx, hy)))
  local hero = W.Hero.main(agent)
  recoverPulled(agent, army, rx, ry, nil)
  local nearby, joining = {}, {}
  for _, u in ipairs(army) do
    if not agent.pulled[GetHandleId(u)] then
      local atRally = W.dist(GetUnitX(u), GetUnitY(u), rx, ry) <= 680
      local group = atRally and nearby or joining
      group[#group + 1] = u
    end
  end
  A.order(agent, joining, "move", rx, ry)
  if #nearby == 0 or (hero and W.dist(GetUnitX(hero), GetUnitY(hero), rx, ry) > 750) then return end
  local foes = enemiesNear(agent, x, y, 900)
  if #foes > 0 then W.Micro.fight(agent, nearby, foes, rx, ry) end
end

-- Creep camp choice: strong enough with margin, close, not in the enemy's
-- half early on; bigger camps preferred once we can take them.
local function pickCamp(agent, force, fx, fy, split, cautious)
  local myPow = W.Tracker.powerOf(force)
  local best, bs = nil, 1e12
  for i = 1, #W.World.camps do
    local c = W.World.camps[i]
    W.World.refreshCamp(c)
    if not c.cleared and W.time >= (agent.campRetry[c] or 0) then
      local cp = W.Tracker.powerOf(c.units)
      local dHome = W.dist(c.x, c.y, agent.baseX, agent.baseY)
      local dEnemy = W.dist(c.x, c.y, agent.enemyX, agent.enemyY)
      local safe = dEnemy > 2200 or W.time > 720
      if split or cautious then
        safe = c.level <= 9 and dHome < dEnemy and dHome < (split and 2600 or 3100)
          and #combatOnly(enemiesNear(agent, c.x, c.y, 1300)) == 0
      end
      -- creeps don't focus or chase, so a small edge is enough
      if safe and myPow >= cp * ((split or cautious) and 1.35 or 1.1) then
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
  local expansion = agent.expansionSite
  if expansion then
    local raiders = threats(enemiesNear(agent, expansion.x, expansion.y, 1150))
    if #raiders > 0 then return W.centroid(raiders) end
  end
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
    agent.unitOrders = {}
    agent.combatTargets = {}
    agent.regroupUntil = nil
    if m ~= "creep" then agent.campLoot = nil end
    agent.marchPause, agent.marchOrderLogged = nil, nil
    W.log(agent, "mode -> " .. m .. (why and (" (" .. why .. ")") or ""))
  end
end

local function startWithdrawal(agent, foes)
  local ex, ey = W.centroid(foes)
  local x, y = W.toward(agent.baseX, agent.baseY, ex, ey, -400)
  if IsTerrainPathable(x, y, PATHING_TYPE_WALKABILITY) then x, y = recoveryRally(agent) end
  agent.retreatX, agent.retreatY = x, y
  agent.retreatPortalUntil = nil
  agent.harassHero, agent.harassReturning, agent.creepLead = nil, nil, nil
  agent.harassNoTargetSince, agent.harassFocusUntil = nil, nil
  agent.nextHarass = W.time + 100
end

local function regroupedAtHome(agent, army)
  local x, y = agent.retreatX or agent.baseX, agent.retreatY or agent.baseY
  if W.time < (agent.retreatPortalUntil or 0) then return false end
  for _, u in ipairs(army) do
    if A.isArmyMember(agent, u) then
      if W.dist(GetUnitX(u), GetUnitY(u), x, y) > 850 then return false end
      if #combatOnly(enemiesNear(agent, GetUnitX(u), GetUnitY(u), 600)) > 0 then return false end
    end
  end
  return true
end

local function withdraw(agent, army)
  local x, y = agent.retreatX or agent.baseX, agent.retreatY or agent.baseY
  local hero = W.Hero.main(agent)
  if hero and W.time >= (agent.retreatPortalUntil or 0) and W.alive(agent.hall)
      and W.udist(hero, agent.hall) > 1800 and W.hpPct(hero) < 0.55
      and #combatOnly(enemiesNear(agent, GetUnitX(hero), GetUnitY(hero), 650)) > 0
      and W.Hero.townPortal(agent, hero) then
    agent.retreatPortalUntil = W.time + 5.25
  end
  local portal = hero and W.time < (agent.retreatPortalUntil or 0)
  local walking = W.filter(army, function(u)
    local waiting = portal and W.udist(u, hero) <= 650
    return not waiting and W.dist(GetUnitX(u), GetUnitY(u), x, y) > 240
  end)
  A.order(agent, walking, "move", x, y, true)
  if not portal then W.Micro.escape(agent, x, y) end
end

local function startCamp(agent, camp, reason)
  agent.camp = camp
  agent.campPower = W.Tracker.powerOf(camp.units)
  agent.campProgressAt = W.time
  agent.campLoot = nil
  setMode(agent, "creep", reason)
end

-- Blademaster harass: wind walk into the enemy base, pick off lumber wisps,
-- leave when hurt or when the army shows up.
local WISP = FourCC('ewsp')
local WW = FourCC('AOwk')

local function recallHarass(agent, reason)
  if not agent.harassHero or agent.harassReturning then return end
  agent.harassReturning = true
  W.log(agent, "recalling Blademaster (" .. reason .. ")")
end

local function collectCampLoot(agent, camp)
  local loot = agent.campLoot
  if not loot then
    loot = { retryAt = W.time + 0.5, expiresAt = W.time + 12 }
    agent.campLoot = loot
    W.log(agent, string.format("camp cleared at %.0f, %.0f", camp.x, camp.y))
  end
  if W.time < loot.retryAt then return end

  local returning = W.alive(agent.creepLead) and agent.harassHero or nil
  local item, hero, returnItem, unclaimed = W.Hero.findCampLoot(agent, camp, returning)
  if W.time < loot.expiresAt then
    if item then
      if W.Human.act(agent, 1) and IssueTargetOrder(hero, "smart", item) then
        if loot.item ~= item or loot.hero ~= hero then
          W.log(agent, GetHeroProperName(hero) .. " taking camp item " .. GetItemName(item))
        end
        loot.item, loot.hero = item, hero
        loot.retryAt = W.time + 1.25
      else
        loot.retryAt = W.time + 0.5
      end
      return
    end
    if returnItem then
      if not loot.recalled then
        loot.recalled, loot.expiresAt = true, W.time + 30
        recallHarass(agent, "creep item ready")
      end
      loot.retryAt = W.time + 0.5
      return
    end
  end

  if unclaimed then W.log(agent, "uncollected camp item: " .. GetItemName(unclaimed)) end
  agent.camp, agent.campLoot = nil, nil
  agent.decideAt = 0
end

local function rallySite(x, y)
  for r = 0, 540, 180 do
    for k = 0, (r == 0 and 0 or 7) do
      local px, py = x + r * math.cos(k * math.pi / 4), y + r * math.sin(k * math.pi / 4)
      if not IsTerrainPathable(px, py, PATHING_TYPE_WALKABILITY) then
        local blocked = false
        for _, u in ipairs(W.unitsInRange(px, py, 220)) do
          if W.alive(u) and W.isStructure(u) then blocked = true; break end
        end
        if not blocked then return px, py end
      end
    end
  end
  return x, y
end

local function advanceAttack(agent, army, force, hero, x, y)
  local core = agent.pushMembers
  if core and hero then
    for _, u in ipairs(force) do
      if A.isArmyMember(agent, u) and W.udist(u, hero) <= 550 then core[GetHandleId(u)] = true end
    end
  end
  local moving, joining = {}, {}
  for _, u in ipairs(army) do
    local id = GetHandleId(u)
    if not agent.pulled[id] then
      local withCore = not core or core[id] or not A.isArmyMember(agent, u)
      local group = withCore and moving or joining
      group[#group + 1] = u
    end
  end
  if core and hero then
    local active, behind = 0, 0
    for _, u in ipairs(moving) do
      if core[GetHandleId(u)] then
        active = active + 1
        if W.udist(u, hero) > FORMATION_RADIUS then behind = behind + 1 end
      end
    end
    if behind < math.max(2, math.ceil(active * .35)) then
      agent.marchPause = nil
    elseif not agent.marchPause then
      local px, py = rallySite(x, y)
      agent.marchPause = {x = px, y = py, untilTime = W.time + 6}
      W.log(agent, "holding the front for " .. behind .. " troops")
    end
    local pause = agent.marchPause
    if pause and W.time < pause.untilTime then
      A.order(agent, moving, "move", pause.x, pause.y)
      rejoin(agent, joining, pause.x, pause.y, false)
      return
    end
  end
  local tx, ty = attackTarget(agent, x, y)
  if A.order(agent, moving, "attack", tx, ty) and not agent.marchOrderLogged then
    agent.marchOrderLogged = true
    W.log(agent, string.format("army advancing toward %.0f, %.0f", tx, ty))
  end
  rejoin(agent, joining, x, y, false)
end

local function startAssembly(agent, x, y, reason)
  agent.resumeAttack = agent.mode == "attack"
  agent.assemblyForCare = next(agent.pulled) ~= nil
  if agent.assemblyForCare then x, y = recoveryRally(agent) end
  if not agent.assemblyForCare then x, y = rallySite(x, y) end
  agent.assemblyX, agent.assemblyY = x, y
  agent.assemblyStarted, agent.assemblyProgressAt = W.time, W.time
  local army = A.force(agent)
  agent.assemblyBestMissing = missingAtRally(agent, army, x, y, stagingRadius(army))
  agent.assemblyRestaged = false
  recallHarass(agent, "army assembling")
  setMode(agent, "assemble", reason or "waiting for the full army")
end

local function clearExpansionCamp(agent, force, hero)
  local mine = agent.expandMine
  if not mine or not hero or W.hpPct(hero) < .65 then return false end
  local guard = W.Production.guard(mine)
  if not guard or W.time < (agent.campRetry[guard] or 0)
      or W.Tracker.powerOf(force) < W.Tracker.powerOf(guard.units) * 1.15
      or #threats(enemiesNear(agent, guard.x, guard.y, 1000)) > 0 then return false end
  startCamp(agent, guard, "clearing the expansion")
  return true
end

local function rememberRaid(agent, power, x, y)
  local plan = agent.raidPlan
  if not plan then
    plan = {
      camp = agent.mode == "creep" and agent.camp or nil,
      pushing = agent.mode == "attack" or agent.mode == "assemble",
      power = 0,
    }
    agent.raidPlan = plan
    agent.nextHarass = math.max(agent.nextHarass, W.time + 25)
  end
  plan.power = math.max(plan.power, power)
  plan.x, plan.y, plan.seenAt = x, y, W.time
  plan.healUntil, plan.rallyX, plan.rallyY = nil, nil, nil
end

local function holdRaidRoute(agent, plan)
  if not plan.rallyX then
    local x, y = W.toward(agent.baseX, agent.baseY, plan.x, plan.y, 500)
    plan.rallyX, plan.rallyY = rallySite(x, y)
    plan.holdUntil = W.time + RAID_HOLD
    W.log(agent, "raid over, regrouping by the defended base")
  end
  -- Holding is a short pause, not a new state: once it runs out, drop the
  -- plan so the normal recover/creep/harass/attack logic takes over again.
  if W.time >= (plan.holdUntil or 0) then
    agent.raidPlan = nil
    W.log(agent, "raid over, back to normal play")
    return
  end
  setMode(agent, "gather", "holding the home route")
end

local function resumeAfterRaid(agent, army, force, hero, fx, fy)
  local plan = agent.raidPlan
  if not hero or agent.harassHero then
    holdRaidRoute(agent, plan)
    return
  end

  local heroHurt = W.hpPct(hero) < 0.68
  local injured = heroHurt or next(agent.pulled) ~= nil
  if injured and (not plan.healUntil or W.time < plan.healUntil) then
    if not plan.healUntil then
      plan.healUntil = W.time + 20
      agent.troopRecoveryUntil = plan.healUntil
      agent.nextTroopRecovery = W.time + 35
    end
    setMode(agent, "recover", "raid over, treating the wounded")
    return
  end

  local visible = W.Tracker.powerOf(threats(agent.enemySeen))
  local enemyPower = W.time - plan.seenAt <= 45 and math.max(plan.power, visible) or visible
  local combatArmy = W.filter(army, function(u) return A.isArmyMember(agent, u) end)
  -- After the heal window only the hero's health gates a new push: pulled
  -- troops are brought back by the assembly's own care rally.
  local ready = not heroHurt and foodOf(army) >= agent.persona.attackFood
    and W.Tracker.powerOf(combatArmy) >= enemyPower * 1.35
  if ready and plan.pushing then
    startAssembly(agent, fx, fy, "raid over, resuming the attack")
  else
    local camp = plan.camp
    if camp then W.World.refreshCamp(camp) end
    if camp and not camp.cleared and W.hpPct(hero) >= 0.66 and W.time >= (agent.campRetry[camp] or 0)
        and W.Tracker.powerOf(force) >= W.Tracker.powerOf(camp.units) * 1.2
        and #threats(enemiesNear(agent, camp.x, camp.y, 1000)) == 0 then
      startCamp(agent, camp, "raid over, returning to the interrupted camp")
    elseif ready then
      startAssembly(agent, fx, fy, "raid over, preparing a counterattack")
    elseif not clearExpansionCamp(agent, force, hero) then
      local safer = W.hpPct(hero) >= 0.66 and pickCamp(agent, force, fx, fy, false, true)
      if safer then
        startCamp(agent, safer, "raid over, taking a safer camp")
      else
        holdRaidRoute(agent, plan)
        return
      end
    end
  end
  agent.raidPlan = nil
end

local function recoverAssembly(agent, army, force, lead, missing, pulled)
  if missing < (agent.assemblyBestMissing or math.huge) then
    agent.assemblyBestMissing, agent.assemblyProgressAt = missing, W.time
  end
  if W.time - (agent.assemblyProgressAt or W.time) < 16 then return end
  agent.assemblyProgressAt = W.time
  if pulled > 0 or W.hpPct(lead) <= 0.6 then
    agent.troopRecoveryUntil = W.time + 20
    setMode(agent, "recover", string.format("%d wounded still out of formation", pulled))
    return
  end
  if clearExpansionCamp(agent, force, lead) then return end
  if agent.assemblyRestaged then
    local x, y = GetUnitX(lead), GetUnitY(lead)
    local camp = pickCamp(agent, force, x, y, false, true)
    if camp then
      startCamp(agent, camp, "creeping while reinforcements regroup")
      return
    end
  end
  local x, y = agent.rallyX, agent.rallyY
  if W.dist(x, y, agent.assemblyX, agent.assemblyY) < 480 then
    x, y = W.toward(agent.baseX, agent.baseY, agent.enemyX, agent.enemyY, 1130)
  end
  if agent.assemblyRestaged then
    local farthest, gap = nil, 650
    for _, u in ipairs(army) do
      local d = W.dist(GetUnitX(u), GetUnitY(u), agent.assemblyX, agent.assemblyY)
      if A.isArmyMember(agent, u) and d > gap
          and W.dist(GetUnitX(u), GetUnitY(u), agent.baseX, agent.baseY) < 1600 then
        farthest, gap = u, d
      end
    end
    if farthest then x, y = W.toward(GetUnitX(farthest), GetUnitY(farthest), x, y, 220) end
  end
  agent.assemblyX, agent.assemblyY = rallySite(x, y)
  agent.assemblyRestaged, agent.assemblyBestMissing = true, nil
  W.log(agent, string.format("moving rally point: %d of %d still outside", missing, #army))
end

local function harassTick(agent)
  local h = agent.harassHero
  if not W.alive(h) then
    agent.harassHero, agent.harassReturning, agent.creepLead = nil, nil, nil
    return
  end
  if agent.harassReturning then
    local _, _, _, x, y = formation(agent, A.force(agent))
    if agent.mode == "retreat" then x, y = agent.baseX, agent.baseY end
    if agent.mode == "assemble" then x, y = agent.assemblyX, agent.assemblyY end
    if W.dist(GetUnitX(h), GetUnitY(h), x, y) <= 650 then
      agent.harassHero, agent.harassReturning, agent.creepLead = nil, nil, nil
      agent.harassNoTargetSince = nil
      agent.nextHarass = W.time + 100
      W.log(agent, "harass hero rejoined")
    else
      A.order(agent, { h }, "move", x, y)
    end
    return
  end
  local hx, hy = GetUnitX(h), GetUnitY(h)
  local near = enemiesNear(agent, hx, hy, 900)
  local threat = W.Tracker.powerOf(W.filter(combatOnly(near), function(u) return GetUnitTypeId(u) ~= WISP end))
  local mana = GetUnitState(h, UNIT_STATE_MANA)
  local done = W.time > agent.harassEnd or W.hpPct(h) < 0.45 or threat > W.Tracker.power(h) * 0.8
  if done then
    if W.Micro.canCast(h, WW) and W.hpPct(h) < 0.6 and W.Human.act(agent, 1) then
      IssueImmediateOrder(h, "windwalk")
    end
    recallHarass(agent, "timer, health or enemy army")
    return
  end
  local d = W.dist(hx, hy, agent.enemyX, agent.enemyY)
  if d > 1500 then
    A.order(agent, { h }, "move", agent.enemyX, agent.enemyY)
    return
  end
  if W.time < (agent.harassMicroAt or 0) then return end
  local busyUntil = agent.camBusyUntil
  if not W.Human.look(agent, hx, hy, 1) then
    if agent.camBusyUntil > busyUntil then agent.harassFocusUntil = W.time + 0.5 end
    return
  end
  agent.harassMicroAt = W.time + (agent.creepLead and 1.75 or 0.75)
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
    agent.harassNoTargetSince = nil
    IssueTargetOrder(h, "attack", tgt)
  elseif d > 600 then
    IssuePointOrder(h, "move", agent.enemyX, agent.enemyY)
  else
    agent.harassNoTargetSince = agent.harassNoTargetSince or W.time
    if W.time - agent.harassNoTargetSince >= 7 then recallHarass(agent, "no safe target") end
  end
end

local function maybeStartHarass(agent)
  if not agent.persona.harass or agent.harassHero or agent.raidPlan or W.time < agent.nextHarass then return end
  if agent.mode ~= "gather" and agent.mode ~= "creep" then return end
  local h = W.Hero.main(agent)
  if h == nil or GetUnitTypeId(h) ~= W.Orc.BM then return end
  if GetUnitAbilityLevel(h, WW) == 0 or W.hpPct(h) < 0.8 or W.manaPct(h) < 0.7 then return end
  if W.time > 720 or agent.inCombat or #combatOnly(enemyNearBase(agent)) > 0 then return end
  if agent.camp and agent.mode == "creep" then
    W.World.refreshCamp(agent.camp)
    if agent.camp.cleared then return end
  end

  local grunts = W.filter(A.force(agent), function(u)
    return GetUnitTypeId(u) == W.Orc.GRUNT and not agent.pulled[GetHandleId(u)]
      and W.hpPct(u) >= 0.65 and W.udist(u, h) <= FORMATION_RADIUS
  end)
  if #grunts >= 2 then
    local x, y = W.centroid(grunts)
    local camp = pickCamp(agent, grunts, x, y, true)
    if camp then
      agent.creepLead = grunts[1]
      agent.harassHero = h
      agent.harassEnd = W.time + 65
      startCamp(agent, camp, "split creep")
      W.log(agent, "split: Blademaster harass, " .. #grunts .. " Grunts creep")
      return
    end
  end
  if agent.mode == "creep" or GetHeroLevel(h) < 2 then return end
  agent.harassHero = h
  agent.harassEnd = W.time + 75
  W.log(agent, "BM harass!")
end

function A.decide(agent)
  local army = A.force(agent)
  local force, _, hero, fx, fy = formation(agent, army)

  -- 1) home defence, after the reaction delay
  local raid = enemyNearBase(agent)
  local raidCombat = threats(raid)
  if #raidCombat > 0 then
    agent.threatClearSince = nil
    if agent.threatSince == nil then
      agent.threatSince = W.time + W.Human.reactionDelay(agent)
    end
    if W.time >= agent.threatSince then
      recallHarass(agent, "base under attack")
      local rx, ry = W.centroid(raidCombat)
      local raidPow = W.Tracker.powerOf(raidCombat)
      rememberRaid(agent, raidPow, rx, ry)
      local defenders = W.filter(army, function(u)
        return W.dist(GetUnitX(u), GetUnitY(u), agent.baseX, agent.baseY) < 1800
      end)
      local atMain = W.dist(rx, ry, agent.baseX, agent.baseY) < 1800
      if atMain and W.Tracker.powerOf(defenders) < raidPow * 0.6 and W.Tracker.powerOf(force) < raidPow * 1.2 then
        W.Economy.battleStations(agent, true)
      end
      if #army > 0 and agent.mode ~= "defend" and agent.mode ~= "retreat" then
        setMode(agent, "defend", "base under attack")
        if W.chance(0.3) then W.Chat.react(agent, "defend") end
      end
      agent.targetX, agent.targetY = rx, ry
    end
  else
    agent.threatSince = nil
    if agent.burrowed or agent.raidPlan then
      agent.threatClearSince = agent.threatClearSince or W.time
      if agent.burrowed and W.time - agent.threatClearSince > 4 then W.Economy.battleStations(agent, false) end
    end
    if agent.mode == "defend" and (not agent.raidPlan
        or W.time - agent.threatClearSince >= RAID_CLEAR_DELAY) then
      setMode(agent, "gather", "raid over")
    end
  end

  -- 2) retreat when losing a fight
  local foes = (#force > 0) and threats(battleEnemies(agent, force, fx, fy)) or {}
  agent.inCombat = #foes > 0
  agent.needsMoreSupply = #foes >= 4
    and W.Tracker.powerOf(foes) >= math.max(350, W.Tracker.powerOf(force) * .9)
  if agent.creepLead and (not W.alive(agent.creepLead) or agent.pulled[GetHandleId(agent.creepLead)]
      or #force < 2 or agent.inCombat) then
    recallHarass(agent, "creep group needs support")
  end
  if agent.inCombat and agent.mode ~= "retreat" then
    local mine = W.filter(force, function(u) return W.dist(GetUnitX(u), GetUnitY(u), fx, fy) < FIGHT_RADIUS end)
    local myPow, foePow = W.Tracker.powerOf(mine), W.Tracker.powerOf(foes)
    -- at home there is nowhere to retreat to: hold much longer
    local ratio = agent.persona.retreatRatio
    if W.dist(fx, fy, agent.baseX, agent.baseY) < 1400 then ratio = 0.3 end
    if myPow < foePow * ratio then
      setMode(agent, "retreat", string.format("%.0f vs %.0f", myPow, foePow))
      recallHarass(agent, "army retreating")
      agent.retreatUntil = W.time + 10
      startWithdrawal(agent, foes)
    end
  end
  if agent.mode == "retreat" then
    if W.time < agent.retreatUntil then return end
    if not regroupedAtHome(agent, army) then return end
    setMode(agent, "gather", "regrouped")
  end
  if agent.mode == "defend" then return end

  -- 3) offence / creeping
  if agent.raidPlan then
    if #raidCombat == 0 and #foes == 0 and W.time - agent.threatClearSince >= RAID_CLEAR_DELAY then
      resumeAfterRaid(agent, army, force, hero, fx, fy)
    end
    return
  end
  if agent.mode == "recover" and #foes == 0 and W.time < (agent.troopRecoveryUntil or 0)
      and #W.Hero.woundedTroops(agent) > 0 then return end
  local lead = W.Hero.main(agent)
  local food = foodOf(army)
  if W.alive(agent.harassHero) then food = food + GetUnitFoodUsed(agent.harassHero) end
  if agent.mode == "attack" then
    if food < agent.persona.attackFood * 0.45 or lead == nil then
      setMode(agent, "gather", "army too small")
    end
    return
  end
  if agent.mode == "assemble" then
    local minimum = agent.persona.attackFood * (agent.resumeAttack and 0.45 or 1)
    local missing, pulled = missingAtRally(agent, army, agent.assemblyX, agent.assemblyY, stagingRadius(army))
    if lead == nil or food < minimum then
      setMode(agent, "gather", "army too small")
    elseif #foes == 0 and pulled == 0 and clearExpansionCamp(agent, force, hero) then
      return
    elseif W.hpPct(lead) > 0.6 and missing == 0 then
      agent.pushMembers = {}
      for _, u in ipairs(army) do
        if A.isArmyMember(agent, u) then agent.pushMembers[GetHandleId(u)] = true end
      end
      setMode(agent, "attack", "full army assembled, " .. food .. " food")
    elseif #foes == 0 then
      if next(agent.pulled) or W.hpPct(lead) <= 0.6 then agent.assemblyForCare = true end
      if agent.assemblyForCare then agent.assemblyX, agent.assemblyY = recoveryRally(agent) end
      recoverAssembly(agent, army, force, lead, missing, pulled)
    end
    return
  end
  local split = W.alive(agent.creepLead) and agent.harassHero ~= nil and #force >= 2
  local c = agent.mode == "creep" and agent.camp
  if c then
    W.World.refreshCamp(c)
    if c.cleared then return end -- let the army tick handle the drop
  end
  if c and (hero or split) then
    local power = W.Tracker.powerOf(c.units)
    if power < agent.campPower * 0.9 then
      agent.campPower = power
      agent.campProgressAt = W.time
    end
    local canFinish = (hero and W.hpPct(hero) > 0.4)
      or (split and not agent.inCombat and W.Tracker.powerOf(force) >= power * 1.05)
    if canFinish and W.time - agent.campProgressAt < 35 then return end
    agent.campRetry[c] = W.time + 45
    agent.camp = nil
    W.log(agent, "leaving camp (low health or no progress)")
  end
  if hero and #foes == 0 and not agent.harassHero and W.time >= (agent.nextTroopRecovery or 0)
      and #W.Hero.woundedTroops(agent) > 0 and W.Hero.canTreatTroops(agent) then
    agent.troopRecoveryUntil = W.time + (agent.raceData == W.Alliance and 24 or 50)
    agent.nextTroopRecovery = W.time + 80
    setMode(agent, "recover", "treating wounded troops")
    return
  end
  if agent.raceData == W.Alliance and agent.persona.expandTier == 1
      and agent.expandMine and W.time < 420 and hero and W.hpPct(hero) >= 0.65 then
    local guard = W.Production.guard(agent.expandMine)
    if guard and W.time >= (agent.campRetry[guard] or 0)
        and W.Tracker.powerOf(force) >= W.Tracker.powerOf(guard.units) * 1.1
        and #combatOnly(enemiesNear(agent, guard.x, guard.y, 950)) == 0 then
      startCamp(agent, guard, "clearing the expansion")
      return
    end
  end
  if #foes == 0 and clearExpansionCamp(agent, force, hero) then return end
  if lead and food >= agent.persona.attackFood and W.hpPct(lead) > 0.6 then
    startAssembly(agent, fx, fy)
    return
  end
  local health = hero and W.hpPct(hero) or 0
  if health >= 0.52 or (split and not agent.harassReturning) then
    local c = pickCamp(agent, force, fx, fy, split, hero and health < 0.7)
    if c then
      startCamp(agent, c, "camp lvl " .. c.level)
      return
    end
  end
  if hero and health < 0.7 and not agent.harassHero and #foes == 0 then
    setMode(agent, "recover", "hero health")
    return
  end
  setMode(agent, "gather", hero and "waiting for reinforcements" or nil)
end

function A.tick(agent)
  if W.time >= agent.decideAt then
    agent.decideAt = W.time + DECIDE_EVERY
    maybeStartHarass(agent)
    A.decide(agent)
  end
  if agent.harassHero then harassTick(agent) end

  local army = A.force(agent)
  if #army == 0 then return end
  local human = agent.raceData == W.Alliance
  if agent.mode == "defend" then
    defendTogether(agent, army)
    return
  end
  if agent.mode == "retreat" then
    withdraw(agent, army)
    return
  end
  local force, tail, hero, fx, fy = formation(agent, army)
  local m = agent.mode
  if m == "assemble" then
    recoverPulled(agent, army, agent.assemblyX, agent.assemblyY, hero)
  else
    recoverPulled(agent, army, fx, fy, hero)
  end
  force, tail, hero, fx, fy = formation(agent, army)
  local foes = battleEnemies(agent, force, fx, fy)
  if (m == "creep" or m == "recover") and #threats(foes) == 0 then
    foes = W.filter(foes, function(u) return W.isStructure(u) and W.Tracker.power(u) > 0 end)
  end
  local raidPlan = agent.raidPlan
  if m == "gather" and raidPlan and raidPlan.rallyX and #threats(foes) == 0 then
    local x, y = raidPlan.rallyX, raidPlan.rallyY
    local arriving = W.filter(army, function(u) return W.dist(GetUnitX(u), GetUnitY(u), x, y) > 200 end)
    A.order(agent, arriving, "move", x, y)
    return
  end
  if m == "assemble" and #threats(foes) == 0 then
    local x, y = agent.assemblyX, agent.assemblyY
    local radius = stagingRadius(army)
    local ready = W.filter(army, function(u)
      local id = GetHandleId(u)
      return A.isArmyMember(agent, u) and not agent.pulled[id] and (not agent.unitOrders[id]
        or W.dist(GetUnitX(u), GetUnitY(u), x, y) > radius)
    end)
    rejoin(agent, ready, x, y, false)
    return
  end
  if human and m == "recover" and hero and #foes == 0 then
    local x, y = recoveryRally(agent)
    local returning = W.filter(army, function(u) return W.dist(GetUnitX(u), GetUnitY(u), x, y) > 210 end)
    A.order(agent, returning, "move", x, y)
    W.Hero.recover(agent, hero)
    return
  end
  if m == "recover" and hero and #threats(foes) == 0 and next(agent.pulled) then
    local x, y = recoveryRally(agent)
    local returning = W.filter(army, function(u) return W.dist(GetUnitX(u), GetUnitY(u), x, y) > 175 end)
    A.order(agent, returning, "move", x, y)
    W.Hero.recover(agent, hero)
    return
  end
  if m == "creep" and agent.camp then
    W.World.refreshCamp(agent.camp)
    if agent.camp.cleared and #foes == 0 then
      collectCampLoot(agent, agent.camp)
      local picker = agent.campLoot and agent.campLoot.hero
      rejoin(agent, W.filter(tail, function(u) return u ~= picker end), fx, fy, false)
      return
    end
    if agent.campLoot then
      agent.campLoot.retryAt = W.time + 0.5
      agent.campLoot.expiresAt = math.max(agent.campLoot.expiresAt, W.time + 12)
    end
  end
  if human and m == "creep" and hero and #tail >= math.max(2, #force)
      and (not agent.camp or not agent.camp.cleared) and #foes == 0 then
    if W.time >= (agent.nextCreepRally or 0) then
      agent.nextCreepRally = W.time + 4
      local tx, ty = W.centroid(tail)
      agent.creepRallyX, agent.creepRallyY = W.toward(fx, fy, tx, ty, math.min(625, W.dist(fx, fy, tx, ty)))
    end
    local x, y = agent.creepRallyX, agent.creepRallyY
    local stragglers = W.filter(army, function(u) return W.dist(GetUnitX(u), GetUnitY(u), x, y) > 240 end)
    A.order(agent, stragglers, "move", x, y)
    return
  end
  if m ~= "attack" or #foes > 0 then rejoin(agent, tail, fx, fy, #foes > 0) end
  if #force == 0 then return end
  if #force == 1 and #tail > 0 and #combatOnly(foes) > 0 and agent.mode ~= "defend" then
    local x, y = W.toward(fx, fy, agent.baseX, agent.baseY, 550)
    A.order(agent, force, "move", x, y)
    return
  end
  if agent.mode == "recover" and #foes == 0 then
    local h = hero
    if h == nil then return end
    if W.Hero.recover(agent, h) then return end
    local rest = W.Hero.recoveryPoint(agent)
    local shop = rest and GetUnitTypeId(rest) == agent.raceData.SHOP
    local well = rest and agent.raceData == W.NightElf and GetUnitTypeId(rest) == agent.raceData.SUPPLY
    local range = well and 225 or (shop and W.Hero.SHOP_RANGE or 450)
    if W.alive(rest) and W.udist(h, rest) > range then
      local x, y = W.toward(GetUnitX(rest), GetUnitY(rest), GetUnitX(h), GetUnitY(h), well and 160 or 225)
      A.order(agent, force, "move", x, y)
    end
    return
  end
  if #foes > 0 or (agent.mode == "creep" and agent.camp and W.dist(fx, fy, agent.camp.x, agent.camp.y) < 700) then
    local targets = foes
    if #targets == 0 and agent.camp then targets = W.filter(agent.camp.units, W.alive) end
    if #targets > 0 then
      if W.time >= (agent.harassFocusUntil or 0) then W.Micro.fight(agent, force, targets, fx, fy) end
      return
    end
  end

  if m == "creep" and #tail > 0 and #tail >= #force then
    if agent.regroupUntil == nil then
      agent.regroupUntil = W.time + 6
      W.log(agent, "waiting for " .. #tail .. " stragglers")
    end
    if W.time < agent.regroupUntil then
      A.order(agent, force, "move", fx, fy)
      return
    end
  else
    agent.regroupUntil = nil
  end
  if m == "attack" then
    advanceAttack(agent, army, force, hero, fx, fy)
  elseif m == "creep" and agent.camp then
    A.order(agent, force, "attack", agent.camp.x, agent.camp.y)
  else
    -- gather at the rally point; idle stragglers walk over
    local far = W.filter(force, function(u)
      return W.dist(GetUnitX(u), GetUnitY(u), agent.rallyX, agent.rallyY) > 500
    end)
    if #far > 0 then A.order(agent, far, "attack", agent.rallyX, agent.rallyY) end
  end
end
