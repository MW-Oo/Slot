/**
 * 选关界面（复刻原版 src/ui/mainmenu.lua drawStageSelectOverlay）。
 * 弹簧滑入的选关窗 + 三张关卡卡（含未解锁抖动）+ 难度层 + ENDLESS 入口 + 返回按钮。
 * 只负责自身界面与输入；场景绑定、字体、语言刷新等公共服务由宿主 Main 提供。
 */
import { Color, Label, Node, Sprite, SpriteFrame, Texture2D, UITransform, resources } from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { t } from '../Model/Language';
import { menuSystem } from '../Game/Systems/MenuSystem';

// stagewindow.png(640x360) + stagewindowrope.png；3 张 stagecard.png(91x220)，中心 x=210.5/319.5/428.5，中心 y=227；
// 卡面 stage1/2/3.png 在卡框下层；卡名 yPx=194（卡片底边上方）scale 1.15；
// 标题 stagetitle.png 顶部居中 y=64-37=27 scale 1.15；返回按钮 44x48×0.9 中心(60,60)；
// 难度层：stagecard_easy/normal/hard(98x82) 中心 x=204/320/436, y=227；标题图 stage1title/stage2title/titlebackground 顶部 y=25。
const CARD_X = [-109.5, -0.5, 108.5];
const CARD_Y = -47;
const CARD_SHAKE_SEC = 0.28;

export class StageSelectView {
    private root: Node | null = null;
    private diffRoot: Node | null = null;
    private cardArts: Sprite[] = [];
    private cardTitles: Label[] = [];
    private cardShake: number[] = [0, 0, 0];
    private diffCards: Sprite[] = [];
    private diffLocks: Sprite[] = [];
    private diffTitle: Sprite | null = null;
    private diffTitleFrames: (SpriteFrame | null)[] = [null, null, null];
    private backSprite: Sprite | null = null;
    /** 选关界面的「无尽模式」入口（原版开始游戏第二项 ENDLESS） */
    private endlessBtn: Sprite | null = null;
    private endlessLabel: Label | null = null;
    private winY = -LUA_H;
    private winV = 0;
    private diffY = LUA_H;
    private diffV = 0;
    private diffActive = false;

    constructor(private readonly main: Main) {}

