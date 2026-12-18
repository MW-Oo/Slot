/**
 * 波间三选一（IntermissionPanel）+ 物品面板（ItemPanel）+ 升级面板（UpgradePanel）。
 * 只负责自身界面文案与输入；场景节点绑定 / 语言 / 货币显示等公共服务由宿主 Main 提供。
 */
import { Color, Label, Node, Sprite, SpriteFrame, resources } from 'cc';
import type { Main } from '../Main';
import {
    t, tf, classDisplayName, itemDisplayName, stoneDisplayName, imprintDisplayName,
} from '../Model/Language';
import { GAME_CONFIG } from '../Model/Config/GameConfig';
import { STONES } from '../Model/Config/StoneData';
import { ITEM_DEFS } from '../Model/Config/ItemData';
import { gameManager } from '../Manager/GameManager';
import { shopSystem } from '../Game/Systems/ShopSystem';
import { upgradeSystem } from '../Game/Systems/UpgradeSystem';
import { intermissionSystem } from '../Game/Systems/IntermissionSystem';
import { rosterSystem } from '../Game/Battle/RosterSystem';
import { stoneSystem } from '../Game/Systems/StoneSystem';

export class ProgressionPanels {
    // ---- 波间三选一（随机词条 / 晋升·印记吸收 共用卡片） ----
    kindLabel!: Label;
    summaryLabel!: Label;
    msgLabel!: Label;
    tags: Label[] = [];
    names: Label[] = [];
    /** class select 卡的晋升立绘（运行时子节点，growth 布局时显示） */
    portraits: (Sprite | null)[] = [];
    /** 波间标签的场景原位 y（bindUI 时记录，growth 布局按「原位 + 偏移」计算） */
    defaultLabelPos: Record<string, number> | null = null;
    descs: Label[] = [];
    offers: any[] = [];
    private wave = 0;
    private stoneHint = '';
    private isGrowth = false;

    // ---- 物品面板（石头 / 道具 / 印记三栏，点击使用） ----
    private tab = 0;
    private rows: any[] = [];
    slotNodes: Node[] = [];
    rowLabels: Label[] = [];
    tabLabels: Label[] = [];
    itemMsg!: Label;
    itemSummary!: Label;

    // ---- 升级树 ----
    stonesLabel!: Label;
    bonusLabel!: Label;
    pageRows: Label[] = [];
    private page = 0;

    constructor(private readonly main: Main) {}

    // ---- 波间三选一 UI（随机词条 / 晋升·印记吸收） ----

    /** 把逻辑层统一报价写进场景节点并显示面板（由 Main.update 在回放结束后调用） */
    show(p: any): void {
        this.offers = (p && Array.isArray(p.offers)) ? p.offers : [];
        this.wave = p ? Number(p.wave) || 0 : 0;
        this.isGrowth = !!(p && p.kind === 'growth');
        const hintKey = p && p.stoneHint && String(p.stoneHint).indexOf('STONE ') === 0
            ? String(p.stoneHint).substring(6) : '';
        this.stoneHint = hintKey ? tf('ui_stone_hint', hintKey) : t('ui_no_stone_hint');
        this.refreshHeader();
        // 先显示面板再刷新：立绘帧异步加载的回填回调需要面板处于激活层级
        this.main.showScreen('IntermissionPanel');
        this.refresh();
    }

    /** 面板头：标题 + 波次说明（语言切换时也要重刷） */
    refreshHeader(): void {
        this.kindLabel.string = t(this.isGrowth ? 'class_select_title' : 'ui_random_option');
        this.msgLabel.string = tf('ui_wave_choose', this.wave, this.stoneHint);
    }

