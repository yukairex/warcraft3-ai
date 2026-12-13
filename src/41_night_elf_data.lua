-- Night Elf mirror profiles from 33 W3Champions Echo Isles recordings.
local W = WAI
local N = {}
W.NightElf = N
local id = FourCC

N.WORKER = id('ewsp')
N.HALL, N.STRONG, N.FORT = id('etol'), id('etoa'), id('etoe')
N.ALTAR, N.SUPPLY, N.SHOP = id('eate'), id('emow'), id('eden')
N.WAR, N.LORE, N.WIND, N.HUNTRESS_HALL = id('eaom'), id('eaoe'), id('eaow'), id('edob')
N.MINE = id('egol')
N.ARCHER, N.HUNTRESS, N.GLAIVE = id('earc'), id('esen'), id('ebal')
N.DRYAD, N.CLAW, N.BEAR, N.TALON = id('edry'), id('edoc'), id('edcm'), id('edot')
N.CLAW_TRAINING = id('Redc')
N.DH, N.POTM, N.KEEPER, N.WARDEN = id('Edem'), id('Emoo'), id('Ekee'), id('Ewar')
N.ITEM_TP, N.ITEM_HEAL = id('stwp'), id('phea')
N.HEROES = { N.DH, N.POTM, N.KEEPER, N.WARDEN }
N.PRODUCTION = { N.WAR, N.LORE, N.WIND }
N.EXTRA_PRODUCTION = N.LORE
N.SUPPLY_BUFFER = 4
N.CONSUMES_BUILDER = true

-- Gold, lumber, population. Rejected engine orders back off as for Orc.
N.COST = {
  [N.WORKER] = { 60, 0, 1 }, [N.ARCHER] = { 130, 10, 2 },
  [N.HUNTRESS] = { 195, 20, 3 }, [N.GLAIVE] = { 210, 65, 3 },
  [N.DRYAD] = { 145, 60, 3 }, [N.CLAW] = { 255, 80, 4 }, [N.TALON] = { 135, 20, 2 },
  [N.HALL] = { 340, 185, 0 }, [N.STRONG] = { 320, 180, 0 }, [N.FORT] = { 330, 200, 0 },
  [N.ALTAR] = { 180, 50, 0 }, [N.SUPPLY] = { 180, 40, 0 }, [N.SHOP] = { 90, 30, 0 },
  [N.WAR] = { 150, 60, 0 }, [N.LORE] = { 155, 145, 0 },
  [N.WIND] = { 150, 140, 0 }, [N.HUNTRESS_HALL] = { 210, 100, 0 },
  [N.CLAW_TRAINING] = { 100, 50, 0 },
}
N.RESEARCH_NEXT = { [N.CLAW_TRAINING] = { 100, 150, 0 } }
for i = 1, #N.HEROES do N.COST[N.HEROES[i]] = { 425, 100, 5 } end

N.SIZE = {
  [N.HALL] = 160, [N.ALTAR] = 128, [N.SUPPLY] = 96, [N.WAR] = 128,
  [N.LORE] = 128, [N.WIND] = 128, [N.SHOP] = 96, [N.HUNTRESS_HALL] = 128,
}
N.TRAINER = {
  [N.ARCHER] = N.WAR, [N.HUNTRESS] = N.WAR, [N.GLAIVE] = N.WAR,
  [N.DRYAD] = N.LORE, [N.CLAW] = N.LORE, [N.TALON] = N.WIND,
  [N.CLAW_TRAINING] = N.LORE,
  [N.DH] = N.ALTAR, [N.POTM] = N.ALTAR, [N.KEEPER] = N.ALTAR, [N.WARDEN] = N.ALTAR,
}
N.NEEDS_T2 = { [N.LORE] = true, [N.WIND] = true }
N.PREREQUISITE = { [N.HUNTRESS] = N.HUNTRESS_HALL, [N.GLAIVE] = N.HUNTRESS_HALL }
N.COUNT_AS = { [N.CLAW] = N.BEAR }

