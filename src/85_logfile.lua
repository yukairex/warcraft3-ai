-- Log file: writes the decision log, errors and a status snapshot every
-- 30 seconds to  Documents\Warcraft III\CustomMapData\WarcraftAI_log.txt
-- so a game can be reviewed afterwards without screenshots.
--
-- Uses the Preload trick: PreloadGenClear, one Preload per line, then
-- PreloadGenEnd(file) writes them out (each line shows up wrapped as
--   call Preload( "..." )  in the file). It is a local file write only and
-- changes no game state, so it is safe in multiplayer.
-- The file is rewritten whole every 30 s and overwritten by the next game.
local W = WAI
local F = {}
W.LogFile = F

F.PATH = "WarcraftAI_log.txt"
local SNAP_EVERY = 30
local CHUNK = 200        -- Preload truncates long strings; split lines

local nextSnap = SNAP_EVERY

local function clean(s)
  s = string.gsub(s, "|c%x%x%x%x%x%x%x%x", "")
  s = string.gsub(s, "|r", "")
  s = string.gsub(s, '[\r\n"\\]', function(c) return (c == '"') and "'" or " " end)
  return s
end

local function roleCounts(agent)
  local ps = W.Economy.peons(agent)
  local g, l, b, none = 0, 0, 0, 0
  for i = 1, #ps do
    local r = agent.role[GetHandleId(ps[i])]
    if r == "gold" then g = g + 1 elseif r == "lumber" then l = l + 1
    elseif r == "build" then b = b + 1 else none = none + 1 end
  end
  return #ps, g, l, b, none
end

function F.snapshot()
  local T = W.Tracker
  for i = 1, #W.agents do
    local a = W.agents[i]
    local n, g, l, b, none = roleCounts(a)
    local heroes = {}
    for k = 1, #a.heroes do
      local h = a.heroes[k]
      heroes[#heroes + 1] = GetHeroProperName(h) .. " L" .. GetHeroLevel(h)
        .. (W.alive(h) and "" or " (dead)")
    end
    local apm = (W.time > 10) and math.floor(a.actions * 60 / W.time) or 0
    W.record(string.format(
      "[STATUS P%d] %s | %s | mode %s | step %d/%d | food %d/%d | gold %d lumber %d"
        .. " | peons %d (gold %d, lumber %d, build %d, none %d) | army %d | heroes: %s"
        .. " | apm %d | errors %d%s",
      GetPlayerId(a.p) + 1, a.prof.label, a.personaName, tostring(a.mode), a.step, #a.persona.steps,
      T.foodUsed(a), T.foodCap(a), T.gold(a), T.lumber(a), n, g, l, b, none,
      #W.Army.force(a), (#heroes > 0) and table.concat(heroes, ", ") or "none",
      apm, a.errors or 0, a.saving and " | saving" or ""))
  end
end

function F.flush()
  PreloadGenClear()
  PreloadGenStart()
  local header = string.format("Warcraft AI log v%s, game time %ds, %d lines",
    W.VERSION, math.floor(W.time), #W.logLines)
  Preload(header)
  local L = W.logLines
  for i = 1, #L do
    local s = clean(L[i])
    local pos = 1
    repeat
      Preload(string.sub(s, pos, pos + CHUNK - 1))
      pos = pos + CHUNK
    until pos > #s
  end
  PreloadGenEnd(F.PATH)
end

-- Called from the brain timer every tick.
function F.tick()
  if W.time < nextSnap then return end
  nextSnap = W.time + SNAP_EVERY
  F.snapshot()
  F.flush()
end