    /** class select 卡的属性预览文本（目标 rank 的 PWR 倍率换算 + 技能名）。
     *  最终结算走 RosterUnit.applyClassSelection（同一倍率口径），预览仅展示用。 */
    private classPreviewText(i: number): string {
        const cs = intermissionSystem.classPending;
        const o = this.offers[i];
        if (!cs || !o) return '';
        const evo: any = (GAME_CONFIG.evolution as any).rankMultipliers || {};
        const mult = (evo[String(cs.unit.grade)] || {}) as any;
        const tm = Number(mult[cs.targetRank] || 1) || 1;
        const pm = Number(mult[cs.prevRank] || 1) || 1;
        const k = tm / Math.max(1e-9, pm);
        const hp = Math.max(1, Math.floor((cs.base.hp || cs.unit.hp) * k + 0.5));
        const atk = Math.round((cs.base.atk ?? cs.unit.atk) * k);
        const aspd = Math.round((cs.base.aspd ?? cs.unit.aspd) * k * 100) / 100;
        const opt = cs.options[i];
        const skillName = opt && opt.skillName ? this.main.asciiOnly(String(opt.skillName)) : '';
        let s = t('tip_stat_hp') + ' ' + hp + '  ' + t('tip_stat_atk') + ' ' + atk + '\n'
            + t('tip_stat_aspd') + ' ' + aspd;
        if (skillName) s += '\n' + t('tip_stat_skill') + ': ' + skillName;
        return s;
    }

    /** 三张卡片 + 成长摘要。文案走多语言（系统字体可渲染中日韩）。 */
    refresh(): void {
        const growth = this.isGrowth && this.offers.length > 0;
        for (let i = 0; i < 3; i++) {
            const o = this.offers[i];
            if (!o) {
                this.tags[i].string = '-';
                this.names[i].string = t('ui_empty');
                this.descs[i].string = '';
                this.setCardGrowth(i, false, '');
                continue;
            }
            const isClass = o.tag === 'CLASS';
            this.tags[i].string = o.available
                ? (isClass ? t('ui_class_tag') : t(String(o.tag))) : t('ui_locked');
            const title = isClass
                ? classDisplayName(String(o.nameKo || ''), String(o.asset || ''))
                : t(String(o.title));
            this.names[i].string = this.main.asciiOnly(title);
            const desc = isClass
                ? this.classPreviewText(i)
                : t(String(o.desc));
            this.descs[i].string = this.main.asciiOnly(desc);
            // 立绘：rank2/3 晋升阶帧（原版卡片上半是子类 idle 立绘）
            let portKey = '';
            if (isClass) {
                const tier = (o.rank || 2) >= 3 ? '3' : '2';
                portKey = String(o.symbol || 'W') + tier;
                this.main.battlefield.ensureTierFrames(portKey);
            }
            this.setCardGrowth(i, isClass && o.available, portKey);
        }
        let maxRank = 1, maxLv = 1;
        for (let i = 0; i < rosterSystem.units.length; i++) {
            const u = rosterSystem.units[i];
            if (u.rank > maxRank) maxRank = u.rank;
            if (u.absorbLv > maxLv) maxLv = u.absorbLv;
        }
        this.summaryLabel.string = tf('ui_army_summary', rosterSystem.units.length, maxRank, maxLv) +
            '   ' + t('ui_stones') + ' ' + stoneSystem.availableCount();
    }

