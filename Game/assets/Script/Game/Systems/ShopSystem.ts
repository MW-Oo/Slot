/**
 * 【职责】商店三选一（纯逻辑层）：按波次生成报价、购买扣币入背包、付费重 roll、开关店事件。
 *          不 import 'cc'，可在纯 Node（CommonJS 产物）下直接 require 运行。
 * 【依赖数据表】Model/Config/ItemData.ts：
 *          - ITEM_DEFS（20 个道具定义，id/name/effect/rarity 全部取自它，不硬编码道具表）
 *          - offer(n, waveId, inventory, rngFn) —— 三选一主逻辑（排除满级 / 去重 / 空池回退）
 *          - RARITY_DIST（波次稀有度权重表，仅用于把 wave 规整到权重表覆盖范围内）
 * 【价格梯度取值来源假设（C/U/R/L）】
 *   - 观察 ITEM_DEFS 的 def.price：C 档 2~3、U 档 3~4；def.prices 升级序列
 *     （[2,3,4] / [3,4,5] / [4,6]）显示每升一档 / 每升一级约 +1~2。
 *   - 数据表当前没有 R / L 道具，按同一梯度外推 R=8、L=12。
 *   - 这里只定义「稀有度 → 价格」梯度常量，绝不硬编码任何道具条目。
 * 【事件总线】Manager/EventBus.ts 的 eventBus（on 只有 2 个参数；emit 用 `as any` 规避联合类型）。
 * 【事件列表】
 *   - 'shopOpened'        open()，payload = ShopOffer[]
 *   - 'shopClosed'        close()，无 payload
 *   - 'shopOfferChanged'  reroll()，payload = ShopOffer[]
 *   - 'itemPurchased'     select() 成功，payload = 被买下的 ShopOffer
 *   - 'shopCoinsChanged'  金币变化时，payload = 当前 coins
 * 【事件重名处理】EventBus.GameEventType 已含 'coinsChanged'（GameManager 在用），
 *   为避免与战斗金币语义混淆，本模块金币变化事件按约定改用 'shopCoinsChanged'。
 * 【契约补充】select() 成功会移除该 offer，并把剩余 offer 的 index 重新编号为 0..len-1，
 *   保证「index 即数组下标」不变式，方便 UI 直接用下标点击。
 *   select() 成功除 'itemPurchased' 外还会广播 'shopCoinsChanged'（金币确实变了）。
 */

import { ITEM_DEFS, RARITY_DIST, offer as offerItems } from '../../Model/Config/ItemData';
import { eventBus } from '../../Manager/EventBus';

export interface ShopOffer {
    index: number;
    id: string;
    name: string;
    desc: string;
    rarity: string;
    price: number;
}

/** 稀有度 → 售价梯度（见文件头「取值来源假设」） */
const RARITY_PRICE: { [k: string]: number } = { C: 3, U: 5, R: 8, L: 12 };

export class ShopSystem {
    /** 当前三个报价（长度恒为 3，除非被购买移除） */
    offers: ShopOffer[] = [];
    coins: number = 0;
    inventory: string[] = [];
    /** 词条16 Regular Customer：波次胜利后，下一次 reroll 免费（消费一次后清零）。由 Bootstrap 在胜利时置位。 */
    freeRerollPending: boolean = false;

    private _wave: number = 1;
    private _inventory: string[] = [];
    private _rng: () => number = Math.random;

    /** 开店：设置金币 / 背包，生成三选一，广播 'shopOpened' */
    open(wave: number, coins: number, inventory?: string[], rng?: () => number): ShopOffer[] {
        this.coins = Math.max(0, Math.floor(Number(coins) || 0));
        this._wave = normalizeWave(wave);
        this._inventory = inventory ? inventory.slice() : [];
        this.inventory = this._inventory.slice();
        this._rng = rng || Math.random;
        this.offers = this._roll();
        eventBus.emit('shopOpened' as any, this.offers);
        return this.offers;
    }

