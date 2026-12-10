-- Brain: creates one agent per AI-controlled player and runs the tick loop.
local W = WAI
local Br = {}
W.Brain = Br

-- The lobby's Easy / Normal / Insane picks the starting profile;
-- -ai <level> changes it during the game.
local function lobbyProfile(p)
  local d = GetAIDifficulty(p)
  if d == AI_DIFFICULTY_NEWBIE then return "easy" end
  if d == AI_DIFFICULTY_INSANE then return "hard" end
  return "normal"
end

function Br.setPersona(agent, name)
  agent.persona = W.Orc.PERSONAS[name]
  agent.personaName = name
  if agent.step > #agent.persona.steps + 1 then agent.step = #agent.persona.steps + 1 end
end

local function findHall(agent)
  local halls = W.filter(W.unitsOf(agent.p), function(u)
    local t = GetUnitTypeId(u)
    return t == W.Orc.HALL or t == W.Orc.STRONG or t == W.Orc.FORT
  end)
  return W.nearest(halls, agent.baseX, agent.baseY)
end

function Br.add(p)
  W.World.scan()
  local agent = { p = p, enemies = {}, errors = 0, muted = false }
  for i = 0, bj_MAX_PLAYERS - 1 do
    local q = Player(i)
    if q ~= p and GetPlayerSlotState(q) == PLAYER_SLOT_STATE_PLAYING and IsPlayerEnemy(p, q) then
      agent.enemies[#agent.enemies + 1] = q
    end
  end
  agent.baseX, agent.baseY = W.World.startOf(p)
  agent.hall = findHall(agent)
  if agent.hall then agent.baseX, agent.baseY = GetUnitX(agent.hall), GetUnitY(agent.hall) end
  local mine = W.World.nearestMine(agent.baseX, agent.baseY)
  agent.mine = mine and mine.u
  agent.mineX, agent.mineY = mine and mine.x or agent.baseX, mine and mine.y or agent.baseY
  -- the opponent's start: a 1v1 map has two, and every player knows both
  if #agent.enemies > 0 then
    agent.enemyX, agent.enemyY = W.World.startOf(agent.enemies[1])
  else
    agent.enemyX, agent.enemyY = 0, 0
  end

  local order = W.Orc.PERSONA_ORDER
  agent.step = 1
  Br.setPersona(agent, order[W.rand(1, #order)])
  W.Human.init(agent, lobbyProfile(p))
  W.Tracker.init(agent)
  W.Build.init(agent)
  W.Economy.init(agent)
  W.Production.init(agent)
  W.Hero.init(agent)
  W.Army.init(agent)
  agent.chatStartAt = W.randf(3, 9)
  W.agents[#W.agents + 1] = agent
  W.log(agent, "start: persona " .. agent.personaName .. ", profile " .. agent.prof.label)
  return agent
end

local function tickAgent(agent)
  local dt = W.TICK
  W.Human.tick(agent, dt)
  W.Tracker.refresh(agent)
  if #W.Tracker.halls(agent) == 0 and #W.Army.force(agent) < 2 then
    if not agent.saidGG then
      agent.saidGG = true
      W.Chat.react(agent, "gg")
      W.log(agent, "base lost, gg")
      W.safe(agent, "logfile", function() W.LogFile.snapshot(); W.LogFile.flush() end)
    end
  end
  if agent.chatStartAt and W.time >= agent.chatStartAt then
    agent.chatStartAt = nil
    if W.chance(0.8) then W.Chat.react(agent, "start") end
  end
  W.safe(agent, "build", W.Build.tick, agent)
  W.safe(agent, "economy", W.Economy.tick, agent)
  W.safe(agent, "production", W.Production.tick, agent)
  W.safe(agent, "hero", W.Hero.tick, agent)
  W.safe(agent, "army", W.Army.tick, agent)
end

function Br.start()
  if #W.agents == 0 then return end
  W.Chat.init()
  local t = CreateTimer()
  TimerStart(t, W.TICK, true, function()
    W.time = W.time + W.TICK
    for i = 1, #W.agents do
      W.safe(W.agents[i], "tick", tickAgent, W.agents[i])
    end
    W.safe(W.agents[1], "logfile", W.LogFile.tick)
  end)
end
