-- Orc data: ids, costs, build orders, personas, hero skill plans.
-- Anything here can be wrong for a given patch without breaking the AI:
-- a rejected order just marks the thing unavailable for a while.
local W = WAI
local O = {}
W.Orc = O

local id = FourCC

O.PEON      = id('opeo')
O.HALL      = id('ogre')
O.STRONG    = id('ostr')
O.FORT      = id('ofrt')
O.BURROW    = id('otrb')
O.ALTAR     = id('oalt')
O.BARRACKS  = id('obar')
O.WARMILL   = id('ofor')
O.LOUNGE    = id('ovln')
O.LODGE     = id('osld')
O.BEAST     = id('obea')
O.TOTEM     = id('otto')
O.TOWER     = id('owtw')

O.GRUNT     = id('ogru')
O.HUNTER    = id('ohun')
O.DEMO      = id('ocat')
O.RAIDER    = id('orai')
O.KODO      = id('okod')
O.SHAMAN    = id('oshm')
O.DOCTOR    = id('odoc')
O.TAUREN    = id('otau')

O.BM = id('Obla'); O.FS = id('Ofar'); O.TC = id('Otch'); O.SH = id('Oshd')
O.WORKER, O.SUPPLY, O.SHOP = O.PEON, O.BURROW, O.LOUNGE
O.HEROES = { O.BM, O.FS, O.SH, O.TC }
O.PRODUCTION = { O.BARRACKS, O.BEAST, O.LODGE }
O.EXTRA_PRODUCTION = O.BEAST

-- gold, lumber, food
O.COST = {
  [O.PEON] = { 75, 0, 1 },     [O.GRUNT] = { 200, 0, 3 },  [O.HUNTER] = { 135, 20, 2 },
  [O.DEMO] = { 220, 50, 4 },   [O.RAIDER] = { 180, 40, 3 }, [O.KODO] = { 255, 60, 4 },
  [O.SHAMAN] = { 130, 20, 2 }, [O.DOCTOR] = { 145, 25, 2 }, [O.TAUREN] = { 280, 80, 5 },
  [O.BM] = { 425, 100, 5 }, [O.FS] = { 425, 100, 5 }, [O.TC] = { 425, 100, 5 }, [O.SH] = { 425, 100, 5 },
  [O.BURROW] = { 160, 40, 0 }, [O.ALTAR] = { 180, 50, 0 }, [O.BARRACKS] = { 180, 50, 0 },
  [O.WARMILL] = { 205, 0, 0 }, [O.LOUNGE] = { 130, 30, 0 }, [O.LODGE] = { 150, 150, 0 },
  [O.BEAST] = { 145, 140, 0 }, [O.TOTEM] = { 135, 155, 0 }, [O.TOWER] = { 110, 80, 0 },
  [O.HALL] = { 385, 185, 0 },  [O.STRONG] = { 315, 190, 0 }, [O.FORT] = { 325, 360, 0 },
  [id('Roen')] = { 75, 125, 0 },  -- ensnare
}

-- Footprint half-size used by the placement search (map units).
O.SIZE = {
  [O.BURROW] = 96, [O.ALTAR] = 128, [O.BARRACKS] = 128, [O.WARMILL] = 128,
  [O.LOUNGE] = 96, [O.LODGE] = 128, [O.BEAST] = 128, [O.TOTEM] = 128,
  [O.TOWER] = 64, [O.HALL] = 160,
}

-- Which building trains what.
O.TRAINER = {
  [O.PEON] = O.HALL, [O.GRUNT] = O.BARRACKS, [O.HUNTER] = O.BARRACKS, [O.DEMO] = O.BARRACKS,
  [O.RAIDER] = O.BEAST, [O.KODO] = O.BEAST, [O.SHAMAN] = O.LODGE, [O.DOCTOR] = O.LODGE,
  [O.TAUREN] = O.TOTEM,
  [O.BM] = O.ALTAR, [O.FS] = O.ALTAR, [O.TC] = O.ALTAR, [O.SH] = O.ALTAR,
  [id('Roen')] = O.BEAST,
}

-- Units that need tier 2 (stronghold) before their building can exist.
O.NEEDS_T2 = { [O.BEAST] = true, [O.LODGE] = true, [O.TOTEM] = true }
O.PREREQUISITE = { [O.KODO] = O.WARMILL, [O.HUNTER] = O.WARMILL }

O.BLADE_SKILLS = {
  windwalk = { 'AOwk', 'AOcr', 'AOwk', 'AOcr', 'AOwk', 'AOww', 'AOcr', 'AOmi', 'AOmi', 'AOmi' },
  mirror = { 'AOmi', 'AOcr', 'AOmi', 'AOcr', 'AOmi', 'AOww', 'AOcr', 'AOwk', 'AOwk', 'AOwk' },
  critical = { 'AOcr', 'AOwk', 'AOwk', 'AOcr', 'AOwk', 'AOww', 'AOcr', 'AOmi', 'AOmi', 'AOmi' },
}
O.SKILLS = {
  [O.BM] = O.BLADE_SKILLS.windwalk,
  [O.FS] = { 'AOsf', 'AOcl', 'AOsf', 'AOcl', 'AOsf', 'AOeq', 'AOcl', 'AOfs', 'AOfs', 'AOfs' },
  [O.SH] = { 'AOhx', 'AOhw', 'AOhw', 'AOhx', 'AOhw', 'AOvd', 'AOhx', 'AOsw', 'AOsw', 'AOsw' },
  [O.TC] = { 'AOsh', 'AOws', 'AOsh', 'AOae', 'AOsh', 'AOre', 'AOws', 'AOae', 'AOws', 'AOae' },
}

