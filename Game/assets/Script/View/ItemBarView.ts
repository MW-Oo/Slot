/**
 * 局内物品栏 + 道具提示浮层（复刻原版 main.lua 9667-10250 / 18100-18315 与
 * render.lua 11017-11200 drawItemInfoOverlay）。
 * 物品栏：面板 → 阴影(+4) → 图标(居中, y+13) → 战斗灰色罩；stone_* 面板可点击激活，
 * 被动道具面板仅展示（原版点击直接 break）。提示浮层：informationrope 先画，iteminformation
 * 板在下，整体从 hiddenY=-360 以弹簧 k=90/d=14 滑入；名称 / 效果打字机 70cps。
 * 只负责自身界面与输入；场景绑定、字体、语言刷新等公共服务由宿主 Main 提供。
 */
import {
    Color, Label, Node, Sprite, SpriteFrame, Texture2D, UITransform, resources,
} from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { t, itemDisplayName, itemEffectText, stoneDisplayName, stoneDisplayDesc } from '../Model/Language';
import { getItemById, itemEffectEn } from '../Model/Config/ItemData';
import { STONES } from '../Model/Config/StoneData';
import { shopSystem } from '../Game/Systems/ShopSystem';
import { stoneSystem } from '../Game/Systems/StoneSystem';
import { gameManager } from '../Manager/GameManager';

/**
 * 局内物品栏单个面板（原版 main.lua 9667-10250 绘制 / 18100-18315 点击）：
 * 面板 → 阴影(+4) → 图标(居中, y+13) → 战斗灰色罩；stone_* 面板可点击激活，
 * 被动道具面板仅展示（原版点击直接 break）。
 */
interface ItemBarSlot {
    root: Node;
    panel: Sprite;
    shadow: Sprite;
    icon: Sprite;
    grey: Sprite;
    key: string;                 // 'item:<id>' / 'stone:<key>'
    kind: 'empty' | 'item' | 'stone' | 'broken';
    stoneKey: string;
    dropT: number;
    hoverU: number;
    popPhase: 'none' | 'wait' | 'up' | 'down';
    popT: number;
    denyT: number;
    pendingIcon: string;         // 异步图标回填校验
}

// 局内物品栏（config.lua ui.itemInventory / main.lua 9667-10250）：
// itempanel.png 46x56，锚定 battlefield-bottom-left（offsetX=5 / offsetY=-55 / gapX=0），
// 阴影 +4，drop 0.70s（-50→0），hover 下移 3px（冷却中上移 4px），click pop 10px/0.16s。
const ITEM_PANEL_W = 46, ITEM_PANEL_H = 56;
const ITEM_BAR_STEP = ITEM_PANEL_W;      // gapX=0
const ITEM_BAR_LUA_X = 218 + 5;          // battlefield.x + offsetX
const ITEM_BAR_LUA_Y = 32 + 260 - ITEM_PANEL_H + 55;  // r.y + r.h - ih - offsetY(-55)
const ITEM_DROP_START = -50;
const ITEM_DROP_SEC = 0.70;
const ITEM_HOVER_DOWN = 3;
const ITEM_HOVER_UP_CD = 4;
const ITEM_HOVER_IN_RATE = 12;
const ITEM_HOVER_OUT_RATE = 10;
const ITEM_POP_UP = 10, ITEM_POP_UP_SEC = 0.16, ITEM_POP_DOWN_SEC = 0.16, ITEM_POP_WAIT_SEC = 0.08;

