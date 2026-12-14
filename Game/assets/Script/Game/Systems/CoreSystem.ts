/**
 * 【职责】核心（遗物）三选一（纯逻辑层）：按已选次数档位生成报价、记录已拥有、每轮一次免费重 roll。
 *          不 import 'cc'，可在纯 Node（CommonJS 产物）下直接 require 运行。
 * 【依赖数据表】Model/Config/CoreData.ts：
 *          - offer(n, selectionOrder, rngFn) —— 按档位权重抽不重复核心的主逻辑
 *          - OFFER_RARITY_WEIGHTS_BY_ORDER（8 档权重，用于把 selectionOrder clamp 到 1..8）
 *          - INITIAL_OFFER_CORE_IDS（24 个默认解锁 id，用作报价池校验 / 兜底补齐）
 *          - getCore(id) —— 兜底补齐时按 id 取 CoreDef
 * 【事件总线】Manager/EventBus.ts 的 eventBus（on 只有 2 个参数；emit 用 `as any` 规避联合类型）。
 * 【事件列表】
 *   - 'coreOpened'        open()，payload = CoreOffer[]
 *   - 'coreSelected'      select() 成功，payload = 被选中的 CoreOffer
 *   - 'coreClosed'        close()，无 payload
 *   - 'coreOfferChanged'  rerollFree() 成功，payload = CoreOffer[]
 * 【契约说明 / 与字面契约的差异】
 *   - selectionOrder 语义为「已选次数」，初始 0；CoreData.offer 的第二参是 1-based 档位，
 *     故 open() 未传参时用 selectionOrder + 1 作为档位，传参时直接把该数字当档位用。
 *   - select() 成功只记录 owned / selectionOrder++ / 广播 'coreSelected'，不移除报价
 *     （字面契约未要求移除，与 ShopSystem 不同）；offers 保持完整。
 *   - rerollFree() 的「每轮一次」以一次 open() 为一轮：open() 重置免费次数，
 *     未 open 或已用过时返回 false，不广播任何事件。
 */

import {
    OFFER_RARITY_WEIGHTS_BY_ORDER,
    INITIAL_OFFER_CORE_IDS,
    getCore,
    offer as offerCores,
} from '../../Model/Config/CoreData';
import { eventBus } from '../../Manager/EventBus';

export interface CoreOffer {
    index: number;
    id: string;
    name: string;
    desc: string;
    rarity: string;
}

export class CoreSystem {
    /** 当前三个报价 */
    offers: CoreOffer[] = [];
    /** 已拥有的核心 id */
    owned: string[] = [];
    /** 已选次数，初始 0 */
    selectionOrder: number = 0;

    private _order: number = 1;              // 当前报价档位（1-based，传给 CoreData.offer）
    private _rng: () => number = Math.random;
    private _freeRerollUsed: boolean = false;

    /** 开报价：广播 'coreOpened'，并重置本轮免费重 roll 次数 */
    open(selectionOrder?: number, rng?: () => number): CoreOffer[] {
        const order = selectionOrder === undefined ? this.selectionOrder + 1 : selectionOrder;
        this._order = clampOrder(order);
        this._rng = rng || Math.random;
        this._freeRerollUsed = false;
        this.offers = this._roll();
        eventBus.emit('coreOpened' as any, this.offers);
        return this.offers;
    }

    /** 选择：校验 index，记录 owned / selectionOrder++，广播 'coreSelected' */
    select(index: number): { ok: boolean; reason?: string; offer?: CoreOffer } {
        const i = Math.floor(Number(index));
        if (!(i >= 0 && i < this.offers.length)) {
            return { ok: false, reason: 'invalidIndex' };
        }
        const offer = this.offers[i];
        this.owned.push(offer.id);
        this.selectionOrder++;
        eventBus.emit('coreSelected' as any, offer);
        return { ok: true, offer: offer };
    }

    /** 免费重 roll：每轮（每次 open）一次，成功广播 'coreOfferChanged' */
    rerollFree(): boolean {
        if (this._freeRerollUsed) return false;
        if (this.offers.length === 0) return false;
        this._freeRerollUsed = true;
        this.offers = this._roll();
        eventBus.emit('coreOfferChanged' as any, this.offers);
        return true;
    }

    /** 付费重抽（原版核心三选一 reroll）：不限次数，费用由上层按波次递增扣除 */
    rerollPaid(): boolean {
        if (this.offers.length === 0) return false;
        this.offers = this._roll();
        eventBus.emit('coreOfferChanged' as any, this.offers);
        return true;
    }

    /** 关报价：广播 'coreClosed' */
    close(): void {
        eventBus.emit('coreClosed' as any);
    }

    /** 生成三选一：复用 CoreData.offer；不足 3 个时从 INITIAL_OFFER_CORE_IDS 兜底补齐 */
    private _roll(): CoreOffer[] {
        let defs = offerCores(3, this._order, this._rng);
        if (defs.length < 3) {
            const used: { [id: string]: boolean } = {};
            for (const d of defs) used[d.id] = true;
            for (const id of INITIAL_OFFER_CORE_IDS) {
                if (defs.length >= 3) break;
                if (used[id]) continue;
                used[id] = true;
                const d = getCore(id);
                if (d) defs.push(d);
            }
        }

        const out: CoreOffer[] = [];
        for (let i = 0; i < defs.length; i++) {
            const d = defs[i];
            out.push({
                index: i,
                id: d.id,
                name: d.name,
                desc: d.desc,
                rarity: d.rarity,
            });
        }
        return out;
    }
}

/** 把档位 clamp 到 OFFER_RARITY_WEIGHTS_BY_ORDER 的 [1, 8] 区间 */
function clampOrder(order: number): number {
    const n = Math.max(1, Math.floor(Number(order) || 1));
    const max = OFFER_RARITY_WEIGHTS_BY_ORDER.length;
    return n > max ? max : n;
}

/** 全局单例（构造函数内无任何可能抛错的 IO） */
export const coreSystem = new CoreSystem();
