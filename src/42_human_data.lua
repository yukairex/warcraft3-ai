-- Human vs Night Elf profiles from 21 W3Champions Echo Isles games.
local W = WAI
local H = {}
W.Alliance = H
local id = FourCC

H.WORKER, H.MILITIA = id('hpea'), id('hmil')
H.HALL, H.STRONG, H.FORT = id('htow'), id('hkee'), id('hcas')
H.ALTAR, H.SUPPLY, H.SHOP = id('halt'), id('hhou'), id('hvlt')
H.BARRACKS, H.SMITH, H.SANCTUM, H.AVIARY = id('hbar'), id('hbla'), id('hars'), id('hgra')
H.LUMBER_MILL, H.SCOUT_TOWER, H.GUARD_TOWER = id('hlum'), id('hwtw'), id('hgtw')
H.FOOTMAN, H.RIFLE, H.PRIEST, H.SORCERESS = id('hfoo'), id('hrif'), id('hmpr'), id('hsor')
H.BREAKER, H.HAWK, H.GRYPHON = id('hspt'), id('hdhw'), id('hgyr')
H.AM, H.MK, H.BLOOD, H.PALADIN = id('Hamg'), id('Hmkg'), id('Hblm'), id('Hpal')
H.LONG_RIFLES, H.PRIEST_TRAINING = id('Rhri'), id('Rhpt')
H.ITEM_TP, H.ITEM_HEAL, H.ITEM_REGEN = id('stwp'), id('phea'), id('sreg')
H.PRODUCTION, H.EXTRA_PRODUCTION = { H.BARRACKS, H.SANCTUM, H.AVIARY }, H.SANCTUM
H.HEROES = { H.AM, H.MK, H.BLOOD, H.PALADIN }
H.SUPPLY_BUFFER = 4

H.COST = {
  [H.WORKER] = { 75, 0, 1 }, [H.FOOTMAN] = { 135, 0, 2 }, [H.RIFLE] = { 205, 30, 3 },
  [H.PRIEST] = { 135, 10, 2 }, [H.SORCERESS] = { 155, 20, 2 }, [H.BREAKER] = { 215, 30, 3 },
  [H.HAWK] = { 200, 30, 3 }, [H.GRYPHON] = { 280, 70, 4 },
  [H.HALL] = { 385, 205, 0 }, [H.STRONG] = { 320, 210, 0 }, [H.FORT] = { 360, 210, 0 },
  [H.ALTAR] = { 180, 50, 0 }, [H.SUPPLY] = { 80, 20, 0 }, [H.SHOP] = { 130, 30, 0 },
  [H.BARRACKS] = { 160, 60, 0 }, [H.SMITH] = { 140, 60, 0 }, [H.SANCTUM] = { 150, 140, 0 },
  [H.AVIARY] = { 140, 150, 0 }, [H.LUMBER_MILL] = { 120, 0, 0 },
  [H.SCOUT_TOWER] = { 30, 20, 0 }, [H.GUARD_TOWER] = { 70, 50, 0 },
  [H.LONG_RIFLES] = { 75, 125, 0 }, [H.PRIEST_TRAINING] = { 100, 50, 0 },
}
for _, hero in ipairs(H.HEROES) do H.COST[hero] = { 425, 100, 5 } end

H.SIZE = {
  [H.HALL] = 160, [H.ALTAR] = 96, [H.SUPPLY] = 64, [H.SHOP] = 96,
  [H.BARRACKS] = 128, [H.SMITH] = 96, [H.SANCTUM] = 112, [H.AVIARY] = 112,
  [H.SCOUT_TOWER] = 64, [H.LUMBER_MILL] = 96,
}
H.TRAINER = {
  [H.FOOTMAN] = H.BARRACKS, [H.RIFLE] = H.BARRACKS, [H.PRIEST] = H.SANCTUM,
  [H.SORCERESS] = H.SANCTUM, [H.BREAKER] = H.SANCTUM, [H.HAWK] = H.AVIARY, [H.GRYPHON] = H.AVIARY,
  [H.LONG_RIFLES] = H.BARRACKS, [H.PRIEST_TRAINING] = H.SANCTUM,
  [H.AM] = H.ALTAR, [H.MK] = H.ALTAR, [H.BLOOD] = H.ALTAR, [H.PALADIN] = H.ALTAR,
}
H.NEEDS_T2 = { [H.SANCTUM] = true, [H.AVIARY] = true }
H.PREREQUISITE = { [H.RIFLE] = H.SMITH, [H.GRYPHON] = H.FORT }
H.SKILLS = {
  [H.AM] = { 'AHwe', 'AHab', 'AHwe', 'AHab', 'AHwe', 'AHmt', 'AHab', 'AHbz', 'AHbz', 'AHbz' },
  [H.MK] = { 'AHtb', 'AHbh', 'AHtb', 'AHbh', 'AHtb', 'AHav', 'AHbh', 'AHtc', 'AHtc', 'AHtc' },
  [H.BLOOD] = { 'AHdr', 'AHbn', 'AHdr', 'AHfs', 'AHdr', 'AHpx', 'AHfs', 'AHfs', 'AHbn', 'AHbn' },
  [H.PALADIN] = { 'AHhb', 'AHad', 'AHhb', 'AHds', 'AHhb', 'AHre', 'AHad', 'AHad', 'AHds', 'AHds' },
}

