/**
 * 道具运行时接入（商店背包 → 战斗 / 经济）。
 *
 * 原版道具分两类（item.lua）：
 *   - BATTLE：直接进全局 BattleMods（EffectSystem 已按 effectValues 聚合）；
 *   - TRAINING：只作用于对应兵种（전사/궁수/창병/법사/기병/결투사 系），
 *     原先在 TS 里完全没接入，导致「训练书」买了没有任何效果。
 * 本模块负责：
 *   1) 把 shopSystem.inventory 同步进 EffectSystem（等级 = 购买次数）；
 *   2) 给 WaveFactory 提供逐兵种训练乘区。
 */

import { shopSystem } from '../Systems/ShopSystem';
import { effectSystem } from '../Systems/EffectSystem';
import { getItemById, ItemDef } from '../../Model/Config/ItemData';

/** 训练书 id → 适用兵种（symbol）。注意 ItemData 的 id：31~36 为训练书 */
const TRAINING_SYMBOL: Record<string, string[]> = {
    '31': ['W'],            // WarriorTraining  전사 계열
    '32': ['A'],            // ArcherTraining   궁수 계열
    '33': ['S'],            // SpearmanTraining 창병 계열
    '34': ['M'],            // MageTraining     법사 계열
    '35': ['H'],            // CavalryTraining  기병 계열
    '36': ['W'],            // DuelistTraining  결투사 계열
    '37': ['W', 'S', 'H'],  // ShieldManual     전사 계열(방패)
    '38': ['A'],            // VolleyManual     궁수 계열
};

function valueAt(def: ItemDef, field: string, level: number, fallback: number): number {
    const arr: any = (def.effectValues as any)[field];
    if (!Array.isArray(arr) || arr.length === 0) return fallback;
    const idx = Math.min(Math.max(1, level) - 1, arr.length - 1);
    const v = Number(arr[idx]);
    return isFinite(v) ? v : fallback;
}

/** 背包 id → 等级（购买次数，clamp 到 maxLevel） */
export function inventoryLevels(ids?: string[]): Record<string, number> {
    const list = ids || (shopSystem && shopSystem.inventory) || [];
    const counts: Record<string, number> = {};
    for (let i = 0; i < list.length; i++) {
        const id = String(list[i] || '');
        if (!id) continue;
        counts[id] = (counts[id] || 0) + 1;
    }
    return counts;
}

/** 商店背包 → EffectSystem 同步（每次购买 / 开新局调用） */
export function syncItemEffects(): void {
    effectSystem.syncItemsFromInventory(shopSystem.inventory || []);
}

/** 训练书 37 / 38 的"触发型"效果（由 BattleSimulator 逐单位执行） */
export function trainingExtrasFor(symbol: string, subclass?: string): {
    engageDR: number;
    engageDRDur: number;
    volleyEvery: number;
    volleyBonus: number;
} {
    const levels = inventoryLevels();
    let engageDR = 0;
    let engageDRDur = 6;
    let volleyEvery = 0;
    let volleyBonus = 0;
    const sym = String(symbol);

    const shield = levels['37'];
    if (shield && ['W', 'S', 'H'].indexOf(sym) >= 0) {
        const def = getItemById('37');
        if (def) {
            const level = Math.max(1, Math.floor(shield));
            engageDR = valueAt(def, 'damageReduction', level, 0);
            engageDRDur = Number((def.params as any).engagementDuration) || 6;
        }
    }
    const volley = levels['38'];
    if (volley && sym === 'A') {
        const def = getItemById('38');
        if (def) {
            const level = Math.max(1, Math.floor(volley));
            volleyBonus = valueAt(def, 'bonusDamage', level, 0);
            volleyEvery = Number((def.params as any).attackCount) || 5;
        }
    }
    return { engageDR, engageDRDur, volleyEvery, volleyBonus };
}

export function trainingModsFor(symbol: string, subclass?: string): { hpMul: number; atkMul: number; aspdMul: number } {
    const levels = inventoryLevels();
    let hpMul = 1;
    let atkMul = 1;
    let aspdMul = 1;
    for (const id of Object.keys(levels)) {
        const allow = TRAINING_SYMBOL[id];
        if (!allow) continue;
        if (allow.indexOf(String(symbol)) < 0) continue;
        // 결투사(Duelist) 训练书只作用于决斗系子类；rank1 无子类时按 W 处理
        if (id === '36' && subclass && subclass.length > 0 && !/Duelist|결투사/.test(subclass)) {
            continue;
        }
        const def = getItemById(id);
        if (!def) continue;
        const level = Math.max(1, Math.floor(levels[id] || 1));
        const hp = valueAt(def, 'maxHpBonus', level, 0);
        const atk = valueAt(def, 'atkBonus', level, 0);
        const aspd = valueAt(def, 'aspdBonus', level, 0);
        if (hp) hpMul *= (1 + hp);
        if (atk) atkMul *= (1 + atk);
        if (aspd) aspdMul *= (1 + aspd);
    }
    return { hpMul: hpMul, atkMul: atkMul, aspdMul: aspdMul };
}