    // ================= 构建 =================
    build(): void {
        const panel = this.main.systemPanels['StageSelect'];
        if (!panel) return;
        for (const c of panel.children.slice()) c.active = false;

        const blocker = this.main.makeUINode(panel, 'stageBlocker', LUA_W, LUA_H, 0, 0);
        blocker.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });

        const dim = this.main.makeUISprite(panel, 'stageDim', LUA_W, LUA_H, 0, 0);
        if (this.main.whiteFrame) dim.spriteFrame = this.main.whiteFrame;
        dim.color = new Color(0, 0, 0, 166);

        // 选关主体（整体随 winY 上下滑动）
        const root = this.main.makeUINode(panel, 'stageWindowRoot', LUA_W, LUA_H, 0, 360);
        this.root = root;

        const win = this.main.makeUISprite(root, 'stageWindow', 640, 360, 0, 0);
        this.main.loadOrigFrame(win, 'textures/orig/mainmenu/stagewindow');

        const cardX = CARD_X;
        const cardY = CARD_Y;
        const stageNames = ['Open Forest', 'Deep Cave', 'Wasteland'];
        for (let i = 0; i < 3; i++) {
            const art = this.main.makeUISprite(root, 'stageArt' + i, 91, 220, cardX[i], cardY);
            this.main.loadOrigFrame(art, 'textures/orig/mainmenu/stage' + (i + 1));
            this.cardArts[i] = art;

            const frame = this.main.makeUISprite(root, 'stageFrame' + i, 91, 220, cardX[i], cardY);
            this.main.loadOrigFrame(frame, 'textures/orig/mainmenu/stagecard');

            // 卡名：原版 relY = (yPx*scale + offY) - cardH*scale*0.5 = (194-4)*0.8-88 = 64
            // → 顶部 lua y = 卡中心 227 + 64 = 291（cocos -111），旧值 -131 偏下 20px
            const lb = this.main.makeMenuLabel(root, 'stageTitle' + i, stageNames[i], cardX[i], -111, 10);
            lb.node.getComponent(UITransform)!.setAnchorPoint(0.5, 1);
            lb.node.getComponent(UITransform)!.setContentSize(120, 14);
            lb.node.setScale(1.15, 1.15, 1);
            this.cardTitles[i] = lb;

            const idx = i + 1;
            frame.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.onCardClick(idx);
            });
            const baseScale = 1;
            frame.node.on(Node.EventType.MOUSE_ENTER, () => frame.node.setScale(baseScale * 1.08, baseScale * 1.08, 1));
            frame.node.on(Node.EventType.MOUSE_LEAVE, () => frame.node.setScale(baseScale, baseScale, 1));
        }

        const title = this.main.makeUISprite(root, 'stageTitleBanner', 85, 24, 0, 139);
        title.node.setScale(1.15, 1.15, 1);
        this.main.loadOrigFrame(title, 'textures/orig/mainmenu/stagetitle');

        // 无尽模式入口（原版开始游戏的第二个选项 ENDLESS）：以当前关卡/难度直接开无尽，
        // 波次不封顶、不触发通关，直到基地被破才结算。
        const endlessBg = this.main.makeUISprite(root, 'stageEndlessBg', 150, 20, 0, -166);
        if (this.main.whiteFrame) endlessBg.spriteFrame = this.main.whiteFrame;
        endlessBg.color = new Color(52, 38, 62, 235);
        this.endlessBtn = endlessBg;
        const endlessLb = this.main.makeMenuLabel(root, 'stageEndlessLabel', t('menu_endless'), 0, -166, 10);
        if (this.main.pixelFont) this.main.setUiFontLb(endlessLb);
        this.endlessLabel = endlessLb;
        endlessBg.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.playClip('click');
            this.main.unitPosCache = {};
            this.diffActive = false;
            menuSystem.startRun('endless');
            this.main.menu.applyTestGold();
        });
        endlessBg.node.on(Node.EventType.MOUSE_ENTER, () => endlessBg.node.setScale(1.06, 1.06, 1));
        endlessBg.node.on(Node.EventType.MOUSE_LEAVE, () => endlessBg.node.setScale(1, 1, 1));
        // 提到窗口最上层，避免被 stagewindowrope 前景图盖住
        endlessBg.node.setSiblingIndex(root.children.length - 1);
        endlessLb.node.setSiblingIndex(root.children.length - 1);

        const rope = this.main.makeUISprite(root, 'stageRope', 640, 360, 0, 0);
        this.main.loadOrigFrame(rope, 'textures/orig/mainmenu/stagewindowrope');

        // 难度层（整体随 diffY 从下方滑入）
        const diff = this.main.makeUINode(panel, 'stageDiffRoot', LUA_W, LUA_H, 0, 360);
        diff.active = false;
        this.diffRoot = diff;

        const dt = this.main.makeUISprite(diff, 'stageDiffTitle', 100, 24, 0, 180 - (25 + 12));
        this.diffTitle = dt;
        const diffX = [-116, 0, 116];
        const diffFiles = ['stagecard_easy', 'stagecard_normal', 'stagecard_hard'];
        for (let i = 0; i < 3; i++) {
            const card = this.main.makeUISprite(diff, 'stageDiffCard' + i, 98, 82, diffX[i], -47);
            this.main.loadOrigFrame(card, 'textures/orig/mainmenu/' + diffFiles[i]);
            this.diffCards[i] = card;
            const lock = this.main.makeUISprite(diff, 'stageDiffLock' + i, 22, 24, diffX[i], -50);
            lock.node.setScale(2.2, 2.2, 1);
            lock.node.active = false;
            this.main.loadOrigFrame(lock, 'textures/orig/icons/stoneicon/000lock');
            this.diffLocks[i] = lock;

            const idx = i + 1;
            card.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.onDifficultyClick(idx);
            });
            card.node.on(Node.EventType.MOUSE_ENTER, () => card.node.setScale(1.08, 1.08, 1));
            card.node.on(Node.EventType.MOUSE_LEAVE, () => card.node.setScale(1, 1, 1));
        }

        // 返回按钮（两种状态共用：难度层→选关；选关→主菜单）
        const back = this.main.makeUISprite(panel, 'stageBack', 44, 48, -260, 120);
        back.node.setScale(0.9, 0.9, 1);
        this.main.loadOrigFrame(back, 'textures/orig/mainmenu/backbutton');
        back.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            if (this.diffActive) {
                this.main.playClip('click');
                this.diffActive = false;
                this.refresh();
            } else {
                this.main.playClip('click');
                this.main.showScreen('MainMenu');
            }
        });
        this.backSprite = back;

        // 预载难度标题图（stage1title / stage2title / titlebackground）
        const titles = ['stage1title', 'stage2title', 'titlebackground'];
        for (let i = 0; i < 3; i++) {
            resources.load('textures/orig/mainmenu/' + titles[i] + '/spriteFrame', SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.diffTitleFrames[i] = this.main.cleanFrame(f);
            });
        }

        this.applyPositions();
    }

    // ================= 打开 / 刷新 =================
    /** 打开面板时：窗口从上方滑入，难度层归位隐藏 */
    reset(): void {
        this.winY = -LUA_H;
        this.winV = 0;
        this.diffY = LUA_H;
        this.diffV = 0;
        this.diffActive = false;
        if (this.diffRoot) this.diffRoot.active = false;
        this.refresh();
        this.applyPositions();
    }

    refresh(): void {
        for (let i = 0; i < 3; i++) {
            const idx = i + 1;
            const unlocked = menuSystem.isStageUnlocked(idx);
            const art = this.cardArts[i];
            if (art) art.color = unlocked ? new Color(255, 255, 255, 255) : new Color(115, 77, 158, 255);
            const lb = this.cardTitles[i];
            if (lb) {
                lb.string = unlocked
                    ? t(['menu_stage_name_1', 'menu_stage_name_2', 'menu_stage_name_3'][i]) : '???';
                if (this.main.pixelFont) this.main.setUiFontLb(lb);
            }
            const dcard = this.diffCards[i];
            if (dcard) {
                const locked = !menuSystem.isDifficultyUnlocked(menuSystem.stage, idx);
                dcard.color = locked ? new Color(102, 102, 102, 255) : new Color(255, 255, 255, 255);
                const lk = this.diffLocks[i];
                if (lk) lk.node.active = locked;
            }
        }
        // 难度层标题：stage1/2 用图片，stage3 用 titlebackground + 文本由图自带
        if (this.diffTitle) {
            const s = menuSystem.stage;
            const fr = this.diffTitleFrames[Math.max(1, Math.min(3, s)) - 1];
            if (fr) this.diffTitle.spriteFrame = fr;
            const ut = this.diffTitle.node.getComponent(UITransform)!;
            ut.setContentSize(s === 3 ? 94 : (s === 2 ? 108 : 100), s === 3 ? 40 : 24);
            this.diffTitle.node.setPosition(0, 180 - (25 + ut.contentSize.height / 2), 0);
        }
        if (this.endlessLabel) {
            this.endlessLabel.string = t('menu_endless');
            if (this.main.pixelFont) this.main.setUiFontLb(this.endlessLabel);
        }
    }

    // ================= 输入 =================
    private onCardClick(idx: number): void {
        if (!menuSystem.isStageUnlocked(idx)) {
            this.cardShake[idx - 1] = CARD_SHAKE_SEC;
            this.main.playClip('click');
            return;
        }
        // 保留当前难度（若在目标关卡不可用则回落到 EASY）
        const d = menuSystem.isDifficultyUnlocked(idx, menuSystem.difficulty) ? menuSystem.difficulty : 1;
        menuSystem.selectStage(idx, d);
        this.main.playClip('click');
        this.diffActive = true;
        this.refresh();
        if (this.diffRoot) this.diffRoot.active = true;
    }

    private onDifficultyClick(idx: number): void {
        if (!menuSystem.isDifficultyUnlocked(menuSystem.stage, idx)) {
            this.main.playClip('click');
            return;
        }
        this.main.playClip('click');
        menuSystem.selectStage(menuSystem.stage, idx);
        this.main.onRunStart();
    }

    private applyPositions(): void {
        if (this.root) this.root.setPosition(0, -this.winY, 0);
        if (this.diffRoot) this.diffRoot.setPosition(0, -this.diffY, 0);
    }

    /** 窗口/难度层弹簧动画（原版 k=90 c=14 / k=110 c=16，最大速度 2000） */
    update(dt: number): void {
        if (!this.root || !this.diffRoot) return;
        const target = this.diffActive ? -LUA_H : 0;
        const targetD = this.diffActive ? 0 : LUA_H;
        const a = (target - this.winY) * 90 - this.winV * 14;
        this.winV = Math.max(-2000, Math.min(2000, this.winV + a * dt));
        this.winY += this.winV * dt;
        if (Math.abs(target - this.winY) < 0.5 && Math.abs(this.winV) < 5) {
            this.winY = target;
            this.winV = 0;
        }
        const ad = (targetD - this.diffY) * 110 - this.diffV * 16;
        this.diffV = Math.max(-2000, Math.min(2000, this.diffV + ad * dt));
        this.diffY += this.diffV * dt;
        if (Math.abs(targetD - this.diffY) < 0.5 && Math.abs(this.diffV) < 5) {
            this.diffY = targetD;
            this.diffV = 0;
        }
        this.applyPositions();

        // 未解锁卡片点击抖动（原版 0.28s，amp 2.5，freq 58）
        for (let i = 0; i < 3; i++) {
            if (this.cardShake[i] <= 0) continue;
            this.cardShake[i] = Math.max(0, this.cardShake[i] - dt);
            const t = CARD_SHAKE_SEC - this.cardShake[i];
            const off = Math.sin(t * 58) * 2.5 * (1 - Math.min(1, t / CARD_SHAKE_SEC));
            const art = this.cardArts[i];
            const frame = this.root.getChildByName('stageFrame' + i);
            if (art) art.node.setPosition(CARD_X[i] + off, CARD_Y, 0);
            if (frame) frame.setPosition(CARD_X[i] + off, CARD_Y, 0);
        }
    }
}
