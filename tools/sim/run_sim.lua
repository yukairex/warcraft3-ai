-- usage: lua5.3 tools/sim/run_sim.lua <api_defaults.lua> <seconds> <seed> src/*.lua
local defaults, seconds, seed = arg[1], tonumber(arg[2]), tonumber(arg[3])
math.randomseed(seed)
dofile(defaults)
local E = dofile((arg[0]:gsub("run_sim.lua$", "engine.lua")))
-- SIM_IDLE_WORKERS=1: old behaviour, starting/trained peons stand idle
E.realWorkers = os.getenv("SIM_IDLE_WORKERS") == nil
E.setupWorld()
for i = 4, #arg do dofile(arg[i]) end
WAI.debug = os.getenv("SIM_QUIET") == nil
if os.getenv("SIM_PERSONA") then
  WAI.Orc.PERSONA_WEIGHTS = { { os.getenv("SIM_PERSONA"), 1 } }
end
if os.getenv("SIM_DIFF") == "insane" then E.difficulty = AI_DIFFICULTY_INSANE end
if os.getenv("SIM_DIFF") == "easy" then E.difficulty = AI_DIFFICULTY_NEWBIE end

MeleeStartingAI()
local agent = WAI.agents[1]
assert(agent, "AI did not start")
E.log("persona=" .. agent.personaName .. " profile=" .. agent.prof.label)

local function summary()
  local counts, order = {}, {}
  for _, u in ipairs(E.units) do
    if u.owner == E.ai and u.hp > 0 and not u.removed then
      local k = u.code .. (u.building and "*" or "")
      if not counts[k] then counts[k] = 0; order[#order + 1] = k end
      counts[k] = counts[k] + 1
    end
  end
  table.sort(order)
  local parts = {}
  for _, k in ipairs(order) do parts[#parts + 1] = k .. "=" .. counts[k] end
  local heroes = {}
  for _, h in ipairs(agent.heroes) do heroes[#heroes + 1] = h.code .. " L" .. h.level .. (h.hp > 0 and "" or " (dead)") end
  return string.format("food %d/%d gold %d lumber %d mode %s step %d | %s | heroes: %s",
    GetPlayerState(E.ai, PLAYER_STATE_RESOURCE_FOOD_USED), GetPlayerState(E.ai, PLAYER_STATE_RESOURCE_FOOD_CAP),
    math.floor(E.ai.gold), math.floor(E.ai.lumber), agent.mode, agent.step, table.concat(parts, " "),
    table.concat(heroes, ", "))
end

E.run(seconds, function(t)
  if t % 60 == 0 then E.log("== " .. summary()) end
  if t == 300 then E.say(E.human, "-ai status") end
  if t == 420 then E.say(E.human, "-ai save") end
end)

local cleared = 0
for _, c in ipairs(WAI.World.camps) do if c.cleared then cleared = cleared + 1 end end
local casts = {}
for k, v in pairs(E.casts) do casts[#casts + 1] = k .. "=" .. v end
table.sort(casts)
local ne = { units = 0, structs = 0 }
for _, u in ipairs(E.units) do
  if u.owner == E.human and u.hp > 0 and not u.removed then
    if u.s.struct then ne.structs = ne.structs + 1 else ne.units = ne.units + 1 end
  end
end
print("ENEMY left: units=" .. ne.units .. " structures=" .. ne.structs)
print("RESULT errors=" .. (agent.errors or 0) .. " camps_cleared=" .. cleared .. "/" .. #WAI.World.camps
  .. " actions=" .. agent.actions .. " apm=" .. math.floor(agent.actions * 60 / seconds)
  .. " casts: " .. table.concat(casts, " "))