    /** class select 卡布局：立绘占卡片上半，标签下移（默认布局恢复原位） */
    private setCardGrowth(i: number, on: boolean, portKey: string): void {
        const port = this.portraits[i];
        if (port) {
            port.node.active = on && !!portKey;
            if (on && portKey) {
                const arr = this.main.battlefield.unitTierFrames[portKey];
                const f = (arr && arr[0]) || null;
                port.spriteFrame = f;
                if (!f) {
                    // 帧异步加载中：加载完成后由 ensureTierFrames 回调刷新本卡
                    const idx = i;
                    const key = portKey;
                    resources.load(`textures/units/${key}_0/spriteFrame`, SpriteFrame, (err, f2) => {
                        if (err || !f2 || !port) return;
                        if (port.node.activeInHierarchy && this.offers[idx]
                            && this.offers[idx].tag === 'CLASS') {
                            port.spriteFrame = this.main.cleanFrame(f2);
                        }
                    });
                }
            }
        }
        // 标签位置：growth → 立绘上方 / 标签下移；默认 → 场景原位。
        // 用「bindUI 时记录的原位 + 固定偏移」实现，兼容任意卡片坐标 / 标签父级。
        const dyTag = on ? -66 : 0;
        const dyName = on ? -60 : 0;
        const dyDesc = on ? -58 : 0;
        const card = port ? port.node.parent : null;
        if (card && card.parent) {
            const d = this.defaultLabelPos;
            if (d) {
                const place = (name: string, origY: number, dy: number): void => {
                    const n = card.parent!.getChildByName(name) || card.getChildByName(name);
                    if (!n) return;
                    const base = d[name];
                    n.setPosition(n.getPosition().x, (base !== undefined ? base : n.getPosition().y) + dy, 0);
                };
                place('inter_tag_' + i, 0, dyTag);
                place('inter_name_' + i, 0, dyName);
                place('inter_desc_' + i, 0, dyDesc);
            }
        }
    }

    onPick(index: number): void {
        const ret = intermissionSystem.select(index);
        if (!ret.ok) {
            this.main.toast(t('ui_not_available'), new Color(235, 110, 110, 255));
            return;
        }
        const pick = ret.pick as any;
        const nm = pick
            ? (pick.tag === 'CLASS'
                ? classDisplayName(String(pick.nameKo || ''), String(pick.asset || ''))
                : t(String(pick.title)))
            : '';
        this.main.toast(tf('ui_picked', this.main.asciiOnly(nm)),
            new Color(235, 209, 115, 255));
        this.main.hud.refreshExtras();
        this.offers = [];
        // intermissionClosed 事件负责 showScreen(null)
    }

    onSkip(): void {
        intermissionSystem.skip();
        this.offers = [];
    }

    // ---- 物品面板（石头 / 道具 / 印记三栏，点击使用） ----

    openItems(): void {
        this.tab = 0;
        this.refreshItems();
        this.main.showScreen('ItemPanel');
    }

    onItemTab(i: number): void {
        this.tab = Math.max(0, Math.min(2, Math.floor(Number(i) || 0)));
        this.refreshItems();
    }

    refreshItems(): void {
        const rows: any[] = [];
        let imprintTotal = 0;
        for (let i = 0; i < rosterSystem.units.length; i++) {
            const u: any = rosterSystem.units[i];
            if (Array.isArray(u.imprints)) imprintTotal += u.imprints.length;
        }

        if (this.tab === 0) {
            if (stoneSystem.pendingKey) {
                rows.push({
                    key: stoneSystem.pendingKey,
                    title: t('ui_armed_stone'),
                    desc: t('ui_next_spin_stone'),
                });
            }
            for (let i = 0; i < stoneSystem.available.length; i++) {
                const key = stoneSystem.available[i];
                const def = STONES.find((s) => s.key === key || s.id === key);
                rows.push({
                    key: key,
                    title: def ? stoneDisplayName(key, this.main.displayName(def.name)) : key,
                    desc: t('ui_ready_click_arm'),
                });
            }
            this.itemMsg.string = rows.length
                ? t('ui_click_stone_arm') : t('ui_no_stone_yet');
        } else if (this.tab === 1) {
            const counts: Record<string, number> = {};
            for (let i = 0; i < shopSystem.inventory.length; i++) {
                const id = String(shopSystem.inventory[i]);
                counts[id] = (counts[id] || 0) + 1;
            }
            const keys = Object.keys(counts);
            for (let i = 0; i < keys.length; i++) {
                const id = keys[i];
                const def = ITEM_DEFS.find((d) => d.id === id);
                rows.push({
                    key: id,
                    title: def ? itemDisplayName(id, this.main.displayName(def.name)) : id,
                    desc: tf('ui_owned_x', counts[id]),
                });
            }
            this.itemMsg.string = rows.length
                ? t('ui_passive_items') : t('ui_no_items_shop');
        } else {
            for (let i = 0; i < rosterSystem.units.length; i++) {
                const u: any = rosterSystem.units[i];
                const arr: any[] = Array.isArray(u.imprints) ? u.imprints : [];
                for (let k = 0; k < arr.length; k++) {
                    const im = arr[k];
                    rows.push({
                        key: String(im.id),
                        title: `${u.symbol}  ${imprintDisplayName(String(im.id || ''), String(im.name || im.id))}`,
                        desc: tf('ui_slot_fmt', Number(im.level) || 1, k + 1),
                    });
                }
            }
            this.itemMsg.string = rows.length ? t('ui_imprints_on_units') : t('ui_no_imprints');
        }

        this.rows = rows.slice(0, 8);
        for (let i = 0; i < 8; i++) {
            const r = this.rows[i];
            if (r) {
                this.rowLabels[i].string = this.main.asciiOnly(`${r.title}   ${r.desc}`);
                this.rowLabels[i].color = new Color(228, 224, 236, 255);
            } else {
                this.rowLabels[i].string = '';
            }
            if (this.slotNodes[i]) this.slotNodes[i].active = !!r;
        }

        const tabs = [t('ui_stones'), t('ui_items'), t('ui_imprints')];
        for (let i = 0; i < 3; i++) {
            const active = i === this.tab;
            this.tabLabels[i].string = (active ? '> ' : '') + tabs[i];
            this.tabLabels[i].color = active
                ? new Color(255, 220, 120, 255) : new Color(178, 172, 196, 255);
        }
        this.itemSummary.string =
            tf('ui_stones_items_imprints', stoneSystem.availableCount(), shopSystem.inventory.length, imprintTotal);
    }