H.PERSONAS = {
  rifles = {
    label = 'Human / Archmage, Rifles and Casters', peons = 13,
    firstHeroes = { { H.AM, 1 } }, openingUnit = H.FOOTMAN, openingLimit = 4,
    transitionLimit = 4, expandAfter = 420, attackFood = 23, retreatRatio = 0.68,
    steps = {
      { build = H.ALTAR }, { build = H.SUPPLY }, { build = H.BARRACKS }, { hero = H.AM },
      { food = 15, build = H.SUPPLY, n = 2 }, { workers = 10, upgrade = H.STRONG },
      { build = H.SMITH }, { build = H.SHOP },
      { hero = H.MK, alternatives = { { H.MK, 3 }, { H.BLOOD, 2 }, { H.PALADIN, 1 } }, n = 2, support = H.SANCTUM },
      { research = H.LONG_RIFLES, following = H.RIFLE, tier = 2 },
      { research = H.PRIEST_TRAINING, following = H.PRIEST, tier = 2 },
    },
    comp = { { H.FOOTMAN, 1 }, { H.RIFLE, 6 }, { H.PRIEST, 3 }, { H.SORCERESS, 1 } },
  },
  expand = {
    label = 'Human / Archmage, Fast Expansion', peons = 15,
    firstHeroes = { { H.AM, 1 } }, openingUnit = H.FOOTMAN, transitionLimit = 7,
    expandAfter = 170, expandFood = 18, expandTier = 1, attackFood = 25, retreatRatio = 0.66,
    steps = {
      { build = H.ALTAR }, { build = H.SUPPLY }, { build = H.BARRACKS }, { hero = H.AM },
      { food = 15, build = H.SUPPLY, n = 2 }, { build = H.SHOP },
      { expandBy = 370, upgrade = H.STRONG }, { build = H.SMITH },
      { hero = H.MK, n = 2, support = H.SANCTUM },
      { research = H.LONG_RIFLES, following = H.RIFLE, tier = 2 },
      { research = H.PRIEST_TRAINING, following = H.PRIEST, tier = 2 },
      { build = H.SANCTUM, n = 2 },
    },
    comp = { { H.FOOTMAN, 2 }, { H.RIFLE, 5 }, { H.PRIEST, 3 }, { H.SORCERESS, 1 }, { H.BREAKER, 1 } },
  },
  mountain = {
    label = 'Human / Mountain King, Fast Expansion into Air', peons = 16,
    firstHeroes = { { H.MK, 1 } }, openingUnit = H.FOOTMAN, transitionLimit = 6,
    expandAfter = 165, expandFood = 17, expandTier = 1, attackFood = 26, retreatRatio = 0.69,
    extraProduction = H.AVIARY,
    steps = {
      { build = H.ALTAR }, { build = H.SUPPLY }, { build = H.BARRACKS }, { hero = H.MK },
      { food = 15, build = H.SUPPLY, n = 2 }, { build = H.SHOP },
      { expandBy = 395, upgrade = H.STRONG }, { build = H.SMITH },
      { hero = H.BLOOD, alternatives = { { H.BLOOD, 2 }, { H.AM, 1 } }, n = 2, support = H.AVIARY },
      { build = H.SANCTUM }, { upgrade = H.FORT, tier = 2 }, { build = H.AVIARY, n = 2 },
    },
    comp = { { H.FOOTMAN, 1 }, { H.RIFLE, 3 }, { H.PRIEST, 2 }, { H.HAWK, 3 }, { H.GRYPHON, 3 } },
  },
}
-- Early expansion means a Town Hall order before six minutes. The 11
-- remaining sides all opened Archmage and began Keep before 3:21.
H.PERSONA_WEIGHTS = { { 'rifles', 11 }, { 'expand', 7 }, { 'mountain', 3 } }
