-- Fake Warcraft III engine for smoke-testing the AI off-game.
-- Crude on purpose: peons mine at fixed rates, units walk in straight lines,
-- fights are dps-vs-hp. The goal is to execute every AI code path against
-- plausible state and watch the build order / mode timeline, not to model
-- the game faithfully.
local E = { time = 0, units = {}, trees = {}, timers = {}, triggers = {}, chat = {}, nextId = 1 }
SIM = E

bj_MAX_PLAYERS = 24
PLAYER_NEUTRAL_AGGRESSIVE = 24
PLAYER_NEUTRAL_PASSIVE = 27

-- Preload file writing (the AI's log file): written under SIM_OUT like the
-- game writes to CustomMapData.
local preloadBuf = {}
function PreloadGenClear() preloadBuf = {} end
function PreloadGenStart() end
function Preload(s) preloadBuf[#preloadBuf + 1] = s end
function PreloadGenEnd(name)
  local dir = os.getenv("SIM_OUT") or "/tmp"
  local f = assert(io.open(dir .. "/" .. name, "w"))
  f:write("function PreloadFiles takes nothing returns nothing\n\n\tcall PreloadStart()\n")
  for _, l in ipairs(preloadBuf) do f:write('\tcall Preload( "' .. l .. '" )\n') end
  f:write("\tcall PreloadEnd( 0.0 )\n\nendfunction\n")
  f:close()
end

function FourCC(s) return string.unpack(">I4", s) end
function GetRandomInt(a, b) return math.random(a, b) end
function GetRandomReal(a, b) return a + (b - a) * math.random() end
local function cc(i) return string.pack(">I4", i) end

-- ---------------------------------------------------------------- data
local S = {}  -- unit stats by fourcc string
local function def(code, t) t.code = code; S[code] = t end
-- orc
def('opeo', { hp = 250, dmg = 7, cd = 1.0, range = 90, speed = 270, food = 1, time = 15 })
def('ogru', { hp = 700, dmg = 19, cd = 1.6, range = 90, speed = 270, food = 3, time = 30 })
def('ohun', { hp = 350, dmg = 24, cd = 2.3, range = 450, speed = 270, food = 2, time = 20, ranged = true })
def('orai', { hp = 610, dmg = 26, cd = 1.85, range = 90, speed = 350, food = 3, time = 28 })
def('okod', { hp = 1000, dmg = 17, cd = 1.44, range = 500, speed = 220, food = 4, time = 30, ranged = true })
def('oshm', { hp = 335, dmg = 9, cd = 2.0, range = 600, speed = 270, food = 2, time = 30, ranged = true, mana = 200 })
def('Obla', { hp = 650, dmg = 26, cd = 1.77, range = 90, speed = 320, food = 5, time = 55, hero = true, mana = 255 })
def('Ofar', { hp = 600, dmg = 24, cd = 2.0, range = 600, speed = 320, food = 5, time = 55, hero = true, mana = 300, ranged = true })
def('Oshd', { hp = 550, dmg = 22, cd = 2.0, range = 600, speed = 320, food = 5, time = 55, hero = true, mana = 300, ranged = true })
def('Otch', { hp = 800, dmg = 26, cd = 2.2, range = 90, speed = 270, food = 5, time = 55, hero = true, mana = 250 })
def('ogre', { hp = 1500, struct = true, cap = 10, time = 150 })
def('ostr', { hp = 2000, struct = true, cap = 10, time = 140 })
def('otrb', { hp = 600, struct = true, cap = 10, time = 50 })
def('oalt', { hp = 900, struct = true, time = 60 })
def('obar', { hp = 1200, struct = true, time = 60 })
def('ofor', { hp = 1000, struct = true, time = 70 })
def('ovln', { hp = 500, struct = true, time = 30 })
def('obea', { hp = 1100, struct = true, time = 60 })
def('osld', { hp = 800, struct = true, time = 60 })
-- night elf
def('etol', { hp = 1300, struct = true, cap = 10, time = 120 })
def('etoa', { hp = 1700, struct = true, cap = 10, time = 140 })
def('etoe', { hp = 2000, struct = true, cap = 10, time = 140 })
def('eate', { hp = 900, struct = true, time = 60 })
def('eaom', { hp = 1000, struct = true, time = 60 })
def('edob', { hp = 1100, struct = true, time = 60 })
def('eden', { hp = 500, struct = true, time = 45 })
def('eaoe', { hp = 900, struct = true, time = 70 })
def('eaow', { hp = 900, struct = true, time = 60 })
def('egol', { hp = 2000, struct = true })
def('etrp', { hp = 600, struct = true, dmg = 49, cd = 2.0, range = 700 })
def('emow', { hp = 600, struct = true, cap = 10, time = 50, mana = 300 })
def('ewsp', { hp = 120, dmg = 0, cd = 1, range = 90, speed = 270, food = 1, time = 14 })
def('earc', { hp = 310, dmg = 17, cd = 1.5, range = 500, speed = 270, food = 2, ranged = true, time = 20 })
def('esen', { hp = 600, dmg = 18, cd = 1.8, range = 225, speed = 350, food = 3, ranged = true, time = 30 })
def('ebal', { hp = 300, dmg = 47, cd = 3.5, range = 1150, speed = 220, food = 3, ranged = true, time = 45 })
def('edry', { hp = 435, dmg = 17, cd = 2, range = 500, speed = 350, food = 3, ranged = true, time = 30 })
def('edoc', { hp = 430, dmg = 24, cd = 1.6, range = 90, speed = 270, food = 4, mana = 200, time = 30 })
def('edcm', { hp = 960, dmg = 35, cd = 1.5, range = 90, speed = 270, food = 4, mana = 200 })
def('edot', { hp = 330, dmg = 12, cd = 1.6, range = 600, speed = 270, food = 2, mana = 200, ranged = true, time = 22 })
def('Edem', { hp = 650, dmg = 25, cd = 1.6, range = 90, speed = 320, food = 5, hero = true, mana = 240, time = 55 })
def('Emoo', { hp = 550, dmg = 24, cd = 1.8, range = 600, speed = 320, food = 5, hero = true, mana = 235, ranged = true, time = 55 })
def('Ekee', { hp = 500, dmg = 21, cd = 1.8, range = 600, speed = 320, food = 5, hero = true, mana = 300, ranged = true, time = 55 })
def('Ewar', { hp = 550, dmg = 24, cd = 1.8, range = 90, speed = 320, food = 5, hero = true, mana = 240, time = 55 })
-- human
def('htow', { hp = 1500, struct = true, cap = 12, time = 180 })
def('hkee', { hp = 2000, struct = true, cap = 12, time = 140 })
def('hcas', { hp = 2500, struct = true, cap = 12, time = 140 })
def('halt', { hp = 900, struct = true, time = 60 })
def('hhou', { hp = 500, struct = true, cap = 6, time = 35 })
def('hbar', { hp = 1200, struct = true, time = 60 })
def('hbla', { hp = 1200, struct = true, time = 70 })
def('hvlt', { hp = 500, struct = true, time = 60 })
def('hars', { hp = 1050, struct = true, time = 70 })
def('hgra', { hp = 1200, struct = true, time = 75 })
def('hlum', { hp = 900, struct = true, time = 60 })
def('hwtw', { hp = 300, struct = true, time = 20 })
def('hgtw', { hp = 500, struct = true, time = 40, dmg = 25, cd = .9, range = 700 })
def('hpea', { hp = 230, dmg = 6, cd = 1.5, range = 90, speed = 270, food = 1, time = 15 })
def('hmil', { hp = 230, dmg = 13, cd = 1.2, range = 90, speed = 270, food = 1 })
def('hfoo', { hp = 420, dmg = 13, cd = 1.35, range = 90, speed = 270, food = 2, time = 20 })
def('hrif', { hp = 535, dmg = 21, cd = 1.5, range = 400, speed = 270, food = 3, time = 26, ranged = true })
def('hmpr', { hp = 290, dmg = 8, cd = 2, range = 600, speed = 270, food = 2, time = 28, mana = 200, ranged = true })
def('hsor', { hp = 325, dmg = 11, cd = 1.8, range = 600, speed = 270, food = 2, time = 30, mana = 200, ranged = true })
def('hspt', { hp = 600, dmg = 13, cd = 1.9, range = 250, speed = 300, food = 3, time = 28, mana = 250, ranged = true })
def('hdhw', { hp = 575, dmg = 19, cd = 1.75, range = 300, speed = 350, food = 3, time = 28, ranged = true })
def('hgyr', { hp = 825, dmg = 50, cd = 2.2, range = 450, speed = 320, food = 4, time = 45, ranged = true })
def('Hamg', { hp = 550, dmg = 24, cd = 1.8, range = 600, speed = 320, food = 5, time = 55, hero = true, mana = 300, ranged = true })
def('Hmkg', { hp = 700, dmg = 28, cd = 1.7, range = 90, speed = 320, food = 5, time = 55, hero = true, mana = 225 })
def('Hblm', { hp = 550, dmg = 23, cd = 1.8, range = 600, speed = 320, food = 5, time = 55, hero = true, mana = 300, ranged = true })
def('Hpal', { hp = 650, dmg = 25, cd = 1.8, range = 90, speed = 320, food = 5, time = 55, hero = true, mana = 255 })
-- undead
def('uaco', { hp = 220, dmg = 9, cd = 2.5, range = 90, speed = 220, food = 1, time = 15 })
def('ugho', { hp = 340, dmg = 13, cd = 1.3, range = 90, speed = 270, food = 2, time = 18 })
def('ucry', { hp = 550, dmg = 28, cd = 2, range = 550, speed = 270, food = 3, time = 30, ranged = true })
def('uobs', { hp = 500, dmg = 8, cd = 2.1, range = 575, speed = 270, food = 3, time = 45, mana = 600, ranged = true })
def('Udea', { hp = 675, dmg = 25, cd = 1.7, range = 90, speed = 320, food = 5, time = 55, hero = true, mana = 260 })
def('Ulic', { hp = 475, dmg = 23, cd = 1.8, range = 600, speed = 320, food = 5, time = 55, hero = true, mana = 300, ranged = true })
def('unpl', { hp = 1500, struct = true, cap = 10, time = 90 })
def('unp1', { hp = 1750, struct = true, cap = 10, time = 140 })
def('unp2', { hp = 2000, struct = true, cap = 10, time = 140 })
def('ugol', { hp = 950, struct = true, time = 100 })
def('uaod', { hp = 900, struct = true, time = 60 })
def('uzig', { hp = 550, struct = true, cap = 10, time = 50 })
def('usep', { hp = 1300, struct = true, time = 60 })
def('utom', { hp = 475, struct = true, time = 60 })
def('ugrv', { hp = 900, struct = true, time = 70 })
def('uslh', { hp = 1200, struct = true, time = 60 })
-- neutral
def('ngol', { hp = 2000, struct = true })
def('nmrr', { hp = 200, dmg = 9, cd = 1.5, range = 90, speed = 270, level = 1 })
def('ngnb', { hp = 330, dmg = 12, cd = 1.5, range = 90, speed = 270, level = 2 })
def('nogr', { hp = 600, dmg = 20, cd = 1.8, range = 90, speed = 270, level = 3 })
def('nfsh', { hp = 700, dmg = 22, cd = 1.8, range = 90, speed = 270, level = 5 })

local TRAINS = {
  ogre = { 'opeo' }, ostr = { 'opeo' }, obar = { 'ogru', 'ohun' }, obea = { 'orai', 'okod' }, osld = { 'oshm' },
  oalt = { 'Obla', 'Ofar', 'Oshd', 'Otch' },
  etol = { 'ewsp' }, etoa = { 'ewsp' }, etoe = { 'ewsp' },
  eaom = { 'earc', 'esen', 'ebal' }, eaoe = { 'edoc', 'edry' }, eaow = { 'edot' },
  eate = { 'Edem', 'Emoo', 'Ekee', 'Ewar' },
  htow = { 'hpea' }, hkee = { 'hpea' }, hcas = { 'hpea' },
  halt = { 'Hamg', 'Hmkg', 'Hblm', 'Hpal' },
  hbar = { 'hfoo', 'hrif' }, hars = { 'hmpr', 'hsor', 'hspt' }, hgra = { 'hdhw', 'hgyr' },
  unpl = { 'uaco' }, unp1 = { 'uaco' }, unp2 = { 'uaco' },
  usep = { 'ugho', 'ucry' }, uaod = { 'Udea', 'Ulic' }, uslh = { 'uobs' },
}
local ULTS = { AOww = true, AOeq = true, AOvd = true, AOre = true, AEme = true, AEsf = true,
  AEtq = true, AEsv = true, AHmt = true, AHav = true, AHpx = true, AHre = true }

-- ---------------------------------------------------------------- players
local players = {}
function Player(i)
  local p = players[i]
  if p == nil then p = { __handle = "player", id = i, gold = 0, lumber = 0 }; players[i] = p end
  return p
end
E.human, E.ai = Player(0), Player(1)
E.ai.gold, E.ai.lumber = 500, 150
E.ai.heroTokens = 1
E.human.gold, E.human.lumber = 500, 150
E.START = { [0] = { -5184, 4480 }, [1] = { 4672, 4480 } }

function GetPlayerId(p) return p.id end
function GetPlayerName(p) return p == E.ai and "OrcAI" or ("Player " .. (p.id + 1)) end
function GetPlayerController(p)
  if p == E.human then return MAP_CONTROL_USER end
  if p == E.ai then return MAP_CONTROL_COMPUTER end
  return MAP_CONTROL_NONE
end
function GetPlayerSlotState(p)
  if p == E.human or p == E.ai then return PLAYER_SLOT_STATE_PLAYING end
  return PLAYER_SLOT_STATE_EMPTY
end
function GetPlayerRace(p) return p == E.ai and (E.aiRace or RACE_ORC) or (E.opponentRace or RACE_NIGHTELF) end
function GetAIDifficulty(p) return E.difficulty or AI_DIFFICULTY_NORMAL end
function IsPlayerEnemy(a, b) return a ~= b end
function GetPlayerStartLocation(p) return p.id end
function GetStartLocationX(i) return E.START[i][1] end
function GetStartLocationY(i) return E.START[i][2] end

local function foodUsed(p)
  local f = 0
  for _, u in ipairs(E.units) do
    if u.owner == p and u.hp > 0 and not u.building then f = f + (u.s.food or 0) end
    if u.owner == p and u.queue and u.queue[1] and S[u.queue[1].code] then
      f = f + (S[u.queue[1].code].food or 0)
    end
  end
  return f
end
local function foodCap(p)
  local c = 0
  for _, u in ipairs(E.units) do
    if u.owner == p and u.hp > 0 and not u.building then c = c + (u.s.cap or 0) end
  end
  return math.min(c, 100)
end
function GetPlayerState(p, st)
  if st == PLAYER_STATE_RESOURCE_HERO_TOKENS then return p.heroTokens or 0 end
  if st == PLAYER_STATE_RESOURCE_GOLD then return math.floor(p.gold) end
  if st == PLAYER_STATE_RESOURCE_LUMBER then return math.floor(p.lumber) end
  if st == PLAYER_STATE_RESOURCE_FOOD_USED then return foodUsed(p) end
  if st == PLAYER_STATE_RESOURCE_FOOD_CAP then return foodCap(p) end
  return 0
end

-- ---------------------------------------------------------------- units
local function cost(code)
  local tid = FourCC(code)
  local c = WAI and (WAI.Orc.COST[tid] or (WAI.NightElf and WAI.NightElf.COST[tid])
    or (WAI.Alliance and WAI.Alliance.COST[tid]) or (WAI.Undead and WAI.Undead.COST[tid]))
  return c and c[1] or 0, c and c[2] or 0
end

function E.addUnit(p, code, x, y, opts)
  local s = assert(S[code], "no stats for " .. code)
  local u = {
    __handle = "unit", id = E.nextId, code = code, tid = FourCC(code), s = s, owner = p,
    x = x, y = y, hp = s.hp, maxhp = s.hp, mana = s.mana or 0, maxmana = s.mana or 0,
    order = 0, abil = {}, cds = {}, level = s.hero and 1 or (s.level or 1), xp = 0,
    skillPoints = s.hero and 1 or 0, items = {}, homeX = x, homeY = y,
  }
  E.nextId = E.nextId + 1
  if opts then for k, v in pairs(opts) do u[k] = v end end
  if code == 'hmpr' then u.abil[FourCC('Ahea')] = 1 end
  E.units[#E.units + 1] = u
  return u
end

local function alive(u) return u and u.hp > 0 and not u.removed end
local function dist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
local function dxy(x1, y1, x2, y2) return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) end

function GetUnitTypeId(u) if u == nil or u.removed then return 0 end return u.tid end
function GetWidgetLife(w) return w and (w.hp or w.life or 0) or 0 end
function GetResourceAmount(u)
  return (u.code == 'ngol' or u.code == 'egol' or u.code == 'ugol') and (u.goldRemaining or 10000) or 0
end
function GetUnitX(u) return u.x end
function GetUnitY(u) return u.y end
function GetWidgetX(u) return u.x end
function GetOwningPlayer(u) return u.owner end
function GetUnitState(u, st)
  if st == UNIT_STATE_LIFE then return u.hp end
  if st == UNIT_STATE_MAX_LIFE then return u.maxhp end
  if st == UNIT_STATE_MANA then return u.mana end
  if st == UNIT_STATE_MAX_MANA then return u.maxmana end
  return 0
end
function IsUnitType(u, t)
  if t == UNIT_TYPE_HERO then return u.s.hero == true end
  if t == UNIT_TYPE_STRUCTURE then return u.s.struct == true end
  if t == UNIT_TYPE_UNDEAD then return u.code:match('^[uU]') ~= nil end
  if t == UNIT_TYPE_RANGED_ATTACKER then return u.s.ranged == true end
  return false
end
function IsUnitEnemy(u, p) return u.owner ~= p and u.owner ~= Player(PLAYER_NEUTRAL_PASSIVE) end
function IsUnitAlly(u, p) return u.owner == p end
function IsUnitOwnedByPlayer(u, p) return u.owner == p end
local function sees(p, x, y)
  for _, v in ipairs(E.units) do
    if v.owner == p and alive(v) and dxy(v.x, v.y, x, y) < 1200 then return true end
  end
  return false
end
function IsUnitVisible(u, p) return u.owner == p or sees(p, u.x, u.y) end
function IsVisibleToPlayer(x, y, p) return sees(p, x, y) end
function IsUnitHidden(u) return false end
function IsUnitLoaded(u) return u.loaded == true end
function IsUnitIllusion(u) return false end
function GetUnitLevel(u) return u.level end
function GetHeroLevel(u) return u.level end
function GetHeroProperName(u) return u.code end
function GetHeroSkillPoints(u) return u.skillPoints end
function GetUnitFoodUsed(u) return u.s.food or 0 end
function GetHandleId(h) return h.id end
function BlzGetUnitWeaponBooleanField(u) return (u.s.dmg or 0) > 0 end
function BlzGetUnitWeaponRealField(u) return u.s.range or 90 end
function BlzGetUnitAttackCooldown(u) return u.s.cd or 0 end
function BlzGetUnitBaseDamage(u) return u.s.dmg or 0 end
function BlzGetUnitDiceNumber(u) return 1 end
function BlzGetUnitDiceSides(u) return 1 end
function BlzGetUnitArmor(u) return 1 end
function GetObjectName(id) return cc(id) end
function GetUnitAbilityLevel(u, a)
  if cc(a) == 'Aens' and u.code == 'orai' and E.ensnare then return 1 end
  return u.abil[a] or 0
end
function BlzGetUnitAbilityCooldownRemaining(u, a) return math.max(0, (u.cds[a] or 0) - E.time) end
function BlzGetUnitAbilityManaCost(u, a, l) return 50 end
function SelectHeroSkill(u, a)
  local code = cc(a)
  local lvl = u.abil[a] or 0
  if u.skillPoints <= 0 then return end
  if ULTS[code] then
    if u.level < 6 or lvl >= 1 then return end
  elseif lvl >= 3 or u.level < lvl * 2 + 1 then
    return
  end
  u.abil[a] = lvl + 1
  u.skillPoints = u.skillPoints - 1
end
function UnitInventorySize(u) return u.s.hero and 6 or 0 end
function UnitItemInSlot(u, s) return u.items[s + 1] end
function GetItemTypeId(it) return it.tid end
function UnitUseItem(u, it)
  for i = 1, 6 do
    if u.items[i] == it then
      u.items[i] = nil
      if it.tid == FourCC('sreg') then
        for _, v in ipairs(E.units) do
          if v.owner == u.owner and alive(v) and not v.s.struct and dist(v, u) <= 600 then
            v.hp = math.min(v.maxhp, v.hp + 225)
          end
        end
        E.casts.regen = (E.casts.regen or 0) + 1
      else
        u.hp = math.min(u.maxhp, u.hp + 400)
      end
      return true
    end
  end
  return false
end
function UnitUseItemTarget(u, it, target)
  for i = 1, 6 do
    if u.items[i] == it then
      u.items[i] = nil
      target.hp = math.min(target.maxhp, target.hp + 400)
      return true
    end
  end
  return false
end
function UnitUseItemPoint(u, it, x, y)
  for i = 1, 6 do
    if u.items[i] == it then
      u.items[i] = nil
      for _, v in ipairs(E.units) do
        if v.owner == u.owner and alive(v) and not v.s.struct and dist(v, u) < 900 then
          v.x, v.y, v.order, v.target = x, y, 0, nil
        end
      end
      E.log("TP home")
      return true
    end
  end
  return false
end
function EnumItemsInRect() end

-- groups
function CreateGroup() return { __handle = "group", list = {} } end
function GroupClear(g) g.list = {} end
function BlzGroupGetSize(g) return #g.list end
function BlzGroupUnitAt(g, i) return g.list[i + 1] end
function GroupEnumUnitsOfPlayer(g, p)
  g.list = {}
  for _, u in ipairs(E.units) do if u.owner == p and not u.removed then g.list[#g.list + 1] = u end end
end
function GroupEnumUnitsInRange(g, x, y, r)
  g.list = {}
  for _, u in ipairs(E.units) do
    if not u.removed and dxy(u.x, u.y, x, y) <= r then g.list[#g.list + 1] = u end
  end
end

-- destructables / terrain
function E.addTree(x, y)
  E.trees[#E.trees + 1] = { __handle = "destructable", id = E.nextId, x = x, y = y, life = 50, wood = 300 }
  E.nextId = E.nextId + 1
end
function Rect(a, b, c, d) return { minx = a, miny = b, maxx = c, maxy = d } end
function RemoveRect() end
local enumD
function EnumDestructablesInRect(r, f, fn)
  for _, t in ipairs(E.trees) do
    if t.x >= r.minx and t.x <= r.maxx and t.y >= r.miny and t.y <= r.maxy then
      enumD = t; fn()
    end
  end
  enumD = nil
end
function GetEnumDestructable() return enumD end
function GetDestructableLife(d) return d.life end
function GetDestructableX(d) return d.x end
function GetDestructableY(d) return d.y end
function IsTerrainPathable(x, y, t) return math.abs(x) > 6200 or math.abs(y) > 6200 end
function IsPointBlighted(x, y)
  for _, u in ipairs(E.units) do
    if alive(u) and (u.code:match('^unp') or u.code == 'ugol' or u.code == 'uzig')
        and dxy(u.x, u.y, x, y) < 1300 then return true end
  end
  return false
end

-- ---------------------------------------------------------------- triggers
local CTX = {}
function CreateTrigger() return { __handle = "trigger", actions = {} } end
function TriggerRegisterPlayerUnitEvent(t, p, ev) E.triggers[#E.triggers + 1] = { t = t, p = p, ev = ev } end
function TriggerRegisterPlayerChatEvent(t, p, s) E.chat[#E.chat + 1] = { t = t, p = p } end
function TriggerAddAction(t, fn) t.actions[#t.actions + 1] = fn end
local function fire(ev, p, ctx)
  for _, r in ipairs(E.triggers) do
    if r.ev == ev and r.p == p then
      CTX = ctx
      for _, fn in ipairs(r.t.actions) do fn() end
    end
  end
  CTX = {}
end
function E.say(p, msg)
  for _, r in ipairs(E.chat) do
    if r.p == p then CTX = { player = p, chat = msg }; for _, fn in ipairs(r.t.actions) do fn() end end
  end
  CTX = {}
end
function GetTriggerUnit() return CTX.unit end
function GetConstructingStructure() return CTX.unit end
function GetCancelledStructure() return CTX.unit end
function GetTrainedUnit() return CTX.trained end
function GetTrainedUnitType() return CTX.ttype end
function GetResearched() return CTX.tech end
function GetResearchingUnit() return CTX.unit end
function GetDyingUnit() return CTX.unit end
function GetRevivingUnit() return CTX.unit end
function GetTriggerPlayer() return CTX.player end
function GetEventPlayerChatString() return CTX.chat end

function CreateTimer() return { __handle = "timer" } end
function TimerStart(t, dt, periodic, fn) E.timers[#E.timers + 1] = { dt = dt, next = E.time + dt, fn = fn, periodic = periodic } end

function DisplayTimedTextToPlayer(p, x, y, d, s)
  if p ~= E.human then return end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  E.log(s)
end
function E.log(s) print(string.format("[%2d:%02d] %s", math.floor(E.time / 60), math.floor(E.time % 60), s)) end
function PickMeleeAI() end
function ShareEverythingWithTeamAI() end
function RecycleGuardPosition() end

-- ---------------------------------------------------------------- orders
local ORDER_IDS, nextOrder = {}, 851000
function OrderId(s)
  if ORDER_IDS[s] == nil then ORDER_IDS[s] = nextOrder; nextOrder = nextOrder + 1 end
  return ORDER_IDS[s]
end
function GetUnitCurrentOrder(u) return u.order end
E.orders = 0

local function setOrder(u, name, extra)
  E.orders = E.orders + 1
  u.order = OrderId(name)
  u.oname = name
  u.target, u.tx, u.ty = nil, nil, nil
  if extra then for k, v in pairs(extra) do u[k] = v end end
  return true
end

local SPELLS = { windwalk = 'AOwk', mirrorimage = 'AOmi', whirlwind = 'AOww', spiritwolf = 'AOsf',
  chainlightning = 'AOcl', healingwave = 'AOhw', hex = 'AOhx', ward = 'AOsw', voodoo = 'AOvd',
  shockwave = 'AOsh', stomp = 'AOws', ensnare = 'Aens', manaburn = 'AEmb', metamorphosis = 'AEme',
  flamingarrows = 'AHfa', forceofnature = 'AEfn', entanglingroots = 'AEer', fanofknives = 'AEfk', shadowstrike = 'AEsh',
  waterelemental = 'AHwe', blizzard = 'AHbz', thunderbolt = 'AHtb', thunderclap = 'AHtc',
  avatar = 'AHav', drain = 'AHdr', banish = 'AHbn', holybolt = 'AHhb', divineshield = 'AHds', heal = 'Ahea',
  deathcoil = 'AUdc', frostnova = 'AUfn' }
E.casts = {}
local function cast(u, name)
  local a = SPELLS[name]
  if a == nil then return false end
  local id = FourCC(a)
  if GetUnitAbilityLevel(u, id) == 0 or BlzGetUnitAbilityCooldownRemaining(u, id) > 0 or u.mana < 50 then return false end
  u.mana = u.mana - 50
  u.cds[id] = E.time + 12
  E.casts[name] = (E.casts[name] or 0) + 1
  return true
end

function IssuePointOrder(u, name, x, y)
  if cast(u, name) then return true end
  if name == "setrally" and u.s.struct then
    u.rallyX, u.rallyY = x, y
    return true
  end
  if u.s.struct then return false end
  return setOrder(u, name, { tx = x, ty = y })
end
function IssueTargetOrder(u, name, w)
  if cast(u, name) then
    if name == "healingwave" then w.hp = math.min(w.maxhp, w.hp + 130) end
    if name == "holybolt" then w.hp = math.min(w.maxhp, w.hp + 200) end
    if name == "heal" then w.hp = math.min(w.maxhp, w.hp + 25) end
    if name == "deathcoil" and w.owner == u.owner then w.hp = math.min(w.maxhp, w.hp + 200) end
    return true
  end
  if name == "militiaconvert" and u.code == 'hpea' and w.code:match('^h[tkc]') then
    u.code, u.tid, u.s, u.militiaEnds = 'hmil', FourCC('hmil'), S.hmil, E.time + 45
    return setOrder(u, "stop")
  end
  if name == "smart" and u.code == 'hpea' and w.code == 'htow' and w.building then
    return setOrder(u, "assist", { target = w })
  end
  if name == "recharge" and u.code == 'emow' then
    if u.mana < 10 or dist(u, w) > 240 then return false end
    local used = math.min(u.mana, (w.maxhp - w.hp) / 2)
    u.mana, w.hp = u.mana - used, w.hp + used * 2
    E.casts.recharge = (E.casts.recharge or 0) + 1
    return used > 0
  end
  if name == "entangle" and u.code:match('^eto') and w.code == 'ngol' then
    if w.entangled and alive(w.entangled) then return false end
    w.entangled = E.addUnit(u.owner, 'egol', w.x, w.y)
    return true
  end
  if name == "harvest" or (name == "smart" and (u.code == 'ewsp' or u.code == 'uaco')) then
    if u.code ~= 'opeo' and u.code ~= 'ewsp' and u.code ~= 'hpea' and u.code ~= 'uaco' and u.code ~= 'ugho' then
      return false
    end
    return setOrder(u, "harvest", { harvest = (w.__handle == "destructable") and "lumber" or "gold", target = w })
  end
  if name == "smart" then return setOrder(u, "smart", { tx = w.x, ty = w.y }) end
  return setOrder(u, name, { target = w })
end
function IssueTargetOrderById(u, tid, target)
  if u.code ~= 'uaco' or cc(tid) ~= 'ugol' or not alive(target) or target.code ~= 'ngol' then return false end
  return setOrder(u, "build", { tx = target.x, ty = target.y, buildCode = 'ugol' })
end
function IssueImmediateOrder(u, name)
  if cast(u, name) then return true end
  if name == "bearform" and u.code == 'edoc' then
    local health = u.hp / u.maxhp
    u.code, u.tid, u.s = 'edcm', FourCC('edcm'), S.edcm
    u.hp, u.maxhp = health * S.edcm.hp, S.edcm.hp
    return true
  elseif name == "stop" then
    u.order, u.oname, u.target = 0, nil, nil
    return true
  elseif name == "battlestations" then
    for _, v in ipairs(E.units) do
      if v.owner == u.owner and v.code == 'opeo' and dist(u, v) < 900 then v.loaded = true; v.order = 0 end
    end
    return true
  elseif name == "standdown" then
    for _, v in ipairs(E.units) do if v.owner == u.owner and v.loaded then v.loaded = false end end
    return true
  end
  return name == "bloodluston" or name == "healon" or name == "slowon" or name == "replenishlifeon"
    or name == "flamingarrowson"
end

local function canPay(p, code)
  local g, l = cost(code)
  if p.gold < g or p.lumber < l then return false end
  p.gold, p.lumber = p.gold - g, p.lumber - l
  return true
end

function IssueBuildOrderById(u, tid, x, y)
  local code = cc(tid)
  if (u.code ~= 'opeo' and u.code ~= 'ewsp' and u.code ~= 'hpea' and u.code ~= 'uaco') or not S[code] then return false end
  if u.code == 'uaco' and code ~= 'unpl' and not IsPointBlighted(x, y) then return false end
  return setOrder(u, "build", { tx = x, ty = y, buildCode = code })
end

function IssueImmediateOrderById(b, tid)
  local code = cc(tid)
  b.queue = b.queue or {}
  if #b.queue >= 7 then return false end
  if b.building then return false end
  if (code == 'ostr' and b.code == 'ogre') or (code == 'etoa' and b.code == 'etol')
      or (code == 'etoe' and b.code == 'etoa') or (code == 'hkee' and b.code == 'htow')
      or (code == 'hcas' and b.code == 'hkee') or (code == 'hgtw' and b.code == 'hwtw')
      or (code == 'unp1' and b.code == 'unpl') or (code == 'unp2' and b.code == 'unp1') then
    if #b.queue > 0 and code:sub(1, 1) == 'h' then return false end
    if not canPay(b.owner, code) then return false end
    b.queue[#b.queue + 1] = { code = code, left = S[code].time, upgrade = true }
    fire(EVENT_PLAYER_UNIT_UPGRADE_START, b.owner, { unit = b })
    return true
  end
  if (code == 'Roen' and b.code == 'obea') or (code == 'Redc' and b.code == 'eaoe')
      or (code == 'Redt' and b.code == 'eaow') or (code == 'Rhri' and b.code == 'hbar')
      or (code == 'Rhpt' and b.code == 'hars') or (code == 'Rugf' and b.code == 'usep') then
    if not canPay(b.owner, code) then return false end
    b.queue[#b.queue + 1] = { code = code, left = 40, tech = true }
    return true
  end
  local list = TRAINS[b.code]
  if list == nil then return false end
  for _, c in ipairs(list) do
    if c == code then
      -- revive if a dead hero of this type exists
      for _, h in ipairs(E.units) do
        if S[code].hero and h.owner == b.owner and h.code == code and h.hp <= 0 then
          b.queue[#b.queue + 1] = { code = code, left = 30, revive = h }
          return true
        end
      end
      if foodUsed(b.owner) + (S[code].food or 0) > foodCap(b.owner) then return false end
      if S[code].hero and (b.owner.heroTokens or 0) > 0 then
        b.owner.heroTokens = b.owner.heroTokens - 1
      elseif not canPay(b.owner, code) then
        return false
      end
      b.queue[#b.queue + 1] = { code = code, left = S[code].time }
      return true
    end
  end
  return false
end
function IssueNeutralImmediateOrderById(p, shop, tid)
  if shop.code ~= 'hvlt' or tid ~= FourCC('sreg') or p.gold < 100 then return false end
  for _, u in ipairs(E.units) do
    if u.owner == p and u.s.hero and alive(u) and dist(shop, u) <= 375 then
      for i = 1, 6 do
        if not u.items[i] then
          u.items[i] = { tid = tid }
          p.gold = p.gold - 100
          return true
        end
      end
    end
  end
  return false
end

-- ---------------------------------------------------------------- simulation
local function moveToward(u, x, y, dt)
  local d = dxy(u.x, u.y, x, y)
  local step = (u.s.speed or 0) * dt
  if d <= step then u.x, u.y = x, y; return true end
  u.x, u.y = u.x + (x - u.x) * step / d, u.y + (y - u.y) * step / d
  return false
end

local function kill(u, killer)
  u.hp = 0
  u.order, u.target, u.queue = 0, nil, nil
  if killer and killer.s.hero then
    killer.xp = killer.xp + 25 * u.level + (u.s.hero and 100 or 0)
    while killer.xp >= 100 * killer.level + 100 and killer.level < 10 do
      killer.xp = killer.xp - (100 * killer.level + 100)
      killer.level = killer.level + 1
      killer.skillPoints = killer.skillPoints + 1
    end
  end
  fire(EVENT_PLAYER_UNIT_DEATH, u.owner, { unit = u })
  if not u.s.hero then u.removed = true end
end

local function nearestEnemy(u, r)
  local best, bd = nil, r
  for _, v in ipairs(E.units) do
    if alive(v) and v.owner ~= u.owner and v.owner ~= Player(PLAYER_NEUTRAL_PASSIVE) and not v.loaded and not v.building then
      local neutral = u.owner == Player(PLAYER_NEUTRAL_AGGRESSIVE) or v.owner == Player(PLAYER_NEUTRAL_AGGRESSIVE)
      local d = dist(u, v)
      if d < bd and (not neutral or v.owner ~= Player(PLAYER_NEUTRAL_AGGRESSIVE) or u.owner ~= Player(PLAYER_NEUTRAL_AGGRESSIVE)) then
        best, bd = v, d
      end
    end
  end
  return best
end

local function combat(u, dt)
  if (u.s.dmg or 0) <= 0 or u.loaded or u.building then return end
  local creep = u.owner == Player(PLAYER_NEUTRAL_AGGRESSIVE)
  local passive = u.oname == "move" or u.oname == "harvest" or u.oname == "build" or u.oname == "smart"
    or (u.code == 'hpea' and (u.oname == "constructing" or u.oname == "assist"))
  -- a harvest/build target (the gold mine) is not something to hit
  local t = (not passive) and u.target or nil
  if t ~= nil and (t.__handle ~= "unit" or not alive(t)) then
    if u.oname == "attack" and t.__handle == "unit" then u.order, u.target = 0, nil end
    t = nil
  end
  if t == nil and not passive then t = nearestEnemy(u, creep and 350 or 550) end
  if t == nil then return end
  if creep and dxy(t.x, t.y, u.homeX, u.homeY) > 700 then
    moveToward(u, u.homeX, u.homeY, dt); return
  end
  if dist(u, t) <= (u.s.range or 90) + 40 then
    t.hp = t.hp - (u.s.dmg / u.s.cd) * dt
    if t.hp <= 0 then kill(t, u) end
    return true
  elseif not u.s.struct then
    moveToward(u, t.x, t.y, dt)
    return true
  end
end

local function finishBuilding(b)
  b.building = nil
  fire(EVENT_PLAYER_UNIT_CONSTRUCT_FINISH, b.owner, { unit = b })
  if b.builder then b.builder.order = 0; b.builder.oname = nil end
end

local function stepUnit(u, dt)
  if not alive(u) then return end
  if u.militiaEnds and E.time >= u.militiaEnds then
    u.code, u.tid, u.s, u.militiaEnds = 'hpea', FourCC('hpea'), S.hpea, nil
    u.order, u.oname, u.target = 0, nil, nil
  end
  u.mana = math.min(u.maxmana, u.mana + 0.6 * dt)
  local regen = u.s.hero and (1.0 + 0.3 * u.level) or (u.s.struct and 0 or 0.25)
  u.hp = math.min(u.maxhp, u.hp + regen * dt)
  if u.building then
    u.building = u.building - dt
    if u.building <= 0 then finishBuilding(u) end
    return
  end
  if u.queue and #u.queue > 0 then
    local q = u.queue[1]
    q.left = q.left - dt
    if q.left <= 0 then
      table.remove(u.queue, 1)
      if q.upgrade then
        u.code, u.tid, u.s = q.code, FourCC(q.code), S[q.code]
        fire(EVENT_PLAYER_UNIT_UPGRADE_FINISH, u.owner, { unit = u })
      elseif q.tech then
        if q.code == 'Roen' then E.ensnare = true end
        fire(EVENT_PLAYER_UNIT_RESEARCH_FINISH, u.owner, { unit = u, tech = FourCC(q.code) })
      elseif q.revive then
        local h = q.revive
        h.hp, h.x, h.y, h.order = h.maxhp, u.x, u.y - 200, 0
        fire(EVENT_PLAYER_HERO_REVIVE_FINISH, u.owner, { unit = h })
      else
        local n = E.addUnit(u.owner, q.code, u.x, u.y - 220)
        -- real game: the hall's rally point is the mine, new peons go mine
        if (q.code == 'opeo' or q.code == 'ewsp' or q.code == 'hpea' or q.code == 'uaco') and u.rallyX then
          IssuePointOrder(n, "move", u.rallyX, u.rallyY)
        elseif E.realWorkers and q.code == 'opeo' and u.owner == E.ai and E.aiMine then
          setOrder(n, "harvest", { harvest = "gold", target = E.aiMine })
        end
        if n.s.hero and not E.gotItems then
          E.gotItems = true
          n.items[1] = { __handle = "item", tid = FourCC('stwp') }
          n.items[2] = { __handle = "item", tid = FourCC('phea') }
        end
        fire(EVENT_PLAYER_UNIT_TRAIN_FINISH, u.owner, { unit = u, trained = n })
      end
    end
  end
  if u.loaded then return end
  local fighting = combat(u, dt)
  if fighting then return end
  if u.oname == "harvest" and u.target then
    local tgt = u.target
    local tx, ty = tgt.x, tgt.y
    if dxy(u.x, u.y, tx, ty) > 150 then moveToward(u, tx, ty, dt)
    elseif u.harvest == "gold" then u.owner.gold = u.owner.gold + 2.2 * dt
    else
      u.owner.lumber = u.owner.lumber + 0.75 * dt
      if u.code ~= 'ewsp' then tgt.wood = tgt.wood - 0.75 * dt end
      if tgt.wood <= 0 then tgt.life = 0; u.order = 0; u.oname = nil end
    end
  elseif u.oname == "assist" and u.target then
    local building = u.target
    if not alive(building) or not building.building then
      u.order, u.oname, u.target = 0, nil, nil
    elseif dist(u, building) < 190 then
      building.building = building.building - 0.55 * dt
    else
      moveToward(u, building.x, building.y, dt)
    end
  elseif u.oname == "build" then
    if moveToward(u, u.tx, u.ty, dt) then
      if canPay(u.owner, u.buildCode) then
        local builder = u.code ~= 'uaco' and u or nil
        local b = E.addUnit(u.owner, u.buildCode, u.tx, u.ty, { building = S[u.buildCode].time, builder = builder })
        fire(EVENT_PLAYER_UNIT_CONSTRUCT_START, u.owner, { unit = b })
        if u.code == 'ewsp' then
          u.removed = true
        elseif u.code == 'uaco' then
          u.order, u.oname = 0, nil
        else
          u.oname = "constructing"
        end
      else
        u.order, u.oname = 0, nil
      end
    end
  elseif (u.oname == "move" or u.oname == "attack" or u.oname == "smart") and u.tx then
    if moveToward(u, u.tx, u.ty, dt) then u.order, u.oname, u.tx = 0, nil, nil end
  end
end

-- scripted night elf opponent: sits at home, sends a raid at 7:30 and a
-- bigger push at 12:00
local function scriptNE()
  local function push(n, withHero)
    local sx, sy = E.START[0][1], E.START[0][2]
    for i = 1, n do
      local a = E.addUnit(E.human, 'earc', sx + 300 + i * 30, sy - 300)
      a.oname, a.order, a.tx, a.ty = "attack", OrderId("attack"), E.START[1][1], E.START[1][2]
    end
    if withHero then
      for _, u in ipairs(E.units) do
        if u.owner == E.human and u.code == 'Edem' and alive(u) then
          u.oname, u.order, u.tx, u.ty = "attack", OrderId("attack"), E.START[1][1], E.START[1][2]
        end
      end
    end
  end
  if not E.raid1 and E.time >= 450 then E.raid1 = true; E.log("SIM: NE raid (4 archers)"); push(4, false) end
  if not E.raid2 and E.time >= 720 then E.raid2 = true; E.log("SIM: NE push (8 archers + DH)"); push(8, true) end
end

function E.setupWorld()
  local ox, oy = E.START[1][1], E.START[1][2]
  local nx, ny = E.START[0][1], E.START[0][2]
  local neutral, creeps = Player(PLAYER_NEUTRAL_PASSIVE), Player(PLAYER_NEUTRAL_AGGRESSIVE)
  E.addUnit(neutral, 'ngol', nx + 350, ny + 420)
  E.addUnit(neutral, 'ngol', 0, 2500)
  local aiMine = E.addUnit(neutral, 'ngol', ox - 350, oy + 420)
  local elf = E.aiRace == RACE_NIGHTELF
  local human = E.aiRace == RACE_HUMAN
  local undead = E.aiRace == RACE_UNDEAD
  if human then E.addUnit(neutral, 'ngol', ox - 2050, oy - 1200) end
  E.aiMine = (elf or undead) and E.addUnit(E.ai, elf and 'egol' or 'ugol', aiMine.x, aiMine.y) or aiMine
  if elf then aiMine.entangled = E.aiMine end
  E.addUnit(E.ai, elf and 'etol' or (human and 'htow' or (undead and 'unpl' or 'ogre')), ox, oy)
  for i = 1, undead and 3 or 5 do
    local w = E.addUnit(E.ai, elf and 'ewsp' or (human and 'hpea' or (undead and 'uaco' or 'opeo')),
      ox - 100 + i * 40, oy - 200)
    -- real game: starting workers mine gold on their own (never idle)
    if E.realWorkers and not elf then setOrder(w, "harvest", { harvest = "gold", target = E.aiMine }) end
  end
  if undead then E.addUnit(E.ai, 'ugho', ox + 240, oy) end
  E.addUnit(E.human, 'etol', nx, ny)
  E.addUnit(E.human, 'etrp', nx + 400, ny - 200)
  E.addUnit(E.human, 'Edem', nx + 200, ny - 400)
  for i = 1, 5 do E.addUnit(E.human, 'ewsp', nx - 500 + i * 30, ny + 600) end
  for i = 1, 2 do E.addUnit(E.human, 'earc', nx + 100 * i, ny - 300) end
  -- trees: a line behind the orc base and the NE base
  for x = -1000, 1000, 64 do E.addTree(ox + x, oy + 900); E.addTree(nx + x, ny + 900) end
  -- creep camps: small near home, medium in the middle, big at centre
  local function camp(x, y, list) for i, c in ipairs(list) do E.addUnit(creeps, c, x + i * 60, y) end end
  camp(ox - 1400, oy - 1200, { 'nmrr', 'nmrr', 'ngnb' })
  camp(ox - 600, oy - 2400, { 'ngnb', 'ngnb', 'nogr' })
  camp(1500, 1000, { 'nogr', 'nogr', 'ngnb', 'ngnb' })
  camp(0, -1000, { 'nfsh', 'nogr', 'nogr', 'ngnb' })
  camp(nx + 1400, ny - 1200, { 'nmrr', 'nmrr', 'ngnb' })
end

function E.run(seconds, onSecond)
  local dt = 0.25
  while E.time < seconds do
    E.time = E.time + dt
    for _, u in ipairs(E.units) do stepUnit(u, dt) end
    scriptNE()
    for _, t in ipairs(E.timers) do
      if E.time >= t.next - 1e-9 then t.fn(); t.next = t.next + t.dt end
    end
    if onSecond and math.abs(E.time - math.floor(E.time)) < 1e-9 then onSecond(E.time) end
  end
end

return E
