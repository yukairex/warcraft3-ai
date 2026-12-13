-- Heroes: skill plans, revive, shopping, item use, loot pickup.
local W = WAI
local Hr = {}
W.Hero = Hr
Hr.SHOP_RANGE = 375

function Hr.init(agent)
  agent.skillIdx = {}     -- hero handle id -> next index into its skill plan
  agent.heroSkills = {}
  agent.deadHeroes = {}
  agent.nextShop = 0
  agent.salveUntil = {}
end

function Hr.onTrained(agent, h)
  local hid = GetHandleId(h)
  agent.skillIdx[hid] = 1
  if GetUnitTypeId(h) == W.Orc.BM then
    agent.heroSkills[hid] = W.Orc.BLADE_SKILLS[agent.bladeSkill]
  elseif GetUnitTypeId(h) == agent.firstHero then
    agent.heroSkills[hid] = agent.firstHeroPlan
  end
  W.log(agent, "hero ready: " .. GetHeroProperName(h))
  W.Army.onTrained(agent, h)
end

function Hr.onDeath(agent, h)
  agent.deadHeroes[#agent.deadHeroes + 1] = h
end

function Hr.onRevived(agent, h)
  local keep = {}
  for i = 1, #agent.deadHeroes do
    if agent.deadHeroes[i] ~= h then keep[#keep + 1] = agent.deadHeroes[i] end
  end
  agent.deadHeroes = keep
end

function Hr.alive(agent)
  return W.filter(agent.heroes, W.alive)
end

-- Main hero = first alive hero (the one the army is built around).
function Hr.main(agent)
  for i = 1, #agent.heroes do
    if W.alive(agent.heroes[i]) then return agent.heroes[i] end
  end
  return nil
end

function Hr.findItem(h, itemId)
  for s = 0, UnitInventorySize(h) - 1 do
    local it = UnitItemInSlot(h, s)
    if it ~= nil and GetItemTypeId(it) == itemId then return it end
  end
  return nil
end

function Hr.freeSlots(h)
  local n = 0
  for s = 0, UnitInventorySize(h) - 1 do
    if UnitItemInSlot(h, s) == nil then n = n + 1 end
  end
  return n
end

function Hr.woundedTroops(agent)
  return W.filter(agent.units, function(u)
    return W.Army.isArmyMember(agent, u) and not W.isHero(u) and not IsUnitLoaded(u)
      and not IsUnitType(u, UNIT_TYPE_MECHANICAL) and W.hpPct(u) < W.Army.REJOIN_HEALTH
  end)
end

function Hr.recoveryPoint(agent)
  if agent.raceData == W.NightElf then
    local wells = W.Tracker.list(agent, agent.raceData.SUPPLY)
    for _, well in ipairs(wells) do
      if GetUnitState(well, UNIT_STATE_MANA) >= 20 then return well end
    end
    return wells[1] or W.Tracker.halls(agent)[1]
  end
  return W.Tracker.list(agent, agent.raceData.SHOP)[1] or W.Tracker.halls(agent)[1]
end

function Hr.canTreatTroops(agent)
  if agent.raceData == W.NightElf then
    for _, well in ipairs(W.Tracker.list(agent, agent.raceData.SUPPLY)) do
      if GetUnitState(well, UNIT_STATE_MANA) >= 20 then return true end
    end
    return false
  end
  if agent.raceData == W.Alliance then
    local H, T = W.Alliance, W.Tracker
    for _, u in ipairs(T.list(agent, H.PRIEST)) do
      if GetUnitState(u, UNIT_STATE_MANA) >= 10 then return true end
    end
    for _, h in ipairs(Hr.alive(agent)) do
      if Hr.findItem(h, H.ITEM_REGEN) or GetUnitAbilityLevel(h, FourCC('AHhb')) > 0 then return true end
    end
    return T.count(agent, H.SHOP) > 0 and T.gold(agent) - agent.reservedGold >= 100
  end
  if agent.raceData == W.Undead then
    if W.Tracker.count(agent, W.Undead.STATUE) > 0 then return true end
    for _, h in ipairs(Hr.alive(agent)) do
      if W.Micro.canCast(h, FourCC('AUdc')) then return true end
    end
    return false
  end
  local canBuy = #W.Tracker.list(agent, agent.raceData.SHOP) > 0
    and W.Tracker.gold(agent) - agent.reservedGold >= 100
  for _, h in ipairs(Hr.alive(agent)) do
    if h ~= agent.harassHero and (Hr.findItem(h, W.Orc.ITEM_SALVE)
        or GetUnitAbilityLevel(h, FourCC('AOhw')) > 0
        or (canBuy and Hr.freeSlots(h) > 0)) then
      return true
    end
  end
  return false
end

local function safeToSalve(agent, u)
  local x, y = GetUnitX(u), GetUnitY(u)
  if #W.Army.enemiesNear(agent, x, y, 650) > 0 then return false end
  local camp = agent.camp
  return agent.mode ~= "creep" or not camp or camp.cleared or W.dist(x, y, camp.x, camp.y) > 850
end

local function recharge(agent, target)
  if W.time < (agent.nextWell or 0) or not safeToSalve(agent, target) then return false end
  for _, well in ipairs(W.Tracker.list(agent, agent.raceData.SUPPLY)) do
    if W.udist(well, target) <= 240 and GetUnitState(well, UNIT_STATE_MANA) >= 10
        and W.Human.act(agent, 1) and IssueTargetOrder(well, "recharge", target) then
      agent.nextWell = W.time + 0.75
      W.log(agent, "Moon Well recharged " .. GetObjectName(GetUnitTypeId(target)))
      return true
    end
  end
  return false
end

local function salve(agent, h, target)
  local id = GetHandleId(target)
  if W.time < (agent.salveUntil[id] or 0) or W.udist(h, target) > 400 or not safeToSalve(agent, target) then
    return false
  end
  local item = Hr.findItem(h, W.Orc.ITEM_SALVE)
  if item and W.Human.act(agent, 1) and UnitUseItemTarget(h, item, target) then
    agent.salveUntil[id] = W.time + 45
    W.log(agent, "healing salve on " .. GetObjectName(GetUnitTypeId(target)))
    return true
  end
  return false
end

local function healTroops(agent, h, troops)
  local wound, health = nil, W.Army.REJOIN_HEALTH
  for i = 1, #troops do
    local u = troops[i]
    if W.udist(h, u) <= 400 and W.hpPct(u) < health and W.time >= (agent.salveUntil[GetHandleId(u)] or 0)
        and safeToSalve(agent, u) then
      wound, health = u, W.hpPct(u)
    end
  end
  if not wound then return end
  if W.Micro.canCast(h, FourCC('AOhw')) and W.Human.act(agent, 1)
      and IssueTargetOrder(h, "healingwave", wound) then
    W.log(agent, "healing wave on " .. GetObjectName(GetUnitTypeId(wound)))
    return
  end
  salve(agent, h, wound)
end

local function learnSkills(agent, h)
  if GetHeroSkillPoints(h) <= 0 then return end
  local hid = GetHandleId(h)
  local plan = agent.heroSkills[hid] or agent.raceData.SKILLS[GetUnitTypeId(h)]
  if plan == nil then return end
  local idx = agent.skillIdx[hid] or 1
  -- try the planned skill; if the engine refuses (e.g. ult before 6) take
  -- the first later entry it accepts so a point is never left unspent. The
  -- refused entry stays next in line; entries already maxed just fail.
  for k = idx, #plan do
    local before = GetHeroSkillPoints(h)
    SelectHeroSkill(h, FourCC(plan[k]))
    if GetHeroSkillPoints(h) < before then
      if k == idx then agent.skillIdx[hid] = idx + 1 end
      return
    end
  end
end

-- A dead hero waiting at a working altar: production holds its gold for it.
function Hr.wantsRevive(agent)
  if #agent.deadHeroes == 0 then return false end
  if W.Tracker.count(agent, agent.raceData.ALTAR) == 0 then return false end
  return W.Tracker.queued(agent, GetUnitTypeId(agent.deadHeroes[1])) == 0
end

local function revive(agent)
  local T, O = W.Tracker, agent.raceData
  if #agent.deadHeroes == 0 then return end
  local altars = T.list(agent, O.ALTAR)
  if #altars == 0 then return end
  local h = agent.deadHeroes[1]
  local tid = GetUnitTypeId(h)
  if T.queued(agent, tid) > 0 then return end
  -- revive cost grows with level; approximate so we don't spam orders
  local need = math.min(700, 170 + 60 * GetHeroLevel(h))
  if T.gold(agent) - (agent.reservedGold or 0) < need then return end
  if T.queueLen(agent, altars[1]) > 0 then return end
  if not W.Human.act(agent, 1) then return end
  if IssueImmediateOrderById(altars[1], tid) then
    T.pushQueue(agent, altars[1], tid)
    W.log(agent, "reviving " .. GetHeroProperName(h))
  end
end

-- Buy potions/TP from our own Voodoo Lounge when the hero is home.
local function shop(agent, h, woundedTroops)
  if W.time < agent.nextShop then return end
  if agent.inCombat then return end
  local T, O = W.Tracker, agent.raceData
  local lounges = T.list(agent, O.SHOP)
  if #lounges == 0 or Hr.freeSlots(h) == 0 then return end
  local lounge = lounges[1]
  if W.udist(h, lounge) > Hr.SHOP_RANGE then return end
  local want = nil
  local gold = T.gold(agent) - agent.reservedGold
  if O.ITEM_REGEN and not Hr.findItem(h, O.ITEM_REGEN) and gold >= 100
      and (woundedTroops or W.hpPct(h) < 0.8 or (gold >= 275 and not agent.savingGold)) then
    want = O.ITEM_REGEN
  elseif O.ITEM_SALVE and Hr.findItem(h, O.ITEM_SALVE) == nil
      and (((W.hpPct(h) < 0.8 or woundedTroops) and gold >= 100) or (gold >= 275 and not agent.savingGold)) then
    want = O.ITEM_SALVE
  elseif Hr.findItem(h, O.ITEM_TP) == nil and T.gold(agent) > 350 then
    want = O.ITEM_TP
  elseif Hr.findItem(h, O.ITEM_HEAL) == nil and T.gold(agent) > 300 then
    want = O.ITEM_HEAL
  end
  if want == nil or not W.Human.act(agent, 2) then return end
  agent.nextShop = W.time + 5
  if not IssueNeutralTargetOrder(agent.p, lounge, "smart", h) then
    IssueTargetOrder(lounge, "smart", h)
  end
  if not IssueNeutralImmediateOrderById(agent.p, lounge, want) then
    IssueImmediateOrderById(lounge, want)
  end
end

local function useRegen(agent, h, wounded)
  if W.time < (agent.nextRegen or 0) or not safeToSalve(agent, h) then return false end
  local item = Hr.findItem(h, agent.raceData.ITEM_REGEN)
  if not item then return false end
  local hurt = W.hpPct(h) < 0.72
  for _, u in ipairs(wounded) do
    if W.udist(h, u) <= 400 and safeToSalve(agent, u) then hurt = true; break end
  end
  if not hurt or not W.Human.act(agent, 1) or not UnitUseItem(h, item) then return false end
  agent.nextRegen = W.time + 35
  W.log(agent, "Scroll of Regeneration")
  return true
end

local function humanHealers(agent, wounded, heroes)
  local H = W.Alliance
  wounded = W.filter(wounded, function(u) return W.hpPct(u) < (W.isHero(u) and 0.75 or W.Army.REJOIN_HEALTH) end)
  for _, h in ipairs(heroes) do
    if W.Micro.canCast(h, FourCC('AHhb')) then
      local other = W.filter(wounded, function(u) return u ~= h end)
      local target = W.nearest(other, GetUnitX(h), GetUnitY(h))
      if target and W.udist(h, target) <= 650 and W.Human.act(agent, 1)
          and IssueTargetOrder(h, "holybolt", target) then return end
    end
  end
  for _, priest in ipairs(W.Tracker.list(agent, H.PRIEST)) do
    if W.Micro.canCast(priest, FourCC('Ahea')) then
      local target = W.nearest(wounded, GetUnitX(priest), GetUnitY(priest))
      if target and W.udist(priest, target) <= 350 and W.Human.act(agent, 1)
          and IssueTargetOrder(priest, "heal", target) then return end
    end
  end
end

-- Hero items: drink when low, used by micro too.
function Hr.drink(agent, h)
  if W.hpPct(h) > 0.45 then return false end
  local it = Hr.findItem(h, W.Orc.ITEM_HEAL)
  if it == nil or not W.Human.act(agent, 1) then return false end
  if not UnitUseItem(h, it) then return false end
  W.log(agent, "healing potion")
  return true
end

function Hr.recover(agent, h)
  if agent.raceData == W.NightElf then
    local hp = W.hpPct(h)
    if hp < 0.8 and recharge(agent, h) then return true end
    return Hr.drink(agent, h)
  end
  if agent.raceData == W.Alliance then
    return useRegen(agent, h, Hr.woundedTroops(agent)) or Hr.drink(agent, h)
  end
  if W.hpPct(h) >= 0.8 then return false end
  return salve(agent, h, h) or Hr.drink(agent, h)
end

function Hr.townPortal(agent, h)
  local it = Hr.findItem(h, W.Orc.ITEM_TP)
  if it == nil or not W.Human.act(agent, 2) then return false end
  if UnitUseItemPoint(h, it, agent.baseX, agent.baseY) then
    W.log(agent, "town portal home")
    return true
  end
  return false
end

function Hr.findCampLoot(agent, camp, returningHero)
  local heroes = W.filter(Hr.alive(agent), function(h)
    return (h ~= agent.harassHero or h == returningHero) and not IsUnitLoaded(h)
      and not agent.pulled[GetHandleId(h)] and UnitInventorySize(h) > 0
  end)
  local freeSlots = {}
  for _, h in ipairs(heroes) do freeSlots[h] = Hr.freeSlots(h) end

  local nearest, found, picker, returnItem, unclaimed = 1250
  local seen = {}
  local function scan(x, y, radius)
    local r = Rect(x - radius, y - radius, x + radius, y + radius)
    EnumItemsInRect(r, nil, function()
      local item = GetEnumItem()
      if seen[item] or GetWidgetLife(item) <= 0 or not IsItemVisible(item) or IsItemOwned(item) then return end
      seen[item] = true
      local ix, iy = GetItemX(item), GetItemY(item)
      if not IsVisibleToPlayer(ix, iy, agent.p) then return end
      unclaimed = unclaimed or item
      local powerup = GetItemType(item) == ITEM_TYPE_POWERUP
      for _, h in ipairs(heroes) do
        if freeSlots[h] > 0 or powerup then
          local distance = W.dist(GetUnitX(h), GetUnitY(h), ix, iy)
          if h == returningHero then
            returnItem = returnItem or item
          elseif distance < nearest then
            nearest, found, picker = distance, item, h
          end
        end
      end
    end)
    RemoveRect(r)
  end

  scan(camp.x, camp.y, 550)
  -- Creeps can be pulled out of the camp before dropping their items.
  for _, point in ipairs(camp.deaths or {}) do scan(point.x, point.y, 240) end
  return found, picker, returnItem, unclaimed
end

function Hr.tick(agent)
  local hs = Hr.alive(agent)
  local wounded = Hr.woundedTroops(agent)
  for i = 1, #hs do
    local h = hs[i]
    learnSkills(agent, h)
    if not agent.campLoot or agent.campLoot.hero ~= h then shop(agent, h, #wounded > 0) end
    if not agent.inCombat and agent.mode ~= "creep" and h ~= agent.harassHero
        and #W.Army.enemiesNear(agent, GetUnitX(h), GetUnitY(h), 700) == 0 then
      Hr.recover(agent, h)
      if agent.raceData == W.Orc then healTroops(agent, h, wounded) end
    end
  end
  if agent.raceData == W.NightElf then
    for _, u in ipairs(wounded) do
      if recharge(agent, u) then break end
    end
    local n = agent.raceData
    for _, druid in ipairs(W.Tracker.list(agent, n.CLAW)) do
      if W.Micro.canCast(druid, FourCC('Arej')) then
        local target = W.nearest(wounded, GetUnitX(druid), GetUnitY(druid))
        if target and W.udist(druid, target) < 400 and safeToSalve(agent, target)
            and W.time >= (agent.salveUntil[GetHandleId(target)] or 0) and W.Human.act(agent, 1)
            and IssueTargetOrder(druid, "rejuvination", target) then
          agent.salveUntil[GetHandleId(target)] = W.time + 12
          break
        end
      end
    end
    if (agent.researched[n.CLAW_TRAINING] or 0) >= 2 then
      for _, druid in ipairs(W.Tracker.list(agent, n.CLAW)) do
        if W.Human.act(agent, 1) and IssueImmediateOrder(druid, "bearform") then break end
      end
    end
  end
  if agent.raceData == W.Alliance then
    for _, h in ipairs(hs) do
      if W.hpPct(h) < 0.75 then wounded[#wounded + 1] = h end
    end
    humanHealers(agent, wounded, hs)
  end
  if agent.raceData == W.Undead then
    for _, h in ipairs(hs) do
      if W.Micro.canCast(h, FourCC('AUdc')) then
        local target = W.nearest(wounded, GetUnitX(h), GetUnitY(h))
        if target and W.udist(h, target) < 650 and W.Human.act(agent, 1)
            and IssueTargetOrder(h, "deathcoil", target) then break end
      end
    end
  end
  revive(agent)
end
