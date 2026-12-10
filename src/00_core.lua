-- Core: namespace, logging, math, group helpers.
--
-- Determinism rule (multiplayer runs this on every client in lockstep):
--   * never iterate a hash table with pairs() in logic that issues orders;
--     keep ordered arrays and loop with numeric for
--   * never use math.random / os.* — use W.rand / W.randf (GetRandom*)
--   * never branch on GetLocalPlayer()
WAI = WAI or {}
local W = WAI

-- The engine provides FourCC; keep module load safe regardless.
if FourCC == nil then
  FourCC = function(s) return string.unpack(">I4", s) end
end

W.VERSION = "0.1.0"
W.TICK = 0.25          -- brain tick, seconds
W.time = 0.0           -- game time since AI start, advanced by the brain
W.debug = false
W.agents = {}          -- array of agents (one per AI-controlled player)

function W.id(s) return FourCC(s) end

function W.rand(a, b) return GetRandomInt(a, b) end
function W.randf(a, b) return GetRandomReal(a, b) end
function W.chance(p) return GetRandomReal(0, 1) < p end

function W.dist(x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  return math.sqrt(dx * dx + dy * dy)
end

function W.udist(a, b)
  return W.dist(GetUnitX(a), GetUnitY(a), GetUnitX(b), GetUnitY(b))
end

function W.clamp(v, lo, hi)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

-- Point `d` units from (x1,y1) toward (x2,y2).
function W.toward(x1, y1, x2, y2, d)
  local len = W.dist(x1, y1, x2, y2)
  if len < 1 then return x1, y1 end
  return x1 + (x2 - x1) * d / len, y1 + (y2 - y1) * d / len
end

function W.alive(u)
  return u ~= nil and GetUnitTypeId(u) ~= 0 and GetWidgetLife(u) > 0.405
end

function W.hpPct(u)
  local m = GetUnitState(u, UNIT_STATE_MAX_LIFE)
  if m <= 0 then return 0 end
  return GetWidgetLife(u) / m
end

function W.manaPct(u)
  local m = GetUnitState(u, UNIT_STATE_MAX_MANA)
  if m <= 0 then return 0 end
  return GetUnitState(u, UNIT_STATE_MANA) / m
end

function W.isHero(u) return IsUnitType(u, UNIT_TYPE_HERO) end
function W.isStructure(u) return IsUnitType(u, UNIT_TYPE_STRUCTURE) end

-- One reusable group; enumeration results are copied into fresh arrays so
-- callers never hold the group itself.
local G = nil
local function grp()
  if G == nil then G = CreateGroup() end
  return G
end

local function drain(g)
  local out = {}
  local n = BlzGroupGetSize(g)
  for i = 0, n - 1 do
    local u = BlzGroupUnitAt(g, i)
    if u ~= nil then out[#out + 1] = u end
  end
  GroupClear(g)
  return out
end

function W.unitsOf(p)
  local g = grp()
  GroupEnumUnitsOfPlayer(g, p, nil)
  return drain(g)
end

function W.unitsInRange(x, y, r)
  local g = grp()
  GroupEnumUnitsInRange(g, x, y, r, nil)
  return drain(g)
end

-- Enemies of `p` near a point that `p` can actually see (no maphack).
function W.visibleEnemies(p, x, y, r)
  local out = {}
  local us = W.unitsInRange(x, y, r)
  for i = 1, #us do
    local u = us[i]
    if W.alive(u) and IsUnitEnemy(u, p) and IsUnitVisible(u, p)
        and not IsUnitHidden(u) and GetOwningPlayer(u) ~= Player(PLAYER_NEUTRAL_PASSIVE) then
      out[#out + 1] = u
    end
  end
  return out
end

function W.centroid(units)
  local sx, sy, n = 0, 0, 0
  for i = 1, #units do
    if W.alive(units[i]) then
      sx = sx + GetUnitX(units[i]); sy = sy + GetUnitY(units[i]); n = n + 1
    end
  end
  if n == 0 then return nil, nil end
  return sx / n, sy / n
end

function W.filter(arr, fn)
  local out = {}
  for i = 1, #arr do if fn(arr[i]) then out[#out + 1] = arr[i] end end
  return out
end

function W.nearest(arr, x, y)
  local best, bd = nil, 1e12
  for i = 1, #arr do
    local u = arr[i]
    local d = W.dist(x, y, GetUnitX(u), GetUnitY(u))
    if d < bd then best, bd = u, d end
  end
  return best, bd
end

-- Log file buffer: every decision and error is kept here whether or not
-- -ai debug is on, and 85_logfile writes it to disk. Bounded so a long
-- game can't grow it forever (the oldest lines are dropped).
W.logLines = {}
W.LOG_MAX = 2500

function W.record(line)
  local L = W.logLines
  local m = math.floor(W.time / 60)
  L[#L + 1] = string.format("[%2d:%02d] %s", m, math.floor(W.time - m * 60), line)
  if #L > W.LOG_MAX then table.remove(L, 1) end
end

-- Messages: debug log goes only to human players, chat to all.
function W.log(agent, msg)
  W.record("[AI P" .. (agent and GetPlayerId(agent.p) + 1 or "-") .. "] " .. msg)
  if not W.debug then return end
  local s = "|cff88ccff[AI P" .. (agent and GetPlayerId(agent.p) + 1 or "-") .. "]|r " .. msg
  for i = 0, bj_MAX_PLAYERS - 1 do
    if GetPlayerController(Player(i)) == MAP_CONTROL_USER then
      DisplayTimedTextToPlayer(Player(i), 0, 0, 8, s)
    end
  end
end

function W.say(agent, msg)
  if agent.muted then return end
  local name = GetPlayerName(agent.p)
  for i = 0, bj_MAX_PLAYERS - 1 do
    DisplayTimedTextToPlayer(Player(i), 0, 0, 10, name .. ": " .. msg)
  end
end

-- Protected call so one bad tick never kills the AI for the rest of the game.
function W.safe(agent, what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    agent.errors = (agent.errors or 0) + 1
    if agent.errors <= 200 then W.record("[AI error] " .. what .. ": " .. tostring(err)) end
    if agent.errors <= 20 then
      local s = "|cffff4444[AI error]|r " .. what .. ": " .. tostring(err)
      for i = 0, bj_MAX_PLAYERS - 1 do
        if GetPlayerController(Player(i)) == MAP_CONTROL_USER then
          DisplayTimedTextToPlayer(Player(i), 0, 0, 15, s)
        end
      end
    end
  end
  return ok
end
