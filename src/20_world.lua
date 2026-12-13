-- World knowledge every player has from the map itself: start locations,
-- gold mines, creep camps, neutral shops, trees near base. Scanned once at
-- start; camps are refreshed as creeps die.
local W = WAI
local World = {}
W.World = World

local ID_MINE = FourCC('ngol')
local SHOP_IDS = {
  FourCC('ngme'), -- goblin merchant
  FourCC('ntav'), -- tavern
  FourCC('ngad'), -- goblin laboratory
  FourCC('nmer'), -- mercenary camp
  FourCC('nmrk'), -- marketplace
}

World.mines = {}
World.camps = {}
World.shops = {}
World.scanned = false

local function isShop(tid)
  for i = 1, #SHOP_IDS do if SHOP_IDS[i] == tid then return true end end
  return false
end

local function scanCamps()
  local creeps = W.filter(W.unitsOf(Player(PLAYER_NEUTRAL_AGGRESSIVE)), function(u)
    return W.alive(u) and not W.isStructure(u)
  end)
  local used = {}
  for i = 1, #creeps do
    if not used[i] then
      local camp = { units = { creeps[i] }, cleared = false }
      used[i] = true
      -- Grow the cluster transitively: creeps within 450 of any member.
      local k = 1
      while k <= #camp.units do
        local a = camp.units[k]
        for j = 1, #creeps do
          if not used[j] and W.udist(a, creeps[j]) < 450 then
            used[j] = true
            camp.units[#camp.units + 1] = creeps[j]
          end
        end
        k = k + 1
      end
      World.camps[#World.camps + 1] = camp
    end
  end
  for i = 1, #World.camps do World.refreshCamp(World.camps[i]) end
end

function World.refreshCamp(camp)
  if camp.cleared then return end
  local alive = {}
  local lvl = 0
  for _, u in ipairs(camp.units) do
    if W.alive(u) then
      alive[#alive + 1] = u
      lvl = lvl + GetUnitLevel(u)
    elseif GetUnitTypeId(u) ~= 0 then
      camp.deaths = camp.deaths or {}
      camp.deaths[#camp.deaths + 1] = { x = GetUnitX(u), y = GetUnitY(u) }
    end
  end
  camp.units = alive
  camp.level = lvl
  if #alive == 0 then
    camp.cleared = true
  elseif camp.x == nil then
    camp.x, camp.y = W.centroid(alive)
  end
end

function World.scan()
  if World.scanned then return end
  World.scanned = true
  local passive = W.unitsOf(Player(PLAYER_NEUTRAL_PASSIVE))
  for i = 1, #passive do
    local u = passive[i]
    local tid = GetUnitTypeId(u)
    if tid == ID_MINE then
      World.mines[#World.mines + 1] = { u = u, x = GetUnitX(u), y = GetUnitY(u) }
    elseif isShop(tid) then
      World.shops[#World.shops + 1] = { u = u, x = GetUnitX(u), y = GetUnitY(u), tid = tid }
    end
  end
  scanCamps()
end

function World.startOf(p)
  local idx = GetPlayerStartLocation(p)
  return GetStartLocationX(idx), GetStartLocationY(idx)
end

function World.nearestMine(x, y)
  local best, bd = nil, 1e12
  for i = 1, #World.mines do
    local m = World.mines[i]
    local d = W.dist(x, y, m.x, m.y)
    if d < bd then best, bd = m, d end
  end
  return best, bd
end

function World.nearestShop(x, y, tid)
  local best, bd = nil, 1e12
  for i = 1, #World.shops do
    local s = World.shops[i]
    if (tid == nil or s.tid == tid) and W.alive(s.u) then
      local d = W.dist(x, y, s.x, s.y)
      if d < bd then best, bd = s, d end
    end
  end
  return best, bd
end

-- Trees around a point, nearest first. Used to pick lumber targets.
function World.treesNear(x, y, r)
  local out = {}
  local rect = Rect(x - r, y - r, x + r, y + r)
  EnumDestructablesInRect(rect, nil, function()
    local d = GetEnumDestructable()
    if GetDestructableLife(d) > 0 then
      local dx, dy = GetDestructableX(d), GetDestructableY(d)
      local dd = W.dist(x, y, dx, dy)
      if dd <= r then out[#out + 1] = { d = d, dist = dd } end
    end
  end)
  RemoveRect(rect)
  table.sort(out, function(a, b) return a.dist < b.dist end)
  return out
end