-- Build orders. Steps run in sequence; each waits for its food threshold.
--   build = structure to ensure `n` of     hero = altar hero to ensure as hero #n
--   upgrade = hall tier                    research = tech code
-- After the list is done the macro loop takes over (supply, production, tech).
O.PERSONAS = {
  -- A few Grunts into quick tech, Shadow Hunter, Raiders and Kodos.
  standard = {
    label = "Blademaster / quick tech",
    peons = 14,
    firstHeroes = { { O.BM, 1 } },
    bladeSkills = { { "windwalk", 29 }, { "mirror", 12 }, { "critical", 5 } },
    openingUnit = O.GRUNT, openingLimit = 3, expandAfter = 480,
    steps = {
      { food = 5,  build = O.ALTAR, n = 1 },
      { food = 6,  build = O.BURROW, n = 1 },
      { food = 7,  build = O.BARRACKS, n = 1 },
      { hero = O.BM, n = 1 },
      { food = 14, build = O.BURROW, n = 2 },
      { food = 13, build = O.LOUNGE, n = 1 },
      { food = 21, upgrade = O.STRONG },
      { hero = O.SH, n = 2, support = O.BEAST },
      { research = id('Roen') },
      { build = O.WARMILL, n = 1 },
    },
    comp = { { O.GRUNT, 3 }, { O.RAIDER, 3 }, { O.KODO, 1 } },
    harass = true, attackFood = 30, retreatRatio = 0.65,
  },
  -- Headhunters are the army core. Add caster support before a late Kodo.
  hunters = {
    label = "Headhunters / Shamans",
    peons = 14,
    firstHeroes = { { O.BM, 7 }, { O.FS, 2 } },
    bladeSkills = { { "mirror", 1 } },
    openingUnit = O.HUNTER, openingLimit = 5, expandAfter = 720,
    steps = {
      { food = 5, build = O.ALTAR, n = 1 },
      { food = 6, build = O.BURROW, n = 1 },
      { food = 7, build = O.BARRACKS, n = 1 },
      { build = O.WARMILL, n = 1 },
      { hero = O.BM, n = 1 },
      { food = 14, build = O.BURROW, n = 2 },
      { food = 18, upgrade = O.STRONG },
      { build = O.LOUNGE, n = 1 },
      { hero = O.SH, n = 2, support = O.LODGE },
      { food = 42, build = O.BEAST, n = 1 },
    },
    comp = { { O.HUNTER, 5 }, { O.SHAMAN, 2 }, { O.KODO, 1 } },
    harass = false, attackFood = 30, retreatRatio = 0.68,
  },
  -- Manual option for the original two-Barracks pressure.
  rush = {
    label = "Grunt rush",
    peons = 13,
    firstHeroes = { { O.BM, 1 } },
    openingUnit = O.GRUNT,
    steps = {
      { food = 5,  build = O.ALTAR, n = 1 },
      { food = 6,  build = O.BURROW, n = 1 },
      { food = 7,  build = O.BARRACKS, n = 1 },
      { hero = O.BM, n = 1 },
      { food = 13, build = O.BURROW, n = 2 },
      { food = 15, build = O.BARRACKS, n = 2 },
      { food = 18, build = O.LOUNGE, n = 1 },
      { food = 24, build = O.WARMILL, n = 1 },
    },
    comp = { { O.GRUNT, 5 }, { O.HUNTER, 1 } },
    harass = false, attackFood = 20, retreatRatio = 0.5,
  },
  -- Far Seer and wolves lead Grunts into Raider and Ensnare play.
  macro = {
    label = "Far Seer / Raiders",
    peons = 14,
    firstHeroes = { { O.FS, 1 } },
    openingUnit = O.GRUNT, openingLimit = 4, expandAfter = 420,
    steps = {
      { food = 5,  build = O.ALTAR, n = 1 },
      { food = 6,  build = O.BURROW, n = 1 },
      { food = 7,  build = O.BARRACKS, n = 1 },
      { hero = O.FS, n = 1 },
      { food = 14, build = O.BURROW, n = 2 },
      { food = 16, build = O.LOUNGE, n = 1 },
      { food = 22, upgrade = O.STRONG },
      { hero = O.SH, n = 2, support = O.BEAST },
      { research = id('Roen') },
      { food = 38, build = O.WARMILL, n = 1 },
    },
    comp = { { O.GRUNT, 4 }, { O.RAIDER, 4 }, { O.KODO, 1 } },
    harass = false, attackFood = 33, retreatRatio = 0.7,
  },
}
-- Counts from 59 Echo Isles Orc vs Night Elf ladder replays.
O.PERSONA_WEIGHTS = { { "standard", 46 }, { "hunters", 9 }, { "macro", 4 } }

-- Shop items: id, gold, uses
O.ITEM_TP      = id('stwp')
O.ITEM_HEAL    = id('phea')  -- potion of healing
O.ITEM_SALVE   = id('hslv')  -- healing salve
O.ITEM_MANA    = id('pman')
