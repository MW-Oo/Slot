/**
 * 波间三选一 / 晋升选子类编排（纯逻辑层，不引 cc）。
 *
 * 【P3 重构】成长分支不再使用「跨波成长模板」，而是直接消费持久化 roster：
 *   - 吸收触发 rank 提升后，rosterSystem 会留下 needsClassSelect；
 *   - open() 优先打开 class select（选项来自 PromotionOptions.getPromotionOptions）；
 *   - 选择后若还有别的单位待晋升，会连续弹出，直到全部处理完。
 *   - 原版没有波间随机词条三选一（词条在单位出生时自动 roll），无待晋升时不弹面板。
 */
import { eventBus } from '../../Manager/EventBus';
import { stoneSystem } from './StoneSystem';
import { rosterSystem, PendingClassSelect } from '../Battle/RosterSystem';
import { PromotionOption } from '../Progression/PromotionOptions';

export type IntermissionKind = 'option' | 'growth' | 'none';

export interface IntermissionOffer {
    index: number;
    title: string;
    desc: string;
    tag: string;
    payload: string;
    available: boolean;
    /** class select：原版韩文职业名 / 立绘 asset / 阶级 / 吸收等级，供 UI 按当前语言本地化 */
    nameKo?: string;
    asset?: string;
    rank?: number;
    absorbLv?: number;
    symbol?: string;
}

export interface IntermissionPayload {
    wave: number;
    kind: IntermissionKind;
    offers: IntermissionOffer[];
    summary: string;
    stoneHint: string;
}

/** 韩文标签无法用像素字体渲染：有拉丁 asset 就用 asset，否则给 CLASS n */
function optionLabel(o: PromotionOption, i: number): string {
    const asset = String(o.asset || '');
    let latin = asset.length > 0;
    for (let k = 0; k < asset.length; k++) {
        const c = asset.charCodeAt(k);
        if (c < 32 || c > 126) { latin = false; break; }
    }
    return latin ? asset : ('CLASS ' + (i + 1));
}

export class IntermissionSystem {
    pending: boolean = false;
    wave: number = 0;
    kind: IntermissionKind = 'option';
    offers: IntermissionOffer[] = [];
    lastPick: string = '';
    classPending: PendingClassSelect | null = null;
    private lastRandom: () => number = () => 0.5;

    /** 胜利后生成三选一：优先 class select，其次随机词条 */
    open(wave: number, rng?: () => number): IntermissionOffer[] {
        this.wave = Math.max(1, Math.floor(Number(wave) || 1));
        this.lastRandom = typeof rng === 'function' ? rng : () => 0.5;
        this.offers = [];

        const cs = rosterSystem.beginClassSelect(this.lastRandom);
        if (cs) {
            this.kind = 'growth';
            this.classPending = cs;
            this.buildClassOffers(cs);
            this.pending = true;
            this.emitOpened();
            return this.offers;
        }

        this.classPending = null;
        // 原版波间没有「随机词条三选一」：词条在单位出生时自动 roll（RosterSystem.rollSpawnOption），
        // 波间只处理 class select；无待晋升时不弹面板。
        this.kind = 'none';
        this.pending = false;
        return this.offers;
    }

    /**
     * 立即打开当前待处理的 class select（拖拽吸收触发，原版在吸收当场弹窗，
     * 不必等到本波结束）。无待处理单位时返回 false。
     */
    openClassSelect(rng?: () => number): boolean {
        if (typeof rng === 'function') this.lastRandom = rng;
        const cs = rosterSystem.beginClassSelect(this.lastRandom);
        if (!cs) return false;
        this.kind = 'growth';
        this.classPending = cs;
        this.buildClassOffers(cs);
        this.pending = true;
        this.emitOpened();
        return true;
    }

    private buildClassOffers(cs: PendingClassSelect): void {        this.offers = [];
        for (let i = 0; i < cs.options.length; i++) {
            const o = cs.options[i];
            this.offers.push({
                index: i,
                title: optionLabel(o, i),
                desc: String(cs.unit.symbol) + ' R' + cs.targetRank + ' CLASS  ALV' + cs.unit.absorbLv,
                tag: 'CLASS',
                payload: String(i),
                available: true,
                nameKo: String(o.name || ''),
                asset: String(o.asset || ''),
                rank: cs.targetRank,
                absorbLv: cs.unit.absorbLv,
                symbol: String(cs.unit.symbol),
            });
        }
    }

    private emitOpened(): void {
        const payload: IntermissionPayload = {
            wave: this.wave, kind: this.kind, offers: this.offers,
            summary: rosterSystem.summary(),
            stoneHint: stoneSystem.activeKey ? ('STONE ' + stoneSystem.activeKey) : 'NO STONE',
        };
        eventBus.emit('intermissionOpened' as any, payload);
    }

    /** 选择一张卡；成功后落到 roster class select 或随机词条 */
    select(index: number): { ok: boolean; reason?: string; pick?: IntermissionOffer } {
        if (!this.pending) return { ok: false, reason: 'notOpen' };
        const i = Math.floor(Number(index));
        if (!(i >= 0 && i < this.offers.length)) return { ok: false, reason: 'invalidIndex' };
        const offer = this.offers[i];
        if (!offer.available) return { ok: false, reason: 'unavailable' };

        let ok = false;
        if (this.kind === 'growth') {
            ok = rosterSystem.applyClassOption(i).ok;
        }
        if (!ok) return { ok: false, reason: 'applyFailed' };

        this.lastPick = this.kind + ':' + offer.payload;
        eventBus.emit('intermissionSelected' as any, { wave: this.wave, kind: this.kind, pick: offer });

        // class select：还有别的单位待晋升就继续弹
        if (this.kind === 'growth' && rosterSystem.hasPendingClassSelect()) {
            const next = rosterSystem.beginClassSelect(this.lastRandom);
            if (next) {
                this.classPending = next;
                this.buildClassOffers(next);
                this.emitOpened();
                return { ok: true, pick: offer };
            }
        }

        this.pending = false;
        this.classPending = null;
        eventBus.emit('intermissionClosed' as any, this.lastPick);
        return { ok: true, pick: offer };
    }

    /** 跳过本次选择（class select 跳过不会丢单位，下次仍会再弹） */
    skip(): void {
        if (!this.pending) return;
        this.pending = false;
        this.lastPick = 'skipped';
        eventBus.emit('intermissionClosed' as any, this.lastPick);
    }

    reset(): void {
        this.pending = false;
        this.wave = 0;
        this.kind = 'option';
        this.offers = [];
        this.lastPick = '';
        this.classPending = null;
        this.lastRandom = () => 0.5;
    }
}

export const intermissionSystem = new IntermissionSystem();
