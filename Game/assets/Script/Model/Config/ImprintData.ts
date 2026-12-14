/**
 * 印记数据表 —— 忠实移植自 SlotBound（LÖVE 原型）。
 * 主数据：src/data/constants.lua L37-542 的 M.imprint（slots / definitions，共 32 个印记，每个 5 级）。
 * IMPRINT_BY_UNIT：手工转录自 src/ui/imprint.lua L605-694 的 getImprintFromUnit（按符号 × 品级映射，逻辑代码）。
 * 纯 TS 数据 + 类型，自包含，不 import 'cc'，不 import 任何项目模块。
 * name/shortDesc/desc/condition 为原版韩文；nameKo 为同义可选取值。所有数值与原版 Lua 完全一致。
 */

export type GradeKey = 'normal' | 'advanced' | 'rare' | 'legendary' | 'prism';
export type SymbolKey = 'W' | 'A' | 'S' | 'M' | 'H' | 'D';

/** 每个品级可用的印记槽位数（constants.lua L38-44） */
export interface ImprintSlots {
    normal: number;
    advanced: number;
    rare: number;
    legendary: number;
    prism: number;
}

/** 单个等级的印记数值与描述（constants.lua L53-59 等） */
export interface ImprintLevel {
    stats: Record<string, number>;
    desc: string;
    shortDesc: string;
}

/** 一个印记定义，levels 固定 5 级（levels[1..5]） */
export interface ImprintDef {
    id: string;
    name: string;
    nameKo?: string;
    tag: string;
    condition: string;
    shortDesc: string;
    icon: string;
    shortIcon?: string;
    levels: ImprintLevel[];
}

/** constants.lua L38-44 */
export const IMPRINT_SLOTS: ImprintSlots = {
  normal: 1,
  advanced: 2,
  rare: 3,
  legendary: 4,
  prism: 5
};