local burn = { 'AEmb', 'AEev', 'AEmb', 'AEev', 'AEmb', 'AEme', 'AEev', 'AEim', 'AEim', 'AEim' }
local evasion = { 'AEev', 'AEmb', 'AEmb', 'AEev', 'AEmb', 'AEme', 'AEev', 'AEim', 'AEim', 'AEim' }
local immolation = { 'AEim', 'AEmb', 'AEim', 'AEmb', 'AEim', 'AEme', 'AEmb', 'AEev', 'AEev', 'AEev' }
local arrows = { 'AHfa', 'AEar', 'AEar', 'AHfa', 'AEar', 'AEsf', 'AHfa', 'AEst', 'AEst', 'AEst' }
local aura = { 'AEar', 'AHfa', 'AEar', 'AHfa', 'AEar', 'AEsf', 'AHfa', 'AEst', 'AEst', 'AEst' }
local strike = { 'AEsh', 'AEbl', 'AEsh', 'AEfk', 'AEsh', 'AEsv', 'AEfk', 'AEfk', 'AEbl', 'AEbl' }
local knives = { 'AEfk', 'AEbl', 'AEfk', 'AEsh', 'AEfk', 'AEsv', 'AEsh', 'AEsh', 'AEbl', 'AEbl' }
N.SKILLS = {
  [N.DH] = burn, [N.POTM] = arrows, [N.WARDEN] = strike,
  [N.KEEPER] = { 'AEfn', 'AEer', 'AEfn', 'AEer', 'AEfn', 'AEtq', 'AEer', 'AEah', 'AEah', 'AEah' },
}

N.PERSONAS = {
  bears = {
    label = 'Night Elf / Demon Hunter, Bears and Dryads', peons = 14,
    firstHeroes = { { N.DH, 1 } }, heroPlans = { [N.DH] = { { burn, 15 }, { evasion, 14 }, { immolation, 2 } } },
    openingUnit = N.ARCHER, openingLimit = 5, archerLimit = 5,
    expandAfter = 540, attackFood = 27, retreatRatio = 0.65,
    steps = {
      { build = N.ALTAR }, { build = N.SUPPLY }, { build = N.WAR }, { hero = N.DH },
      { food = 15, build = N.SUPPLY, n = 2 }, { build = N.SHOP },
      { food = 18, workers = 9, upgrade = N.STRONG }, { build = N.HUNTRESS_HALL },
      { hero = N.KEEPER, n = 2, support = N.LORE },
      { upgrade = N.FORT, tier = 2 },
      { research = N.CLAW_TRAINING, tier = 2 }, { research = N.CLAW_TRAINING, level = 2, tier = 3 },
      { build = N.LORE, n = 2 },
    },
    comp = { { N.ARCHER, 2 }, { N.DRYAD, 3 }, { N.CLAW, 4 } },
  },
  hunts = {
    label = 'Night Elf / Priestess, Huntresses and Glaives', peons = 13,
    firstHeroes = { { N.POTM, 1 } }, heroPlans = { [N.POTM] = { { arrows, 9 }, { aura, 3 } } },
    openingUnit = N.ARCHER, expandAfter = 300, expandTier = 1, expandFood = 26,
    attackFood = 20, retreatRatio = 0.69, extraProduction = N.WAR,
    steps = {
      { build = N.ALTAR }, { build = N.SUPPLY }, { build = N.WAR }, { hero = N.POTM },
      { build = N.HUNTRESS_HALL }, { food = 15, build = N.SUPPLY, n = 2 },
      { build = N.WAR, n = 2 }, { build = N.SHOP },
    },
    comp = { { N.HUNTRESS, 5 }, { N.GLAIVE, 1 } },
  },
  archers = {
    label = 'Night Elf / Archers into Talons', peons = 13,
    firstHeroes = { { N.POTM, 10 }, { N.KEEPER, 5 }, { N.WARDEN, 2 } },
    heroPlans = { [N.POTM] = { { arrows, 8 }, { aura, 2 } }, [N.WARDEN] = { { strike, 1 }, { knives, 1 } } },
    openingUnit = N.ARCHER, openingLimit = 8, archerLimit = 8,
    expandAfter = 660, attackFood = 24, retreatRatio = 0.68,
    extraProduction = N.WIND,
    steps = {
      { build = N.ALTAR }, { build = N.SUPPLY }, { build = N.WAR }, { hero = N.POTM },
      { food = 15, build = N.SUPPLY, n = 2 }, { food = 18, workers = 9, upgrade = N.STRONG },
      { build = N.SHOP },
      { hero = N.KEEPER, fallback = N.POTM, n = 2, support = N.WIND },
    },
    comp = { { N.ARCHER, 6 }, { N.TALON, 3 } },
  },
}

-- 60 sides with supported altar openers out of 66. Five tavern openers and
-- one side without an identifiable opening do not contribute to the weights.
N.PERSONA_WEIGHTS = { { 'bears', 31 }, { 'hunts', 12 }, { 'archers', 17 } }
