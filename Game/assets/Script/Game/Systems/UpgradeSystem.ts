/**
 * 【职责】局外升级树（纯逻辑层）：30 个节点的列表 / 可购买判定 / 购买扣石 / 加成汇总 / 重置。
 *          不 import 'cc'，可在纯 Node（CommonJS 产物）下直接 require 运行。
 * 【依赖数据表】Model/Config/UpgradeData.ts：
 *          - UPGRADE_NODES（30 个节点）、getUpgradeNode(key)
 *          - 各 getter 均接受 maxedKeys: string[]，本模块传 this.ownedKeys。
 * 【UpgradeNodeView 的 name / desc 取值来源假设】
 *   UpgradeData 只提供本地化键（nameKey / descKey）与 stat 效果摘要，没有直接显示文案：
 *   - name 透传 node.nameKey（UI 可用它 / node.key 去本地化表换文案）；
 *   - desc 用 node.stat（数据表里唯一人类可读的效果摘要，如 "5 -> 6"）。
 *   cost 取 node.cost，owned 由 this.ownedKeys 判定。
 * 【totalBonus() 调用的 getter（以 UpgradeData 实际导出名为准）】
 *   startGold               <- getStartGoldBonus
 *   baseHP                  <- getBaseHPBonus
 *   maxUnit                 <- getMaxUnitBonus
 *   prepTimeSec             <- getPrepTimeBonusSec      （注意不是 getPrepTimeBonus）
 *   maxInterest             <- getMaxInterestBonus      （注意不是 getInterestBonus）
 *   coreFreeReroll          <- getCoreFreeRerollBonus
 *   shopFirstRerollDiscount <- getShopFirstRerollDiscount
 *   itemInventoryAdd        <- getItemInventoryAdd
 *   itemRefundRate          <- getItemRefundRate
 * 【事件总线】Manager/EventBus.ts 的 eventBus（on 只有 2 个参数；emit 用 `as any` 规避联合类型）。
 * 【事件列表】
 *   - 'upgradePurchased'  buy() 成功，payload = { key, cost, stones }
 *   - 'stonesChanged'     grantStones() / buy() 成功后，payload = 当前 stones
 *   注：reset() 按字面契约只重置状态、不广播事件，UI 层需主动刷新。
 */

import {
    UPGRADE_NODES,
    getUpgradeNode,
    getStartGoldBonus,
    getBaseHPBonus,
    getMaxUnitBonus,
    getPrepTimeBonusSec,
    getMaxInterestBonus,
    getCoreFreeRerollBonus,
    getShopFirstRerollDiscount,
    getItemInventoryAdd,
    getItemRefundRate,
} from '../../Model/Config/UpgradeData';
import { eventBus } from '../../Manager/EventBus';

export interface UpgradeNodeView {
    key: string;
    name: string;
    /** 本地化键（localization.lua upgrade_*_name / upgrade_*_desc） */
    nameKey: string;
    descKey: string;
    cost: number;
    owned: boolean;
    desc: string;
}

export class UpgradeSystem {
    /** 升级石数量，初始 0 */
    stones: number = 0;
    /** 已购买节点 key */
    ownedKeys: string[] = [];

    /** 30 个节点的视图列表 */
    list(): UpgradeNodeView[] {
        const out: UpgradeNodeView[] = [];
        for (const n of UPGRADE_NODES) {
            out.push({
                key: n.key,
                name: n.nameKey,
                nameKey: n.nameKey,
                descKey: n.descKey,
                cost: n.cost,
                owned: this.ownedKeys.indexOf(n.key) >= 0,
                desc: n.stat,
            });
        }
        return out;
    }

    /** 是否可购买：节点存在 + 未拥有 + 石头够 */
    canBuy(key: string): boolean {
        const n = getUpgradeNode(key);
        if (!n) return false;
        if (this.ownedKeys.indexOf(key) >= 0) return false;
        return this.stones >= n.cost;
    }

    /** 购买：扣石、记录、广播 'upgradePurchased' + 'stonesChanged' */
    buy(key: string): { ok: boolean; reason?: string; cost: number } {
        const n = getUpgradeNode(key);
        if (!n) return { ok: false, reason: 'unknownKey', cost: 0 };
        if (this.ownedKeys.indexOf(key) >= 0) return { ok: false, reason: 'alreadyOwned', cost: n.cost };
        if (this.stones < n.cost) return { ok: false, reason: 'notEnoughStones', cost: n.cost };

        this.stones -= n.cost;
        this.ownedKeys.push(key);
        eventBus.emit('upgradePurchased' as any, { key: key, cost: n.cost, stones: this.stones });
        eventBus.emit('stonesChanged' as any, this.stones);
        return { ok: true, cost: n.cost };
    }

    /** 发放升级石并广播 'stonesChanged' */
    grantStones(n: number): void {
        this.stones += Math.max(0, Math.floor(Number(n) || 0));
        eventBus.emit('stonesChanged' as any, this.stones);
    }

    /** 汇总已购节点的全部加成（调用 UpgradeData 真实 getter） */
    totalBonus(): {
        startGold: number;
        baseHP: number;
        maxUnit: number;
        prepTimeSec: number;
        maxInterest: number;
        coreFreeReroll: number;
        shopFirstRerollDiscount: number;
        itemInventoryAdd: number;
        itemRefundRate: number;
    } {
        const k = this.ownedKeys;
        return {
            startGold: getStartGoldBonus(k),
            baseHP: getBaseHPBonus(k),
            maxUnit: getMaxUnitBonus(k),
            prepTimeSec: getPrepTimeBonusSec(k),
            maxInterest: getMaxInterestBonus(k),
            coreFreeReroll: getCoreFreeRerollBonus(k),
            shopFirstRerollDiscount: getShopFirstRerollDiscount(k),
            itemInventoryAdd: getItemInventoryAdd(k),
            itemRefundRate: getItemRefundRate(k),
        };
    }

    /** 重置石头与已购节点（不广播事件，见文件头说明） */
    reset(): void {
        this.stones = 0;
        this.ownedKeys = [];
    }
}

/** 全局单例（构造函数内无任何可能抛错的 IO） */
export const upgradeSystem = new UpgradeSystem();