/** constants.lua L45-541，32 个印记，按原版顺序 */
export const IMPRINT_DEFINITIONS: ImprintDef[] = [
    {
  id: "fortify",
  name: "견고함",
  nameKo: "견고함",
  tag: "buff",
  condition: "상시",
  shortDesc: "피해감소",
  icon: "src/sprites/icons/imprinticons/01Fortify.png",
  levels: [
    {
      stats: {
        damageReduction: 0.15
      },
      desc: "받는 피해 15% 감소",
      shortDesc: "피해감소"
    },
    {
      stats: {
        damageReduction: 0.22
      },
      desc: "받는 피해 22% 감소",
      shortDesc: "피해감소"
    },
    {
      stats: {
        damageReduction: 0.27
      },
      desc: "받는 피해 27% 감소",
      shortDesc: "피해감소"
    },
    {
      stats: {
        damageReduction: 0.31
      },
      desc: "받는 피해 31% 감소",
      shortDesc: "피해감소"
    },
    {
      stats: {
        damageReduction: 0.34
      },
      desc: "받는 피해 34% 감소",
      shortDesc: "피해감소"
    }
  ]
},
    {
  id: "pierce",
  name: "관통",
  nameKo: "관통",
  tag: "buff",
  condition: "기본 공격 시",
  shortDesc: "공격관통",
  icon: "src/sprites/icons/imprinticons/01Pierce.png",
  levels: [
    {
      stats: {
        maxPierceTargets: 1
      },
      desc: "기본 공격이 최대 1명 추가 관통",
      shortDesc: "공격관통"
    },
    {
      stats: {
        maxPierceTargets: 2
      },
      desc: "기본 공격이 최대 2명 추가 관통",
      shortDesc: "공격관통"
    },
    {
      stats: {
        maxPierceTargets: 3
      },
      desc: "기본 공격이 최대 3명 추가 관통",
      shortDesc: "공격관통"
    },
    {
      stats: {
        maxPierceTargets: 4
      },
      desc: "기본 공격이 최대 4명 추가 관통",
      shortDesc: "공격관통"
    },
    {
      stats: {
        maxPierceTargets: 5
      },
      desc: "기본 공격이 최대 5명 추가 관통",
      shortDesc: "공격관통"
    }
  ]
},
    {
  id: "brace",
  name: "굳히기",
  nameKo: "굳히기",
  tag: "buff",
  condition: "공격시",
  shortDesc: "공격강화",
  icon: "src/sprites/icons/imprinticons/01Brace.png",
  levels: [
    {
      stats: {
        nextHitDamageMult: 1.25,
        afterAttackDelay: 0.25
      },
      desc: "기본 공격 후 기를 모아, 다음 기본 공격 피해 +25%",
      shortDesc: "공격강화"
    },
    {
      stats: {
        nextHitDamageMult: 1.35,
        afterAttackDelay: 0.25
      },
      desc: "기본 공격 후 기를 모아, 다음 기본 공격 피해 +35%",
      shortDesc: "공격강화"
    },
    {
      stats: {
        nextHitDamageMult: 1.50,
        afterAttackDelay: 0.25
      },
      desc: "기본 공격 후 기를 모아, 다음 기본 공격 피해 +50%",
      shortDesc: "공격강화"
    },
    {
      stats: {
        nextHitDamageMult: 1.65,
        afterAttackDelay: 0.25
      },
      desc: "기본 공격 후 기를 모아, 다음 기본 공격 피해 +65%",
      shortDesc: "공격강화"
    },
    {
      stats: {
        nextHitDamageMult: 1.80,
        afterAttackDelay: 0.25
      },
      desc: "기본 공격 후 기를 모아, 다음 기본 공격 피해 +80%",
      shortDesc: "공격강화"
    }
  ]
},
    {
  id: "volley",
  name: "연사",
  nameKo: "연사",
  tag: "spawn",
  condition: "3번째 공격마다",
  shortDesc: "공격추가",
  icon: "src/sprites/icons/imprinticons/01Volley.png",
  levels: [
    {
      stats: {
        every: 3,
        extraHitFrac: 0.40
      },
      desc: "3번째 기본 공격마다 동일 대상에게 40% 피해로 즉시 한번 더 기본 공격",
      shortDesc: "공격추가"
    },
    {
      stats: {
        every: 3,
        extraHitFrac: 0.60
      },
      desc: "3번째 기본 공격마다 동일 대상에게 60% 피해로 즉시 한번 더 기본 공격",
      shortDesc: "공격추가"
    },
    {
      stats: {
        every: 3,
        extraHitFrac: 0.80
      },
      desc: "3번째 기본 공격마다 동일 대상에게 80% 피해로 즉시 한번 더 기본 공격",
      shortDesc: "공격추가"
    },
    {
      stats: {
        every: 3,
        extraHitFrac: 1.00
      },
      desc: "3번째 기본 공격마다 동일 대상에게 100% 피해로 즉시 한번 더 기본 공격",
      shortDesc: "공격추가"
    },
    {
      stats: {
        every: 3,
        extraHitFrac: 1.30
      },
      desc: "3번째 기본 공격마다 동일 대상에게 130% 피해로 즉시 한번 더 기본 공격",
      shortDesc: "공격추가"
    }
  ]
},
    {
  id: "blind",
  name: "실명",
  nameKo: "실명",
  tag: "buff",
  condition: "공격시 16%",
  shortDesc: "공격무효",
  icon: "src/sprites/icons/imprinticons/02Blind.png",
  levels: [
    {
      stats: {
        chance: 0.16,
        blindDur: 0.4,
        icd: 2.0
      },
      desc: "공격 시 16% 확률로 대상 적이 실명 상태가 되어 0.4초간 공격이 빗나간다",
      shortDesc: "공격무효"
    },
    {
      stats: {
        chance: 0.16,
        blindDur: 0.6,
        icd: 2.0
      },
      desc: "공격 시 16% 확률로 대상 적이 실명 상태가 되어 0.6초간 공격이 빗나간다",
      shortDesc: "공격무효"
    },
    {
      stats: {
        chance: 0.16,
        blindDur: 0.8,
        icd: 2.0
      },
      desc: "공격 시 16% 확률로 대상 적이 실명 상태가 되어 0.8초간 공격이 빗나간다",
      shortDesc: "공격무효"
    },
    {
      stats: {
        chance: 0.16,
        blindDur: 1.0,
        icd: 2.0
      },
      desc: "공격 시 16% 확률로 대상 적이 실명 상태가 되어 1.0초간 공격이 빗나간다",
      shortDesc: "공격무효"
    },
    {
      stats: {
        chance: 0.16,
        blindDur: 1.3,
        icd: 2.0
      },
      desc: "공격 시 16% 확률로 대상 적이 실명 상태가 되어 1.3초간 공격이 빗나간다",
      shortDesc: "공격무효"
    }
  ]
},
    {
  id: "transfer",
  name: "전이",
  nameKo: "전이",
  tag: "buff",
  condition: "공격시",
  shortDesc: "피해전이",
  icon: "src/sprites/icons/imprinticons/01Diffusion.png",
  levels: [
    {
      stats: {
        spreadFrac: 0.40,
        spreadTargets: 1,
        spreadRange: 36
      },
      desc: "공격 시, 주변의 다른 적 1명에게 공격의 40% 피해가 번진다",
      shortDesc: "피해전이"
    },
    {
      stats: {
        spreadFrac: 0.40,
        spreadTargets: 1,
        spreadRange: 36
      },
      desc: "공격 시, 주변의 다른 적 1명에게 공격의 40% 피해가 번진다",
      shortDesc: "피해전이"
    },
    {
      stats: {
        spreadFrac: 0.40,
        spreadTargets: 2,
        spreadRange: 36
      },
      desc: "공격 시, 주변의 다른 적 2명에게 공격의 40% 피해가 번진다",
      shortDesc: "피해전이"
    },
    {
      stats: {
        spreadFrac: 0.40,
        spreadTargets: 2,
        spreadRange: 36
      },
      desc: "공격 시, 주변의 다른 적 2명에게 공격의 40% 피해가 번진다",
      shortDesc: "피해전이"
    },
    {
      stats: {
        spreadFrac: 0.40,
        spreadTargets: 3,
        spreadRange: 36
      },
      desc: "공격 시, 주변의 다른 적 3명에게 공격의 40% 피해가 번진다",
      shortDesc: "피해전이"
    }
  ]
},
    {
  id: "overdrive",
  name: "오버드라이브",
  nameKo: "오버드라이브",
  tag: "buff",
  condition: "적 처치 후",
  shortDesc: "격파강화",
  icon: "src/sprites/icons/imprinticons/01Overdrive.png",
  levels: [
    {
      stats: {
        killDamageBoost: 0.75
      },
      desc: "적 처치 시, 다음 기본 공격 피해 +75%",
      shortDesc: "격파강화"
    },
    {
      stats: {
        killDamageBoost: 1.00
      },
      desc: "적 처치 시, 다음 기본 공격 피해 +100%",
      shortDesc: "격파강화"
    },
    {
      stats: {
        killDamageBoost: 1.25
      },
      desc: "적 처치 시, 다음 기본 공격 피해 +125%",
      shortDesc: "격파강화"
    },
    {
      stats: {
        killDamageBoost: 1.50
      },
      desc: "적 처치 시, 다음 기본 공격 피해 +150%",
      shortDesc: "격파강화"
    },
    {
      stats: {
        killDamageBoost: 1.75
      },
      desc: "적 처치 시, 다음 기본 공격 피해 +175%",
      shortDesc: "격파강화"
    }
  ]
},
    {
  id: "relentless",
  name: "집요함",
  nameKo: "집요함",
  tag: "buff",
  condition: "공격시",
  shortDesc: "연타가속",
  icon: "src/sprites/icons/imprinticons/01Relentless.png",
  levels: [
    {
      stats: {
        aspdPerStack: 0.04,
        maxStacks: 4,
        resetAfter: 0.50
      },
      desc: "연속 공격마다 공격 속도 +4% (최대 4중첩)",
      shortDesc: "연타가속"
    },
    {
      stats: {
        aspdPerStack: 0.05,
        maxStacks: 4,
        resetAfter: 0.50
      },
      desc: "연속 공격마다 공격 속도 +5% (최대 4중첩)",
      shortDesc: "연타가속"
    },
    {
      stats: {
        aspdPerStack: 0.05,
        maxStacks: 5,
        resetAfter: 0.50
      },
      desc: "연속 공격마다 공격 속도 +5% (최대 5중첩)",
      shortDesc: "연타가속"
    },
    {
      stats: {
        aspdPerStack: 0.06,
        maxStacks: 5,
        resetAfter: 0.50
      },
      desc: "연속 공격마다 공격 속도 +6% (최대 5중첩)",
      shortDesc: "연타가속"
    },
    {
      stats: {
        aspdPerStack: 0.06,
        maxStacks: 6,
        resetAfter: 0.50
      },
      desc: "연속 공격마다 공격 속도 +6% (최대 6중첩)",
      shortDesc: "연타가속"
    }
  ]
},
    {
  id: "bash",
  name: "충격타",
  nameKo: "충격타",
  tag: "buff",
  condition: "공격시 18%",
  shortDesc: "기절",
  icon: "src/sprites/icons/imprinticons/02Bash.png",
  levels: [
    {
      stats: {
        chance: 0.18,
        stunDur: 0.5,
        icd: 2.0
      },
      desc: "공격 시 18% 확률로 대상을 0.5초간 기절",
      shortDesc: "기절"
    },
    {
      stats: {
        chance: 0.18,
        stunDur: 0.7,
        icd: 2.0
      },
      desc: "공격 시 18% 확률로 대상을 0.7초간 기절",
      shortDesc: "기절"
    },
    {
      stats: {
        chance: 0.18,
        stunDur: 0.9,
        icd: 2.0
      },
      desc: "공격 시 18% 확률로 대상을 0.9초간 기절",
      shortDesc: "기절"
    },
    {
      stats: {
        chance: 0.18,
        stunDur: 1.1,
        icd: 2.0
      },
      desc: "공격 시 18% 확률로 대상을 1.1초간 기절",
      shortDesc: "기절"
    },
    {
      stats: {
        chance: 0.18,
        stunDur: 1.3,
        icd: 2.0
      },
      desc: "공격 시 18% 확률로 대상을 1.3초간 기절",
      shortDesc: "기절"
    }
  ]
},
    {
  id: "knockback",
  name: "넉백",
  nameKo: "넉백",
  tag: "body",
  condition: "공격시 22%",
  shortDesc: "밀쳐내기",
  icon: "src/sprites/icons/imprinticons/02Knockback.png",
  levels: [
    {
      stats: {
        chance: 0.22,
        knockbackDist: 20,
        icd: 1.5
      },
      desc: "공격 시 22% 확률로 대상 적을 살짝 밀쳐낸다",
      shortDesc: "밀쳐내기"
    },
    {
      stats: {
        chance: 0.22,
        knockbackDist: 28,
        icd: 1.5
      },
      desc: "공격 시 22% 확률로 대상 적을 확실히 밀쳐낸다",
      shortDesc: "밀쳐내기"
    },
    {
      stats: {
        chance: 0.22,
        knockbackDist: 36,
        icd: 1.5
      },
      desc: "공격 시 22% 확률로 대상 적을 크게 밀쳐낸다",
      shortDesc: "밀쳐내기"
    },
    {
      stats: {
        chance: 0.22,
        knockbackDist: 45,
        icd: 1.5
      },
      desc: "공격 시 22% 확률로 대상 적을 강하게 밀쳐낸다",
      shortDesc: "밀쳐내기"
    },
    {
      stats: {
        chance: 0.22,
        knockbackDist: 55,
        icd: 1.5
      },
      desc: "공격 시 22% 확률로 대상 적을 멀리 밀쳐낸다",
      shortDesc: "밀쳐내기"
    }
  ]
},
    {
  id: "poison",
  name: "독",
  nameKo: "독",
  tag: "buff",
  condition: "공격시",
  shortDesc: "맹독",
  icon: "src/sprites/icons/imprinticons/02Poison.png",
  levels: [
    {
      stats: {
        chance: 0.25,
        duration: 2.0,
        maxHPFrac: 0.012,
        maxStacks: 1,
        tickInterval: 0.5
      },
      desc: "공격 시 25% 확률로 독을 부여한다 (2초 지속)",
      shortDesc: "맹독"
    },
    {
      stats: {
        chance: 0.25,
        duration: 2.5,
        maxHPFrac: 0.012,
        maxStacks: 1,
        tickInterval: 0.5
      },
      desc: "공격 시 25% 확률로 독을 부여한다 (2.5초 지속)",
      shortDesc: "맹독"
    },
    {
      stats: {
        chance: 0.25,
        duration: 3.0,
        maxHPFrac: 0.012,
        maxStacks: 1,
        tickInterval: 0.5
      },
      desc: "공격 시 25% 확률로 독을 부여한다 (3초 지속)",
      shortDesc: "맹독"
    },
    {
      stats: {
        chance: 0.25,
        duration: 4.0,
        maxHPFrac: 0.012,
        maxStacks: 1,
        tickInterval: 0.5
      },
      desc: "공격 시 25% 확률로 독을 부여한다 (4초 지속)",
      shortDesc: "맹독"
    },
    {
      stats: {
        chance: 0.25,
        duration: 5.0,
        maxHPFrac: 0.012,
        maxStacks: 1,
        tickInterval: 0.5
      },
      desc: "공격 시 25% 확률로 독을 부여한다 (5초 지속)",
      shortDesc: "맹독"
    }
  ]
},
    {
  id: "block",
  name: "블록",
  nameKo: "블록",
  tag: "buff",
  condition: "상시",
  shortDesc: "공격차단",
  icon: "src/sprites/icons/imprinticons/02Block.png",
  levels: [
    {
      stats: {
        blockProb: 0.15
      },
      desc: "피격 시 15% 확률로 공격을 막아낸다",
      shortDesc: "공격차단"
    },
    {
      stats: {
        blockProb: 0.18
      },
      desc: "피격 시 18% 확률로 공격을 막아낸다",
      shortDesc: "공격차단"
    },
    {
      stats: {
        blockProb: 0.22
      },
      desc: "피격 시 22% 확률로 공격을 막아낸다",
      shortDesc: "공격차단"
    },
    {
      stats: {
        blockProb: 0.26
      },
      desc: "피격 시 26% 확률로 공격을 막아낸다",
      shortDesc: "공격차단"
    },
    {
      stats: {
        blockProb: 0.30
      },
      desc: "피격 시 30% 확률로 공격을 막아낸다",
      shortDesc: "공격차단"
    }
  ]
},
    {
  id: "lifesteal",
  name: "흡혈",
  nameKo: "흡혈",
  tag: "buff",
  condition: "상시",
  shortDesc: "체력흡혈",
  icon: "src/sprites/icons/imprinticons/02Lifesteal.png",
  levels: [
    {
      stats: {
        stealFrac: 0.06
      },
      desc: "공격으로 준 피해의 6%를 체력으로 회복한다",
      shortDesc: "체력흡혈"
    },
    {
      stats: {
        stealFrac: 0.08
      },
      desc: "공격으로 준 피해의 8%를 체력으로 회복한다",
      shortDesc: "체력흡혈"
    },
    {
      stats: {
        stealFrac: 0.10
      },
      desc: "공격으로 준 피해의 10%를 체력으로 회복한다",
      shortDesc: "체력흡혈"
    },
    {
      stats: {
        stealFrac: 0.12
      },
      desc: "공격으로 준 피해의 12%를 체력으로 회복한다",
      shortDesc: "체력흡혈"
    },
    {
      stats: {
        stealFrac: 0.15
      },
      desc: "공격으로 준 피해의 15%를 체력으로 회복한다",
      shortDesc: "체력흡혈"
    }
  ]
},
    {
  id: "self_destruct",
  name: "자폭",
  nameKo: "자폭",
  tag: "body",
  condition: "사망시",
  shortDesc: "대폭발",
  icon: "src/sprites/icons/imprinticons/03SelfDestruct.png",
  levels: [
    {
      stats: {
        atkDamageFrac: 2.00
      },
      desc: "사망 시 폭발하여 주변 적 각각에게 자신의 최대 ATK의 200% 피해를 준다",
      shortDesc: "대폭발"
    },
    {
      stats: {
        atkDamageFrac: 2.20
      },
      desc: "사망 시 폭발하여 주변 적 각각에게 자신의 최대 ATK의 220% 피해를 준다",
      shortDesc: "대폭발"
    },
    {
      stats: {
        atkDamageFrac: 2.50
      },
      desc: "사망 시 폭발하여 주변 적 각각에게 자신의 최대 ATK의 250% 피해를 준다",
      shortDesc: "대폭발"
    },
    {
      stats: {
        atkDamageFrac: 2.90
      },
      desc: "사망 시 폭발하여 주변 적 각각에게 자신의 최대 ATK의 290% 피해를 준다",
      shortDesc: "대폭발"
    },
    {
      stats: {
        atkDamageFrac: 3.40
      },
      desc: "사망 시 폭발하여 주변 적 각각에게 자신의 최대 ATK의 340% 피해를 준다",
      shortDesc: "대폭발"
    }
  ]
},
    {
  id: "fear",
  name: "공포",
  nameKo: "공포",
  tag: "body",
  condition: "공격 적중시",
  shortDesc: "공포도주",
  icon: "src/sprites/icons/imprinticons/03Fear.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/fireskeleton.png",
  levels: [
    {
      stats: {
        chance: 0.12,
        duration: 0.8
      },
      desc: "공격 시 12% 확률로 적을 공포 상태로 만들어 잠시 뒤로 도망치게 한다",
      shortDesc: "공포도주"
    },
    {
      stats: {
        chance: 0.14,
        duration: 0.8
      },
      desc: "공격 시 14% 확률로 적을 공포 상태로 만들어 잠시 뒤로 도망치게 한다",
      shortDesc: "공포도주"
    },
    {
      stats: {
        chance: 0.16,
        duration: 0.8
      },
      desc: "공격 시 16% 확률로 적을 공포 상태로 만들어 잠시 뒤로 도망치게 한다",
      shortDesc: "공포도주"
    },
    {
      stats: {
        chance: 0.18,
        duration: 0.8
      },
      desc: "공격 시 18% 확률로 적을 공포 상태로 만들어 잠시 뒤로 도망치게 한다",
      shortDesc: "공포도주"
    },
    {
      stats: {
        chance: 0.20,
        duration: 0.8
      },
      desc: "공격 시 20% 확률로 적을 공포 상태로 만들어 잠시 뒤로 도망치게 한다",
      shortDesc: "공포도주"
    }
  ]
},
    {
  id: "chain",
  name: "연쇄",
  nameKo: "연쇄",
  tag: "spawn",
  condition: "공격 적중 시",
  shortDesc: "연쇄타격",
  icon: "src/sprites/icons/imprinticons/03Chain.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/multihit.png",
  levels: [
    {
      stats: {
        chance: 0.30,
        bounceDamageFrac: 0.60,
        bounces: 1
      },
      desc: "공격이 적중하면 가장 가까운 다른 적에게 1회 연쇄 피해를 준다",
      shortDesc: "연쇄타격"
    },
    {
      stats: {
        chance: 0.30,
        bounceDamageFrac: 0.60,
        bounces: 2
      },
      desc: "공격이 적중하면 가장 가까운 다른 적에게 2회 연쇄 피해를 준다",
      shortDesc: "연쇄타격"
    },
    {
      stats: {
        chance: 0.30,
        bounceDamageFrac: 0.60,
        bounces: 3
      },
      desc: "공격이 적중하면 가장 가까운 다른 적에게 3회 연쇄 피해를 준다",
      shortDesc: "연쇄타격"
    },
    {
      stats: {
        chance: 0.30,
        bounceDamageFrac: 0.60,
        bounces: 4
      },
      desc: "공격이 적중하면 가장 가까운 다른 적에게 4회 연쇄 피해를 준다",
      shortDesc: "연쇄타격"
    },
    {
      stats: {
        chance: 0.30,
        bounceDamageFrac: 0.60,
        bounces: 5
      },
      desc: "공격이 적중하면 가장 가까운 다른 적에게 5회 연쇄 피해를 준다",
      shortDesc: "연쇄타격"
    }
  ]
},
    {
  id: "chill",
  name: "냉기",
  nameKo: "냉기",
  tag: "buff",
  condition: "공격시",
  shortDesc: "냉기둔화",
  icon: "src/sprites/icons/imprinticons/03Chill.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/ice.png",
  levels: [
    {
      stats: {
        slowFrac: 0.30,
        dur: 2.0
      },
      desc: "공격 시 적의 이동 및 공격 속도가 30% 감소한다",
      shortDesc: "냉기둔화"
    },
    {
      stats: {
        slowFrac: 0.35,
        dur: 2.0
      },
      desc: "공격 시 적의 이동 및 공격 속도가 35% 감소한다",
      shortDesc: "냉기둔화"
    },
    {
      stats: {
        slowFrac: 0.40,
        dur: 2.0
      },
      desc: "공격 시 적의 이동 및 공격 속도가 40% 감소한다",
      shortDesc: "냉기둔화"
    },
    {
      stats: {
        slowFrac: 0.45,
        dur: 2.0
      },
      desc: "공격 시 적의 이동 및 공격 속도가 45% 감소한다",
      shortDesc: "냉기둔화"
    },
    {
      stats: {
        slowFrac: 0.50,
        dur: 2.0
      },
      desc: "공격 시 적의 이동 및 공격 속도가 50% 감소한다",
      shortDesc: "냉기둔화"
    }
  ]
},
    {
  id: "enlarge",
  name: "거대화",
  nameKo: "거대화",
  tag: "buff",
  condition: "피격시 15% 확률로",
  shortDesc: "거대화",
  icon: "src/sprites/icons/imprinticons/03Enlarge.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/enlarge.png",
  levels: [
    {
      stats: {
        duration: 4,
        hpBoost: 0.30,
        atkBoost: 0.25,
        chance: 0.15
      },
      desc: "공격을 맞을 때 15% 확률로 4초 동안 거대화 상태가 된다",
      shortDesc: "거대화"
    },
    {
      stats: {
        duration: 5,
        hpBoost: 0.30,
        atkBoost: 0.25,
        chance: 0.15
      },
      desc: "공격을 맞을 때 15% 확률로 5초 동안 거대화 상태가 된다",
      shortDesc: "거대화"
    },
    {
      stats: {
        duration: 6,
        hpBoost: 0.30,
        atkBoost: 0.25,
        chance: 0.15
      },
      desc: "공격을 맞을 때 15% 확률로 6초 동안 거대화 상태가 된다",
      shortDesc: "거대화"
    },
    {
      stats: {
        duration: 8,
        hpBoost: 0.30,
        atkBoost: 0.25,
        chance: 0.15
      },
      desc: "공격을 맞을 때 15% 확률로 8초 동안 거대화 상태가 된다",
      shortDesc: "거대화"
    },
    {
      stats: {
        duration: 10,
        hpBoost: 0.30,
        atkBoost: 0.25,
        chance: 0.15
      },
      desc: "공격을 맞을 때 15% 확률로 10초 동안 거대화 상태가 된다",
      shortDesc: "거대화"
    }
  ]
},
    {
  id: "execute",
  name: "처형",
  nameKo: "처형",
  tag: "buff",
  condition: "공격 적중시",
  shortDesc: "처형",
  icon: "src/sprites/icons/imprinticons/03Execute.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/execute.png",
  levels: [
    {
      stats: {
        threshold: 0.12
      },
      desc: "직접 공격 시 체력이 12% 이하인 적(보스 제외)을 즉시 처치한다",
      shortDesc: "처형"
    },
    {
      stats: {
        threshold: 0.14
      },
      desc: "직접 공격 시 체력이 14% 이하인 적(보스 제외)을 즉시 처치한다",
      shortDesc: "처형"
    },
    {
      stats: {
        threshold: 0.16
      },
      desc: "직접 공격 시 체력이 16% 이하인 적(보스 제외)을 즉시 처치한다",
      shortDesc: "처형"
    },
    {
      stats: {
        threshold: 0.18
      },
      desc: "직접 공격 시 체력이 18% 이하인 적(보스 제외)을 즉시 처치한다",
      shortDesc: "처형"
    },
    {
      stats: {
        threshold: 0.20
      },
      desc: "직접 공격 시 체력이 20% 이하인 적(보스 제외)을 즉시 처치한다",
      shortDesc: "처형"
    }
  ]
},
    {
  id: "earthquake",
  name: "지진",
  nameKo: "지진",
  tag: "body",
  condition: "공격 시 8%",
  shortDesc: "전장붕괴",
  icon: "src/sprites/icons/imprinticons/04Earthquake.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/earthquake.png",
  levels: [
    {
      stats: {
        damageMult: 2.20,
        chance: 0.08,
        icd: 6.0,
        stunDur: 0.8
      },
      desc: "공격 적중 시 전장 적 전체에게 공격력 220% 피해와 기절을 준다",
      shortDesc: "전장붕괴"
    },
    {
      stats: {
        damageMult: 2.60,
        chance: 0.08,
        icd: 6.0,
        stunDur: 0.8
      },
      desc: "공격 적중 시 전장 적 전체에게 공격력 260% 피해와 기절을 준다",
      shortDesc: "전장붕괴"
    },
    {
      stats: {
        damageMult: 3.00,
        chance: 0.08,
        icd: 6.0,
        stunDur: 0.8
      },
      desc: "공격 적중 시 전장 적 전체에게 공격력 300% 피해와 기절을 준다",
      shortDesc: "전장붕괴"
    },
    {
      stats: {
        damageMult: 3.40,
        chance: 0.08,
        icd: 6.0,
        stunDur: 0.8
      },
      desc: "공격 적중 시 전장 적 전체에게 공격력 340% 피해와 기절을 준다",
      shortDesc: "전장붕괴"
    },
    {
      stats: {
        damageMult: 4.00,
        chance: 0.08,
        icd: 6.0,
        stunDur: 0.8
      },
      desc: "공격 적중 시 전장 적 전체에게 공격력 400% 피해와 기절을 준다",
      shortDesc: "전장붕괴"
    }
  ]
},
    {
  id: "annihilation",
  name: "궤멸",
  nameKo: "궤멸",
  tag: "spawn",
  condition: "공격 시 35% 확률로",
  shortDesc: "광역궤멸",
  icon: "src/sprites/icons/imprinticons/04Annihilation.png",
  levels: [
    {
      stats: {
        damageMult: 1.60,
        chance: 0.35,
        maxTargets: 5,
        range: 60
      },
      desc: "공격 시 35% 확률로 주변 최대 5명의 적에게 공격력 160%의 궤멸 피해를 준다",
      shortDesc: "광역궤멸"
    },
    {
      stats: {
        damageMult: 1.80,
        chance: 0.35,
        maxTargets: 5,
        range: 60
      },
      desc: "공격 시 35% 확률로 주변 최대 5명의 적에게 공격력 180%의 궤멸 피해를 준다",
      shortDesc: "광역궤멸"
    },
    {
      stats: {
        damageMult: 2.10,
        chance: 0.35,
        maxTargets: 5,
        range: 60
      },
      desc: "공격 시 35% 확률로 주변 최대 5명의 적에게 공격력 210%의 궤멸 피해를 준다",
      shortDesc: "광역궤멸"
    },
    {
      stats: {
        damageMult: 2.50,
        chance: 0.35,
        maxTargets: 5,
        range: 60
      },
      desc: "공격 시 35% 확률로 주변 최대 5명의 적에게 공격력 250%의 궤멸 피해를 준다",
      shortDesc: "광역궤멸"
    },
    {
      stats: {
        damageMult: 3.00,
        chance: 0.35,
        maxTargets: 5,
        range: 60
      },
      desc: "공격 시 35% 확률로 주변 최대 5명의 적에게 공격력 300%의 궤멸 피해를 준다",
      shortDesc: "광역궤멸"
    }
  ]
},
    {
  id: "meteor",
  name: "메테오",
  nameKo: "메테오",
  tag: "spawn",
  condition: "공격시 10% 확률로",
  shortDesc: "운석낙하",
  icon: "src/sprites/icons/imprinticons/04Meteor.png",
  levels: [
    {
      stats: {
        damageMult: 2.80,
        chance: 0.10,
        icd: 8.0
      },
      desc: "공격 시 10% 확률로 거대한 메테오를 떨어뜨린다 (피해 280%)",
      shortDesc: "운석낙하"
    },
    {
      stats: {
        damageMult: 3.20,
        chance: 0.10,
        icd: 8.0
      },
      desc: "공격 시 10% 확률로 거대한 메테오를 떨어뜨린다 (피해 320%)",
      shortDesc: "운석낙하"
    },
    {
      stats: {
        damageMult: 3.60,
        chance: 0.10,
        icd: 8.0
      },
      desc: "공격 시 10% 확률로 거대한 메테오를 떨어뜨린다 (피해 360%)",
      shortDesc: "운석낙하"
    },
    {
      stats: {
        damageMult: 4.20,
        chance: 0.10,
        icd: 8.0
      },
      desc: "공격 시 10% 확률로 거대한 메테오를 떨어뜨린다 (피해 420%)",
      shortDesc: "운석낙하"
    },
    {
      stats: {
        damageMult: 5.00,
        chance: 0.10,
        icd: 8.0
      },
      desc: "공격 시 10% 확률로 거대한 메테오를 떨어뜨린다 (피해 500%)",
      shortDesc: "운석낙하"
    }
  ]
},
    {
  id: "shadow_clone",
  name: "분신술",
  nameKo: "분신술",
  tag: "spawn",
  condition: "상시 (전투 시)",
  shortDesc: "그림자분신",
  icon: "src/sprites/icons/imprinticons/04ShadowClone.png",
  levels: [
    {
      stats: {
        hpFrac: 0.55,
        atkFrac: 0.70,
        dur: 8,
        respawn: 2
      },
      desc: "분신을 소환해 함께 싸운다. 분신이 쓰러지면 2초 후 다시 소환된다",
      shortDesc: "그림자분신"
    },
    {
      stats: {
        hpFrac: 0.60,
        atkFrac: 0.75,
        dur: 8,
        respawn: 2
      },
      desc: "더 강한 분신을 소환해 함께 싸운다. 분신이 쓰러지면 2초 후 다시 소환된다",
      shortDesc: "그림자분신"
    },
    {
      stats: {
        hpFrac: 0.65,
        atkFrac: 0.80,
        dur: 8,
        respawn: 2
      },
      desc: "강력한 분신을 소환해 함께 싸운다. 분신이 쓰러지면 2초 후 다시 소환된다",
      shortDesc: "그림자분신"
    },
    {
      stats: {
        hpFrac: 0.70,
        atkFrac: 0.85,
        dur: 8,
        respawn: 2
      },
      desc: "더욱 강력한 분신을 소환해 함께 싸운다. 분신이 쓰러지면 2초 후 다시 소환된다",
      shortDesc: "그림자분신"
    },
    {
      stats: {
        hpFrac: 0.75,
        atkFrac: 0.90,
        dur: 8,
        respawn: 2
      },
      desc: "본체와 비슷한 강함의 분신을 소환해 함께 싸운다. 분신이 쓰러지면 2초 후 다시 소환된다",
      shortDesc: "그림자분신"
    }
  ]
},
    {
  id: "panther_fury",
  name: "흑표의 맹습",
  nameKo: "흑표의 맹습",
  tag: "spawn",
  condition: "상시 (전투 시)",
  shortDesc: "흑표범",
  icon: "src/sprites/icons/imprinticons/04PantherFury.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/pantherscratch.png",
  levels: [
    {
      stats: {
        hpFrac: 0.40,
        atkFrac: 0.55,
        dur: 10,
        cooldown: 5
      },
      desc: "유닛의 체력 40%, 공격력 55%를 가진 흑표범을 소환한다",
      shortDesc: "흑표범"
    },
    {
      stats: {
        hpFrac: 0.50,
        atkFrac: 0.65,
        dur: 10,
        cooldown: 5
      },
      desc: "유닛의 체력 50%, 공격력 65%를 가진 흑표범을 소환한다",
      shortDesc: "흑표범"
    },
    {
      stats: {
        hpFrac: 0.60,
        atkFrac: 0.75,
        dur: 10,
        cooldown: 5
      },
      desc: "유닛의 체력 60%, 공격력 75%를 가진 흑표범을 소환한다",
      shortDesc: "흑표범"
    },
    {
      stats: {
        hpFrac: 0.70,
        atkFrac: 0.85,
        dur: 10,
        cooldown: 5
      },
      desc: "유닛의 체력 70%, 공격력 85%를 가진 흑표범을 소환한다",
      shortDesc: "흑표범"
    },
    {
      stats: {
        hpFrac: 0.80,
        atkFrac: 1.00,
        dur: 10,
        cooldown: 5
      },
      desc: "유닛의 체력 80%, 공격력 100%를 가진 흑표범을 소환한다",
      shortDesc: "흑표범"
    }
  ]
},
    {
  id: "revival",
  name: "부활",
  nameKo: "부활",
  tag: "buff",
  condition: "사망 시",
  shortDesc: "전장복귀",
  icon: "src/sprites/icons/imprinticons/04Revival.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/cross.png",
  levels: [
    {
      stats: {
        hpFrac: 0.40,
        atkBoost: 0.20,
        duration: 4
      },
      desc: "사망 시 한 번 부활한다. 체력 40%으로 되살아나며 공격력 +20% (4초)",
      shortDesc: "전장복귀"
    },
    {
      stats: {
        hpFrac: 0.50,
        atkBoost: 0.25,
        duration: 5
      },
      desc: "사망 시 한 번 부활한다. 체력 50%으로 되살아나며 공격력 +25% (5초)",
      shortDesc: "전장복귀"
    },
    {
      stats: {
        hpFrac: 0.60,
        atkBoost: 0.30,
        duration: 6
      },
      desc: "사망 시 한 번 부활한다. 체력 60%으로 되살아나며 공격력 +30% (6초)",
      shortDesc: "전장복귀"
    },
    {
      stats: {
        hpFrac: 0.70,
        atkBoost: 0.35,
        duration: 7
      },
      desc: "사망 시 한 번 부활한다. 체력 70%으로 되살아나며 공격력 +35% (7초)",
      shortDesc: "전장복귀"
    },
    {
      stats: {
        hpFrac: 0.80,
        atkBoost: 0.40,
        duration: 8
      },
      desc: "사망 시 한 번 부활한다. 체력 80%으로 되살아나며 공격력 +40% (8초)",
      shortDesc: "전장복귀"
    }
  ]
},
    {
  id: "majesty",
  name: "위엄",
  nameKo: "위엄",
  tag: "debuff",
  condition: "상시 (생존 시)",
  shortDesc: "적 약화",
  icon: "src/sprites/icons/imprinticons/05Majesty.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/angry.png",
  levels: [
    {
      stats: {
        atkDebuff: 0.12,
        hpDebuff: 0.15
      },
      desc: "존재만으로 모든 적의 공격력 -12%, 최대 체력 -15% 감소",
      shortDesc: "적 약화"
    },
    {
      stats: {
        atkDebuff: 0.20,
        hpDebuff: 0.23
      },
      desc: "존재만으로 모든 적의 공격력 -20%, 최대 체력 -23% 감소",
      shortDesc: "적 약화"
    },
    {
      stats: {
        atkDebuff: 0.27,
        hpDebuff: 0.30
      },
      desc: "존재만으로 모든 적의 공격력 -27%, 최대 체력 -30% 감소",
      shortDesc: "적 약화"
    },
    {
      stats: {
        atkDebuff: 0.35,
        hpDebuff: 0.38
      },
      desc: "존재만으로 모든 적의 공격력 -35%, 최대 체력 -38% 감소",
      shortDesc: "적 약화"
    },
    {
      stats: {
        atkDebuff: 0.42,
        hpDebuff: 0.45
      },
      desc: "존재만으로 모든 적의 공격력 -42%, 최대 체력 -45% 감소",
      shortDesc: "적 약화"
    }
  ]
},
    {
  id: "ruin",
  name: "섬멸",
  nameKo: "섬멸",
  tag: "buff",
  condition: "상시",
  shortDesc: "지속압살",
  icon: "src/sprites/icons/imprinticons/05Ruin.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/eye.png",
  levels: [
    {
      stats: {
        dotRatio: 0.06
      },
      desc: "존재만으로 모든 적이 1초마다 해당 유닛 공격력의 6% 지속 피해를 받는다.",
      shortDesc: "지속압살"
    },
    {
      stats: {
        dotRatio: 0.09
      },
      desc: "존재만으로 모든 적이 1초마다 해당 유닛 공격력의 9% 지속 피해를 받는다.",
      shortDesc: "지속압살"
    },
    {
      stats: {
        dotRatio: 0.12
      },
      desc: "존재만으로 모든 적이 1초마다 해당 유닛 공격력의 12% 지속 피해를 받는다.",
      shortDesc: "지속압살"
    },
    {
      stats: {
        dotRatio: 0.16
      },
      desc: "존재만으로 모든 적이 1초마다 해당 유닛 공격력의 16% 지속 피해를 받는다.",
      shortDesc: "지속압살"
    },
    {
      stats: {
        dotRatio: 0.20
      },
      desc: "존재만으로 모든 적이 1초마다 해당 유닛 공격력의 20% 지속 피해를 받는다.",
      shortDesc: "지속압살"
    }
  ]
},
    {
  id: "colossus_descent",
  name: "거신강림",
  nameKo: "거신강림",
  tag: "spawn",
  condition: "상시",
  shortDesc: "거신소환",
  icon: "src/sprites/icons/imprinticons/05ColossusDescent.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/golem.png",
  levels: [
    {
      stats: {
        hpFrac: 2.00,
        atkFrac: 0.40,
        skillDmg: 1.00,
        stun: 0.0,
        respawn: 3,
        skillEvery: 5,
        skillTargets: 5,
        knockback: 20
      },
      desc: "유닛의 체력 200%, 공격력 40%인 거신을 소환한다.",
      shortDesc: "거신소환"
    },
    {
      stats: {
        hpFrac: 2.40,
        atkFrac: 0.50,
        skillDmg: 1.40,
        stun: 0.0,
        respawn: 3,
        skillEvery: 5,
        skillTargets: 5,
        knockback: 22
      },
      desc: "유닛의 체력 240%, 공격력 50%인 거신을 소환한다.",
      shortDesc: "거신소환"
    },
    {
      stats: {
        hpFrac: 3.00,
        atkFrac: 0.60,
        skillDmg: 2.00,
        stun: 0.4,
        respawn: 3,
        skillEvery: 5,
        skillTargets: 5,
        knockback: 25
      },
      desc: "유닛의 체력 300%, 공격력 60%인 거신을 소환한다. 거신이 넉백후 적을 0.4초 기절 시킨다",
      shortDesc: "거신소환"
    },
    {
      stats: {
        hpFrac: 3.40,
        atkFrac: 0.75,
        skillDmg: 2.40,
        stun: 0.6,
        respawn: 3,
        skillEvery: 5,
        skillTargets: 5,
        knockback: 28
      },
      desc: "유닛의 체력 340%, 공격력 75%인 거신을 소환한다. 거신이 넉백후 적을 0.6초 기절 시킨다",
      shortDesc: "거신소환"
    },
    {
      stats: {
        hpFrac: 4.00,
        atkFrac: 0.90,
        skillDmg: 3.00,
        stun: 0.8,
        respawn: 3,
        skillEvery: 5,
        skillTargets: 5,
        knockback: 32
      },
      desc: "유닛의 체력 400%, 공격력 90%인 거신을 소환한다. 거신이 넉백후 적을 0.8초 기절 시킨다",
      shortDesc: "거신소환"
    }
  ]
},
    {
  id: "overlord",
  name: "군주",
  nameKo: "군주",
  tag: "spawn",
  condition: "적 처치 후",
  shortDesc: "그림자 군주",
  icon: "src/sprites/icons/imprinticons/05Overlord.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/fear.png",
  levels: [
    {
      stats: {
        maxFollowers: 2,
        pwrMul: 1.00
      },
      desc: "처치한 모든 종류의 적을 최대 2명 부하로 만든다",
      shortDesc: "그림자 군주"
    },
    {
      stats: {
        maxFollowers: 3,
        pwrMul: 1.00
      },
      desc: "처치한 모든 종류의 적을 최대 3명 부하로 만든다",
      shortDesc: "그림자 군주"
    },
    {
      stats: {
        maxFollowers: 4,
        pwrMul: 1.00
      },
      desc: "처치한 모든 종류의 적을 최대 4명 부하로 만든다",
      shortDesc: "그림자 군주"
    },
    {
      stats: {
        maxFollowers: 4,
        pwrMul: 2.00
      },
      desc: "처치한 모든 종류의 적을 최대 4명 부하로 만들고 그림자들이 더 강해진다",
      shortDesc: "그림자 군주"
    },
    {
      stats: {
        maxFollowers: 4,
        pwrMul: 4.00
      },
      desc: "처치한 모든 종류의 적을 최대 4명 부하로 만들고 그림자들이 더욱 강해진다",
      shortDesc: "그림자 군주"
    }
  ]
},
    {
  id: "undying_soul",
  name: "불사혼",
  nameKo: "불사혼",
  tag: "buff",
  condition: "사망 시",
  shortDesc: "사후전투",
  icon: "src/sprites/icons/imprinticons/05UndyingSoul.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/holy.png",
  levels: [
    {
      stats: {
        atkFrac: 0.40
      },
      desc: "사망 시, 공격력 40%의 불사혼 상태로 전투에 남는다",
      shortDesc: "사후전투"
    },
    {
      stats: {
        atkFrac: 0.60
      },
      desc: "사망 시, 공격력 60%의 불사혼 상태로 전투에 남는다",
      shortDesc: "사후전투"
    },
    {
      stats: {
        atkFrac: 0.80
      },
      desc: "사망 시, 공격력 80%의 불사혼 상태로 전투에 남는다",
      shortDesc: "사후전투"
    },
    {
      stats: {
        atkFrac: 1.00
      },
      desc: "사망 시, 공격력 100%의 불사혼 상태로 전투에 남는다",
      shortDesc: "사후전투"
    },
    {
      stats: {
        atkFrac: 1.20
      },
      desc: "사망 시, 공격력 120%의 불사혼 상태로 전투에 남는다",
      shortDesc: "사후전투"
    }
  ]
},
    {
  id: "timeless",
  name: "타임리스",
  nameKo: "타임리스",
  tag: "buff",
  condition: "공격 시 8% 확률로",
  shortDesc: "시간정지",
  icon: "src/sprites/icons/imprinticons/05Timeless.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/hourglass.png",
  levels: [
    {
      stats: {
        chance: 0.08,
        duration: 3,
        icd: 5
      },
      desc: "공격 시 8% 확률로 3초동안 시간을 정지 시킨다",
      shortDesc: "시간정지"
    },
    {
      stats: {
        chance: 0.10,
        duration: 3.5,
        icd: 5
      },
      desc: "공격 시 10% 확률로 3.5초동안 시간을 정지 시킨다",
      shortDesc: "시간정지"
    },
    {
      stats: {
        chance: 0.12,
        duration: 4,
        icd: 5
      },
      desc: "공격 시 12% 확률로 4초동안 시간을 정지 시킨다",
      shortDesc: "시간정지"
    },
    {
      stats: {
        chance: 0.15,
        duration: 5,
        icd: 5
      },
      desc: "공격 시 15% 확률로 5초동안 시간을 정지 시킨다",
      shortDesc: "시간정지"
    },
    {
      stats: {
        chance: 0.18,
        duration: 6,
        icd: 5
      },
      desc: "공격 시 18% 확률로 6초동안 시간을 정지 시킨다",
      shortDesc: "시간정지"
    }
  ]
},
    {
  id: "amplify",
  name: "증폭 (스킬)",
  nameKo: "증폭 (스킬)",
  tag: "buff",
  condition: "스킬 발동 시",
  shortDesc: "범위증가",
  icon: "src/sprites/icons/imprinticons/01Amplify.png",
  shortIcon: "src/sprites/icons/imprinticons/shortsicons/skillsizeupgrade.png",
  levels: [
    {
      stats: {
        skillRangeMult: 1.30
      },
      desc: "스킬 크기 30% 증가",
      shortDesc: "범위증가"
    },
    {
      stats: {
        skillRangeMult: 1.35
      },
      desc: "스킬 크기 35% 증가",
      shortDesc: "범위증가"
    },
    {
      stats: {
        skillRangeMult: 1.40
      },
      desc: "스킬 크기 40% 증가",
      shortDesc: "범위증가"
    },
    {
      stats: {
        skillRangeMult: 1.45
      },
      desc: "스킬 크기 45% 증가",
      shortDesc: "범위증가"
    },
    {
      stats: {
        skillRangeMult: 1.50
      },
      desc: "스킬 크기 50% 증가",
      shortDesc: "범위증가"
    }
  ]
}
];

