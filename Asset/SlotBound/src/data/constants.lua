local M = {}
M.virtual = { W = 640, H = 360 }
M.vfx = {
  earthquake = {
    magnitude = 6,
    duration = 5.0,
    visualDuration = 2.0,
    floatDuration = 1.2,
    frameTime = 0.05
  }
}
M.colors = {
  -- Background color (hex #2e222f)
  bg = {0.18, 0.13, 0.18},
  panel = {0.14, 0.16, 0.22},
  panelDark = {0.11, 0.12, 0.17},
  -- Slot/Roulette inner background (soft off-white with slight purple tint to match #2e222f)
  reelBg = {0.93, 0.90, 0.95}, -- #EDE6F3
  accent = {0.95, 0.77, 0.17},
  grid = {0.85, 0.88, 0.93},
  text = {0.92, 0.94, 0.97},
  subtle = {1,1,1,0.2},
}
-- UI display preferences (purely visual; does not affect gameplay math)
M.ui = {
  aspd = {
    -- Player-facing ASPD score. Keep integers but exaggerate deltas relative to internal.
    -- internalScale bumped to 0.30; using displayScale=20 keeps the UI delta ≈6× internal.
    displayScale = 20
  },
  -- Localizable UI labels
  labels = {
    -- Text shown when absorb progress is capped at max rank
    maxAbsorbText = 'MAX'
  }
}
M.imprint = {
  slots = {
    normal = 1,
    advanced = 2,
    rare = 3,
    legendary = 4,
    prism = 5,
  },
  definitions = {
    fortify = {
      id = 'fortify',
      name = '견고함',
      tag = 'buff',
      condition = '상시',
      shortDesc = '피해감소',
      icon = 'src/sprites/icons/imprinticons/01Fortify.png',
      levels = {
        { stats = { damageReduction = 0.15 }, desc = '받는 피해 15% 감소', shortDesc = '피해감소' },
        { stats = { damageReduction = 0.22 }, desc = '받는 피해 22% 감소', shortDesc = '피해감소' },
        { stats = { damageReduction = 0.27 }, desc = '받는 피해 27% 감소', shortDesc = '피해감소' },
        { stats = { damageReduction = 0.31 }, desc = '받는 피해 31% 감소', shortDesc = '피해감소' },
        { stats = { damageReduction = 0.34 }, desc = '받는 피해 34% 감소', shortDesc = '피해감소' },
      }
    },
    pierce = {
      id = 'pierce',
      name = '관통',
      tag = 'buff',
      condition = '기본 공격 시',
      shortDesc = '공격관통',
      icon = 'src/sprites/icons/imprinticons/01Pierce.png',
      levels = {
        { stats = { maxPierceTargets = 1 }, desc = '기본 공격이 최대 1명 추가 관통', shortDesc = '공격관통' },
        { stats = { maxPierceTargets = 2 }, desc = '기본 공격이 최대 2명 추가 관통', shortDesc = '공격관통' },
        { stats = { maxPierceTargets = 3 }, desc = '기본 공격이 최대 3명 추가 관통', shortDesc = '공격관통' },
        { stats = { maxPierceTargets = 4 }, desc = '기본 공격이 최대 4명 추가 관통', shortDesc = '공격관통' },
        { stats = { maxPierceTargets = 5 }, desc = '기본 공격이 최대 5명 추가 관통', shortDesc = '공격관통' },
      }
    },
    brace = {
      id = 'brace',
      name = '굳히기',
      tag = 'buff',
      condition = '공격시',
      shortDesc = '공격강화',
      icon = 'src/sprites/icons/imprinticons/01Brace.png',
      levels = {
          { stats = { nextHitDamageMult = 1.25, afterAttackDelay = 0.25 }, desc = '기본 공격 후 기를 모아, 다음 기본 공격 피해 +25%', shortDesc = '공격강화' },
          { stats = { nextHitDamageMult = 1.35, afterAttackDelay = 0.25 }, desc = '기본 공격 후 기를 모아, 다음 기본 공격 피해 +35%', shortDesc = '공격강화' },
          { stats = { nextHitDamageMult = 1.50, afterAttackDelay = 0.25 }, desc = '기본 공격 후 기를 모아, 다음 기본 공격 피해 +50%', shortDesc = '공격강화' },
          { stats = { nextHitDamageMult = 1.65, afterAttackDelay = 0.25 }, desc = '기본 공격 후 기를 모아, 다음 기본 공격 피해 +65%', shortDesc = '공격강화' },
          { stats = { nextHitDamageMult = 1.80, afterAttackDelay = 0.25 }, desc = '기본 공격 후 기를 모아, 다음 기본 공격 피해 +80%', shortDesc = '공격강화' },
      }
    },
    volley = {
      id = 'volley',
      name = '연사',
      tag = 'spawn',
      condition = '3번째 공격마다',
      shortDesc = '공격추가',
      icon = 'src/sprites/icons/imprinticons/01Volley.png',
      levels = {
        { stats = { every = 3, extraHitFrac = 0.40 }, desc = '3번째 기본 공격마다 동일 대상에게 40% 피해로 즉시 한번 더 기본 공격', shortDesc = '공격추가' },
        { stats = { every = 3, extraHitFrac = 0.60 }, desc = '3번째 기본 공격마다 동일 대상에게 60% 피해로 즉시 한번 더 기본 공격', shortDesc = '공격추가' },
        { stats = { every = 3, extraHitFrac = 0.80 }, desc = '3번째 기본 공격마다 동일 대상에게 80% 피해로 즉시 한번 더 기본 공격', shortDesc = '공격추가' },
        { stats = { every = 3, extraHitFrac = 1.00 }, desc = '3번째 기본 공격마다 동일 대상에게 100% 피해로 즉시 한번 더 기본 공격', shortDesc = '공격추가' },
        { stats = { every = 3, extraHitFrac = 1.30 }, desc = '3번째 기본 공격마다 동일 대상에게 130% 피해로 즉시 한번 더 기본 공격', shortDesc = '공격추가' },
      }
    },
    blind = {
      id = 'blind',
      name = '실명',
      tag = 'buff',
      condition = '공격시 16%',
      shortDesc = '공격무효',
      icon = 'src/sprites/icons/imprinticons/02Blind.png',
      levels = {
        { stats = { chance = 0.16, blindDur = 0.4, icd = 2.0 }, desc = '공격 시 16% 확률로 대상 적이 실명 상태가 되어 0.4초간 공격이 빗나간다', shortDesc = '공격무효' },
        { stats = { chance = 0.16, blindDur = 0.6, icd = 2.0 }, desc = '공격 시 16% 확률로 대상 적이 실명 상태가 되어 0.6초간 공격이 빗나간다', shortDesc = '공격무효' },
        { stats = { chance = 0.16, blindDur = 0.8, icd = 2.0 }, desc = '공격 시 16% 확률로 대상 적이 실명 상태가 되어 0.8초간 공격이 빗나간다', shortDesc = '공격무효' },
        { stats = { chance = 0.16, blindDur = 1.0, icd = 2.0 }, desc = '공격 시 16% 확률로 대상 적이 실명 상태가 되어 1.0초간 공격이 빗나간다', shortDesc = '공격무효' },
        { stats = { chance = 0.16, blindDur = 1.3, icd = 2.0 }, desc = '공격 시 16% 확률로 대상 적이 실명 상태가 되어 1.3초간 공격이 빗나간다', shortDesc = '공격무효' },
      }
    },
    transfer = {
      id = 'transfer',
      name = '전이',
      tag = 'buff',
      condition = '공격시',
      shortDesc = '피해전이',
      icon = 'src/sprites/icons/imprinticons/01Diffusion.png',
      levels = {
        { stats = { spreadFrac = 0.40, spreadTargets = 1, spreadRange = 36 }, desc = '공격 시, 주변의 다른 적 1명에게 공격의 40% 피해가 번진다', shortDesc = '피해전이' },
        { stats = { spreadFrac = 0.40, spreadTargets = 1, spreadRange = 36 }, desc = '공격 시, 주변의 다른 적 1명에게 공격의 40% 피해가 번진다', shortDesc = '피해전이' },
        { stats = { spreadFrac = 0.40, spreadTargets = 2, spreadRange = 36 }, desc = '공격 시, 주변의 다른 적 2명에게 공격의 40% 피해가 번진다', shortDesc = '피해전이' },
        { stats = { spreadFrac = 0.40, spreadTargets = 2, spreadRange = 36 }, desc = '공격 시, 주변의 다른 적 2명에게 공격의 40% 피해가 번진다', shortDesc = '피해전이' },
        { stats = { spreadFrac = 0.40, spreadTargets = 3, spreadRange = 36 }, desc = '공격 시, 주변의 다른 적 3명에게 공격의 40% 피해가 번진다', shortDesc = '피해전이' },
      }
    },
    overdrive = {
      id = 'overdrive',
      name = '오버드라이브',
      tag = 'buff',
      condition = '적 처치 후',
      shortDesc = '격파강화',
      icon = 'src/sprites/icons/imprinticons/01Overdrive.png',
      levels = {
        { stats = { killDamageBoost = 0.75 }, desc = '적 처치 시, 다음 기본 공격 피해 +75%', shortDesc = '격파강화' },
        { stats = { killDamageBoost = 1.00 }, desc = '적 처치 시, 다음 기본 공격 피해 +100%', shortDesc = '격파강화' },
        { stats = { killDamageBoost = 1.25 }, desc = '적 처치 시, 다음 기본 공격 피해 +125%', shortDesc = '격파강화' },
        { stats = { killDamageBoost = 1.50 }, desc = '적 처치 시, 다음 기본 공격 피해 +150%', shortDesc = '격파강화' },
        { stats = { killDamageBoost = 1.75 }, desc = '적 처치 시, 다음 기본 공격 피해 +175%', shortDesc = '격파강화' },
      }
    },
    relentless = {
      id = 'relentless',
      name = '집요함',
      tag = 'buff',
      condition = '공격시',
      shortDesc = '연타가속',
      icon = 'src/sprites/icons/imprinticons/01Relentless.png',
      levels = {
        { stats = { aspdPerStack = 0.04, maxStacks = 4, resetAfter = 0.50 }, desc = '연속 공격마다 공격 속도 +4% (최대 4중첩)', shortDesc = '연타가속' },
        { stats = { aspdPerStack = 0.05, maxStacks = 4, resetAfter = 0.50 }, desc = '연속 공격마다 공격 속도 +5% (최대 4중첩)', shortDesc = '연타가속' },
        { stats = { aspdPerStack = 0.05, maxStacks = 5, resetAfter = 0.50 }, desc = '연속 공격마다 공격 속도 +5% (최대 5중첩)', shortDesc = '연타가속' },
        { stats = { aspdPerStack = 0.06, maxStacks = 5, resetAfter = 0.50 }, desc = '연속 공격마다 공격 속도 +6% (최대 5중첩)', shortDesc = '연타가속' },
        { stats = { aspdPerStack = 0.06, maxStacks = 6, resetAfter = 0.50 }, desc = '연속 공격마다 공격 속도 +6% (최대 6중첩)', shortDesc = '연타가속' },
      }
    },
    bash = {
      id = 'bash',
      name = '충격타',
      tag = 'buff',
      condition = '공격시 18%',
      shortDesc = '기절',
      icon = 'src/sprites/icons/imprinticons/02Bash.png',
      levels = {
        { stats = { chance = 0.18, stunDur = 0.5, icd = 2.0 }, desc = '공격 시 18% 확률로 대상을 0.5초간 기절', shortDesc = '기절' },
        { stats = { chance = 0.18, stunDur = 0.7, icd = 2.0 }, desc = '공격 시 18% 확률로 대상을 0.7초간 기절', shortDesc = '기절' },
        { stats = { chance = 0.18, stunDur = 0.9, icd = 2.0 }, desc = '공격 시 18% 확률로 대상을 0.9초간 기절', shortDesc = '기절' },
        { stats = { chance = 0.18, stunDur = 1.1, icd = 2.0 }, desc = '공격 시 18% 확률로 대상을 1.1초간 기절', shortDesc = '기절' },
        { stats = { chance = 0.18, stunDur = 1.3, icd = 2.0 }, desc = '공격 시 18% 확률로 대상을 1.3초간 기절', shortDesc = '기절' },
      }
    },
    knockback = {
      id = 'knockback',
      name = '넉백',
      tag = 'body',
      condition = '공격시 22%',
      shortDesc = '밀쳐내기',
      icon = 'src/sprites/icons/imprinticons/02Knockback.png',
      levels = {
        { stats = { chance = 0.22, knockbackDist = 20, icd = 1.5 }, desc = '공격 시 22% 확률로 대상 적을 살짝 밀쳐낸다', shortDesc = '밀쳐내기' },
        { stats = { chance = 0.22, knockbackDist = 28, icd = 1.5 }, desc = '공격 시 22% 확률로 대상 적을 확실히 밀쳐낸다', shortDesc = '밀쳐내기' },
        { stats = { chance = 0.22, knockbackDist = 36, icd = 1.5 }, desc = '공격 시 22% 확률로 대상 적을 크게 밀쳐낸다', shortDesc = '밀쳐내기' },
        { stats = { chance = 0.22, knockbackDist = 45, icd = 1.5 }, desc = '공격 시 22% 확률로 대상 적을 강하게 밀쳐낸다', shortDesc = '밀쳐내기' },
        { stats = { chance = 0.22, knockbackDist = 55, icd = 1.5 }, desc = '공격 시 22% 확률로 대상 적을 멀리 밀쳐낸다', shortDesc = '밀쳐내기' },
      }
    },
    poison = {
      id = 'poison',
      name = '독',
      tag = 'buff',
      condition = '공격시',
      shortDesc = '맹독',
      icon = 'src/sprites/icons/imprinticons/02Poison.png',
      levels = {
        { stats = { chance = 0.25, duration = 2.0, maxHPFrac = 0.012, maxStacks = 1, tickInterval = 0.5 }, desc = '공격 시 25% 확률로 독을 부여한다 (2초 지속)', shortDesc = '맹독' },
        { stats = { chance = 0.25, duration = 2.5, maxHPFrac = 0.012, maxStacks = 1, tickInterval = 0.5 }, desc = '공격 시 25% 확률로 독을 부여한다 (2.5초 지속)', shortDesc = '맹독' },
        { stats = { chance = 0.25, duration = 3.0, maxHPFrac = 0.012, maxStacks = 1, tickInterval = 0.5 }, desc = '공격 시 25% 확률로 독을 부여한다 (3초 지속)', shortDesc = '맹독' },
        { stats = { chance = 0.25, duration = 4.0, maxHPFrac = 0.012, maxStacks = 1, tickInterval = 0.5 }, desc = '공격 시 25% 확률로 독을 부여한다 (4초 지속)', shortDesc = '맹독' },
        { stats = { chance = 0.25, duration = 5.0, maxHPFrac = 0.012, maxStacks = 1, tickInterval = 0.5 }, desc = '공격 시 25% 확률로 독을 부여한다 (5초 지속)', shortDesc = '맹독' },
      }
    },
    block = {
      id = 'block',
      name = '블록',
      tag = 'buff',
      condition = '상시',
      shortDesc = '공격차단',
      icon = 'src/sprites/icons/imprinticons/02Block.png',
      levels = {
        { stats = { blockProb = 0.15 }, desc = '피격 시 15% 확률로 공격을 막아낸다', shortDesc = '공격차단' },
        { stats = { blockProb = 0.18 }, desc = '피격 시 18% 확률로 공격을 막아낸다', shortDesc = '공격차단' },
        { stats = { blockProb = 0.22 }, desc = '피격 시 22% 확률로 공격을 막아낸다', shortDesc = '공격차단' },
        { stats = { blockProb = 0.26 }, desc = '피격 시 26% 확률로 공격을 막아낸다', shortDesc = '공격차단' },
        { stats = { blockProb = 0.30 }, desc = '피격 시 30% 확률로 공격을 막아낸다', shortDesc = '공격차단' },
      }
    },
    lifesteal = {
      id = 'lifesteal',
      name = '흡혈',
      tag = 'buff',
      condition = '상시',
      shortDesc = '체력흡혈',
      icon = 'src/sprites/icons/imprinticons/02Lifesteal.png',
      levels = {
        { stats = { stealFrac = 0.06 }, desc = '공격으로 준 피해의 6%를 체력으로 회복한다', shortDesc = '체력흡혈' },
        { stats = { stealFrac = 0.08 }, desc = '공격으로 준 피해의 8%를 체력으로 회복한다', shortDesc = '체력흡혈' },
        { stats = { stealFrac = 0.10 }, desc = '공격으로 준 피해의 10%를 체력으로 회복한다', shortDesc = '체력흡혈' },
        { stats = { stealFrac = 0.12 }, desc = '공격으로 준 피해의 12%를 체력으로 회복한다', shortDesc = '체력흡혈' },
        { stats = { stealFrac = 0.15 }, desc = '공격으로 준 피해의 15%를 체력으로 회복한다', shortDesc = '체력흡혈' },
      }
    },
    self_destruct = {
      id = 'self_destruct',
      name = '자폭',
      tag = 'body',
      condition = '사망시',
      shortDesc = '대폭발',
      icon = 'src/sprites/icons/imprinticons/03SelfDestruct.png',
      levels = {
        { stats = { atkDamageFrac = 2.00 }, desc = '사망 시 폭발하여 주변 적 각각에게 자신의 최대 ATK의 200% 피해를 준다', shortDesc = '대폭발' },
        { stats = { atkDamageFrac = 2.20 }, desc = '사망 시 폭발하여 주변 적 각각에게 자신의 최대 ATK의 220% 피해를 준다', shortDesc = '대폭발' },
        { stats = { atkDamageFrac = 2.50 }, desc = '사망 시 폭발하여 주변 적 각각에게 자신의 최대 ATK의 250% 피해를 준다', shortDesc = '대폭발' },
        { stats = { atkDamageFrac = 2.90 }, desc = '사망 시 폭발하여 주변 적 각각에게 자신의 최대 ATK의 290% 피해를 준다', shortDesc = '대폭발' },
        { stats = { atkDamageFrac = 3.40 }, desc = '사망 시 폭발하여 주변 적 각각에게 자신의 최대 ATK의 340% 피해를 준다', shortDesc = '대폭발' },
      }
    },
    fear = {
      id = 'fear',
      name = '공포',
      tag = 'body',
      condition = '공격 적중시',
      shortDesc = '공포도주',
      icon = 'src/sprites/icons/imprinticons/03Fear.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/fireskeleton.png',
      levels = {
        { stats = { chance = 0.12, duration = 0.8 }, desc = '공격 시 12% 확률로 적을 공포 상태로 만들어 잠시 뒤로 도망치게 한다', shortDesc = '공포도주' },
        { stats = { chance = 0.14, duration = 0.8 }, desc = '공격 시 14% 확률로 적을 공포 상태로 만들어 잠시 뒤로 도망치게 한다', shortDesc = '공포도주' },
        { stats = { chance = 0.16, duration = 0.8 }, desc = '공격 시 16% 확률로 적을 공포 상태로 만들어 잠시 뒤로 도망치게 한다', shortDesc = '공포도주' },
        { stats = { chance = 0.18, duration = 0.8 }, desc = '공격 시 18% 확률로 적을 공포 상태로 만들어 잠시 뒤로 도망치게 한다', shortDesc = '공포도주' },
        { stats = { chance = 0.20, duration = 0.8 }, desc = '공격 시 20% 확률로 적을 공포 상태로 만들어 잠시 뒤로 도망치게 한다', shortDesc = '공포도주' },
      }
    },
    chain = {
      id = 'chain',
      name = '연쇄',
      tag = 'spawn',
      condition = '공격 적중 시',
      shortDesc = '연쇄타격',
      icon = 'src/sprites/icons/imprinticons/03Chain.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/multihit.png',
      levels = {
        { stats = { chance = 0.30, bounceDamageFrac = 0.60, bounces = 1 }, desc = '공격이 적중하면 가장 가까운 다른 적에게 1회 연쇄 피해를 준다', shortDesc = '연쇄타격' },
        { stats = { chance = 0.30, bounceDamageFrac = 0.60, bounces = 2 }, desc = '공격이 적중하면 가장 가까운 다른 적에게 2회 연쇄 피해를 준다', shortDesc = '연쇄타격' },
        { stats = { chance = 0.30, bounceDamageFrac = 0.60, bounces = 3 }, desc = '공격이 적중하면 가장 가까운 다른 적에게 3회 연쇄 피해를 준다', shortDesc = '연쇄타격' },
        { stats = { chance = 0.30, bounceDamageFrac = 0.60, bounces = 4 }, desc = '공격이 적중하면 가장 가까운 다른 적에게 4회 연쇄 피해를 준다', shortDesc = '연쇄타격' },
        { stats = { chance = 0.30, bounceDamageFrac = 0.60, bounces = 5 }, desc = '공격이 적중하면 가장 가까운 다른 적에게 5회 연쇄 피해를 준다', shortDesc = '연쇄타격' },
      }
    },
    chill = {
      id = 'chill',
      name = '냉기',
      tag = 'buff',
      condition = '공격시',
      shortDesc = '냉기둔화',
      icon = 'src/sprites/icons/imprinticons/03Chill.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/ice.png',
      levels = {
        { stats = { slowFrac = 0.30, dur = 2.0 }, desc = '공격 시 적의 이동 및 공격 속도가 30% 감소한다', shortDesc = '냉기둔화' },
        { stats = { slowFrac = 0.35, dur = 2.0 }, desc = '공격 시 적의 이동 및 공격 속도가 35% 감소한다', shortDesc = '냉기둔화' },
        { stats = { slowFrac = 0.40, dur = 2.0 }, desc = '공격 시 적의 이동 및 공격 속도가 40% 감소한다', shortDesc = '냉기둔화' },
        { stats = { slowFrac = 0.45, dur = 2.0 }, desc = '공격 시 적의 이동 및 공격 속도가 45% 감소한다', shortDesc = '냉기둔화' },
        { stats = { slowFrac = 0.50, dur = 2.0 }, desc = '공격 시 적의 이동 및 공격 속도가 50% 감소한다', shortDesc = '냉기둔화' },
      }
    },
    enlarge = {
      id = 'enlarge',
      name = '거대화',
      tag = 'buff',
      condition = '피격시 15% 확률로',
      shortDesc = '거대화',
      icon = 'src/sprites/icons/imprinticons/03Enlarge.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/enlarge.png',
      levels = {
        { stats = { duration = 4, hpBoost = 0.30, atkBoost = 0.25, chance = 0.15 }, desc = '공격을 맞을 때 15% 확률로 4초 동안 거대화 상태가 된다', shortDesc = '거대화' },
        { stats = { duration = 5, hpBoost = 0.30, atkBoost = 0.25, chance = 0.15 }, desc = '공격을 맞을 때 15% 확률로 5초 동안 거대화 상태가 된다', shortDesc = '거대화' },
        { stats = { duration = 6, hpBoost = 0.30, atkBoost = 0.25, chance = 0.15 }, desc = '공격을 맞을 때 15% 확률로 6초 동안 거대화 상태가 된다', shortDesc = '거대화' },
        { stats = { duration = 8, hpBoost = 0.30, atkBoost = 0.25, chance = 0.15 }, desc = '공격을 맞을 때 15% 확률로 8초 동안 거대화 상태가 된다', shortDesc = '거대화' },
        { stats = { duration = 10, hpBoost = 0.30, atkBoost = 0.25, chance = 0.15 }, desc = '공격을 맞을 때 15% 확률로 10초 동안 거대화 상태가 된다', shortDesc = '거대화' },
      }
    },
    execute = {
      id = 'execute',
      name = '처형',
      tag = 'buff',
      condition = '공격 적중시',
      shortDesc = '처형',
      icon = 'src/sprites/icons/imprinticons/03Execute.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/execute.png',
      levels = {
        { stats = { threshold = 0.12 }, desc = '직접 공격 시 체력이 12% 이하인 적(보스 제외)을 즉시 처치한다', shortDesc = '처형' },
        { stats = { threshold = 0.14 }, desc = '직접 공격 시 체력이 14% 이하인 적(보스 제외)을 즉시 처치한다', shortDesc = '처형' },
        { stats = { threshold = 0.16 }, desc = '직접 공격 시 체력이 16% 이하인 적(보스 제외)을 즉시 처치한다', shortDesc = '처형' },
        { stats = { threshold = 0.18 }, desc = '직접 공격 시 체력이 18% 이하인 적(보스 제외)을 즉시 처치한다', shortDesc = '처형' },
        { stats = { threshold = 0.20 }, desc = '직접 공격 시 체력이 20% 이하인 적(보스 제외)을 즉시 처치한다', shortDesc = '처형' },
      }
    },
    earthquake = {
      id = 'earthquake',
      name = '지진',
      tag = 'body',
      condition = '공격 시 8%',
      shortDesc = '전장붕괴',
      icon = 'src/sprites/icons/imprinticons/04Earthquake.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/earthquake.png',
      levels = {
        { stats = { damageMult = 2.20, chance = 0.08, icd = 6.0, stunDur = 0.8 }, desc = '공격 적중 시 전장 적 전체에게 공격력 220% 피해와 기절을 준다', shortDesc = '전장붕괴' },
        { stats = { damageMult = 2.60, chance = 0.08, icd = 6.0, stunDur = 0.8 }, desc = '공격 적중 시 전장 적 전체에게 공격력 260% 피해와 기절을 준다', shortDesc = '전장붕괴' },
        { stats = { damageMult = 3.00, chance = 0.08, icd = 6.0, stunDur = 0.8 }, desc = '공격 적중 시 전장 적 전체에게 공격력 300% 피해와 기절을 준다', shortDesc = '전장붕괴' },
        { stats = { damageMult = 3.40, chance = 0.08, icd = 6.0, stunDur = 0.8 }, desc = '공격 적중 시 전장 적 전체에게 공격력 340% 피해와 기절을 준다', shortDesc = '전장붕괴' },
        { stats = { damageMult = 4.00, chance = 0.08, icd = 6.0, stunDur = 0.8 }, desc = '공격 적중 시 전장 적 전체에게 공격력 400% 피해와 기절을 준다', shortDesc = '전장붕괴' },
      }
    },
    annihilation = {
      id = 'annihilation',
      name = '궤멸',
      tag = 'spawn',
      condition = '공격 시 35% 확률로',
      shortDesc = '광역궤멸',
      icon = 'src/sprites/icons/imprinticons/04Annihilation.png',
      levels = {
        { stats = { damageMult = 1.60, chance = 0.35, maxTargets = 5, range = 60 }, desc = '공격 시 35% 확률로 주변 최대 5명의 적에게 공격력 160%의 궤멸 피해를 준다', shortDesc = '광역궤멸' },
        { stats = { damageMult = 1.80, chance = 0.35, maxTargets = 5, range = 60 }, desc = '공격 시 35% 확률로 주변 최대 5명의 적에게 공격력 180%의 궤멸 피해를 준다', shortDesc = '광역궤멸' },
        { stats = { damageMult = 2.10, chance = 0.35, maxTargets = 5, range = 60 }, desc = '공격 시 35% 확률로 주변 최대 5명의 적에게 공격력 210%의 궤멸 피해를 준다', shortDesc = '광역궤멸' },
        { stats = { damageMult = 2.50, chance = 0.35, maxTargets = 5, range = 60 }, desc = '공격 시 35% 확률로 주변 최대 5명의 적에게 공격력 250%의 궤멸 피해를 준다', shortDesc = '광역궤멸' },
        { stats = { damageMult = 3.00, chance = 0.35, maxTargets = 5, range = 60 }, desc = '공격 시 35% 확률로 주변 최대 5명의 적에게 공격력 300%의 궤멸 피해를 준다', shortDesc = '광역궤멸' },
      }
    },
    meteor = {
      id = 'meteor',
      name = '메테오',
      tag = 'spawn',
      condition = '공격시 10% 확률로',
      shortDesc = '운석낙하',
      icon = 'src/sprites/icons/imprinticons/04Meteor.png',
      levels = {
        { stats = { damageMult = 2.80, chance = 0.10, icd = 8.0 }, desc = '공격 시 10% 확률로 거대한 메테오를 떨어뜨린다 (피해 280%)', shortDesc = '운석낙하' },
        { stats = { damageMult = 3.20, chance = 0.10, icd = 8.0 }, desc = '공격 시 10% 확률로 거대한 메테오를 떨어뜨린다 (피해 320%)', shortDesc = '운석낙하' },
        { stats = { damageMult = 3.60, chance = 0.10, icd = 8.0 }, desc = '공격 시 10% 확률로 거대한 메테오를 떨어뜨린다 (피해 360%)', shortDesc = '운석낙하' },
        { stats = { damageMult = 4.20, chance = 0.10, icd = 8.0 }, desc = '공격 시 10% 확률로 거대한 메테오를 떨어뜨린다 (피해 420%)', shortDesc = '운석낙하' },
        { stats = { damageMult = 5.00, chance = 0.10, icd = 8.0 }, desc = '공격 시 10% 확률로 거대한 메테오를 떨어뜨린다 (피해 500%)', shortDesc = '운석낙하' },
      }
    },
    shadow_clone = {
      id = 'shadow_clone',
      name = '분신술',
      tag = 'spawn',
      condition = '상시 (전투 시)',
      shortDesc = '그림자분신',
      icon = 'src/sprites/icons/imprinticons/04ShadowClone.png',
      levels = {
        { stats = { hpFrac = 0.55, atkFrac = 0.70, dur = 8, respawn = 2 }, desc = '분신을 소환해 함께 싸운다. 분신이 쓰러지면 2초 후 다시 소환된다', shortDesc = '그림자분신' },
        { stats = { hpFrac = 0.60, atkFrac = 0.75, dur = 8, respawn = 2 }, desc = '더 강한 분신을 소환해 함께 싸운다. 분신이 쓰러지면 2초 후 다시 소환된다', shortDesc = '그림자분신' },
        { stats = { hpFrac = 0.65, atkFrac = 0.80, dur = 8, respawn = 2 }, desc = '강력한 분신을 소환해 함께 싸운다. 분신이 쓰러지면 2초 후 다시 소환된다', shortDesc = '그림자분신' },
        { stats = { hpFrac = 0.70, atkFrac = 0.85, dur = 8, respawn = 2 }, desc = '더욱 강력한 분신을 소환해 함께 싸운다. 분신이 쓰러지면 2초 후 다시 소환된다', shortDesc = '그림자분신' },
        { stats = { hpFrac = 0.75, atkFrac = 0.90, dur = 8, respawn = 2 }, desc = '본체와 비슷한 강함의 분신을 소환해 함께 싸운다. 분신이 쓰러지면 2초 후 다시 소환된다', shortDesc = '그림자분신' },
      }
    },
    panther_fury = {
      id = 'panther_fury',
      name = '흑표의 맹습',
      tag = 'spawn',
      condition = '상시 (전투 시)',
      shortDesc = '흑표범',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/pantherscratch.png',
      icon = 'src/sprites/icons/imprinticons/04PantherFury.png',
      levels = {
        { stats = { hpFrac = 0.40, atkFrac = 0.55, dur = 10, cooldown = 5 }, desc = '유닛의 체력 40%, 공격력 55%를 가진 흑표범을 소환한다', shortDesc = '흑표범' },
        { stats = { hpFrac = 0.50, atkFrac = 0.65, dur = 10, cooldown = 5 }, desc = '유닛의 체력 50%, 공격력 65%를 가진 흑표범을 소환한다', shortDesc = '흑표범' },
        { stats = { hpFrac = 0.60, atkFrac = 0.75, dur = 10, cooldown = 5 }, desc = '유닛의 체력 60%, 공격력 75%를 가진 흑표범을 소환한다', shortDesc = '흑표범' },
        { stats = { hpFrac = 0.70, atkFrac = 0.85, dur = 10, cooldown = 5 }, desc = '유닛의 체력 70%, 공격력 85%를 가진 흑표범을 소환한다', shortDesc = '흑표범' },
        { stats = { hpFrac = 0.80, atkFrac = 1.00, dur = 10, cooldown = 5 }, desc = '유닛의 체력 80%, 공격력 100%를 가진 흑표범을 소환한다', shortDesc = '흑표범' },
      }
    },
    revival = {
      id = 'revival',
      name = '부활',
      tag = 'buff',
      condition = '사망 시',
      shortDesc = '전장복귀',
      icon = 'src/sprites/icons/imprinticons/04Revival.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/cross.png',
      levels = {
        { stats = { hpFrac = 0.40, atkBoost = 0.20, duration = 4 }, desc = '사망 시 한 번 부활한다. 체력 40%으로 되살아나며 공격력 +20% (4초)', shortDesc = '전장복귀' },
        { stats = { hpFrac = 0.50, atkBoost = 0.25, duration = 5 }, desc = '사망 시 한 번 부활한다. 체력 50%으로 되살아나며 공격력 +25% (5초)', shortDesc = '전장복귀' },
        { stats = { hpFrac = 0.60, atkBoost = 0.30, duration = 6 }, desc = '사망 시 한 번 부활한다. 체력 60%으로 되살아나며 공격력 +30% (6초)', shortDesc = '전장복귀' },
        { stats = { hpFrac = 0.70, atkBoost = 0.35, duration = 7 }, desc = '사망 시 한 번 부활한다. 체력 70%으로 되살아나며 공격력 +35% (7초)', shortDesc = '전장복귀' },
        { stats = { hpFrac = 0.80, atkBoost = 0.40, duration = 8 }, desc = '사망 시 한 번 부활한다. 체력 80%으로 되살아나며 공격력 +40% (8초)', shortDesc = '전장복귀' },
      }
    },
    majesty = {
      id = 'majesty',
      name = '위엄',
      tag = 'debuff',
      condition = '상시 (생존 시)',
      shortDesc = '적 약화',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/angry.png',
      icon = 'src/sprites/icons/imprinticons/05Majesty.png',
      levels = {
        { stats = { atkDebuff = 0.12, hpDebuff = 0.15 }, desc = '존재만으로 모든 적의 공격력 -12%, 최대 체력 -15% 감소', shortDesc = '적 약화' },
        { stats = { atkDebuff = 0.20, hpDebuff = 0.23 }, desc = '존재만으로 모든 적의 공격력 -20%, 최대 체력 -23% 감소', shortDesc = '적 약화' },
        { stats = { atkDebuff = 0.27, hpDebuff = 0.30 }, desc = '존재만으로 모든 적의 공격력 -27%, 최대 체력 -30% 감소', shortDesc = '적 약화' },
        { stats = { atkDebuff = 0.35, hpDebuff = 0.38 }, desc = '존재만으로 모든 적의 공격력 -35%, 최대 체력 -38% 감소', shortDesc = '적 약화' },
        { stats = { atkDebuff = 0.42, hpDebuff = 0.45 }, desc = '존재만으로 모든 적의 공격력 -42%, 최대 체력 -45% 감소', shortDesc = '적 약화' },
      }
    },
    ruin = {
      id = 'ruin',
      name = '섬멸',
      tag = 'buff',
      condition = '상시',
      shortDesc = '지속압살',
      icon = 'src/sprites/icons/imprinticons/05Ruin.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/eye.png',
      levels = {
        { stats = { dotRatio = 0.06 }, desc = '존재만으로 모든 적이 1초마다 해당 유닛 공격력의 6% 지속 피해를 받는다.', shortDesc = '지속압살' },
        { stats = { dotRatio = 0.09 }, desc = '존재만으로 모든 적이 1초마다 해당 유닛 공격력의 9% 지속 피해를 받는다.', shortDesc = '지속압살' },
        { stats = { dotRatio = 0.12 }, desc = '존재만으로 모든 적이 1초마다 해당 유닛 공격력의 12% 지속 피해를 받는다.', shortDesc = '지속압살' },
        { stats = { dotRatio = 0.16 }, desc = '존재만으로 모든 적이 1초마다 해당 유닛 공격력의 16% 지속 피해를 받는다.', shortDesc = '지속압살' },
        { stats = { dotRatio = 0.20 }, desc = '존재만으로 모든 적이 1초마다 해당 유닛 공격력의 20% 지속 피해를 받는다.', shortDesc = '지속압살' },
      }
    },
    colossus_descent = {
      id = 'colossus_descent',
      name = '거신강림',
      tag = 'spawn',
      condition = '상시',
      shortDesc = '거신소환',
      icon = 'src/sprites/icons/imprinticons/05ColossusDescent.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/golem.png',
      levels = {
        { stats = { hpFrac = 2.00, atkFrac = 0.40, skillDmg = 1.00, stun = 0.0, respawn = 3, skillEvery = 5, skillTargets = 5, knockback = 20 }, desc = '유닛의 체력 200%, 공격력 40%인 거신을 소환한다.', shortDesc = '거신소환' },
        { stats = { hpFrac = 2.40, atkFrac = 0.50, skillDmg = 1.40, stun = 0.0, respawn = 3, skillEvery = 5, skillTargets = 5, knockback = 22 }, desc = '유닛의 체력 240%, 공격력 50%인 거신을 소환한다.', shortDesc = '거신소환' },
        { stats = { hpFrac = 3.00, atkFrac = 0.60, skillDmg = 2.00, stun = 0.4, respawn = 3, skillEvery = 5, skillTargets = 5, knockback = 25 }, desc = '유닛의 체력 300%, 공격력 60%인 거신을 소환한다. 거신이 넉백후 적을 0.4초 기절 시킨다', shortDesc = '거신소환' },
        { stats = { hpFrac = 3.40, atkFrac = 0.75, skillDmg = 2.40, stun = 0.6, respawn = 3, skillEvery = 5, skillTargets = 5, knockback = 28 }, desc = '유닛의 체력 340%, 공격력 75%인 거신을 소환한다. 거신이 넉백후 적을 0.6초 기절 시킨다', shortDesc = '거신소환' },
        { stats = { hpFrac = 4.00, atkFrac = 0.90, skillDmg = 3.00, stun = 0.8, respawn = 3, skillEvery = 5, skillTargets = 5, knockback = 32 }, desc = '유닛의 체력 400%, 공격력 90%인 거신을 소환한다. 거신이 넉백후 적을 0.8초 기절 시킨다', shortDesc = '거신소환' },
      }
    },
    overlord = {
      id = 'overlord',
      name = '군주',
      tag = 'spawn',
      condition = '적 처치 후',
      shortDesc = '그림자 군주',
      icon = 'src/sprites/icons/imprinticons/05Overlord.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/fear.png',
      levels = {
        { stats = { maxFollowers = 2, pwrMul = 1.00 }, desc = '처치한 모든 종류의 적을 최대 2명 부하로 만든다', shortDesc = '그림자 군주' },
        { stats = { maxFollowers = 3, pwrMul = 1.00 }, desc = '처치한 모든 종류의 적을 최대 3명 부하로 만든다', shortDesc = '그림자 군주' },
        { stats = { maxFollowers = 4, pwrMul = 1.00 }, desc = '처치한 모든 종류의 적을 최대 4명 부하로 만든다', shortDesc = '그림자 군주' },
        { stats = { maxFollowers = 4, pwrMul = 2.00 }, desc = '처치한 모든 종류의 적을 최대 4명 부하로 만들고 그림자들이 더 강해진다', shortDesc = '그림자 군주' },
        { stats = { maxFollowers = 4, pwrMul = 4.00 }, desc = '처치한 모든 종류의 적을 최대 4명 부하로 만들고 그림자들이 더욱 강해진다', shortDesc = '그림자 군주' },
      }
    },
    undying_soul = {
      id = 'undying_soul',
      name = '불사혼',
      tag = 'buff',
      condition = '사망 시',
      shortDesc = '사후전투',
      icon = 'src/sprites/icons/imprinticons/05UndyingSoul.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/holy.png',
      levels = {
        { stats = { atkFrac = 0.40 }, desc = '사망 시, 공격력 40%의 불사혼 상태로 전투에 남는다', shortDesc = '사후전투' },
        { stats = { atkFrac = 0.60 }, desc = '사망 시, 공격력 60%의 불사혼 상태로 전투에 남는다', shortDesc = '사후전투' },
        { stats = { atkFrac = 0.80 }, desc = '사망 시, 공격력 80%의 불사혼 상태로 전투에 남는다', shortDesc = '사후전투' },
        { stats = { atkFrac = 1.00 }, desc = '사망 시, 공격력 100%의 불사혼 상태로 전투에 남는다', shortDesc = '사후전투' },
        { stats = { atkFrac = 1.20 }, desc = '사망 시, 공격력 120%의 불사혼 상태로 전투에 남는다', shortDesc = '사후전투' },
      }
    },
    timeless = {
      id = 'timeless',
      name = '타임리스',
      tag = 'buff',
      condition = '공격 시 8% 확률로',
      shortDesc = '시간정지',
      icon = 'src/sprites/icons/imprinticons/05Timeless.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/hourglass.png',
      levels = {
        { stats = { chance = 0.08, duration = 3, icd = 5 }, desc = '공격 시 8% 확률로 3초동안 시간을 정지 시킨다', shortDesc = '시간정지' },
        { stats = { chance = 0.10, duration = 3.5, icd = 5 }, desc = '공격 시 10% 확률로 3.5초동안 시간을 정지 시킨다', shortDesc = '시간정지' },
        { stats = { chance = 0.12, duration = 4, icd = 5 }, desc = '공격 시 12% 확률로 4초동안 시간을 정지 시킨다', shortDesc = '시간정지' },
        { stats = { chance = 0.15, duration = 5, icd = 5 }, desc = '공격 시 15% 확률로 5초동안 시간을 정지 시킨다', shortDesc = '시간정지' },
        { stats = { chance = 0.18, duration = 6, icd = 5 }, desc = '공격 시 18% 확률로 6초동안 시간을 정지 시킨다', shortDesc = '시간정지' },
      }
    },
    amplify = {
      id = 'amplify',
      name = '증폭 (스킬)',
      tag = 'buff',
      condition = '스킬 발동 시',
      shortDesc = '범위증가',
      icon = 'src/sprites/icons/imprinticons/01Amplify.png',
      shortIcon = 'src/sprites/icons/imprinticons/shortsicons/skillsizeupgrade.png',
      levels = {
        { stats = { skillRangeMult = 1.30 }, desc = '스킬 크기 30% 증가', shortDesc = '범위증가' },
        { stats = { skillRangeMult = 1.35 }, desc = '스킬 크기 35% 증가', shortDesc = '범위증가' },
        { stats = { skillRangeMult = 1.40 }, desc = '스킬 크기 40% 증가', shortDesc = '범위증가' },
        { stats = { skillRangeMult = 1.45 }, desc = '스킬 크기 45% 증가', shortDesc = '범위증가' },
        { stats = { skillRangeMult = 1.50 }, desc = '스킬 크기 50% 증가', shortDesc = '범위증가' },
      }
    }
  }
}
-- Combat power configuration (baseline and exponents)
-- Power_raw = (HP/HP0)^alpha * (DPS/DPS0)^beta;  Power = 100 * Power_raw
-- 리뉴얼 밸런스: Warrior preset as baseline (HP0=70, ATK0=9, ASPD0=1.5)
M.power = {
  alpha = 0.6,
  beta = 0.8,
  betaAtk = 0.70,   -- DPS ATK exponent (balanced)
  betaASPD = 1.10,  -- DPS ASPD exponent (moderate boost; tau compensates)
  -- ASPD efficiency: ASPD_eff = ASPD / (1 + aspdTau * ASPD)
  -- Tau 0.08: 실전 DPS는 raw ASPD 그대로, PWR만 살짝 감쇠해 밸런스 유지
  aspdTau = 0.08,
  baseline = {
    HP0 = 70,
    ATK0 = 9,
    ASPD0 = 1.5,
  },
  absorb = {
    -- Coefficients mapping victim power to target stat gains (리뉴얼 밸런스 적용)
    -- 신규 PWR: 전사 30.7, 창병 32.8, 궁수 26.5
    --  • Victim power ≈31 (warrior/spear baseline): 흡수 시 적절한 성장
    --  • Victim power ≈27 (archer): 약간 낮은 성장
    hpPerPower    = 0.30,  -- ΔHP = hpPerPower * Power
    atkPerPower   = 0.09,  -- ΔATK = atkPerPower * Power
    aspdPerPower  = 0.035, -- ΔASPD = aspdPerPower * Power
    gaugePerPower = 0.0045,-- ΔGauge(frac 0..1) = gaugePerPower * Power
    -- Equalize option: aim for similar ΔPWR regardless of victim class by solving for Δstat that reaches target ΔPower
    equalize = {
      enabled = true,
      -- Target ΔPower = powerPerPower * victimPower (e.g., victim 100 -> +60 PWR)
      powerPerPower = 0.60,
      -- No per-class bonuses; ASPD handling is generic so future units remain consistent
      bonusByVictim = { }
    }
  }
}

-- Evolution/Promotion system configuration
-- New rank-up thresholds based on absorbLV and grade
M.evolution = {
  rankThresholds = {
    normal    = { [2] = 5,  [3] = 12 },
    advanced  = { [2] = 6,  [3] = 14 },
    rare      = { [2] = 8,  [3] = 18 },
    legendary = { [2] = 10, [3] = 20 },
    prism     = { [2] = 16, [3] = 28 }
  },
  maxRankByGrade = {
    normal    = 3,
    advanced  = 3,
    rare      = 3,
    legendary = 3,
    prism     = 3
  },
  -- Dynamic base Delta PWR per absorb: base + absorberPWR * scale
  baseDeltaPWR = {
    base = 58,
    scaleByAbsorber = 0.12, -- 0.10~0.12 recommended; using 0.12 by default
  },
  -- ASPD growth tuning: dampen internal gains, optionally exaggerate UI deltas
  aspdGrowth = {
    internalScale = 0.35,     -- gameplay: 적용 ΔASPD = solverΔ × internalScale
    displayDeltaMul = 8.0,    -- UI: 보이는 수치는 크게 올라서 체감 만족도↑
    maxDeltaPerAbsorb = 1.20, -- 한 번에 최대 1.2 ASPD 적용 (soft shoulder)
    maxDeltaRel = 0.35,       -- 상대 캡: 현재 ASPD의 35%를 넘기기 어려움(부드럽게 수렴)
  },
  -- Extra growth bonus when unit is at MAX tier (no further promotions)
  maxTierBonus = 1.25,
  -- Absorb level multipliers for HP, ATK, ASPD
  getAbsorbLvMultipliers = function(absorbLv)
    local lv = math.max(0, math.floor(tonumber(absorbLv or 0) or 0))
    return {
      atk = 1.0 + 0.010 * lv,
      aspd = 1.0 + 0.005 * lv,
      hp = 1.0 + 0.015 * lv,
    }
  end,
  -- Class-based promotion PWR bonus percentages applied at each promotion explosion
  -- Only classes present currently (W=Warrior, A=Archer, S=Spear)
  classBonus = {
    W = 0.35, -- Warrior +35%
    A = 0.35, -- Archer +35%
    S = 0.30, -- Spear/Lancer +30%
    -- Future classes (kept for reference): M=0.40, P=0.30, X=0.35
  },
  -- Rank-up total PWR multipliers relative to Rank 1 (by grade).
  -- These are the exact targets the promotion (등급 업) should reach.
  rankMultipliers = {
    normal    = { [1] = 1.0, [2] = 2.2, [3] = 4.8 },
    advanced  = { [1] = 1.0, [2] = 2.7, [3] = 6.0 },
    rare      = { [1] = 1.0, [2] = 3.1, [3] = 7.2 },
    legendary = { [1] = 1.0, [2] = 3.6, [3] = 9.5 },
    prism     = { [1] = 1.0, [2] = 4.2, [3] = 12.8 },
  },

  -- MAX-tier (rank 3) immediate stat growth per absorbed unit type
  -- Apply one stat based on the absorbed unit's symbol with minimum step safeguards
  maxTier = {
    rates = {
      W = { hp = 0.05 }, -- Absorb Warrior -> +5% HP
      S = { atk = 0.04 }, -- Absorb Spear   -> +4% ATK
      A = { aspd = 0.03 }, -- Absorb Archer  -> +3% ASPD
    },
    mins = {
      hp = 6,       -- At least +6 HP
      atk = 3,      -- At least +3 ATK
      aspd = 0.10,  -- At least +0.10 ASPD (UI shows x10 score => +1)
    }
  }
}

-- Economy: coins, spin costs, rewards (tunable)
M.economy = {
  spins = {
    freePerWave = 3,          -- 무료 스핀 수 (웨이브 당)
    paidStartCost = 100,      -- 추가 스핀 시작 가격
    paidCostStep = 50,        -- 같은 웨이브에서 추가 스핀 구매할 때마다 증가액
    paidMaxPerWave = 3,       -- 웨이브 당 추가 스핀 최대 횟수(요청: 3)
    refundOnFail = 0,         -- 스핀 실패(3개 불일치) 환급 코인
  },
  absorb = {
    -- 등급/강함에 비례한 흡수 보상 (비활성화)
    rewardByRank = {},
  },
  wave = {
    baseClear = 100,          -- 웨이브 클리어 기본 보상
    fastClearBonusMax = 20,   -- 빠른 클리어 보너스 최대치
    fastClearTime = 20.0,     -- 보너스 기준 시간(초). 이 시간보다 빨리 끝낼수록 보너스↑
    survivalBonusMax = 10,    -- 생존(아군 사망 적음) 보너스 최대치
    condolenceOnFail = 10,    -- 실패 시 위로금 (0으로도 가능)
  }
}

-- Slot machine symbol probabilities (per cell, independent)
-- Values need not sum to 1.0; they will be normalized internally.
-- Note: Current game uses only three symbols: W, A, S. If you set each to 0.25,
-- the effective probability becomes equal among them after normalization
-- (i.e., 33.3% each) unless you add a fourth symbol.
M.slot = {
  -- For testing: probability to force at least one 3-in-a-row line on a spin.
  -- Production default is 0 (disabled).
  -- 꽝(0승)일 때 강제로 1개 라인(심볼 3개 일치) 당첨을 만들어줄 확률.
  -- 기본 강제 보정 기능은 제거(0%).
  forceWinProb = 0.0,
  -- Natural win suppression is disabled. Kept as a compatibility field for older UI/debug paths.
  winSuppressProb = 0.0,
  -- Win tiers by number of winning lines (3x3, 5-line evaluation)
  -- Used for labeling and future UI effects
  winTiers = {
    { lines = 5, key = 'jackpot',   labelKo = '잭팟!',     labelEn = 'Jackpot!' },
    { lines = 4, key = 'overdrive', labelKo = '폭주!',     labelEn = 'Overdrive!' },
    { lines = 3, key = 'burst',     labelKo = '폭발!',     labelEn = 'Burst!' },
  },
  symbolWeights = {
    -- Requested distribution:
    -- W/A/S: 20% each (total 60%)
    -- M/H:   15% each (total 30%)
    -- D:     10%
    -- Note: The absolute numbers are normalized internally, so these can be literal percentages.
    W = 0.20, -- Warrior
    A = 0.20, -- Archer
    S = 0.20, -- Spear
    M = 0.15, -- Mage
    H = 0.15, -- Horse (기병)
    D = 0.10, -- Duelist
  }
}

-- Unit grade system (probabilities and display metadata)
M.unitGrades = {
  order = { 'normal', 'advanced', 'rare', 'legendary', 'prism' },
  probabilities = {
    normal = 1.00,
    advanced = 0.00,
    rare = 0.00,
    legendary = 0.00,
    prism = 0.00,
  },
  labels = {
    normal = "일반",
    advanced = "고급",
    rare = "희귀",
    legendary = "전설",
    prism = "프리즘",
  },
  colors = {
    normal = {1, 1, 1, 1},
    advanced = {0.6, 0.85, 0.65, 1},
    rare = {0.6, 0.75, 1.0, 1},
    legendary = {1.0, 0.65, 0.25, 1},
    prism = {0.8, 0.4, 1.0, 1},
  }
}

return M
