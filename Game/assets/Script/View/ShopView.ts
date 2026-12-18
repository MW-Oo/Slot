/**
 * 局内商店（复刻原版 render.lua 11291-12505 itemShop + drawShopKeeper / main.lua shopMode）。
 * 三张全屏背景 + 4 帧店主 + 招牌弹簧 / 逐字弹跳 + 三个出售槽 / 删除槽 / 重抽槽 +
 * 右侧悬浮说明（名称 / 效果打字机 70cps）。只负责自身界面与输入；
 * 场景绑定、字体、语言刷新等公共服务由宿主 Main 提供。
 */
import {
    Color, Graphics, Label, Node, Rect, Sprite, SpriteFrame, Texture2D, UITransform, Vec3, resources,
} from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { t, tf, itemDisplayName, itemEffectText } from '../Model/Language';
import { getItemById, itemEffectEn } from '../Model/Config/ItemData';
import { gameManager } from '../Manager/GameManager';
import { eventBus } from '../Manager/EventBus';
import { shopSystem } from '../Game/Systems/ShopSystem';
import { upgradeSystem } from '../Game/Systems/UpgradeSystem';

/** 局内商店槽位视图（sell / delete / reroll 共用） */
interface ShopSlotView {
    root: Node;
    frame: Sprite;
    icon: Sprite;
    price: Label;
    outline: Graphics;
    lift: number;
    hovered: boolean;
    /** 槽位左上角（Lua 坐标） */
    baseX: number;
    baseY: number;
}

// 布局：ui.itemShop.slots baseX=254 / baseY=185 / spacing=6 / deleteGap=30 / rerollGap=6 / scale=1；
// itemslot.png 52x75（U/R 用 itemslot_uncommon/rare），图标 32x32 居中上移，价格在 y+54；
// 悬浮：上浮 4px + 描边 + 右侧 info 框显示名称/效果（打字机 70cps，数字高亮 #ffd65a）。
export class ShopView {
    private root: Node | null = null;
    private keeperSprite: Sprite | null = null;
    private keeperFrames: SpriteFrame[] = [];
    private keeperT = 0;
    private keeperFrame = 0;
    private keeperPause = false;
    private titleRoot: Node | null = null;
    private titleChars: Label[] = [];
    private titleY = -LUA_H;
    private titleV = 0;
    private slotFrames: SpriteFrame[] = [];
    private iconFrames: Record<string, SpriteFrame> = {};
    private slots: ShopSlotView[] = [];
    private deleteSlot: ShopSlotView | null = null;
    private rerollSlot: ShopSlotView | null = null;
    private infoName: Label | null = null;
    private infoBody: Label | null = null;
    private hoverKind = '';
    private hoverIdx = -1;
    private hoverT = 0;
    private hoverShown = '';
    private purchased: boolean[] = [false, false, false];
    private deleteMode = false;
    private denyShake: number[] = [0, 0, 0];
    private cycle = -1;
    /** 鼠标在 Content 局部坐标（未进入=(-9999,-9999)） */
    private mouse = new Vec3(-9999, -9999, 0);

    constructor(private readonly main: Main) {}

    /** 全局鼠标位置（Content 局部坐标，等价原版 ui.tooltip.mouseX/Y） */
    get mouseX(): number { return this.mouse.x; }
    get mouseY(): number { return this.mouse.y; }

    setMouse(x: number, y: number): void {
        this.mouse.set(x, y, 0);
    }

