/**
 * 局内 HUD（复刻原版 render.lua drawGoldDisplay / drawJungsuDisplay / maxunit + 区段图标）。
 * 顶栏覆盖层 / 数字排布 / 区段亮暗图标 / 关卡信息；节点构建与字体等公共服务由宿主 Main 提供。
 */
import { Color, Label, Node, Sprite, SpriteFrame, Texture2D, UITransform, resources } from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { gameManager } from '../Manager/GameManager';
import { menuSystem } from '../Game/Systems/MenuSystem';
import { rosterSystem } from '../Game/Battle/RosterSystem';
import { fxSystem, FX_COLORS } from '../Game/Systems/FxSystem';
import { t, tf } from '../Model/Language';

export class HudView {
    // ---- 顶栏数字（bindUI / bindSystemUI 绑定，build 里统一重排位置） ----
    coinsLabel!: Label;
    waveLabels: Label[] = [];
    spinsLabel!: Label;
    hudJungsu!: Label;
    hudBaseHP!: Label;
    hudSpinCost!: Label;
    stageInfoLabel!: Label;
    private hudUnitsLabel: Label | null = null;
    private hudWaveLabel: Label | null = null;
    private sectionSprites: Record<string, Sprite> = {};
    /** 区段图标亮/暗两套贴图（原版 render.lua 1247-1264：当前页签亮，其余暗） */
    private sectionFrames: Record<string, { lit: SpriteFrame | null; dark: SpriteFrame | null }> = {};

    // 金币不足拒绝反馈（main.lua 15574-15589 spinGoldDenyFX / 11686-11701 价格红脉冲）
    goldDenyT = 0;
    goldDenyDX = 0;
    private hudSpinCostBaseColor: Color | null = null;

    constructor(private readonly main: Main) {}

    // ================= 局内 HUD 复刻（render.lua drawGoldDisplay / drawJungsuDisplay / maxunit） =================
    // 原版顶栏：maxunit.png + maxuniticon.png（均 640x360 覆盖层），数字全部落在 y=10：
    //   金币 x=288(右, #d7b46a) / 基血 x=318(中, #ff8585) / 单位 N/M x=369(右) / 精气 x=400(中, #9dcaf0) / 波次 N/M x=445(中)
    // 机器：剩余旋转数（slot 面板左上 +28,-24）；单次价格（面板底中心 -21, +面板高 -191），随机器抖动。
    // 战场右侧：battlefield/shop 区段图标（40x32，x=376/382, y=230/194）；战场右下：战斗准备骷髅（28x23 ×2）。
    // 原版没有顶部菜单条与底部 BATTLE/UNITS/QUESTS/MARKS 文字条 —— 全部隐藏。
    build(root: Node): void {
        const hide = (p: Node, n: string): void => { const c = p.getChildByName(n); if (c) c.active = false; };
        hide(root, 'SysBar');
        for (let i = 0; i < 4; i++) hide(root, ['btn_battle', 'btn_units', 'btn_quests', 'btn_marks'][i]);
        const bfNode = root.getChildByName('Battlefield');
        if (bfNode) { hide(bfNode, 'army_bg'); hide(bfNode, 'army_count'); }

        // 顶栏覆盖层：放在 wavecounter 之后，盖住战场与波次横幅
        const waveNode = root.getChildByName('wavecounter');
        const overlay = new Node('HudOverlay');
        overlay.layer = root.layer;
        root.addChild(overlay);
        const out = overlay.addComponent(UITransform);
        out.setContentSize(LUA_W, LUA_H);
        const waveIdx = waveNode ? waveNode.getSiblingIndex() : root.children.length - 1;
        overlay.setSiblingIndex(waveIdx + 1);
        this.main.hudOverlayRoot = overlay;

        const loadFull = (name: string, path: string, luaX: number): Sprite => {
            // 640x360 全屏图：draw(x,0) 的中心 = lua(x+320,180) = cocos(x,0)
            const sp = this.main.makeUISprite(overlay, name, LUA_W, LUA_H, luaX, 0);
            resources.load(path + '/spriteFrame', SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                sp.spriteFrame = this.main.cleanFrame(f);
            });
            return sp;
        };
        loadFull('hudMaxUnit', 'textures/orig/background/mainbackground/maxunit', 0);
        // maxuniticon 原版绘制在 (88,0)：整图右移 88px，单位图标落在 x≈334
        loadFull('hudMaxUnitIcon', 'textures/orig/background/mainbackground/maxuniticon', 88);

        // 顶部数字重排（anchor/对齐方式对齐 love.graphics.print 的左上角语义）
        this.placeHudLabel(this.coinsLabel, 288, 10, 1, Label.HorizontalAlign.RIGHT, new Color(215, 180, 106, 255), 70);
        this.placeHudLabel(this.hudBaseHP, 318, 10, 0.5, Label.HorizontalAlign.CENTER, new Color(255, 133, 133, 255), 50);
        this.placeHudLabel(this.hudJungsu, 400, 10, 0.5, Label.HorizontalAlign.CENTER, new Color(157, 202, 240, 255), 50);
        this.hudUnitsLabel = this.makeHudLabel(overlay, 'hudUnits', 369, 10, 1, Label.HorizontalAlign.RIGHT, new Color(255, 255, 255, 255));
        this.hudWaveLabel = this.makeHudLabel(overlay, 'hudWave', 445, 10, 0.5, Label.HorizontalAlign.CENTER, new Color(255, 255, 255, 255));

