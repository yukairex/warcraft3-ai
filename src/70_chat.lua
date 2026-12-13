-- Chat: player commands (-ai ...) and a little banter from the AI.
local W = WAI
local C = {}
W.Chat = C

local LINES = {
  start  = { "gl hf", "glhf", "hf", "gl" },
  defend = { "?", "...", "nice try", "" },
  gg     = { "gg", "gg wp", "gg" },
}

local function pick(arr) return arr[W.rand(1, #arr)] end

function C.react(agent, kind)
  local lines = LINES[kind]
  if lines == nil then return end
  local now = W.time
  if now - (agent.lastChat or -100) < 25 then return end
  local s = pick(lines)
  if s == "" then return end
  agent.lastChat = now
  W.say(agent, s)
end

local HELP = {
  "-ai easy|normal|hard|insane  difficulty (APM, reaction, mistakes)",
  "-ai style standard|hunters|macro|rush  opening / play style",
  "-ai style bears|hunts|archers  Night Elf style",
  "-ai style rifles|expand|mountain  Human style",
  "-ai style ghouls  Undead style",
  "-ai status   what the AI is doing",
  "-ai debug    toggle decision log",
  "-ai mute     toggle AI chat",
  "-ai save     write the log file now (CustomMapData\\WarcraftAI_log.txt)",
}

local function tell(p, s) DisplayTimedTextToPlayer(p, 0, 0, 12, "|cffffcc00[AI]|r " .. s) end

local function status(p)
  for i = 1, #W.agents do
    local a = W.agents[i]
    local apm = (W.time > 10) and math.floor(a.actions * 60 / W.time) or 0
    tell(p, string.format("P%d %s | %s | mode %s | step %d/%d | food %d/%d | APM %d",
      GetPlayerId(a.p) + 1, a.prof.label, a.persona.label, a.mode, a.step, #a.persona.steps,
      W.Tracker.foodUsed(a), W.Tracker.foodCap(a), apm))
    local E, T, race = W.Economy, W.Tracker, a.raceData
    tell(p, string.format("Workers %d | gold %d | lumber %d | building %d | mines %d | food limit %d",
      T.count(a, race.WORKER), E.countRole(a, "gold"), E.countRole(a, "lumber"),
      E.countRole(a, "build"), #E.workMines(a), a.foodLimit))
    if race == W.Orc then
      tell(p, string.format("Grunts %d | Raiders %d | Kodos %d | Shamans %d | Headhunters %d",
        T.count(a, race.GRUNT), T.count(a, race.RAIDER), T.count(a, race.KODO),
        T.count(a, race.SHAMAN), T.count(a, race.HUNTER)))
    elseif race == W.Alliance then
      tell(p, string.format("Footmen %d | Rifles %d | Priests %d | Sorceresses %d | Air %d",
        T.count(a, race.FOOTMAN), T.count(a, race.RIFLE), T.count(a, race.PRIEST),
        T.count(a, race.SORCERESS), T.count(a, race.HAWK) + T.count(a, race.GRYPHON)))
    elseif race == W.Undead then
      tell(p, string.format("Ghouls %d | Fiends %d | Statues %d",
        T.count(a, race.GHOUL), T.count(a, race.FIEND), T.count(a, race.STATUE)))
    else
      tell(p, string.format("Archers %d | Huntresses %d | Dryads %d | Bears %d | Talons %d",
        T.count(a, race.ARCHER), T.count(a, race.HUNTRESS), T.count(a, race.DRYAD),
        T.count(a, race.BEAR), T.count(a, race.TALON)))
    end
    local hero = W.Hero.main(a)
    if hero then
      tell(p, string.format("%s L%d | HP %d%% | mana %d%%", GetHeroProperName(hero), GetHeroLevel(hero),
        math.floor(W.hpPct(hero) * 100), math.floor(W.manaPct(hero) * 100)))
    end
  end
end

local function onChat()
  local p = GetTriggerPlayer()
  local msg = string.lower(GetEventPlayerChatString())
  local words = {}
  for w in string.gmatch(msg, "%S+") do words[#words + 1] = w end
  if words[1] ~= "-ai" then return end
  local cmd, arg = words[2], words[3]
  W.record("[chat P" .. (GetPlayerId(p) + 1) .. "] " .. msg)
  if cmd == nil or cmd == "help" then
    for i = 1, #HELP do tell(p, HELP[i]) end
  elseif W.PROFILES[cmd] then
    for i = 1, #W.agents do W.Human.setProfile(W.agents[i], cmd) end
    tell(p, "difficulty: " .. cmd)
  elseif cmd == "style" and arg then
    local changed = false
    for _, a in ipairs(W.agents) do
      if a.raceData.PERSONAS[arg] then
        W.Brain.setPersona(a, arg)
        tell(p, "style: " .. a.persona.label)
        changed = true
      end
    end
    if not changed then tell(p, "unknown style for the current opponent, try -ai help") end
  elseif cmd == "debug" then
    W.debug = not W.debug
    tell(p, "debug " .. (W.debug and "on" or "off"))
  elseif cmd == "mute" then
    for i = 1, #W.agents do W.agents[i].muted = not W.agents[i].muted end
    tell(p, "chat toggled")
  elseif cmd == "status" then
    status(p)
  elseif cmd == "save" then
    W.LogFile.snapshot()
    W.LogFile.flush()
    tell(p, "log saved: Documents\\Warcraft III\\CustomMapData\\" .. W.LogFile.PATH)
  else
    tell(p, "unknown command, try -ai help")
  end
end

function C.init()
  local t = CreateTrigger()
  for i = 0, bj_MAX_PLAYERS - 1 do
    if GetPlayerController(Player(i)) == MAP_CONTROL_USER then
      TriggerRegisterPlayerChatEvent(t, Player(i), "-ai", false)
    end
  end
  TriggerAddAction(t, function()
    local ok, err = pcall(onChat)
    if not ok then tell(GetTriggerPlayer(), "error: " .. tostring(err)) end
  end)
end