    /** 购买：校验 index 与 coins，成功扣币 / 入背包 / 移除报价 / 广播事件 */
    select(index: number): { ok: boolean; reason?: string; offer?: ShopOffer } {
        const i = Math.floor(Number(index));
        if (!(i >= 0 && i < this.offers.length)) {
            return { ok: false, reason: 'invalidIndex' };
        }
        const offer = this.offers[i];
        if (this.coins < offer.price) {
            return { ok: false, reason: 'notEnoughCoins', offer: offer };
        }
        this.coins -= offer.price;
        this.inventory.push(offer.id);
        this.offers.splice(i, 1);
        this._reindex();
        eventBus.emit('itemPurchased' as any, offer);
        eventBus.emit('shopCoinsChanged' as any, this.coins);
        return { ok: true, offer: offer };
    }

    /** 原地购买（原版商店槽位保留并置灰）：按给定价格扣币、入背包、不删除/重排报价 */
    purchaseOffer(index: number, price: number): { ok: boolean; reason?: string; offer?: ShopOffer } {
        const i = Math.floor(Number(index));
        if (!(i >= 0 && i < this.offers.length)) return { ok: false, reason: 'invalidIndex' };
        const offer = this.offers[i];
        const p = Math.max(0, Math.floor(Number(price) || 0));
        if (this.coins < p) return { ok: false, reason: 'notEnoughCoins', offer: offer };
        this.coins -= p;
        this.inventory.push(offer.id);
        eventBus.emit('itemPurchased' as any, offer);
        eventBus.emit('shopCoinsChanged' as any, this.coins);
        return { ok: true, offer: offer };
    }

    /** 付费重 roll：金币不足返回 ok:false 且不改动状态；成功扣币并重新生成三个报价。
     *  若 freeRerollPending（词条16）为 true，本次免费并清零该标志。 */
    reroll(cost: number): { ok: boolean; cost: number } {
        const c = Math.max(0, Math.floor(Number(cost) || 0));
        let actual = c;
        if (this.freeRerollPending) { actual = 0; this.freeRerollPending = false; }
        if (this.coins < actual) return { ok: false, cost: actual };
        this.coins -= actual;
        this.offers = this._roll();
        eventBus.emit('shopOfferChanged' as any, this.offers);
        eventBus.emit('shopCoinsChanged' as any, this.coins);
        return { ok: true, cost: actual };
    }

    /** 关店：广播 'shopClosed'（保留 offers / inventory，由上层决定是否清理） */
    close(): void {
        eventBus.emit('shopClosed' as any);
    }

    /** 开新局：清空背包 / 报价 / 免费 reroll 标志（道具是局内物品） */
    reset(): void {
        this.freeRerollPending = false;
        this.inventory = [];
        this._inventory = [];
        this.offers = [];
    }

    /** 生成三选一：复用 ItemData.offer；不足 3 个时从 ITEM_DEFS 补足不重复项 */
    private _roll(): ShopOffer[] {
        // 背包快照取实时 inventory，并按 id 计数得到等级（重复购买 = 升级）
        const counts: { [id: string]: number } = {};
        const inv: Array<{ id: string; level?: number }> = [];
        for (const id of this.inventory) {
            counts[id] = (counts[id] || 0) + 1;
            inv.push({ id: id, level: counts[id] });
        }

        let defs = offerItems(3, this._wave, inv, this._rng);
        if (defs.length < 3) {
            const used: { [id: string]: boolean } = {};
            for (const d of defs) used[d.id] = true;
            for (const d of ITEM_DEFS) {
                if (defs.length >= 3) break;
                if (used[d.id]) continue;
                used[d.id] = true;
                defs.push(d);
            }
        }

        const out: ShopOffer[] = [];
        for (let i = 0; i < defs.length; i++) {
            const d = defs[i];
            out.push({
                index: i,
                id: d.id,
                name: d.name,
                desc: d.effect || d.name,
                rarity: d.rarity,
                price: RARITY_PRICE[d.rarity] || RARITY_PRICE.C,
            });
        }
        return out;
    }

    /** 重排 index，保证与数组下标一致 */
    private _reindex(): void {
        for (let i = 0; i < this.offers.length; i++) this.offers[i].index = i;
    }
}

/** 把 wave 规整到 RARITY_DIST 覆盖的 [1, 最后一档 max] 区间 */
function normalizeWave(wave: number): number {
    const w = Math.max(1, Math.floor(Number(wave) || 1));
    const maxWave = RARITY_DIST[RARITY_DIST.length - 1].max;
    return w > maxWave ? maxWave : w;
}

/** 全局单例（构造函数内无任何可能抛错的 IO） */
export const shopSystem = new ShopSystem();