        // 机器上的剩余旋转数 / 单次价格（原版 y 向下，数字顶部对齐）
        this.placeHudLabel(this.spinsLabel, 53, 74, 0, Label.HorizontalAlign.LEFT, new Color(255, 176, 206, 255), 40);
        this.placeHudLabel(this.hudSpinCost, 92, 97, 0.5, Label.HorizontalAlign.CENTER, new Color(235, 235, 235, 255), 60);

        // 波次数字：wavecounter.png 不透明区 x=325..490 y=34..63，10 等分槽宽 16.6，只显示中间 5 格
        const waveX = [366, 383, 399, 416, 433];
        for (let i = 0; i < 5; i++) {
            const lb = this.waveLabels[i];
            if (!lb) continue;
            const isCur = (i === 2);
            const wtn = lb.node.getComponent(UITransform)!;
            wtn.setAnchorPoint(0.5, 0.5);
            lb.node.setPosition(waveX[i] - LUA_W / 2, LUA_H / 2 - 49, 0);
            lb.horizontalAlign = Label.HorizontalAlign.CENTER;
            lb.verticalAlign = Label.VerticalAlign.CENTER;
            lb.fontSize = isCur ? 18 : 10;
            lb.lineHeight = isCur ? 20 : 12;
            lb.color = isCur ? new Color(230, 234, 242, 255) : new Color(153, 158, 168, 220);
            if (this.main.pixelFont) this.main.setUiFontLb(lb);
        }

