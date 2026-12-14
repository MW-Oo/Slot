/**
 * 升级节点数据表 —— 忠实移植自 SlotBound（LÖVE 原型）src/ui/upgrade.lua。
 * 数据：L541-780 upgrades（30 个节点，key/nodeId/stat/cost/nameKey/descKey/statKey?）。
 * 逻辑：upgradeGradeProbabilities 复刻 L945-974 applyUpgradeEffects；各 getter 复刻 L5309-5421。
 * 纯 TS 数据 + 类型，自包含，不 import 'cc'，不 import 任何项目模块。
 * getter 均接受 maxedKeys: string[]（已满级节点 key 列表），对应原版 upgrades[key].maxed。
 */

export interface UpgradeNode {
    key: string;
    nodeId: string;
    stat: string;
    cost: number;
    nameKey: string;
    descKey: string;
    statKey?: string;
}

/** upgrade.lua L541-780，30 个节点（原版插入顺序） */
export const UPGRADE_NODES: UpgradeNode[] = [
    {
  key: "maxhp",
  nodeId: "A01",
  stat: "5 -> 6",
  cost: 1,
  nameKey: "upgrade_maxhp_name",
  descKey: "upgrade_maxhp_desc"
},
    {
  key: "maxhp2",
  nodeId: "A11",
  stat: "6 -> 7",
  cost: 22,
  nameKey: "upgrade_maxhp2_name",
  descKey: "upgrade_maxhp2_desc",
  statKey: "upgrade_maxhp2_stat"
},
    {
  key: "noviceshield",
  nodeId: "A03",
  stat: "First life loss 0 -> 1",
  cost: 4,
  nameKey: "upgrade_noviceshield_name",
  descKey: "upgrade_noviceshield_desc",
  statKey: "upgrade_noviceshield_stat"
},
    {
  key: "startgold",
  nodeId: "A02",
  stat: "Starting {gold.png} 450 -> 500",
  cost: 2,
  nameKey: "upgrade_startgold_name",
  descKey: "upgrade_startgold_desc",
  statKey: "upgrade_startgold_stat"
},
    {
  key: "comebackspin",
  nodeId: "A06",
  stat: "First spin guaranteed win",
  cost: 20,
  nameKey: "upgrade_comebackspin_name",
  descKey: "upgrade_comebackspin_desc",
  statKey: "upgrade_comebackspin_stat"
},
    {
  key: "gateheal",
  nodeId: "A09",
  stat: "Life recovery",
  cost: 48,
  nameKey: "upgrade_gateheal_name",
  descKey: "upgrade_gateheal_desc",
  statKey: "upgrade_gateheal_stat"
},
    {
  key: "comebackgold",
  nodeId: "A05",
  stat: "After defeat {gold.png} 0 -> 100",
  cost: 9,
  nameKey: "upgrade_comebackgold_name",
  descKey: "upgrade_comebackgold_desc",
  statKey: "upgrade_comebackgold_stat"
},
    {
  key: "startgold2",
  nodeId: "A04",
  stat: "Starting {gold.png} 500 -> 550",
  cost: 7,
  nameKey: "upgrade_startgold2_name",
  descKey: "upgrade_startgold2_desc",
  statKey: "upgrade_startgold2_stat"
},
    {
  key: "slotnudge",
  nodeId: "B02",
  stat: "Nudge spin cost reduction",
  cost: 3,
  nameKey: "upgrade_slotnudge_name",
  descKey: "upgrade_slotnudge_desc",
  statKey: "upgrade_slotnudge_stat"
},
    {
  key: "preptime",
  nodeId: "B03",
  stat: "60s -> 70s",
  cost: 3,
  nameKey: "upgrade_preptime_name",
  descKey: "upgrade_preptime_desc",
  statKey: "upgrade_preptime_stat"
},
    {
  key: "interest",
  nodeId: "B05",
  stat: "Interest 0 -> 50",
  cost: 8,
  nameKey: "upgrade_interest_name",
  descKey: "upgrade_interest_desc",
  statKey: "upgrade_interest_stat"
},
    {
  key: "preptime2",
  nodeId: "B07",
  stat: "70s -> 80s",
  cost: 24,
  nameKey: "upgrade_preptime2_name",
  descKey: "upgrade_preptime2_desc",
  statKey: "upgrade_preptime2_stat"
},
    {
  key: "preptimerdisabled",
  nodeId: "B10",
  stat: "80s -> {infinity}",
  cost: 420,
  nameKey: "upgrade_preptimerdisabled_name",
  descKey: "upgrade_preptimerdisabled_desc",
  statKey: "upgrade_preptimerdisabled_stat"
},
    {
  key: "slotodds",
  nodeId: "S01",
  stat: "Locked -> Unsealed",
  cost: 1,
  nameKey: "upgrade_slotodds_name",
  descKey: "upgrade_slotodds_desc",
  statKey: "upgrade_slotodds_stat"
},
    {
  key: "slotadvanced",
  nodeId: "R01",
  stat: "怨좉툒 0% -> 5%",
  cost: 4,
  nameKey: "upgrade_slotadvanced_name",
  descKey: "upgrade_slotadvanced_desc",
  statKey: "upgrade_slotadvanced_stat"
},
    {
  key: "slotadvanced2",
  nodeId: "R02",
  stat: "Advanced 5% -> 10%",
  cost: 12,
  nameKey: "upgrade_slotadvanced2_name",
  descKey: "upgrade_slotadvanced2_desc",
  statKey: "upgrade_slotadvanced2_stat"
},
    {
  key: "slotadvanced3",
  nodeId: "R03",
  stat: "Advanced 10% -> 15%",
  cost: 28,
  nameKey: "upgrade_slotadvanced3_name",
  descKey: "upgrade_slotadvanced3_desc",
  statKey: "upgrade_slotadvanced3_stat"
},
    {
  key: "slotrare",
  nodeId: "R04",
  stat: "Rare 0% -> 2%",
  cost: 70,
  nameKey: "upgrade_slotrare_name",
  descKey: "upgrade_slotrare_desc",
  statKey: "upgrade_slotrare_stat"
},
    {
  key: "corereroll",
  nodeId: "K01",
  stat: "Free reroll 0 -> 1",
  cost: 10,
  nameKey: "upgrade_corereroll_name",
  descKey: "upgrade_corereroll_desc",
  statKey: "upgrade_corereroll_stat"
},
    {
  key: "firstcorespin",
  nodeId: "K02",
  stat: "First core required spins 0 -> -1",
  cost: 30,
  nameKey: "upgrade_firstcorespin_name",
  descKey: "upgrade_firstcorespin_desc",
  statKey: "upgrade_firstcorespin_stat"
},
    {
  key: "firstcoreuncommon",
  nodeId: "K03",
  stat: "Uncommon core appears",
  cost: 60,
  nameKey: "upgrade_firstcoreuncommon_name",
  descKey: "upgrade_firstcoreuncommon_desc",
  statKey: "upgrade_firstcoreuncommon_stat"
},
    {
  key: "shopreroll",
  nodeId: "M01",
  stat: "Shop reroll discount 0 -> 1",
  cost: 6,
  nameKey: "upgrade_shopreroll_name",
  descKey: "upgrade_shopreroll_desc",
  statKey: "upgrade_shopreroll_stat"
},
    {
  key: "iteminventory",
  nodeId: "M03",
  stat: "Item slots 6 -> 7",
  cost: 45,
  nameKey: "upgrade_iteminventory_name",
  descKey: "upgrade_iteminventory_desc",
  statKey: "upgrade_iteminventory_stat"
},
    {
  key: "itemrefund",
  nodeId: "M04",
  stat: "Refund rate 50% -> 80%",
  cost: 35,
  nameKey: "upgrade_itemrefund_name",
  descKey: "upgrade_itemrefund_desc",
  statKey: "upgrade_itemrefund_stat"
},
    {
  key: "iteminventory2",
  nodeId: "M12",
  stat: "Item slots 7 -> 8",
  cost: 160,
  nameKey: "upgrade_iteminventory2_name",
  descKey: "upgrade_iteminventory2_desc",
  statKey: "upgrade_iteminventory2_stat"
},
    {
  key: "itemresearch",
  nodeId: "M05",
  stat: "2 specialist items added",
  cost: 24,
  nameKey: "upgrade_itemresearch_name",
  descKey: "upgrade_itemresearch_desc",
  statKey: "upgrade_itemresearch_stat"
},
    {
  key: "shoppin",
  nodeId: "M02",
  stat: "Pin product",
  cost: 30,
  nameKey: "upgrade_shoppin_name",
  descKey: "upgrade_shoppin_desc",
  statKey: "upgrade_shoppin_stat"
},
    {
  key: "maxunit",
  nodeId: "B01",
  stat: "5 -> 6",
  cost: 6,
  nameKey: "upgrade_maxunit_name",
  descKey: "upgrade_maxunit_desc"
},
    {
  key: "maxunit2",
  nodeId: "B06",
  stat: "6 -> 7",
  cost: 70,
  nameKey: "upgrade_maxunit2_name",
  descKey: "upgrade_maxunit2_desc",
  statKey: "upgrade_maxunit2_stat"
},
    {
  key: "maxunit3",
  nodeId: "B09",
  stat: "7 -> 8",
  cost: 180,
  nameKey: "upgrade_maxunit3_name",
  descKey: "upgrade_maxunit3_desc",
  statKey: "upgrade_maxunit3_stat"
}
];

