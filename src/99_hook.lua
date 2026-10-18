-- Hook: replace the melee AI start. Orc computer players get this AI; every
-- other race keeps Blizzard's script until we have a module for it.
local W = WAI

function MeleeStartingAI()
  for index = 0, bj_MAX_PLAYERS - 1 do
    local p = Player(index)
    if GetPlayerSlotState(p) == PLAYER_SLOT_STATE_PLAYING
        and GetPlayerController(p) == MAP_CONTROL_COMPUTER then
      local r = GetPlayerRace(p)
      if r == RACE_ORC then
        local ok, err = pcall(W.Brain.add, p)
        if not ok then
          print("[AI] failed to start for player " .. (index + 1) .. ": " .. tostring(err))
          PickMeleeAI(p, "orc.ai", nil, nil)
        end
      elseif r == RACE_HUMAN then
        PickMeleeAI(p, "human.ai", nil, nil)
      elseif r == RACE_UNDEAD then
        PickMeleeAI(p, "undead.ai", nil, nil)
        RecycleGuardPosition(bj_ghoul[index])
      elseif r == RACE_NIGHTELF then
        PickMeleeAI(p, "elf.ai", nil, nil)
      end
      ShareEverythingWithTeamAI(p)
    end
  end
  W.Brain.start()
end
