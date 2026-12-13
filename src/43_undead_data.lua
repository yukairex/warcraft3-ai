-- Melee baseline for the shared tactics, with the Ghoul opening seen in
-- the available Undead vs Night Elf games.
local W = WAI
local U = {}
W.Undead = U
local id = FourCC

U.WORKER, U.WOOD_WORKER, U.MINE = id('uaco'), id('ugho'), id('ugol')
U.HALL, U.STRONG, U.FORT = id('unpl'), id('unp1'), id('unp2')
U.ALTAR, U.SUPPLY, U.SHOP = id('uaod'), id('uzig'), id('utom')
U.CRYPT, U.GRAVEYARD, U.SLAUGHTER = id('usep'), id('ugrv'), id('uslh')
U.GHOUL, U.FIEND, U.STATUE = U.WOOD_WORKER, id('ucry'), id('uobs')
U.DK, U.LICH = id('Udea'), id('Ulic')
U.FRENZY = id('Rugf')
U.ITEM_TP, U.ITEM_HEAL = id('stwp'), id('phea')
U.HEROES = { U.DK, U.LICH }
U.PRODUCTION, U.EXTRA_PRODUCTION = { U.CRYPT, U.SLAUGHTER }, U.SLAUGHTER
U.RELEASE_BUILDER = true
U.WOOD_TARGET = 5
U.SUPPLY_BUFFER = 4

U.COST = {
  [U.WORKER] = { 75, 0, 1 }, [U.GHOUL] = { 120, 0, 2 },
  [U.FIEND] = { 215, 40, 3 }, [U.STATUE] = { 200, 35, 3 },
  [U.DK] = { 425, 100, 5 }, [U.LICH] = { 425, 100, 5 },
  [U.MINE] = { 255, 220, 0 }, [U.HALL] = { 255, 0, 0 },
  [U.STRONG] = { 320, 210, 0 }, [U.FORT] = { 325, 230, 0 },
  [U.CRYPT] = { 200, 50, 0 }, [U.ALTAR] = { 180, 50, 0 },
  [U.SUPPLY] = { 150, 50, 0 }, [U.SHOP] = { 130, 30, 0 },
  [U.GRAVEYARD] = { 215, 0, 0 }, [U.SLAUGHTER] = { 140, 135, 0 },
  [U.FRENZY] = { 100, 150, 0 },
}
U.SIZE = {
  [U.HALL] = 160, [U.MINE] = 128, [U.CRYPT] = 112, [U.ALTAR] = 96,
  [U.SUPPLY] = 80, [U.SHOP] = 80, [U.GRAVEYARD] = 112, [U.SLAUGHTER] = 112,
}
U.TRAINER = {
  [U.DK] = U.ALTAR, [U.LICH] = U.ALTAR, [U.GHOUL] = U.CRYPT,
  [U.FIEND] = U.CRYPT, [U.STATUE] = U.SLAUGHTER, [U.FRENZY] = U.CRYPT,
}
U.NEEDS_T2 = { [U.SLAUGHTER] = true }
U.PREREQUISITE = { [U.FIEND] = U.GRAVEYARD }
U.SKILLS = {
  [U.DK] = { 'AUdc', 'AUau', 'AUdc', 'AUau', 'AUdc', 'AUan', 'AUau', 'AUdp', 'AUdp', 'AUdp' },
  [U.LICH] = { 'AUfn', 'AUfu', 'AUfn', 'AUfu', 'AUfn', 'AUdd', 'AUfu', 'AUdr', 'AUdr', 'AUdr' },
}
U.PERSONAS = {
  ghouls = {
    label = 'Undead / Death Knight, Ghouls and Fiends', peons = 5,
    firstHeroes = { { U.DK, 1 } }, openingUnit = U.GHOUL, transitionLimit = 5,
    attackFood = 23, retreatRatio = .68, expandAfter = 420,
    steps = {
      { build = U.CRYPT }, { build = U.ALTAR }, { build = U.SUPPLY }, { hero = U.DK },
      { build = U.SHOP }, { build = U.SUPPLY, n = 2 },
      { workers = 5, woodWorkers = 3, upgrade = U.STRONG }, { build = U.GRAVEYARD },
      { hero = U.LICH, n = 2, support = U.SLAUGHTER },
      { upgrade = U.FORT, following = U.STATUE, tier = 2 }, { research = U.FRENZY, tier = 3 },
    },
    comp = { { U.GHOUL, 3 }, { U.FIEND, 5 }, { U.STATUE, 2 } },
  },
}
U.PERSONA_WEIGHTS = { { 'ghouls', 1 } }