export function getUpgradeNode(key: string): UpgradeNode | undefined {
    for (const n of UPGRADE_NODES) {
        if (n.key === key) return n;
    }
    return undefined;
}

function isMaxed(maxedKeys: string[], key: string): boolean {
    return maxedKeys.indexOf(key) >= 0;
}

/**
 * 复刻 applyUpgradeEffects 的单位品阶概率分支（upgrade.lua L945-974）。
 * 按 slotrare → slotadvanced3 → slotadvanced2 → slotadvanced → 默认 的优先级判定。
 */
export function upgradeGradeProbabilities(maxedKeys: string[]): { normal: number; advanced: number; rare: number } {
    if (isMaxed(maxedKeys, 'slotrare')) return { normal: 0.83, advanced: 0.15, rare: 0.02 };
    if (isMaxed(maxedKeys, 'slotadvanced3')) return { normal: 0.85, advanced: 0.15, rare: 0.00 };
    if (isMaxed(maxedKeys, 'slotadvanced2')) return { normal: 0.90, advanced: 0.10, rare: 0.00 };
    if (isMaxed(maxedKeys, 'slotadvanced')) return { normal: 0.95, advanced: 0.05, rare: 0.00 };
    return { normal: 1.00, advanced: 0.00, rare: 0.00 };
}