/** 供按 id 查询的索引（由 IMPRINT_DEFINITIONS 派生） */
export const IMPRINT_BY_ID: Record<string, ImprintDef> = (() => {
    const m: Record<string, ImprintDef> = {};
    for (const d of IMPRINT_DEFINITIONS) m[d.id] = d;
    return m;
})();

/**
 * 6 符号 × 5 品级 = 30 个映射（手工转录自 src/ui/imprint.lua L605-694 getImprintFromUnit）。
 * 顺序：prism / legendary / rare / advanced / normal，与 Lua 的 if-elseif 顺序一致。
 */
export const IMPRINT_BY_UNIT: Record<SymbolKey, Record<GradeKey, string>> = {
    W: { prism: 'majesty', legendary: 'earthquake', rare: 'self_destruct', advanced: 'bash', normal: 'brace' },
    S: { prism: 'undying_soul', legendary: 'panther_fury', rare: 'fear', advanced: 'knockback', normal: 'pierce' },
    A: { prism: 'timeless', legendary: 'annihilation', rare: 'chain', advanced: 'blind', normal: 'volley' },
    M: { prism: 'colossus_descent', legendary: 'meteor', rare: 'chill', advanced: 'poison', normal: 'transfer' },
    H: { prism: 'ruin', legendary: 'revival', rare: 'enlarge', advanced: 'block', normal: 'overdrive' },
    D: { prism: 'overlord', legendary: 'shadow_clone', rare: 'execute', advanced: 'lifesteal', normal: 'relentless' },
};

/** 与原版 M.imprint 同构的命名空间对象 */
export const imprint = {
    slots: IMPRINT_SLOTS,
    definitions: IMPRINT_BY_ID,
};

export function getImprint(id: string): ImprintDef | undefined {
    return IMPRINT_BY_ID[id];
}

export function getImprintForUnit(sym: SymbolKey, grade: GradeKey): ImprintDef | undefined {
    const row = IMPRINT_BY_UNIT[sym];
    if (!row) return undefined;
    return getImprint(row[grade]);
}