export class ItemBarView {
    private root: Node | null = null;
    private slots: ItemBarSlot[] = [];
    private frames: Record<string, SpriteFrame> = {};
    private iconFrames: Record<string, SpriteFrame> = {};
    private known: Record<string, boolean> = {};
    private sig = '';
    private hoverIdx = -1;
    // ---- 道具提示（原版 ui.itemInfoOverlay：iteminformation.png + informationrope.png 从下方滑入） ----
    private infoRoot: Node | null = null;
    private infoBoard: Sprite | null = null;
    private infoRope: Sprite | null = null;
    private infoName: Label | null = null;
    private infoBody: Label | null = null;
    private infoBodyText = '';
    private infoY = -LUA_H;
    private infoV = 0;
    private infoKey = '';
    private infoLastKey = '';
    private infoTypeT = 0;

    constructor(private readonly main: Main) {}

    // ================= 构建 =================
    build(): void {
        const content = this.main.content;
        if (!content) return;
        const root = this.main.makeUINode(content, 'ItemBar', LUA_W, LUA_H, 0, 0);
        // 战场之上、符号网格 / HUD 之下
        const bf = this.main.battlefieldNode;
        if (bf && bf.parent === content) root.setSiblingIndex(bf.getSiblingIndex() + 1);
        this.root = root;

        const cx0 = ITEM_BAR_LUA_X + ITEM_PANEL_W / 2 - LUA_W / 2;
        const cy = LUA_H / 2 - (ITEM_BAR_LUA_Y + ITEM_PANEL_H / 2);
        for (let i = 0; i < 8; i++) {
            const slotRoot = this.main.makeUINode(root, 'itemBarSlot' + i,
                ITEM_PANEL_W, ITEM_PANEL_H, cx0 + i * ITEM_BAR_STEP, cy);
            const panel = this.main.makeUISprite(slotRoot, 'panel', ITEM_PANEL_W, ITEM_PANEL_H, 0, 0);
            const shadow = this.main.makeUISprite(slotRoot, 'shadow', ITEM_PANEL_W, ITEM_PANEL_H, 0, -4);
            const icon = this.main.makeUISprite(slotRoot, 'icon', 32, 32, 0, -1);
            const greyNode = this.main.makeUINode(slotRoot, 'grey', ITEM_PANEL_W, ITEM_PANEL_H, 0, 0);
            const grey = greyNode.addComponent(Sprite);
            grey.type = Sprite.Type.SIMPLE;
            grey.sizeMode = Sprite.SizeMode.CUSTOM;
            grey.spriteFrame = this.main.whiteFrame;
            grey.color = new Color(0, 0, 0, 102);   // cooldown.baseAlpha 0.40
            greyNode.active = false;
            panel.node.active = false;
            shadow.node.active = false;
            icon.node.active = false;
            const idx = i;
            slotRoot.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.onClick(idx);
            });
            this.slots.push({
                root: slotRoot, panel, shadow, icon, grey, key: '', kind: 'empty', stoneKey: '',
                dropT: ITEM_DROP_SEC, hoverU: 0, popPhase: 'none', popT: 0, denyT: 0, pendingIcon: '',
            });
        }

        const load = (key: string, path: string): void => {
            resources.load(path + '/spriteFrame', SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.frames[key] = this.main.cleanFrame(f);
            });
        };
        load('panel', 'textures/orig/background/button/itempanel');
        load('panelU', 'textures/orig/background/button/itempanel_uncommon');
        load('panelStone', 'textures/orig/background/button/itempanel_stone');
        load('broken', 'textures/orig/background/button/itempanelbroken');
        load('shadow', 'textures/orig/background/button/itempanelshadow');
        load('shadowU', 'textures/orig/background/button/itempanelshadowuncommon');

        this.buildInfoOverlay();
    }

    /**
     * 道具提示浮层（原版 render.lua 11017-11200 drawItemInfoOverlay）：
     * informationrope 先画（ropeYOffsetPx=-10），iteminformation 板在下，整体从 hiddenY=-360
     * 以弹簧 k=90/d=14 滑到 0；文字：名称 lua(478,79) 暖白，效果 lua(478,93) 宽 345 自动换行。
     */
    private buildInfoOverlay(): void {
        const content = this.main.content;
        if (!content) return;
        const root = this.main.makeUINode(content, 'ItemInfoOverlay', LUA_W, LUA_H, 0, 0);
        root.active = false;
        this.infoRoot = root;
        const board = this.main.makeUISprite(root, 'infoBoard', LUA_W, LUA_H, 0, 0);
        this.infoBoard = board;
        this.main.loadOrigFrame(board, 'textures/orig/background/mainbackground/iteminformation');
        const rope = this.main.makeUISprite(root, 'infoRope', LUA_W, LUA_H, 0, 10);
        this.infoRope = rope;
        this.main.loadOrigFrame(rope, 'textures/orig/background/mainbackground/informationrope');

        const mkLabel = (name: string, x: number, y: number, w: number, h: number, size: number,
            color: Color, wrap: boolean): Label => {
            const n = this.main.makeUINode(root, name, w, h, x - LUA_W / 2, LUA_H / 2 - y);
            n.getComponent(UITransform)!.setAnchorPoint(0, 1);
            const lb = n.addComponent(Label);
            lb.fontSize = size;
            lb.lineHeight = size + 4;
            lb.color = color;
            lb.horizontalAlign = Label.HorizontalAlign.LEFT;
            lb.verticalAlign = Label.VerticalAlign.TOP;
            lb.overflow = wrap ? Label.Overflow.CLAMP : Label.Overflow.NONE;
            lb.enableWrapText = wrap;
            if (this.main.pixelFont) this.main.setUiFontLb(lb);
            return lb;
        };
        // 板面内宽约 112px（iteminformation.png 的可见面板在 x≈468..592），
        // 原版 cfg.text.w=345 会把文字溢出板外，这里按板宽换行。
        const INFO_TEXT_W = 100;
        this.infoName = mkLabel('infoName', 478, 79, INFO_TEXT_W, 14, 10,
            new Color(242, 230, 201, 255), false);
        this.infoBody = mkLabel('infoBody', 478, 93, INFO_TEXT_W, 100, 10,
            new Color(229, 226, 240, 255), true);
        // 层级：紧贴 HUD 覆盖层之上（低于各功能面板），避免盖在对话框/设置窗上
        const hudIdx = this.main.hudOverlayRoot ? this.main.hudOverlayRoot.getSiblingIndex() : -1;
        if (hudIdx >= 0) root.setSiblingIndex(hudIdx + 1);
        else root.setSiblingIndex(content.children.length - 1);
    }

    /** 每帧：根据当前悬浮槽位驱动提示浮层滑入/滑出 + 打字机（原版 70cps） */
    private updateInfoOverlay(dt: number): void {
        const root = this.infoRoot;
        if (!root) return;
        const hoverSlot = this.hoverIdx >= 0 ? this.slots[this.hoverIdx] : null;
        const key = (hoverSlot && (hoverSlot.kind === 'item' || hoverSlot.kind === 'stone'))
            ? hoverSlot.key : '';
        if (key !== this.infoKey) {
            this.infoKey = key;
            this.infoTypeT = 0;
            if (key !== '') {
                this.infoLastKey = key;
                this.refreshInfoText(key);
            }
        }
        const show = this.infoKey !== '' && !this.main.activePanel;
        const target = show ? 0 : -LUA_H;
        let v = this.infoV + ((target - this.infoY) * 90 - 14 * this.infoV) * dt;
        v = Math.max(-2000, Math.min(2000, v));
        this.infoV = v;
        this.infoY += v * dt;
        if (Math.abs(v) < 0.02 && Math.abs(target - this.infoY) < 0.5) {
            this.infoY = target;
            this.infoV = 0;
        }
        const oy = Math.round(this.infoY);
        root.active = show || oy > -LUA_H + 0.5;
        if (!root.active) return;
        if (this.infoBoard) this.infoBoard.node.setPosition(0, -oy, 0);
        if (this.infoRope) this.infoRope.node.setPosition(0, -oy + 10, 0);
        if (this.infoName) this.infoName.node.setPosition(478 - LUA_W / 2, LUA_H / 2 - (79 + oy), 0);
        if (this.infoBody) {
            this.infoBody.node.setPosition(478 - LUA_W / 2, LUA_H / 2 - (93 + oy), 0);
            this.infoTypeT += dt;
            const text = this.infoBodyText;
            this.infoBody.string = text.slice(0, Math.max(0, Math.floor(this.infoTypeT * 70)));
        }
    }

    /** 悬浮道具/石头的名称与效果（原版 lang.getItemName / getItemEffect） */
    private refreshInfoText(key: string): void {
        let name = '';
        let effect = '';
        if (key.indexOf('item:') === 0) {
            const id = key.substring(5);
            const def = getItemById(id);
            if (def) {
                name = itemDisplayName(def.id, this.main.displayName(def.name));
                const owned = this.main.shop.ownedCount(def.id);
                const lv = Math.min(def.maxLevel || 3, owned + 1);
                effect = itemEffectText(def.id, lv, def.maxLevel || 3)
                    || itemEffectEn(def, owned + 1).replace(/\{[^}]*\}/g, '');
            }
        } else if (key.indexOf('stone:') === 0) {
            const sk = key.substring(6);
            const def = STONES.find((s) => s.key === sk || s.id === sk);
            if (def) {
                name = stoneDisplayName(sk, this.main.displayName(def.name));
                effect = stoneDisplayDesc(sk, t('ui_ready_click_arm'));
            }
        }
        if (this.infoName) this.infoName.string = name;
        this.infoBodyText = effect;
        if (this.infoBody) this.infoBody.string = '';
    }

    /** 道具图标（道具 id.png / 石头的 stoneicon 源路径），统一清洗成整图 SpriteFrame */
    private iconFrame(key: string, resPath: string, onReady: (sf: SpriteFrame) => void): void {
        const cached = this.iconFrames[key];
        if (cached) { onReady(cached); return; }
        resources.load(resPath + '/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.iconFrames[key] = this.main.cleanFrame(f);
            onReady(this.iconFrames[key]);
        });
    }

    /** 每帧重建显示列表（道具去重=等级；石头按解锁顺序排在道具之后） */
    private refresh(): void {
        const capacity = this.main.shop.capacity();
        const list: { key: string; kind: 'item' | 'stone'; id: string; stoneKey: string; rarity: string }[] = [];
        const seen: Record<string, boolean> = {};
        const inv = shopSystem.inventory || [];
        for (let i = 0; i < inv.length; i++) {
            const id = String(inv[i]);
            if (seen[id]) continue;
            seen[id] = true;
            const def = getItemById(id);
            list.push({ key: 'item:' + id, kind: 'item', id, stoneKey: '', rarity: def ? String(def.rarity) : 'C' });
        }
        for (let i = 0; i < stoneSystem.available.length; i++) {
            const k = stoneSystem.available[i];
            list.push({ key: 'stone:' + k, kind: 'stone', id: 'stone_' + k, stoneKey: k, rarity: 'C' });
        }
        while (list.length > capacity) list.pop();

        const nextKnown: Record<string, boolean> = {};
        for (let i = 0; i < this.slots.length; i++) {
            const slot = this.slots[i];
            const it = list[i];
            if (!it) {
                const broken = i >= capacity;
                const key = broken ? 'broken:' + i : '';
                if (slot.key !== key) {
                    slot.key = key;
                    slot.kind = broken ? 'broken' : 'empty';
                    slot.stoneKey = '';
                    slot.pendingIcon = '';
                }
                slot.panel.node.active = broken;
                slot.shadow.node.active = broken;
                slot.icon.node.active = false;
                slot.grey.node.active = false;
                if (broken) {
                    if (this.frames['broken']) slot.panel.spriteFrame = this.frames['broken'];
                    if (this.frames['shadow']) slot.shadow.spriteFrame = this.frames['shadow'];
                }
                continue;
            }
            nextKnown[it.key] = true;
            if (slot.key !== it.key) {
                slot.key = it.key;
                slot.kind = it.kind;
                slot.stoneKey = it.stoneKey;
                slot.popPhase = 'none';
                slot.popT = 0;
                slot.denyT = 0;
                slot.hoverU = 0;
                slot.dropT = this.known[it.key] ? ITEM_DROP_SEC : 0;
                slot.pendingIcon = '';
            }
            slot.panel.node.active = true;
            slot.shadow.node.active = true;
            slot.icon.node.active = true;
            slot.grey.node.active = false;
            const pKey = it.kind === 'stone' ? 'panelStone' : (it.rarity === 'U' ? 'panelU' : 'panel');
            const sKey = it.kind === 'item' && it.rarity === 'U' ? 'shadowU' : 'shadow';
            if (this.frames[pKey]) slot.panel.spriteFrame = this.frames[pKey];
            if (this.frames[sKey]) slot.shadow.spriteFrame = this.frames[sKey];

            const iconKey = it.kind === 'stone' ? 'stone:' + it.stoneKey : 'item:' + it.id;
            if (slot.pendingIcon !== iconKey) {
                slot.pendingIcon = iconKey;
                const resPath = it.kind === 'stone'
                    ? 'textures/orig/icons/stoneicon/' + this.stoneIconFile(it.stoneKey)
                    : 'textures/orig/icons/item/' + it.id;
                this.iconFrame(iconKey, resPath, (sf) => {
                    if (slot.pendingIcon === iconKey) slot.icon.spriteFrame = sf;
                });
            }
        }
        this.known = nextKnown;
    }

    /** StoneData.icon：'src/sprites/icons/stoneicon/01Origin Stone.png' → '01Origin Stone' */
    private stoneIconFile(key: string): string {
        for (let i = 0; i < STONES.length; i++) {
            if (STONES[i].key !== key) continue;
            const p = String(STONES[i].icon || '');
            const name = p.substring(p.lastIndexOf('/') + 1);
            return name.replace(/\.png$/i, '');
        }
        return key;
    }

    private deny(index: number): void {
        const s = this.slots[index];
        if (s) s.denyT = 0.0001;
    }

    /** 点击：只有 stone_* 面板可激活（原版非石头面板点击直接 break） */
    private onClick(index: number): void {
        if (this.main.activePanel) return;
        const s = this.slots[index];
        if (!s || s.kind !== 'stone') return;
        if (this.main.simActive || this.main.battleIntroTimer > 0) return;   // 原版战斗中禁止
        if (stoneSystem.pendingKey) { this.deny(index); return; }
        this.main.playClip('click');
        const r = gameManager.useStone();
        if (!r.ok) { this.deny(index); return; }
        s.popPhase = 'wait';
        s.popT = 0;
        this.main.toast('STONE ARMED', new Color(255, 220, 120, 255));
    }

    /** 每帧：物品栏状态机，随后同步道具提示浮层 */
    update(dt: number): void {
        if (this.root) {
            this.refresh();
            const blocked = this.main.activePanel !== null || this.main.panelMode !== 'none';
            const mx = this.main.shop.mouseX, my = this.main.shop.mouseY;
            const pending = stoneSystem.pendingKey;
            const inBattle = this.main.simActive || this.main.battleIntroTimer > 0;

            let hitIdx = -1;
            if (!blocked) {
                for (let i = 0; i < this.slots.length; i++) {
                    const s = this.slots[i];
                    if (s.kind !== 'item' && s.kind !== 'stone') continue;
                    const p = s.root.getPosition();
                    if (Math.abs(mx - p.x) <= ITEM_PANEL_W / 2 && Math.abs(my - p.y) <= ITEM_PANEL_H / 2) {
                        hitIdx = i;
                        break;
                    }
                }
            }
            this.hoverIdx = hitIdx;

            for (let i = 0; i < this.slots.length; i++) {
                const s = this.slots[i];
                if (s.kind === 'empty') { s.root.active = false; continue; }
                s.root.active = true;

                // drop：-50 → 0，easeOutCubic
                if (s.dropT < ITEM_DROP_SEC) {
                    s.dropT = Math.min(ITEM_DROP_SEC, s.dropT + dt);
                }
                const du = s.dropT / ITEM_DROP_SEC;
                const de = 1 - (1 - du) * (1 - du) * (1 - du);
                const dropC = -Math.round(ITEM_DROP_START + (0 - ITEM_DROP_START) * de);

                // hover：常态下移 3px；待消耗石头（冷却态）上移 4px
                const cdActive = s.kind === 'stone' && pending !== '' && pending === s.stoneKey;
                const hovered = i === hitIdx;
                const rate = hovered ? ITEM_HOVER_IN_RATE
                    : -(cdActive ? ITEM_HOVER_OUT_RATE * 3.5 : ITEM_HOVER_OUT_RATE);
                s.hoverU = Math.max(0, Math.min(1, s.hoverU + rate * dt));
                let hoverC = 0;
                if (s.hoverU > 0) {
                    const amp = cdActive ? ITEM_HOVER_UP_CD : ITEM_HOVER_DOWN;
                    const mag = Math.round(amp * s.hoverU + 0.5);
                    hoverC = cdActive ? mag : -mag;
                }

                // click pop：wait 0.08 → up 10px/0.16 → down/0.16
                let popC = 0;
                if (s.popPhase !== 'none') {
                    s.popT += dt;
                    if (s.popPhase === 'wait') {
                        if (s.popT >= ITEM_POP_WAIT_SEC) { s.popPhase = 'up'; s.popT = 0; }
                    } else if (s.popPhase === 'up') {
                        const u = Math.min(1, s.popT / ITEM_POP_UP_SEC);
                        const e = 1 - (1 - u) * (1 - u) * (1 - u);
                        popC = Math.round(ITEM_POP_UP * e);
                        if (u >= 1) { s.popPhase = 'down'; s.popT = 0; }
                    } else if (s.popPhase === 'down') {
                        const u = Math.min(1, s.popT / ITEM_POP_DOWN_SEC);
                        const e = 1 - (1 - u) * (1 - u) * (1 - u);
                        popC = Math.round(ITEM_POP_UP * (1 - e));
                        if (u >= 1) { s.popPhase = 'none'; s.popT = 0; popC = 0; }
                    }
                }

                // 拒绝抖动（横向 0.4s，频率 13，幅度 2）
                let ox = 0;
                if (s.denyT > 0) {
                    s.denyT += dt;
                    if (s.denyT >= 0.4) s.denyT = 0;
                    else ox = Math.sin(s.denyT * 13 * Math.PI * 2) * 2 * (1 - s.denyT / 0.4);
                }

                const lift = dropC + hoverC + popC;
                s.panel.node.setPosition(0, lift, 0);
                s.icon.node.setPosition(0, -1 + lift, 0);
                s.grey.node.setPosition(0, lift, 0);
                s.shadow.node.setPosition(0, dropC - 4, 0);
                const baseX = ITEM_BAR_LUA_X + ITEM_PANEL_W / 2 - LUA_W / 2 + i * ITEM_BAR_STEP;
                s.root.setPosition(baseX + ox, LUA_H / 2 - (ITEM_BAR_LUA_Y + ITEM_PANEL_H / 2), 0);

                // 战斗中石头面板灰罩（原版 isStoneItem && inBattle）
                s.grey.node.active = s.kind === 'stone' && inBattle;
            }
        }
        this.updateInfoOverlay(dt);
    }
}
