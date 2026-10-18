-- Human model: the AI is limited the way a player is.
--   APM       token bucket; every order costs actions, box-selecting an army
--             and right-clicking costs 2 no matter how many units
--   reaction  a new event is only "noticed" after a sampled delay
--   attention camera-bound work (placing buildings, micro) happens where the
--             camera is; switching the camera costs time. Hotkey macro
--             (training from control groups) needs no camera but gets
--             forgotten during fights.
--   mistakes  slow idle-worker checks, late burrows, overchasing
local W = WAI

W.PROFILES = {
  easy = {
    apm = 70, react = 0.9, reactJitter = 0.4, camSwitch = 0.9,
    macroInFight = 0.30, microSkill = 0.25, idleCheck = 12, supplyMargin = 1,
    focusFire = 0.2, retreatWounded = 0.1, label = "easy",
  },
  normal = {
    apm = 130, react = 0.55, reactJitter = 0.25, camSwitch = 0.55,
    macroInFight = 0.55, microSkill = 0.55, idleCheck = 6, supplyMargin = 3,
    focusFire = 0.55, retreatWounded = 0.45, label = "normal",
  },
  hard = {
    apm = 200, react = 0.35, reactJitter = 0.15, camSwitch = 0.35,
    macroInFight = 0.80, microSkill = 0.80, idleCheck = 3, supplyMargin = 5,
    focusFire = 0.85, retreatWounded = 0.75, label = "hard",
  },
  insane = {
    apm = 300, react = 0.22, reactJitter = 0.08, camSwitch = 0.2,
    macroInFight = 0.95, microSkill = 1.0, idleCheck = 1.5, supplyMargin = 6,
    focusFire = 1.0, retreatWounded = 0.95, label = "insane",
  },
}

local H = {}
W.Human = H

function H.init(agent, profileName)
  agent.prof = W.PROFILES[profileName] or W.PROFILES.normal
  agent.apmTokens = agent.prof.apm / 60
  agent.focusX, agent.focusY = agent.baseX, agent.baseY
  agent.camBusyUntil = 0
  agent.actions = 0       -- total actions spent (for -ai stats)
end

function H.setProfile(agent, name)
  if W.PROFILES[name] then agent.prof = W.PROFILES[name]; return true end
  return false
end

function H.tick(agent, dt)
  local rate = agent.prof.apm / 60
  agent.apmTokens = math.min(agent.apmTokens + rate * dt, rate * 3)
end

-- Spend `cost` actions if the budget allows.
function H.act(agent, cost)
  cost = cost or 1
  if agent.apmTokens < cost then return false end
  agent.apmTokens = agent.apmTokens - cost
  agent.actions = agent.actions + cost
  return true
end

-- Camera-bound action at (x,y). Returns true when the camera is (now) there
-- and an action could be paid for; moving the camera makes the AI blind for
-- camSwitch seconds, like a player panning the screen.
function H.look(agent, x, y, cost)
  if W.time < agent.camBusyUntil then return false end
  if W.dist(agent.focusX, agent.focusY, x, y) > 1100 then
    if not H.act(agent, 1) then return false end
    agent.focusX, agent.focusY = x, y
    agent.camBusyUntil = W.time + agent.prof.camSwitch
    return false
  end
  return H.act(agent, cost)
end

function H.reactionDelay(agent)
  local p = agent.prof
  return math.max(0.1, p.react + W.randf(-p.reactJitter, p.reactJitter))
end

-- Hotkey macro during a fight is sometimes forgotten.
-- Rolled per 3-second window so a forgotten cycle really stalls production.
function H.macroAllowed(agent)
  if not agent.inCombat then return true end
  if W.time >= (agent.macroWindowUntil or 0) then
    agent.macroWindowUntil = W.time + 3
    agent.macroWindowOk = W.chance(agent.prof.macroInFight)
  end
  return agent.macroWindowOk
end

function H.skill(agent, key)
  return W.chance(agent.prof[key] or 0.5)
end