    // ================= 构建 =================
    build(): void {
        const panel = this.main.systemPanels['ShopPanel'];
        if (!panel) return;
        for (const c of panel.children.slice()) c.active = false;

        const blocker = this.main.makeUINode(panel, 'shopBlocker', LUA_W, LUA_H, 0, 0);
        blocker.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });

        // 背景三张全屏图（main.lua 10264-10289 的绘制顺序）
        const bg = this.main.makeUISprite(panel, 'shopBg', LUA_W, LUA_H, 0, 0);
        this.main.loadOrigFrame(bg, 'textures/orig/background/mainbackground/shopbackground');
        const inven = this.main.makeUISprite(panel, 'shopInvenBg', LUA_W, LUA_H, 0, 0);
        this.main.loadOrigFrame(inven, 'textures/orig/background/mainbackground/shopbackgroundinvenbackground');
        const info = this.main.makeUISprite(panel, 'shopInfoBg', LUA_W, LUA_H, 0, 0);
        this.main.loadOrigFrame(info, 'textures/orig/background/mainbackground/shopbackgroundinfobackground');

        // 店主：shopkeeper.png 4 帧 63x68，lua(247,54)，scale 2（config ui.shopKeeper）
        const keeper = this.main.makeUISprite(panel, 'shopKeeper', 63, 68,
            247 + 31.5 - LUA_W / 2, LUA_H / 2 - (54 + 34));
        keeper.node.setScale(2, 2, 1);
        this.keeperSprite = keeper;
        resources.load('textures/orig/background/mainbackground/shopkeeper/spriteFrame', SpriteFrame,
            (err, f) => {
                if (err || !f || !f.texture) return;
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.keeperFrames = [];
                for (let i = 0; i < 4; i++) {
                    const sf = new SpriteFrame();
                    sf.texture = f.texture;
                    sf.rect = new Rect(i * 63, 0, 63, 68);
                    this.keeperFrames.push(sf);
                }
                if (this.keeperSprite) this.keeperSprite.spriteFrame = this.keeperFrames[0];
            });

        // 顶部招牌（ui.shopOverlay：hiddenY=-360，弹簧 k=64/c=12，bob 3px @0.45Hz，SHOP 逐字弹跳）
        const titleRoot = this.main.makeUINode(panel, 'shopTitleRoot', LUA_W, LUA_H, 0, 0);
        titleRoot.active = false;
        this.titleRoot = titleRoot;
        const rope = this.main.makeUISprite(titleRoot, 'shopRope', LUA_W, LUA_H, 0, 0);
        this.main.loadOrigFrame(rope, 'textures/orig/background/mainbackground/shoprope');
        const plaque = this.main.makeUISprite(titleRoot, 'shopPlaque', LUA_W, LUA_H, 0, 0);
        this.main.loadOrigFrame(plaque, 'textures/orig/background/mainbackground/shoptitle');
        this.titleChars = [];
        const shopChars = ['S', 'H', 'O', 'P'];
        for (let i = 0; i < shopChars.length; i++) {
            const n = this.main.makeUINode(titleRoot, 'shopTitleChar' + i, 12, 14,
                385 + i * 10 - LUA_W / 2, LUA_H / 2 - 82);
            n.getComponent(UITransform)!.setAnchorPoint(0, 1);
            const lb = n.addComponent(Label);
            lb.string = shopChars[i];
            lb.fontSize = 10;
            lb.lineHeight = 12;
            lb.color = new Color(255, 255, 255, 255);
            lb.horizontalAlign = Label.HorizontalAlign.LEFT;
            if (this.main.pixelFont) this.main.setUiFontLb(lb);
            this.titleChars.push(lb);
        }

        // 三个出售槽 + 删除槽 + 重抽槽（原版从左到右，命中/绘制同一几何）
        const mk = (name: string, luaX: number, counter: boolean): ShopSlotView => {
            const root = this.main.makeUINode(panel, name, 52, 75,
                luaX + 26 - LUA_W / 2, LUA_H / 2 - (185 + 37.5));
            // 描边放在独立子节点上（Graphics 若挂在 root 会把整个槽位节点 active=false）
            const outlineNode = this.main.makeUINode(root, 'outline', 52, 75, 0, 0);
            const outline = outlineNode.addComponent(Graphics);
            outline.lineWidth = 2;
            outline.strokeColor = counter ? new Color(193, 59, 59, 255) : new Color(237, 230, 243, 255);
            outline.roundRect(-27, -38.5, 54, 77, 3);
            outline.stroke();
            outlineNode.active = false;
            const frame = this.main.makeUISprite(root, 'frame', 52, 75, 0, 0);
            const icon = this.main.makeUISprite(root, 'icon', 32, 32, 0, 11.5);
            icon.node.active = false;
            const pn = this.main.makeUINode(root, 'price', 52, 12, 10, -21.5);
            const price = pn.addComponent(Label);
            price.string = '';
            price.fontSize = 10;
            price.lineHeight = 12;
            price.color = new Color(157, 202, 240, 255);
            price.horizontalAlign = Label.HorizontalAlign.CENTER;
            this.main.setUiFontLb(price);
            return { root, frame, icon, price, outline, lift: 0, hovered: false, baseX: luaX, baseY: 185 };
        };

        this.slots = [];
        for (let i = 0; i < 3; i++) {
            const v = mk('shopSlot' + i, 254 + i * 58, false);
            const idx = i;
            v.root.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.main.playClip('click');
                this.buyOffer(idx);
            });
            this.slots.push(v);
        }

        const del = mk('shopSlotDelete', 452, true);
        del.root.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.playClip('click');
            this.deleteMode = !this.deleteMode;
            this.refresh();
        });
        this.deleteSlot = del;

        const rer = mk('shopSlotReroll', 510, false);
        rer.root.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.playClip('click');
            this.reroll();
        });
        this.rerollSlot = rer;

        // 右侧 info 框文字（lua 471/51 名称，470/76 效果，宽 95 自动换行，行距 5）
        const nameN = this.main.makeUINode(panel, 'shopInfoName', 100, 14,
            471 - LUA_W / 2, LUA_H / 2 - 51);
        nameN.getComponent(UITransform)!.setAnchorPoint(0, 1);
        const nameLb = nameN.addComponent(Label);
        nameLb.fontSize = 10;
        nameLb.lineHeight = 12;
        nameLb.color = new Color(255, 255, 255, 255);
        nameLb.horizontalAlign = Label.HorizontalAlign.LEFT;
        nameLb.overflow = Label.Overflow.CLAMP;
        this.main.setUiFontLb(nameLb);
        nameLb.node.active = false;
        this.infoName = nameLb;

        const bodyN = this.main.makeUINode(panel, 'shopInfoBody', 96, 60,
            470 - LUA_W / 2, LUA_H / 2 - 76);
        bodyN.getComponent(UITransform)!.setAnchorPoint(0, 1);
        const bodyLb = bodyN.addComponent(Label);
        bodyLb.fontSize = 10;
        bodyLb.lineHeight = 15;
        bodyLb.color = new Color(209, 214, 219, 255);
        bodyLb.horizontalAlign = Label.HorizontalAlign.LEFT;
        bodyLb.verticalAlign = Label.VerticalAlign.TOP;
        bodyLb.overflow = Label.Overflow.CLAMP;
        bodyLb.enableWrapText = true;
        this.main.setUiFontLb(bodyLb);
        bodyLb.node.active = false;
        this.infoBody = bodyLb;

        // 区段图标（原版 shop 模式下 battlefield 图标用于退出商店）
        const bfIcon = this.main.hud.makeSectionIcon(panel, 'shopSecBattlefield',
            'textures/orig/background/button/battlefieldsection', 594, 262);
        bfIcon.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.playClip('click');
            this.main.showScreen(null);
        });
        const shopIcon = this.main.hud.makeSectionIcon(panel, 'shopSecShop',
            'textures/orig/background/button/shopsection', 600, 226);
        this.main.shopSectionSprites['battlefield'] = bfIcon;
        this.main.shopSectionSprites['shop'] = shopIcon;
        shopIcon.node.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });

        // 预载三种槽位底图
        const slotFiles = ['itemslot', 'itemslot_uncommon', 'itemslot_rare'];
        this.slotFrames = [];
        for (let i = 0; i < slotFiles.length; i++) {
            resources.load('textures/orig/background/button/' + slotFiles[i] + '/spriteFrame', SpriteFrame,
                (err, f) => {
                    if (err || !f) return;
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    this.slotFrames[i] = this.main.cleanFrame(f);
                    this.refresh();
                });
        }
        resources.load('textures/orig/icons/item/delete/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.iconFrames['delete'] = this.main.cleanFrame(f);
            if (this.deleteSlot) this.deleteSlot.icon.spriteFrame = this.iconFrames['delete'];
        });
        resources.load('textures/orig/icons/item/reroll/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.iconFrames['reroll'] = this.main.cleanFrame(f);
            if (this.rerollSlot) this.rerollSlot.icon.spriteFrame = this.iconFrames['reroll'];
        });
        resources.load('textures/orig/icons/item/upgrade/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.iconFrames['upgrade'] = this.main.cleanFrame(f);
        });
    }

    // ================= 面板打开 / 刷新 =================
    open(): void {
        // 原版：每 2 波共享同一批报价；购买/重抽状态在周期切换时重置
        const cycle = Math.max(0, Math.floor((gameManager.wave - 1) / 2));
        if (this.cycle !== cycle || shopSystem.offers.length === 0) {
            // 原版商店消费的是精气（main.lua 18756-18763 / 18811-18826 用 jungsu），不是金币
            shopSystem.open(gameManager.wave, gameManager.jungsu, shopSystem.inventory || []);
            this.cycle = cycle;
            this.purchased = [false, false, false];
            const discount = Math.max(0, Math.floor(upgradeSystem.totalBonus().shopFirstRerollDiscount || 0));
            this.main.shopRerollCost = Math.max(0, 2 - discount);
            shopSystem.freeRerollPending = false;
        } else {
            shopSystem.coins = gameManager.jungsu;
        }
        this.deleteMode = false;
        this.titleY = -LUA_H;
        this.titleV = 0;
        this.showMsg('', new Color(157, 202, 240, 255));
        if (this.titleRoot) this.titleRoot.active = true;
        this.refresh();
        this.main.showScreen('ShopPanel');
    }

    /** 依据当前 offers / 购买态 / 删除模式刷新槽位贴图与价格 */
    refresh(): void {
        // 商店余额显示精气（原版商店顶部显示 jungsu，不是金币）
        if (this.main.shopCoinsLabel) this.main.shopCoinsLabel.string = String(gameManager.jungsu);
        for (let i = 0; i < 3; i++) {
            const v = this.slots[i];
            if (!v) continue;
            const offer = shopSystem.offers[i];
            const def = offer ? getItemById(offer.id) : undefined;
            const bought = !!this.purchased[i];
            let idx = 0;
            if (def && def.rarity === 'U') idx = 1;
            else if (def && def.rarity === 'R') idx = 2;
            const sf = this.slotFrames[idx] || this.slotFrames[0];
            if (sf) v.frame.spriteFrame = sf;
            if (this.deleteMode) v.frame.color = new Color(128, 128, 128, 255);
            else if (bought) v.frame.color = new Color(153, 153, 153, 255);
            else v.frame.color = new Color(255, 255, 255, 255);

            if (def) {
                v.icon.node.active = true;
                this.iconFrame(def.id, (f) => {
                    // 异步回来时槽位可能已重 roll，核对仍是同一商品
                    const cur = shopSystem.offers[i];
                    if (cur && cur.id === def.id) v.icon.spriteFrame = f;
                });
                if (this.deleteMode) v.icon.color = new Color(64, 64, 64, 255);
                else if (bought) v.icon.color = new Color(140, 140, 140, 255);
                else v.icon.color = new Color(255, 255, 255, 255);
                const price = this.offerPrice(def, bought);
                v.price.string = String(price);
                if (this.deleteMode) v.price.color = new Color(94, 121, 144, 255);
                else if (bought) v.price.color = new Color(94, 121, 144, 255);
                else v.price.color = new Color(157, 202, 240, 255);
            } else {
                v.icon.node.active = false;
                v.price.string = '';
            }
        }
        // 删除槽：固定价格 0，删除模式亮起
        if (this.deleteSlot) {
            const d = this.deleteSlot;
            if (this.slotFrames[0]) d.frame.spriteFrame = this.slotFrames[0];
            d.frame.color = new Color(255, 255, 255, 255);
            d.icon.node.active = true;
            d.icon.color = new Color(255, 255, 255, 255);
            d.price.string = '0';
            d.price.color = new Color(157, 202, 240, 255);
            d.outline.strokeColor = new Color(193, 59, 59, 255);
        }
        // 重抽槽：价格 = 当前重抽费；免费时为绿色 0
        if (this.rerollSlot) {
            const r = this.rerollSlot;
            if (this.slotFrames[0]) r.frame.spriteFrame = this.slotFrames[0];
            r.frame.color = this.deleteMode
                ? new Color(128, 128, 128, 255) : new Color(255, 255, 255, 255);
            r.icon.node.active = true;
            r.icon.color = this.deleteMode
                ? new Color(140, 140, 140, 255) : new Color(255, 255, 255, 255);
            const free = shopSystem.freeRerollPending === true;
            r.price.string = free ? '0' : String(this.main.shopRerollCost);
            if (free) r.price.color = new Color(51, 191, 77, 255);
            else if (this.deleteMode) r.price.color = new Color(94, 121, 144, 255);
            else r.price.color = new Color(157, 202, 240, 255);
        }
        this.clearHover();
    }

    clearHover(): void {
        this.hoverKind = '';
        this.hoverIdx = -1;
        this.hoverT = 0;
        if (this.infoName) this.infoName.node.active = false;
        if (this.infoBody) this.infoBody.node.active = false;
    }

    /** 已拥有件数（原版 getItemOwnedCount） */
    ownedCount(id: string): number {
        let n = 0;
        const inv = shopSystem.inventory || [];
        for (let i = 0; i < inv.length; i++) if (String(inv[i]) === id) n++;
        return n;
    }

    /** 道具栏容量：6 + 升级奖励，上限 8 */
    capacity(): number {
        return Math.min(8, 6 + upgradeSystem.totalBonus().itemInventoryAdd);
    }

    /** 原版 getItemPurchasePrice：已拥有 → prices[level]（升级价），否则 prices[0] */
    private offerPrice(def: any, alreadyBought: boolean): number {
        const owned = this.ownedCount(def.id);
        const lv = alreadyBought ? Math.max(1, owned) : owned + 1;
        const prices: number[] = Array.isArray(def.prices) ? def.prices : [];
        if (prices.length > 0) {
            return prices[Math.min(lv - 1, prices.length - 1)] ?? prices[prices.length - 1];
        }
        return Number(def.price) || 0;
    }

    private iconFrame(id: string, onReady: (sf: SpriteFrame) => void): void {
        const key = String(id);
        const cached = this.iconFrames[key];
        if (cached) { onReady(cached); return; }
        resources.load('textures/orig/icons/item/' + key + '/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            const sf = this.main.cleanFrame(f);
            this.iconFrames[key] = sf;
            onReady(sf);
        });
    }

    // ================= 购买 / 重抽 / 提示 =================
    private buyOffer(i: number): void {
        if (this.purchased[i]) return;
        const offer = shopSystem.offers[i];
        if (!offer) return;
        const def = getItemById(offer.id);
        if (!def) return;
        const owned = this.ownedCount(def.id);
        if (owned === 0 && (shopSystem.inventory || []).length >= this.capacity()) {
            this.denyShake[i] = 0.0001;   // 原版：背包满 → 槽位抖动
            this.showMsg(t('ui_inventory_full'), new Color(235, 110, 110, 255));
            return;
        }
        const price = this.offerPrice(def, false);
        if (gameManager.jungsu < price) {
            // 精气不足：抖动 + 面板内提示 + toast（原版靠槽位抖动提示，太不明显）
            this.denyShake[i] = 0.0001;
            this.showMsg(tf('ui_need_jungsu', price, gameManager.jungsu),
                new Color(235, 110, 110, 255));
            this.main.toast(t('ui_not_enough_jungsu'), new Color(235, 110, 110, 255));
            return;
        }
        const r = shopSystem.purchaseOffer(i, price);
        if (!r.ok) {
            this.showMsg(t('ui_cannot_buy_reason'), new Color(235, 110, 110, 255));
            return;
        }
        this.purchased[i] = true;
        this.showMsg('', new Color(157, 202, 240, 255));
        gameManager.jungsu = shopSystem.coins;
        eventBus.emit('jungsuChanged' as any, gameManager.jungsu);
        this.main.refreshEconomy();
        this.main.hud.refreshExtras();
        this.refresh();
    }

    private reroll(): void {
        if (this.deleteMode) return;
        const wasFree = shopSystem.freeRerollPending === true;
        const cost = wasFree ? 0 : this.main.shopRerollCost;
        if (!wasFree && gameManager.jungsu < cost) {
            this.denyShake[2] = 0.0001;
            this.showMsg(tf('ui_need_jungsu', cost, gameManager.jungsu),
                new Color(235, 110, 110, 255));
            this.main.toast(t('ui_not_enough_jungsu'), new Color(235, 110, 110, 255));
            return;
        }
        const r = shopSystem.reroll(cost);
        if (!r.ok) {
            this.denyShake[2] = 0.0001;
            this.showMsg(t('ui_cannot_buy_reason'), new Color(235, 110, 110, 255));
            return;
        }
        this.showMsg('', new Color(157, 202, 240, 255));
        if (!wasFree) this.main.shopRerollCost = cost + 1;
        this.purchased = [false, false, false];
        gameManager.jungsu = shopSystem.coins;
        eventBus.emit('jungsuChanged' as any, gameManager.jungsu);
        this.main.refreshEconomy();
        this.refresh();
    }

    /** 商店面板底部提示行（原版 shopMsg：购买失败原因常驻显示） */
    private showMsg(text: string, color: Color): void {
        if (!this.main.shopMsgLabel) return;
        this.main.shopMsgLabel.string = text;
        this.main.shopMsgLabel.color = color;
    }

    // ================= 逐帧 =================
    /** 商店逐帧：店主动画、招牌弹簧/晃动、槽位悬浮上浮、抖动、悬浮说明打字机 */
    update(dt: number): void {
        // 店主 4 帧：0.5s/帧，播完停 1.4s 在首帧
        if (this.keeperSprite && this.keeperFrames.length > 0) {
            this.keeperT += dt;
            if (this.keeperPause) {
                if (this.keeperT >= 1.4) { this.keeperT = 0; this.keeperPause = false; this.keeperFrame = 0; }
            } else {
                while (this.keeperT >= 0.5) {
                    this.keeperT -= 0.5;
                    this.keeperFrame++;
                    if (this.keeperFrame >= this.keeperFrames.length) {
                        this.keeperPause = true;
                        this.keeperFrame = 0;
                        this.keeperT = 0;
                        break;
                    }
                }
            }
            this.keeperSprite.spriteFrame =
                this.keeperFrames[Math.max(0, Math.min(this.keeperFrame, this.keeperFrames.length - 1))];
        }
        // 招牌：k=64 c=12 maxVel=1500 弹簧 + 3px @0.45Hz 晃动
        const targetTitle = 0;
        const a = (targetTitle - this.titleY) * 64 - 12 * this.titleV;
        this.titleV = Math.max(-1500, Math.min(1500, this.titleV + a * dt));
        this.titleY += this.titleV * dt;
        if (Math.abs(this.titleV) < 0.02 && Math.abs(targetTitle - this.titleY) < 0.5) {
            this.titleY = targetTitle;
            this.titleV = 0;
        }
        if (this.titleRoot) {
            this.titleRoot.active = true;
            const bob = Math.sin(2 * Math.PI * 0.45 * this.main.ambient.ambientTime) * 3;
            this.titleRoot.setPosition(-4, -(this.titleY + bob), 0);
        }
        // SHOP 逐字钢琴弹跳（0.35s 间隔 / 0.26s 时长 / 3px 量化为整像素）
        if (this.titleChars.length > 0) {
            const delay = 0.35, dur = 0.26, amp = 3;
            const cycle = (this.titleChars.length - 1) * delay + dur;
            const t0 = this.main.ambient.ambientTime % cycle;
            for (let i = 0; i < this.titleChars.length; i++) {
                const lb = this.titleChars[i];
                const start = i * delay;
                let off = 0;
                if (t0 >= start && t0 <= start + dur) {
                    const u = (t0 - start) / dur;
                    off = Math.round(Math.abs(-amp * Math.sin(Math.PI * u)));
                }
                lb.node.setPosition(385 + i * 10 - LUA_W / 2, LUA_H / 2 - 82 + off, 0);
            }
        }

        // 悬浮判定（原版 hitTest：用悬浮后（已上浮）的槽位矩形，三类互斥）
        const mx = this.mouse.x, my = this.mouse.y;
        let hitKind = '', hitIdx = -1;
        for (let i = 0; i < this.slots.length; i++) {
            if (this.purchased[i] || this.deleteMode) continue;
            const p = this.slots[i].root.getPosition();
            if (Math.abs(mx - p.x) <= 26 && Math.abs(my - p.y) <= 37.5) { hitKind = 'sell'; hitIdx = i; break; }
        }
        if (hitKind === '' && this.deleteSlot) {
            const p = this.deleteSlot.root.getPosition();
            if (Math.abs(mx - p.x) <= 26 && Math.abs(my - p.y) <= 37.5) { hitKind = 'delete'; hitIdx = 0; }
        }
        if (hitKind === '' && this.rerollSlot && !this.deleteMode) {
            const p = this.rerollSlot.root.getPosition();
            if (Math.abs(mx - p.x) <= 26 && Math.abs(my - p.y) <= 37.5) { hitKind = 'reroll'; hitIdx = 0; }
        }
        const all: ShopSlotView[] = this.slots.slice();
        if (this.deleteSlot) all.push(this.deleteSlot);
        if (this.rerollSlot) all.push(this.rerollSlot);
        for (let i = 0; i < all.length; i++) all[i].hovered = false;
        if (hitKind !== '') {
            const hv = hitKind === 'sell' ? this.slots[hitIdx]
                : (hitKind === 'delete' ? this.deleteSlot : this.rerollSlot);
            if (hv) hv.hovered = true;
            if (this.hoverKind !== hitKind || this.hoverIdx !== hitIdx) {
                this.hoverKind = hitKind;
                this.hoverIdx = hitIdx;
                this.hoverT = 0;
            }
        } else if (this.hoverKind !== '') {
            this.clearHover();
        }

        // 槽位悬浮上浮 + 描边显隐 + 拒绝抖动
        for (let i = 0; i < all.length; i++) {
            const v = all[i];
            const target = v.hovered ? 4 : 0;
            v.lift += (target - v.lift) * (1 - Math.exp(-15 * dt));
            let ox = 0;
            const denyIdx = i < 3 ? i : 2;
            if (this.denyShake[denyIdx] > 0) {
                this.denyShake[denyIdx] += dt;
                const t = this.denyShake[denyIdx];
                if (t >= 0.4) this.denyShake[denyIdx] = 0;
                else ox = Math.sin(t * 13 * Math.PI * 2) * 2 * (1 - t / 0.4);
            }
            const up = Math.round(v.lift);
            v.root.setPosition(v.baseX + 26 - LUA_W / 2 + ox, LUA_H / 2 - (v.baseY + 37.5) + up, 0);
            v.outline.node.active = v.lift > 0.05;
        }

        // 悬浮说明：名称 + 效果（打字机 70 字符/秒）
        if (this.hoverKind === '') { this.clearHover(); return; }
        this.hoverT += dt;
        let title = '';
        let body = '';
        if (this.hoverKind === 'sell') {
            const offer = shopSystem.offers[this.hoverIdx];
            const def = offer ? getItemById(offer.id) : undefined;
            if (!def) { this.clearHover(); return; }
            title = itemDisplayName(def.id, this.main.displayName(def.name));
            const owned = this.ownedCount(def.id);
            const lv = Math.min(def.maxLevel || 3, owned + 1);
            body = itemEffectText(def.id, lv, def.maxLevel || 3)
                || itemEffectEn(def, owned + 1).replace(/\{[^}]*\}/g, '');
        } else if (this.hoverKind === 'delete') {
            title = t('delete_mode_name');
            body = t('delete_mode_desc');
        } else if (this.hoverKind === 'reroll') {
            title = t('reroll_name');
            body = t('reroll_desc');
        }
        if (this.infoName) {
            this.infoName.node.active = true;
            this.infoName.string = title;
        }
        if (this.infoBody) {
            this.infoBody.node.active = true;
            const shown = Math.floor(this.hoverT * 70);
            this.infoBody.string = body.slice(0, Math.max(0, shown));
        }
    }

    // ================= 外部按钮回调 =================
    onBuy(i: number): void {
        this.buyOffer(i);
    }

    onReroll(): void {
        this.reroll();
    }

    onBack(): void {
        shopSystem.close();
        this.main.showScreen(null);
    }
}