        // 区段图标（battlefield-top-left 锚点：x=376/382, y=230/194）
        const battleIcon = this.makeSectionIcon(overlay, 'secBattlefield',
            'textures/orig/background/button/battlefieldsection', 594, 262);
        const shopIcon = this.makeSectionIcon(overlay, 'secShop',
            'textures/orig/background/button/shopsection', 600, 226);
        this.sectionSprites['battlefield'] = battleIcon;
        this.sectionSprites['shop'] = shopIcon;
        this.preloadSectionFrames('battlefieldsection');
        this.preloadSectionFrames('shopsection');
        battleIcon.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.playClip('click');
            this.main.showScreen(null);
        });
        shopIcon.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.playClip('click');
            this.main.shop.open();
        });

        // 战斗准备骷髅（战场右下）+ 睁眼/闭眼两态帧 → 点击进入 fading 再开战（见 View/BattlefieldView.ts）
        this.main.battlefield.buildReadyIcon(root);

        // boss 血条名称（render.lua 9550-9568：条上方白字 + gap 10；Graphics 只画条，文字用 Label）
        const bossLb = this.main.makeLabelBox(root, 'bossBarName', 0, 67, 260, 14, 12);
        bossLb.node.active = false;
        this.main.fx.bossBarLabel = bossLb;

        this.main.coinAnchor = this.coinsLabel.node.getPosition();
    }

    private placeHudLabel(lb: Label, luaX: number, luaY: number, anchorX: number,
        align: any, color: Color, width: number): void {
        const n = lb.node;
        const ut = n.getComponent(UITransform)!;
        ut.setContentSize(width, 12);
        ut.setAnchorPoint(anchorX, 1);
        n.setPosition(luaX - LUA_W / 2, LUA_H / 2 - luaY, 0);
        lb.fontSize = 10;
        lb.lineHeight = 10;
        lb.verticalAlign = Label.VerticalAlign.TOP;
        lb.horizontalAlign = align;
        lb.overflow = Label.Overflow.NONE;
        lb.color = color;
        if (this.main.pixelFont) this.main.setUiFontLb(lb);
    }

    private makeHudLabel(parent: Node, name: string, luaX: number, luaY: number, anchorX: number,
        align: any, color: Color): Label {
        const n = new Node(name);
        n.layer = parent.layer;
        parent.addChild(n);
        n.addComponent(UITransform);
        const lb = n.addComponent(Label);
        lb.string = '';
        this.placeHudLabel(lb, luaX, luaY, anchorX, align, color, 60);
        return lb;
    }

    makeSectionIcon(parent: Node, name: string, path: string, luaX: number, luaY: number): Sprite {
        // luaX/luaY 是图标左上角；40x32 → 中心 = 左上 + (20,16)
        const sp = this.main.makeUISprite(parent, name, 40, 32, luaX + 20 - LUA_W / 2, LUA_H / 2 - (luaY + 16));
        resources.load(path + '/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            sp.spriteFrame = this.main.cleanFrame(f);
        });
        return sp;
    }

    /** 预载区段图标的亮/暗两版（原版：当前页签用亮图，另一页签用 _dark） */
    private preloadSectionFrames(base: string): void {
        const entry = this.sectionFrames[base] || (this.sectionFrames[base] = { lit: null, dark: null });
        const load = (file: string, set: (sf: SpriteFrame) => void): void => {
            resources.load('textures/orig/background/button/' + file + '/spriteFrame',
                SpriteFrame, (err, f) => {
                    if (err || !f) return;
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    set(this.main.cleanFrame(f));
                    this.refreshSectionIcons();
                });
        };
        load(base, (sf) => { entry.lit = sf; });
        load(base + '_dark', (sf) => { entry.dark = sf; });
    }

    /** 商店打开时 shop 亮 / battlefield 暗；回到战斗时相反 */
    refreshSectionIcons(): void {
        const shopMode = this.main.activePanel === 'ShopPanel';
        const pick = (base: string, active: boolean): SpriteFrame | null => {
            const e = this.sectionFrames[base];
            if (!e) return null;
            return active ? (e.lit || e.dark) : (e.dark || e.lit);
        };
        const hud = this.sectionSprites;
        const bfHud = pick('battlefieldsection', !shopMode);
        const shHud = pick('shopsection', shopMode);
        if (hud['battlefield'] && bfHud) hud['battlefield'].spriteFrame = bfHud;
        if (hud['shop'] && shHud) hud['shop'].spriteFrame = shHud;
        const panel = this.main.shopSectionSprites;
        const bfPanel = pick('battlefieldsection', false);
        const shPanel = pick('shopsection', true);
        if (panel['battlefield'] && bfPanel) panel['battlefield'].spriteFrame = bfPanel;
        if (panel['shop'] && shPanel) panel['shop'].spriteFrame = shPanel;
    }

    refreshExtras(): void {
        // 原版顶栏数字：只显示数值，图标由 maxunit.png 提供
        this.hudJungsu.string = `${gameManager.jungsu}`;
        this.hudBaseHP.string = `${gameManager.baseHP}`;
        this.hudSpinCost.string = `${gameManager.spinCost}`;
        if (this.hudUnitsLabel) {
            const n = rosterSystem.units.length;
            this.hudUnitsLabel.string = `${n}/${gameManager.maxUnits}`;
            this.hudUnitsLabel.color = n > gameManager.maxUnits
                ? new Color(255, 107, 94, 255) : new Color(255, 255, 255, 255);
        }
        if (this.hudWaveLabel) {
            this.hudWaveLabel.string = `${gameManager.wave}/${menuSystem.getVictoryWave()}`;
        }
        // HP 下降触发暗角 + 红闪 + 强震动；上升（Damage Recovery 词条）显示绿色回血
        const d = fxSystem.setBaseHP(gameManager.baseHP);
        if (d > 0) {
            const p = this.hudBaseHP.node.getPosition();
            fxSystem.float(`+${d}`, p.x + 12, p.y - 16, FX_COLORS.heal, 1.1);
        }
    }

    refreshStageInfo(): void {
        const dKey = ['', 'ui_easy', 'ui_normal', 'ui_hard'][menuSystem.difficulty] || 'ui_easy';
        this.stageInfoLabel.string =
            `${t('menu_stage')} ${menuSystem.stage}\n${t('ui_difficulty')}: ${t(dKey)}\n` +
            tf('ui_clear_at_wave', menuSystem.getVictoryWave());
    }

    /** 金币不足拒绝反馈（main.lua 15574-15589：dur 0.34s、amp 3px、19Hz、(1-u)² 包络；
     *  11686-11701：价格数字酒红脉冲 p = 0.45+0.55|sin(t·16π)|） */
    updateGoldDeny(dt: number): void {
        if (this.goldDenyT > 0) {
            this.goldDenyT += dt;
            const dur = 0.34;
            const u = Math.max(0, Math.min(1, this.goldDenyT / dur));
            const env = (1 - u) * (1 - u);
            this.goldDenyDX = Math.floor(3 * env * Math.sin(2 * Math.PI * 19 * this.goldDenyT) + 0.5);
            if (this.goldDenyT >= dur) {
                this.goldDenyT = 0;
                this.goldDenyDX = 0;
            }
        } else {
            this.goldDenyDX = 0;
        }
        // 价格数字脉冲着色（deny 期间酒红，结束恢复基线色）
        if (this.hudSpinCost) {
            if (this.goldDenyT > 0) {
                if (!this.hudSpinCostBaseColor) this.hudSpinCostBaseColor = this.hudSpinCost.color.clone();
                const p = 0.45 + 0.55 * Math.abs(Math.sin(this.goldDenyT * Math.PI * 16));
                this.hudSpinCost.color = new Color(
                    Math.round(255 * (0.65 + 0.12 * p)),
                    Math.round(255 * Math.max(0, 0.36 - 0.08 * p)),
                    Math.round(255 * Math.max(0, 0.40 - 0.08 * p)), 255);
            } else if (this.hudSpinCostBaseColor) {
                this.hudSpinCost.color = this.hudSpinCostBaseColor;
                this.hudSpinCostBaseColor = null;
            }
        }
    }
}