/* 以下 getter 手工复刻自 upgrade.lua L5309-5421，参数 maxedKeys 对应原版 upgrades[key].maxed */

export function getBattleSpeedMultiplier(): number { return 1.0; }
export function getSpinLuckForceWinProb(): number { return 0.0; }
export function getSpinLuckSuppressDelta(): number { return 0.0; }

export function getMaxUnitBonus(maxedKeys: string[]): number {
    if (isMaxed(maxedKeys, 'maxunit3')) return 3;
    if (isMaxed(maxedKeys, 'maxunit2')) return 2;
    if (isMaxed(maxedKeys, 'maxunit')) return 1;
    return 0;
}
export function getBaseHPBonus(maxedKeys: string[]): number {
    if (isMaxed(maxedKeys, 'maxhp2')) return 2;
    if (isMaxed(maxedKeys, 'maxhp')) return 1;
    return 0;
}
export function getEarlyBaseShieldEnabled(maxedKeys: string[]): boolean { return isMaxed(maxedKeys, 'noviceshield'); }
export function getStartGoldBonus(maxedKeys: string[]): number {
    if (isMaxed(maxedKeys, 'startgold2')) return 100;
    return isMaxed(maxedKeys, 'startgold') ? 50 : 0;
}
export function getComebackGuaranteedSpinEnabled(maxedKeys: string[]): boolean { return isMaxed(maxedKeys, 'comebackspin'); }
export function getGateRecoveryEnabled(maxedKeys: string[]): boolean { return isMaxed(maxedKeys, 'gateheal'); }
export function getComebackGoldBonus(maxedKeys: string[]): number { return isMaxed(maxedKeys, 'comebackgold') ? 100 : 0; }
export function getNudgeEnabled(): boolean { return true; }
export function getNudgeMissDiscountEnabled(maxedKeys: string[]): boolean { return isMaxed(maxedKeys, 'slotnudge'); }
export function getPrepTimeBonusSec(maxedKeys: string[]): number {
    if (isMaxed(maxedKeys, 'preptime2')) return 20;
    return isMaxed(maxedKeys, 'preptime') ? 10 : 0;
}
export function isPrepTimerDisabled(maxedKeys: string[]): boolean { return isMaxed(maxedKeys, 'preptimerdisabled'); }
export function getMaxInterestBonus(maxedKeys: string[]): number { return isMaxed(maxedKeys, 'interest') ? 50 : 0; }
export function getCoreFreeRerollBonus(maxedKeys: string[]): number { return isMaxed(maxedKeys, 'corereroll') ? 1 : 0; }
export function getFirstCoreSpinReqDelta(maxedKeys: string[]): number { return isMaxed(maxedKeys, 'firstcorespin') ? -1 : 0; }
export function getFirstCoreUncommonGuarantee(maxedKeys: string[]): number { return isMaxed(maxedKeys, 'firstcoreuncommon') ? 1 : 0; }
export function getShopFirstRerollDiscount(maxedKeys: string[]): number { return isMaxed(maxedKeys, 'shopreroll') ? 1 : 0; }
export function getItemInventoryAdd(maxedKeys: string[]): number {
    if (isMaxed(maxedKeys, 'iteminventory2')) return 2;
    return isMaxed(maxedKeys, 'iteminventory') ? 1 : 0;
}
export function getItemRefundRate(maxedKeys: string[]): number { return isMaxed(maxedKeys, 'itemrefund') ? 0.8 : 0.5; }
export function getItemResearchTier(maxedKeys: string[]): number { return isMaxed(maxedKeys, 'itemresearch') ? 1 : 0; }
export function getShopPinCount(maxedKeys: string[]): number { return isMaxed(maxedKeys, 'shoppin') ? 1 : 0; }
