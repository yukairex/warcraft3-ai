-- Connect every playable melee race to the shared tactics.
local W = WAI

local function startCustom(p, race, fallback)
  local ok, err = pcall(W.Brain.add, p, race)
  if not ok then
    print("[AI] failed to start for player " .. (GetPlayerId(p) + 1) .. ": " .. tostring(err))
    PickMeleeAI(p, fallback, nil, nil)
  end
end

function MeleeStartingAI()
  for index = 0, bj_MAX_PLAYERS - 1 do
    local p = Player(index)
    if GetPlayerSlotState(p) == PLAYER_SLOT_STATE_PLAYING
        and GetPlayerController(p) == MAP_CONTROL_COMPUTER then
      local r = GetPlayerRace(p)
      if r == RACE_ORC then
        startCustom(p, W.Orc, "orc.ai")
      elseif r == RACE_HUMAN then
        startCustom(p, W.Alliance, "human.ai")
      elseif r == RACE_UNDEAD then
        startCustom(p, W.Undead, "undead.ai")
      elseif r == RACE_NIGHTELF then
        startCustom(p, W.NightElf, "elf.ai")
      end
      ShareEverythingWithTeamAI(p)
    end
  end
  W.Brain.start()
end