    onItemRow(index: number): void {
        const r = this.rows[index];
        if (!r) return;
        if (this.tab === 0) {
            const ret = gameManager.useStone();
            if (ret.ok) {
                this.main.toast(tf('ui_stone_armed') + ' ' + String(ret.key || ''), new Color(255, 220, 120));
                this.refreshItems();
            } else {
                this.main.toast(t(ret.reason === 'no_stone' ? 'ui_no_stone_item' : 'ui_stone_busy'),
                    new Color(255, 120, 120));
            }
            return;
        }
        this.main.toast(this.main.asciiOnly(String(r.title)) + '   ' + this.main.asciiOnly(String(r.desc)),
            new Color(200, 220, 240));
    }

    // ---- 升级树 ----

    openUpgrade(): void {
        this.page = 0;
        this.main.showScreen('UpgradePanel');
        this.refreshUpgrade();
    }

    refreshUpgrade(): void {
        const b = upgradeSystem.totalBonus();
        this.stonesLabel.string = `${t('ui_stones')} ${upgradeSystem.stones}`;
        this.bonusLabel.string =
            `+${t('ui_coins')} ${b.startGold}  +${t('ui_base_hp')} ${b.baseHP}` +
            `  +${t('ui_units')} ${b.maxUnit}  +INT ${b.maxInterest}`;
        const all = upgradeSystem.list();
        for (let i = 0; i < 6; i++) {
            const n = all[this.page * 6 + i];
            this.pageRows[i].string = n
                ? `${t(n.nameKey)}  ${t(n.descKey)}  [${n.cost}]${n.owned ? '  ' + t('ui_owned') : ''}`
                : '';
        }
    }

    onUpgradeBuy(i: number): void {
        const all = upgradeSystem.list();
        const n = all[this.page * 6 + i];
        if (!n) return;
        const r = upgradeSystem.buy(n.key);
        if (!r.ok) this.main.toast(tf('ui_cannot_buy', r.reason), new Color(235, 180, 110, 255));
        else this.main.toast(t('ui_upgrade_purchased'), new Color(130, 235, 140, 255));
        this.refreshUpgrade();
    }

    onUpgradePage(delta: number): void {
        const pages = Math.max(1, Math.ceil(upgradeSystem.list().length / 6));
        this.page = (this.page + delta + pages) % pages;
        this.refreshUpgrade();
    }
}
