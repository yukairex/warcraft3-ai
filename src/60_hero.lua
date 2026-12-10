-- Heroes: skill plans, revive, shopping, item use, loot pickup.
local W = WAI
local Hr = {}
W.Hero = Hr

function Hr.init(agent)
  agent.skillIdx = {}     -- hero handle id -> next index into its skill plan
  agent.deadHeroes = {}
  agent.nextShop = 0
end

function Hr.onTrained(agent, h)
  agent.skillIdx[GetHandleId(h)] = 1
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

local function learnSkills(agent, h)
  if GetHeroSkillPoints(h) <= 0 then return end
  local plan = W.Orc.SKILLS[GetUnitTypeId(h)]
  if plan == nil then return end
  local hid = GetHandleId(h)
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
  if W.Tracker.count(agent, W.Orc.ALTAR) == 0 then return false end
  return W.Tracker.queued(agent, GetUnitTypeId(agent.deadHeroes[1])) == 0
end

local function revive(agent)
  local T, O = W.Tracker, W.Orc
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
local function shop(agent, h)
  if W.time < agent.nextShop then return end
  agent.nextShop = W.time + 5
  local T, O = W.Tracker, W.Orc
  local lounges = T.list(agent, O.LOUNGE)
  if #lounges == 0 or Hr.freeSlots(h) == 0 then return end
  local lounge = lounges[1]
  if W.udist(h, lounge) > 700 then return end
  local want = nil
  if Hr.findItem(h, O.ITEM_TP) == nil and T.gold(agent) > 350 then
    want = O.ITEM_TP
  elseif Hr.findItem(h, O.ITEM_HEAL) == nil and T.gold(agent) > 300 then
    want = O.ITEM_HEAL
  end
  if want == nil or not W.Human.act(agent, 2) then return end
  if not IssueNeutralImmediateOrderById(agent.p, lounge, want) then
    IssueImmediateOrderById(lounge, want)
  end
end

-- Hero items: drink when low, used by micro too.
function Hr.drink(agent, h)
  if W.hpPct(h) > 0.4 then return false end
  local it = Hr.findItem(h, W.Orc.ITEM_HEAL) or Hr.findItem(h, W.Orc.ITEM_SALVE)
  if it == nil or not W.Human.act(agent, 1) then return false end
  return UnitUseItem(h, it)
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

-- Pick up creep drops near (x,y) — players always grab the loot.
function Hr.loot(agent, h, x, y)
  if Hr.freeSlots(h) == 0 then return false end
  local found = nil
  local r = Rect(x - 450, y - 450, x + 450, y + 450)
  EnumItemsInRect(r, nil, function()
    local it = GetEnumItem()
    if found == nil and GetWidgetLife(it) > 0 and IsItemVisible(it) and not IsItemOwned(it) then
      found = it
    end
  end)
  RemoveRect(r)
  if found == nil or not W.Human.act(agent, 1) then return false end
  return IssueTargetOrder(h, "smart", found)
end

function Hr.tick(agent)
  local hs = Hr.alive(agent)
  for i = 1, #hs do
    learnSkills(agent, hs[i])
    shop(agent, hs[i])
  end
  revive(agent)
end
