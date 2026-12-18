/**
 * 游戏主入口组件（挂在场景根 Canvas 上，场景 assets/main.scene）。
 *
 * 【完美还原 · 第 2 轮】本文件 UI 几何全部取自原版 SlotBound 的 Lua 源码：
 *   - src/ui/layout.lua      —— 布局公式（ui.scale=0.8, 虚拟 640x360, y 向下）
 *   - src/ui/config.lua      —— ui.slot / ui.spinstick / ui.goldDisplay / ui.waveCounter
 *   - main.lua love.draw()   —— 全屏图层合成顺序与稳态偏移
 *   - src/ui/render.lua drawGrid / drawSymbol / drawBattlefieldBackground / wave counter
 *
 * 图层顺序（自底向上，严格对齐 love.draw + drawBattlefield）：
 *   mainbackground → slotbackground(+4) → slotrope(-28) → monster*(+4) → slotleftbackground(+4)
 *   → 战场 [0 sky → 2 sun → 2.5 moon(隐藏) → 1 clouds(滚动) → 3 ground → 4 front]
 *   → 3x3 符号网格 → slotshadow(+4) → wavecounter(0, 在战场之上) → nudge / spinstick
 *   → 金币/波次/旋转数字 → 功能条 + 覆盖面板
 *
 * 坐标约定：Lua 系 (左上原点, y 向下) → Cocos 系 (中心原点, y 向上)：
 *   cocos.x = lua.x - 320 ; cocos.y = 180 - lua.y
 *
 * 【可视化 UI】全部 UI 节点由 assets/main.scene 提供（.workbuddy/gen_scene.py 生成），
 * 层级 / 位置 / 尺寸 / 颜色 / 文案可直接在 Cocos 编辑器里改。
 * 本文件 bindUI() 只按节点名取引用并 FAIL FAST，不再 new Node / addComponent 拼 UI。
 */

import {
    _decorator, Component, Node, Sprite, SpriteFrame, Label, RichText, UITransform,
    Color, resources, Texture2D, AudioClip, AudioSource, Rect, Vec3, Font, Size,
    profiler, Graphics, input, Input, KeyCode, view,
} from 'cc';

const { ccclass } = _decorator;

import { gameManager } from './Manager/GameManager';
import { bootstrap } from './Manager/Bootstrap';
import { eventBus } from './Manager/EventBus';
import { LUA_W, LUA_H } from './View/Layout';
import { SettingsView } from './View/SettingsView';
import { GameOverView } from './View/GameOverView';
import { ShopView } from './View/ShopView';
import { MainMenuView } from './View/MainMenuView';
import { StageSelectView } from './View/StageSelectView';
import { ItemBarView } from './View/ItemBarView';
import { CoreSelectView } from './View/CoreSelectView';
import { AbsorbView } from './View/AbsorbView';
import { JackpotBanner } from './View/JackpotBanner';
import { ProgressionPanels } from './View/ProgressionPanels';
import { ReelView } from './View/ReelView';
import { BattlefieldView, UNIT_SLOTS, BATTLE_INTRO_SEC } from './View/BattlefieldView';
import { FxLayerView } from './View/FxLayerView';
import { HudView } from './View/HudView';
import { AmbientView } from './View/AmbientView';
import { PauseOverlayView } from './View/PauseOverlayView';
import { PostProcessView } from './View/PostProcessView';
import { ProgressionHudView } from './View/ProgressionHudView';
import { FiremanButton } from './View/FiremanButton';
import { UnitTooltipView } from './View/UnitTooltipView';
import { battleManager } from './Game/Battle/BattleManager';
import type { SymbolKey } from './Model/Config/GameConfig';
import { progressionManager } from './Game/Progression/ProgressionManager';
import { markManager } from './Game/Marks/MarkManager';
import { questManager } from './Game/Quest/QuestManager';
import { getAllMarks } from './Game/Marks/MarkRegistry';
import { menuSystem } from './Game/Systems/MenuSystem';
import { shopSystem } from './Game/Systems/ShopSystem';
import { intermissionSystem } from './Game/Systems/IntermissionSystem';
import { rosterSystem } from './Game/Battle/RosterSystem';
import { stoneSystem } from './Game/Systems/StoneSystem';
import { effectSystem } from './Game/Systems/EffectSystem';
import { conditionSystem } from './Game/Systems/ConditionSystem';
import { absorbSystem } from './Game/Systems/AbsorbSystem';
import { fxSystem, FX_COLORS, FX_FLOAT_SLOTS } from './Game/Systems/FxSystem';
import { GAME_CONFIG } from './Model/Config/GameConfig';
import { tutorialSystem, tutorialForceCells, STEP as TUTORIAL_STEP } from './Game/Systems/TutorialSystem';
import { metaProgress } from './Game/Systems/MetaProgress';
import { t, tf, currentLang } from './Model/Language';

// ================= 原版布局常量（layout.lua @ scale=0.8） =================

// ui.slot: cellSize=floor(96*0.8*0.58)=44, gutter=2 => gridW=132
const GRID_X = 26;
const GRID_Y = 100;
const CELL = 44;

// 下列布局常量（MACHINE_DY=+4 / ROPE_DY=-28 / BF=(218,32,380,260) / nudge y=228 /
// spinstick (161,108) / 金币 (288,10) / 波次数字 (400,49)）已固化进 assets/main.scene，
// 由 .workbuddy/gen_scene.py 与原版 Lua 对齐；要改画面请在编辑器里改场景，不要改代码。
// ---- 全局后期（src/game/postprocess_v4.lua）见 View/PostProcessView.ts ----

// JACKPOT 横幅 / 怪物眼睛闪光常量见 View/JackpotBanner.ts

// 战场单位序列帧 / 站位 / 血条 / 回放常量见 View/BattlefieldView.ts
const BATTLE_RESULT_SEC = 2.6;                      // 结算画面停留时长

// 吸收预览面板 / 印记图标 / 印记槽配色常量见 View/AbsorbView.ts
// 火焰人（吸收模式按钮）位置常量见 View/FiremanButton.ts

const SYMBOLS: SymbolKey[] = ['W', 'A', 'S', 'M', 'H', 'D'];
const ICON_FILES: Record<string, string> = {
    W: 'warrior', A: 'archer', S: 'spear', M: 'mage', H: 'horse', D: 'duelist', Joker: 'joker',
};

type PanelMode = 'none' | 'units' | 'quest' | 'marks';

@ccclass('Main')
export class Main extends Component {

    // ---- 视图模块（按功能拆分，见 View/；本类只做编排与共享服务） ----
    readonly settings = new SettingsView(this);
    readonly gameOver = new GameOverView(this);
    readonly shop = new ShopView(this);
    readonly menu = new MainMenuView(this);
    readonly stageSelect = new StageSelectView(this);
    readonly itemBar = new ItemBarView(this);
    readonly coreSelect = new CoreSelectView(this);
    readonly jackpot = new JackpotBanner(this);
    readonly ambient = new AmbientView(this);
    readonly progression = new ProgressionPanels(this);
    readonly reel = new ReelView(this);
    readonly battlefield = new BattlefieldView(this);
    readonly fx = new FxLayerView(this);
    readonly absorb = new AbsorbView(this);
    readonly hud = new HudView(this);
    readonly pause = new PauseOverlayView(this);
    readonly postProcess = new PostProcessView(this);
    readonly progressionHud = new ProgressionHudView(this);
    readonly fireman = new FiremanButton(this);
    readonly unitTooltip = new UnitTooltipView(this);

    // ---- UI 引用（金币/波次/旋转数字/顶栏数字/区段图标见 View/HudView.ts） ----
    private toastLabel!: Label;
    battleLabel!: Label;
    armyLabel!: Label;
    private resultSprite!: Sprite;

    /** 局内单位站位缓存（按单位 id）：获得新角色时不挤动老角色；槽位/序列帧/回放见 View/BattlefieldView.ts */
    unitPosCache: Record<string, { x: number; y: number }> = {};
    /** 结算展示期间冻结 armyChanged（startBattle 会紧接着 emit 空部队，不能立刻清掉结算画面） */
    armyFreeze = 0;
    private pendingArmy: any[] | null = null;
    /** 开战演出：battleEnd 立即到达但结算延后显示，先播攻击动画 */
    battleIntroTimer = 0;
    private pendingBattle: any = null;
    /** 实时战斗逐帧回放：直接驱动 battleEnd.simulation.frames，替代旧的固定时长假动画 */
    simActive = false;

    /** 当前打开的模态面板名（null=主画面）；FxLayer 在面板之上，打开面板时须停画单位阴影 */
    /** 当前打开的模态面板名（null=主画面）；视图模块共用 */
    activePanel: string | null = null;
    armyCount = 0;

    private panelRoot: Node | null = null;
    panelMode: PanelMode = 'none';
    // 功能面板行 / 任务栏 / 印记栏 / 教程提示条见 View/ProgressionHudView.ts

    // ---- 系统 UI（完整复刻第 2 轮：7 组模态面板 + HUD 补充，全部来自 main.scene） ----
    systemPanels: Record<string, Node> = {};
    shopCoinsLabel!: Label;
    shopMsgLabel!: Label;
    private shopNames: Label[] = [];
    private shopDescs: Label[] = [];
    private shopPrices: Label[] = [];
    private resultTitleLabel!: Label;
    private resultDetailLabel!: Label;
    private resultRewardLabel!: Label;
    shopRerollCost = 5;
    /** 结局面板延后到开战演出之后再弹，避免盖住结算徽章动画 */
    pendingEnding: string | null = null;
    endingDelay = 0;

    // ---- 波间三选一（第 4 轮）：逻辑层在 battleEnd 时发事件，视图层延后到回放结束再弹 ----
    // 面板字段 / 刷新 / 点击见 View/ProgressionPanels.ts
    private pendingIntermission: any = null;

    // ---- 准备阶段拖拽吸收（原版 battlefield.lua L3517-4055）：拖拽状态见 View/BattlefieldView.ts ----
    /** 吸收模式开关（原版 main.lua 19207 fireman 按钮）：关闭时拖拽只调整站位 */
    absorbMode = false;
    // 吸收确认面板 / 印记槽 / 悬停说明 / 超容量提示见 View/AbsorbView.ts
    // 火焰人按钮（序列帧 / 动画状态 / 贴图缓存）见 View/FiremanButton.ts
    /** 运行时按需加载的原版贴图缓存（loadOrigFrame 用；tooltip 图标缓存见 View/UnitTooltipView.ts） */
    private origFrameCache: Record<string, SpriteFrame> = {};

    // ---- 新手教程（TutorialSystem 逻辑状态机 + 底部提示条）见 View/ProgressionHudView.ts ----

    // ---- 核心三选一倒计时（main.lua L1415-1427）：状态与面板见 View/CoreSelectView.ts ----

    // ---- 资源 ----
    frames: Record<string, SpriteFrame> = {};
    private clips: Record<string, AudioClip> = {};
    whiteFrame: SpriteFrame | null = null;
    audio: AudioSource | null = null;
    bgm: AudioSource | null = null;
    /** 受击音效限流（避免每帧多次命中叠成噪音） */
    hitSoundCd = 0;
    layerMap: Record<string, Sprite> = {};

    content: Node | null = null;
    /** 战场节点（拖拽吸收时把触摸点换算到它的局部坐标系） */
    battlefieldNode: Node | null = null;

    private bfNodes: Record<string, Sprite> = {};

    // 金币不足拒绝反馈（机身横抖 + 价格数字酒红脉冲）见 View/HudView.ts updateGoldDeny()

    // 云层滚动 / 环境微动画（怪物头呼吸 + 摆绳）/ 整机图层基准 Y 见 View/AmbientView.ts
    // JACKPOT 横幅 / 眼睛闪光见 View/JackpotBanner.ts（抖动叠加与落位见 applyShake）

    // 卷轴滚动 / 中奖高亮 / 落定回弹 / nudge / 拉杆见 View/ReelView.ts

    // ---- 主菜单（原版 mainmenu.lua 复刻，界面见 View/MainMenuView）：共享像素字体 ----
    pixelFont: Font | null = null;

    // ---- 全局后期（原版 postprocess_v4：整屏暖色 + 中心提亮暗角 + 动态颗粒）见 View/PostProcessView.ts ----

    // ---- 局内 HUD（原版 render.lua：maxunit 顶栏 + 金币/基血/单位/精气/波次数字 + 区段图标）见 View/HudView.ts ----
    hudOverlayRoot: Node | null = null;
    // ---- 战备就绪图标 / 倒计时（main.lua waveTimer 17360-17411 + render.lua readyIcon）见 View/BattlefieldView.ts ----
    // ---- boss 血条（render.lua _drawBattlefieldBossHpOverlay 9494-9573）：条身/名称 Label 见 View/FxLayerView.ts ----
    bossBarHp = 0;
    bossBarMax = 0;
    bossBarKind = '';
    // ---- 角色 hover 属性面板（tooltip.lua infoFromRoster 729-832 / pickCandidate 2135-2228）见 View/UnitTooltipView.ts ----
    shopSectionSprites: Record<string, Sprite> = {};

    // ---- 选关界面（原版 mainmenu.lua drawStageSelectOverlay，界面见 View/StageSelectView） ----
    /** 本局模式（campaign / endless），供 HUD 与结算判断 */
    runMode: 'campaign' | 'endless' = 'campaign';

    private resultTimer = 0;

    // ---- 表现层（第 7 轮）：全部载体来自 main.scene 的 FxLayer，代码只改属性（见 View/FxLayerView.ts） ----
    bfOrigin: Vec3 = new Vec3();               // Battlefield 在 Content 中的位置
    coinAnchor: Vec3 = new Vec3();              // 金币数字位置，供 +N 飘字用（HUD 重排时由 HudView 覆写）
    /** 静态文案基线：node.uuid → 场景/构建时的英文原文（切换语言时按当前语言重译） */
    private labelBaseline: Record<string, string> = {};

    onLoad(): void {
        // 预览器自带的性能面板固定盖在屏幕左下角，会遮住 toast / 旋转数字，
        // 正式游戏画面不需要它（开发时可在控制台调用 profiler.showStats() 重新打开）。
        if (profiler && typeof profiler.hideStats === 'function') profiler.hideStats();
        bootstrap();
        fxSystem.reset();
        this.whiteFrame = this.makeWhiteFrame();
        this.bindUI();       // 场景节点按名绑定 FAIL FAST（含按钮事件）
        this.postProcess.setup();   // 全局后期（原版 postprocess_v4）
        this.captureSceneText(); // 记录静态英文原文，供切换语言时整体重译
        this.loadAssets();   // cleanFrame 统一规避 trimType:auto 放大
        this.bindEvents();   // 事件总线订阅

        this.refreshEconomy();
        this.reel.refreshGrid();
        this.progressionHud.refreshProgression();
        this.progressionHud.refreshQuests();
        this.progressionHud.refreshMarks();
        // 原版启动进入主菜单（ui.screen='menu'），PLAY 后再进选关 / 开局
        if (menuSystem.screen === 'menu') this.showScreen('MainMenu');
        this.applyLanguage();
    }

    update(dt: number): void {
        gameManager.update(dt);
        if (this.hitSoundCd > 0) this.hitSoundCd = Math.max(0, this.hitSoundCd - dt);
        tutorialSystem.update(dt);
        this.progressionHud.refreshTutorialOverlay();
        this.maybeOpenPendingCore();
        if (this.activePanel === 'MainMenu' || this.activePanel === 'StageSelect') this.menu.update(dt);
        if (this.activePanel === 'StageSelect') this.stageSelect.update(dt);
        if (this.activePanel === 'ShopPanel') this.shop.update(dt);
        if (this.activePanel === 'CoreSelectPanel') this.coreSelect.update(dt);
        if (this.activePanel === 'SettingsPanel' || this.settings.isOpen) this.settings.update(dt);
        // ESC 文本按钮只在可玩的局内画面显示（任何模态/面板遮挡时都隐藏，不能盖在吸收界面上）
        if (this.pause.escButtonNode) {
            const want = !this.activePanel && !this.settings.isOpen && this.panelMode === 'none'
                && !this.pause.pauseOpen
                && !(this.absorb.confirmRoot && this.absorb.confirmRoot.active);
            if (this.pause.escButtonNode.active !== want) this.pause.escButtonNode.active = want;
        }
        this.itemBar.update(dt);
        // 窗口尺寸变化时同步后期 RT / 全屏 quad（只在尺寸真的变了才重排版）
        {
            const vs = view.getVisibleSize();
            if (vs.width !== this.postProcess.postQuadW || vs.height !== this.postProcess.postQuadH) {
                this.postProcess.layout();
            }
        }

        // 云层滚动 + 环境微动画（怪物头 idle 呼吸 / 绳子 sway）见 View/AmbientView.ts
        this.ambient.update(dt);

        this.jackpot.update(dt);
        this.reel.update(dt);
        this.jackpot.applyShake();

        this.reel.updateNudgeHover(dt);

        // 战场单位序列帧：idle 0.15s/帧 4 帧循环；攻击帧交替独立 0.08s 计时 + 战斗准备骷髅显隐
        this.battlefield.updateSpriteTimers(dt);
        // 有真实模拟帧时逐帧回放位置 / 动画 / 存活，否则回退到旧的固定节拍演出
        this.battlefield.updatePlayback(dt);
        // 层级：站得越靠下（y 小）越靠前，盖住上方的单位（原版按 y 深度绘制）
        this.battlefield.sortUnitLayers();
        // 吸收模式：火焰人按钮动画 + 边框呼吸 + 冷却
        this.absorb.updateMode(dt);
        // 战备状态推进 + 就绪图标两态（闭眼/睁眼）。【用户需求改版】无倒计时：
        // 图标常显睁眼（可点击）态，点击后进入 fading 再开战。
        this.battlefield.updatePrepTimer(dt);
        this.battlefield.syncReadyIcon();
        // 超员：slotbackground 红色闪烁 + 自动进入吸收模式（main.lua 15098-15128）
        this.absorb.updateOverCap(dt);
        // 金币不足拒绝反馈：机身横抖 + 价格数字酒红脉冲（main.lua 15574-15589 / 11686-11701）
        this.hud.updateGoldDeny(dt);
        // 角色 hover 属性面板（tooltip.lua pickCandidate/infoFromRoster）
        this.unitTooltip.update(dt);

        // 开战演出播完 → 才显示结算结果
        if (this.battleIntroTimer > 0) {
            this.battleIntroTimer -= dt;
            if (this.battleIntroTimer <= 0 && this.pendingBattle) {
                const p = this.pendingBattle;
                this.pendingBattle = null;
                this.refreshBattle(p);
            }
        }

        // 结算画面冻结结束后，再应用 startBattle 紧接着发出的空部队
        if (this.armyFreeze > 0) {
            this.armyFreeze -= dt;
            if (this.armyFreeze <= 0) {
                this.battlefield.showArmy(this.pendingArmy || []);
                this.pendingArmy = null;
                this.battlefield.hideEnemyPreview();
                this.battleLabel.string = '';
            }
        }

        // 拉杆 one-shot 动画（main.lua 16486 / 19194）见 View/ReelView.ts
        this.reel.updateStick(dt);

        if (this.resultTimer > 0) {
            this.resultTimer -= dt;
            if (this.resultTimer <= 0 && this.resultSprite) this.resultSprite.node.active = false;
        }

        // 结局面板延后到开战演出播完再弹，避免盖住结算徽章与攻击帧
        // 实时战斗回放期间暂停倒计时，否则长战斗会让结局面板提前盖住画面
        if (this.endingDelay > 0 && !this.simActive) {
            this.endingDelay -= dt;
            if (this.endingDelay <= 0 && this.pendingEnding) {
                this.pendingEnding = null;
                // 原版 drawGameOverScreen：gameClear=true 用胜利窗，否则用失败窗
                this.gameOver.show(gameManager.gameClear === true);
            }
        }

        // 波间三选一延后到 60Hz 战斗回放 + 开战演出都结束再弹，避免盖住结算徽章。
        // 通关 / 失败时结局面板优先，这一次波间奖励展示直接丢弃。
        if (this.pendingIntermission && !this.simActive &&
            this.battleIntroTimer <= 0 && this.endingDelay <= 0) {
            const p = this.pendingIntermission;
            this.pendingIntermission = null;
            if (!gameManager.gameOver && !gameManager.gameClear) this.progression.show(p);
        }

        // 表现层最后统一推进 / 渲染，保证阴影跟随本帧战场单位位置
        this.gameOver.update(dt);
        this.fx.update(dt);
    }

    // ================= 坐标换算（仅中奖彩带/描边需要，其余几何全部在场景里） =================

    private ptPos(lx: number, ly: number): Vec3 {
        return new Vec3(lx - LUA_W / 2, LUA_H / 2 - ly, 0);
    }

    // ================= 场景绑定（可视化 UI · FAIL FAST） =================
    // 节点树 / 层级 / 位置 / 尺寸 / 组件类型 / 颜色 / 文案全部写在 assets/main.scene，
    // 可直接在 Cocos 编辑器里调整；本文件只按节点名取引用，绝不 new Node / addComponent 拼 UI。
    // 缺节点或缺组件立即抛错，避免静默退化成「少一块画面」却查不出原因。

    mustNode(parent: Node, name: string): Node {
        const n = parent.getChildByName(name);
        if (!n) throw new Error(`[Main] main.scene missing node "${name}" under "${parent.name}"`);
        return n;
    }

    mustSprite(n: Node): Sprite {
        const sp = n.getComponent(Sprite);
        if (!sp) throw new Error(`[Main] main.scene node "${n.name}" missing cc.Sprite`);
        sp.type = Sprite.Type.SIMPLE;
        sp.sizeMode = Sprite.SizeMode.CUSTOM;   // 与场景 _sizeMode:0 一致，显式兜底
        return sp;
    }

    mustLabel(n: Node): Label {
        const lb = n.getComponent(Label);
        if (!lb) throw new Error(`[Main] main.scene node "${n.name}" missing cc.Label`);
        return lb;
    }

    /** 场景里的纯色块 / 按钮底：颜色已在场景中，运行时只需补一张 2x2 白图作为贴图 */
    solidSprite(n: Node): Sprite {
        const sp = this.mustSprite(n);
        sp.spriteFrame = this.whiteFrame;
        return sp;
    }

    // ================= 全局后期（src/game/postprocess_v4.lua）见 View/PostProcessView.ts =================

    private bindUI(): void {
        const root = this.mustNode(this.node, 'Content');
        this.content = root;

        // 商店悬浮：全局鼠标位置换算到 Content 局部坐标（等价原版 ui.tooltip.mouseX/Y）
        input.on(Input.EventType.MOUSE_MOVE, (e: any) => {
            if (!this.content) return;
            const p = e && e.getUILocation ? e.getUILocation() : null;
            if (!p) return;
            const ut = this.content.getComponent(UITransform);
            if (!ut) return;
            const v = ut.convertToNodeSpaceAR(new Vec3(p.x, p.y, 0));
            this.shop.setMouse(v.x, v.y);
            // 准备阶段拖拽吸收：鼠标移动不走节点 TOUCH_MOVE，用全局鼠标位置驱动，保证跟手
            if (this.battlefield.dragIndex >= 0) this.battlefield.dragAllyToContent(v.x, v.y);
            // 设置面板：hover / 滑条拖拽（原版 love.mousemoved）
            this.settings.onGlobalMouseMove(v.x, v.y);
        });
        // 鼠标松开：结束角色拖拽（鼠标下的 TOUCH_END 不可靠）
        input.on(Input.EventType.MOUSE_UP, () => {
            if (this.battlefield.dragIndex >= 0) this.battlefield.onAllyDragEnd(this.battlefield.dragIndex, null);
        });

        // Canvas 960x640 → 虚拟 640x360 内容等比放大 1.5 倍居中铺满
        const ts = this.node.getComponent(UITransform);
        if (ts && ts.contentSize.width > 0 && ts.contentSize.height > 0) {
            const s = Math.min(ts.contentSize.width / LUA_W, ts.contentSize.height / LUA_H);
            if (Number.isFinite(s) && s > 0) root.setScale(s, s, 1);
        }

        // 1) 全屏图层（love.draw 合成顺序，spriteFrame 由 loadAssets 的 cleanFrame 赋值）
        const bgNames = [
            'mainbackground', 'slotbackground', 'slotrope', 'monsterbody',
            'monsterheadshadow', 'monsterhead', 'slotleftbackground', 'slotshadow', 'wavecounter',
        ];
        for (let i = 0; i < bgNames.length; i++) {
            this.layerMap[bgNames[i]] = this.mustSprite(this.mustNode(root, bgNames[i]));
        }
        // 缓存整机节点基准 Y（旋转中垂直抖动用，spinImpact 不在这里，走 Content 通道）
        this.ambient.build();
        // JACKPOT 抖动会整体平移这些层（原版 getJackpotShakeY 参与 slotbackground / rope /
        // monster / nudge / spinstick 的绘制 Y），先缓存基准坐标
        for (const nm of ['slotbackground', 'slotleftbackground', 'slotshadow', 'monsterbody',
            'monsterheadshadow', 'monsterhead', 'slotrope', 'nudge0', 'nudge1', 'nudge2', 'spinstick']) {
            const nd = root.getChildByName(nm);
            if (nd) {
                const pp = nd.getPosition();
                this.jackpot.basePos[nm] = { x: pp.x, y: pp.y };
            }
        }

        // 2) 战场层 + 结算 + 单位槽位（moon / result / ally / enemy 在场景里默认 inactive）
        const bf = this.mustNode(root, 'Battlefield');
        this.battlefieldNode = bf;
        this.bfOrigin = bf.getPosition();   // 单位槽位是 Battlefield 局部坐标，画阴影要换算到 Content
        const bfNames = ['sky', 'sun', 'moon', 'clouds', 'ground', 'front'];
        for (let i = 0; i < bfNames.length; i++) {
            const sp = this.mustSprite(this.mustNode(bf, bfNames[i]));
            this.bfNodes[bfNames[i]] = sp;
            if (bfNames[i] === 'clouds') this.ambient.bindClouds(sp);   // 单节点 UV 窗口滚动
        }
        this.battleLabel = this.mustLabel(this.mustNode(bf, 'battle_label'));
        this.resultSprite = this.mustSprite(this.mustNode(bf, 'result'));
        this.armyLabel = this.mustLabel(this.mustNode(bf, 'army_count'));
        this.solidSprite(this.mustNode(bf, 'army_bg'));

        this.battlefield.bindSlots(bf);

        // 3) 3x3 符号网格 + 卷轴裁剪列（场景唯一命名 cell0..cell8，回弹基准 y 取节点初始位置）
        this.reel.build(root);
        // 火焰人（吸收模式开关）：原版 main.lua 19207 fireman 按钮
        this.fireman.build();
        this.absorb.build();
        this.unitTooltip.build();
        this.battlefield.buildUnitShadowLayer(root);
        this.pause.buildEsc();
        this.pause.buildPause();
        this.jackpot.build(root);

        // 4) 中奖连线描边层 + 5) nudge 按钮 / 摇杆
        this.reel.bind(root);

        // 6) 数字与提示
        this.hud.coinsLabel = this.mustLabel(this.mustNode(root, 'coins'));
        this.coinAnchor = this.hud.coinsLabel.node.getPosition();
        for (let i = 0; i < 5; i++) {
            this.hud.waveLabels[i] = this.mustLabel(this.mustNode(root, 'wave' + i));
        }
        this.hud.spinsLabel = this.mustLabel(this.mustNode(root, 'spins'));
        this.toastLabel = this.mustLabel(this.mustNode(root, 'toast'));

        // 7) 功能条 + 功能面板（纯色底需要白图；图标 / 文字在场景中）
        const barNames = ['btn_battle', 'btn_units', 'btn_quests', 'btn_marks'];
        for (let i = 0; i < barNames.length; i++) this.solidSprite(this.mustNode(root, barNames[i]));

        const panel = this.mustNode(root, 'FuncPanel');
        this.panelRoot = panel;
        this.solidSprite(this.mustNode(panel, 'panelBg'));
        for (let i = 0; i < SYMBOLS.length; i++) {
            this.progressionHud.unitRowIcons[i] = this.mustSprite(this.mustNode(panel, 'unit_icon_' + i));
            this.progressionHud.unitRows[i] = this.mustLabel(this.mustNode(panel, 'unit_row_' + i));
            this.solidSprite(this.mustNode(panel, 'unit_promote_' + i));
            this.solidSprite(this.mustNode(panel, 'unit_evolve_' + i));
        }
        this.progressionHud.questLabel = this.mustLabel(this.mustNode(panel, 'quest_label'));
        this.progressionHud.marksLabel = this.mustLabel(this.mustNode(panel, 'marks_label'));
        this.solidSprite(this.mustNode(panel, 'quest_claim'));
        this.solidSprite(this.mustNode(panel, 'marks_unlock'));

        this.bindSystemUI(root);
        this.menu.build();
        this.hud.build(root);
        this.stageSelect.build();
        this.shop.build();
        this.itemBar.build();
        this.gameOver.build();
        this.settings.build();
        this.coreSelect.build();
        this.bindFxUI(root);
        this.bindButtons(root, panel);
    }

    // 主菜单 / 选关界面的构建见 View/MainMenuView.build() 与 View/StageSelectView.build()


    makeUINode(parent: Node, name: string, w: number, h: number, x: number, y: number): Node {
        const n = new Node(name);
        n.layer = this.content ? this.content.layer : 33554432;
        parent.addChild(n);
        const ut = n.addComponent(UITransform);
        ut.setContentSize(w, h);
        n.setPosition(x, y, 0);
        return n;
    }

    makeUISprite(parent: Node, name: string, w: number, h: number, x: number, y: number): Sprite {
        const n = this.makeUINode(parent, name, w, h, x, y);
        const sp = n.addComponent(Sprite);
        sp.type = Sprite.Type.SIMPLE;
        sp.sizeMode = Sprite.SizeMode.CUSTOM;
        return sp;
    }

    makeMenuLabel(parent: Node, name: string, text: string, x: number, y: number, size: number): Label {
        const n = this.makeUINode(parent, name, 200, size + 2, x, y);
        const lb = n.addComponent(Label);
        lb.string = text;
        lb.fontSize = size;
        lb.lineHeight = size + 1;
        lb.color = new Color(235, 232, 220, 255);
        lb.horizontalAlign = Label.HorizontalAlign.CENTER;
        lb.verticalAlign = Label.VerticalAlign.CENTER;
        if (this.pixelFont) this.setUiFontLb(lb);
        return lb;
    }

    // 局内 HUD（顶栏数字 / 区段图标 / 关卡信息）见 View/HudView.ts

    // 选关界面（原版 mainmenu.lua drawStageSelectOverlay）见 View/StageSelectView.build()

    // 核心三选一面板见 View/CoreSelectView.build()

    loadOrigFrame(sp: Sprite, path: string): void {
        resources.load(path + '/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            sp.spriteFrame = this.cleanFrame(f);
        });
    }

    /**
     * 表现层绑定：把 FxLayer 的场景节点取成引用，全部 FAIL FAST。
     * 节点树 / 尺寸 / 颜色在 assets/main.scene 里可视化编辑，这里绝不 new Node / addComponent。
     */
    private bindFxUI(root: Node): void {
        const layer = this.mustNode(root, 'FxLayer');
        const gx = this.mustNode(layer, 'fxGraphics');
        const g = gx.getComponent(Graphics);
        if (!g) throw new Error('[Main] main.scene node "fxGraphics" missing cc.Graphics');
        this.fx.fxGfx = g;
        // 全屏闪光 / tooltip 底都是纯色块，运行时补 2x2 白图（场景 spriteFrame 恒为 null）
        this.fx.fxFlashSprite = this.solidSprite(this.mustNode(layer, 'fxFlash'));

        for (let i = 0; i < FX_FLOAT_SLOTS; i++) {
            const n = this.mustNode(layer, 'fx_float_' + i);
            this.fx.fxFloatNodes.push(n);
            this.fx.fxFloatLabels.push(this.mustLabel(n));
        }

        const tt = this.mustNode(layer, 'FxTooltip');
        this.fx.fxTooltipNode = tt;
        this.solidSprite(this.mustNode(tt, 'fxTooltipBg'));
        this.fx.fxTooltipTitle = this.mustLabel(this.mustNode(tt, 'fxTooltipTitle'));
        this.fx.fxTooltipBody = this.mustLabel(this.mustNode(tt, 'fxTooltipBody'));

        // 长按 0.4s 显示说明：TOUCH_START 起计时，TOUCH_END / TOUCH_CANCEL 立刻收起。
        // 主画面按钮（根节点直挂）
        const rootTips: [string, string][] = [
            ['spinstick', 'spinstick'], ['nudge0', 'nudge0'], ['nudge1', 'nudge1'],
            ['nudge2', 'nudge2'], ['btn_battle', 'btn_battle'], ['btn_units', 'btn_units'],
            ['btn_quests', 'btn_quests'], ['btn_marks', 'btn_marks'],
            ['coins', 'coins'], ['spins', 'spins'], ['wave2', 'wave2'],
        ];
        for (let i = 0; i < rootTips.length; i++) {
            this.bindTooltip(root, rootTips[i][0], rootTips[i][1]);
        }
        // HUD 补充字段 + 系统入口条
        const hud = this.mustNode(root, 'HudExtras');
        this.bindTooltip(hud, 'jungsu', 'jungsu');
        this.bindTooltip(hud, 'base_hp', 'base_hp');
        this.bindTooltip(hud, 'spin_cost', 'spin_cost');
        const sys = this.mustNode(root, 'SysBar');
        for (let i = 0; i < 5; i++) {
            const key = ['btn_menu', 'btn_shop', 'btn_core', 'btn_upgrade', 'btn_settings'][i];
            this.bindTooltip(sys, key, key);
        }
    }

    private bindTooltip(parent: Node, name: string, key: string): void {
        const n = this.mustNode(parent, name);
        const p = n.getPosition();
        n.on(Node.EventType.TOUCH_START, () => fxSystem.pressTooltip(key, p.x, p.y));
        n.on(Node.EventType.TOUCH_END, () => fxSystem.releaseTooltip());
        n.on(Node.EventType.TOUCH_CANCEL, () => fxSystem.releaseTooltip());
    }

    /**
     * 系统面板绑定：7 组模态面板 + HUD 补充 + 系统入口条。
     * 所有面板在场景里默认 inactive，双击 main.scene 直接 Play 时仍是已验证可玩的主画面。
     */
    private bindSystemUI(root: Node): void {
        const solid = (p: Node, nm: string): void => { this.solidSprite(this.mustNode(p, nm)); };

        const panelNames = ['MainMenu', 'StageSelect', 'ShopPanel', 'CoreSelectPanel',
            'ResultPanel', 'UpgradePanel', 'SettingsPanel', 'IntermissionPanel', 'ItemPanel'];
        for (let i = 0; i < panelNames.length; i++) {
            const nm = panelNames[i];
            const p = this.mustNode(root, nm);
            this.systemPanels[nm] = p;
            solid(p, nm + 'Bg');
        }

        // 系统入口条
        const sysbar = this.mustNode(root, 'SysBar');
        const sysButtons = ['btn_menu', 'btn_shop', 'btn_core', 'btn_upgrade', 'btn_settings'];
        for (let i = 0; i < sysButtons.length; i++) solid(sysbar, sysButtons[i]);

        // 各面板内的按钮底 / 卡片底
        const panelButtons: Record<string, string[]> = {
            MainMenu: ['menu_play', 'menu_upgrade', 'menu_settings'],
            StageSelect: ['stage_easy', 'stage_normal', 'stage_hard', 'stage_prev',
                'stage_next', 'stage_start', 'stage_back'],
            ShopPanel: ['shop_buy_0', 'shop_buy_1', 'shop_buy_2', 'shop_reroll', 'shop_back'],
            CoreSelectPanel: ['core_pick_0', 'core_pick_1', 'core_pick_2', 'core_reroll', 'core_back'],
            ResultPanel: ['result_continue', 'result_menu'],
            UpgradePanel: ['upgrade_buy_0', 'upgrade_buy_1', 'upgrade_buy_2', 'upgrade_buy_3',
                'upgrade_buy_4', 'upgrade_buy_5', 'upgrade_prev', 'upgrade_next', 'upgrade_back'],
            SettingsPanel: [],
            IntermissionPanel: ['inter_pick_0', 'inter_pick_1', 'inter_pick_2', 'inter_skip'],
            ItemPanel: ['item_tab_0', 'item_tab_1', 'item_tab_2',
                'item_slot_0', 'item_slot_1', 'item_slot_2', 'item_slot_3',
                'item_slot_4', 'item_slot_5', 'item_slot_6', 'item_slot_7', 'item_close'],
        };
        for (let i = 0; i < panelNames.length; i++) {
            const nm = panelNames[i];
            const arr = panelButtons[nm];
            for (let k = 0; k < arr.length; k++) solid(this.systemPanels[nm], arr[k]);
        }
        const shop = this.systemPanels['ShopPanel'];
        const core = this.systemPanels['CoreSelectPanel'];
        for (let i = 0; i < 3; i++) {
            solid(shop, 'shop_card_' + i);
            solid(core, 'core_card_' + i);
        }

        // HUD 补充
        const hud = this.mustNode(root, 'HudExtras');
        this.hud.hudJungsu = this.mustLabel(this.mustNode(hud, 'jungsu'));
        this.hud.hudBaseHP = this.mustLabel(this.mustNode(hud, 'base_hp'));
        this.hud.hudSpinCost = this.mustLabel(this.mustNode(hud, 'spin_cost'));

        // 选关
        this.hud.stageInfoLabel = this.mustLabel(this.mustNode(this.systemPanels['StageSelect'], 'stageInfo'));

        // 商店三选一
        this.shopCoinsLabel = this.mustLabel(this.mustNode(shop, 'shopCoins'));
        this.shopMsgLabel = this.mustLabel(this.mustNode(shop, 'shopMsg'));
        for (let i = 0; i < 3; i++) {
            this.shopNames[i] = this.mustLabel(this.mustNode(shop, 'shop_name_' + i));
            this.shopDescs[i] = this.mustLabel(this.mustNode(shop, 'shop_desc_' + i));
            this.shopPrices[i] = this.mustLabel(this.mustNode(shop, 'shop_price_' + i));
        }

        // 核心三选一
        this.coreSelect.msgLabel = this.mustLabel(this.mustNode(core, 'coreMsg'));
        for (let i = 0; i < 3; i++) {
            this.coreSelect.names[i] = this.mustLabel(this.mustNode(core, 'core_name_' + i));
            this.coreSelect.descs[i] = this.mustLabel(this.mustNode(core, 'core_desc_' + i));
        }

        // 结算
        const res = this.systemPanels['ResultPanel'];
        this.resultTitleLabel = this.mustLabel(this.mustNode(res, 'ResultPanelTitle'));
        this.resultDetailLabel = this.mustLabel(this.mustNode(res, 'resultDetail'));
        this.resultRewardLabel = this.mustLabel(this.mustNode(res, 'resultReward'));

        // 升级树
        const upg = this.systemPanels['UpgradePanel'];
        this.progression.stonesLabel = this.mustLabel(this.mustNode(upg, 'upgradeStones'));
        this.progression.bonusLabel = this.mustLabel(this.mustNode(upg, 'upgradeBonus'));
        for (let i = 0; i < 6; i++) {
            this.progression.pageRows[i] = this.mustLabel(this.mustNode(upg, 'upgrade_row_' + i));
        }

        // 设置（占位节点全部隐藏，视图由 buildSettingsView 运行时构建）

        // 波间三选一（随机词条 / 晋升·印记吸收 共用卡片）
        const inter = this.systemPanels['IntermissionPanel'];
        this.progression.kindLabel = this.mustLabel(this.mustNode(inter, 'intermissionKind'));
        this.progression.summaryLabel = this.mustLabel(this.mustNode(inter, 'intermissionSummary'));
        this.progression.msgLabel = this.mustLabel(this.mustNode(inter, 'intermissionMsg'));
        for (let i = 0; i < 3; i++) {
            solid(inter, 'inter_card_' + i);
            this.progression.tags[i] = this.mustLabel(this.mustNode(inter, 'inter_tag_' + i));
            this.progression.names[i] = this.mustLabel(this.mustNode(inter, 'inter_name_' + i));
            this.progression.descs[i] = this.mustLabel(this.mustNode(inter, 'inter_desc_' + i));
            // class select 立绘（原版卡片上半是子类 idle 立绘；运行时子节点，growth 布局时启用）
            const cardNode = this.mustNode(inter, 'inter_card_' + i);
            const port = this.makeUISprite(cardNode, 'inter_portrait_' + i, 48, 48, 0, 55);
            port.node.active = false;
            this.progression.portraits[i] = port;
        }
        // 记录标签场景原位 y（growth 布局的「原位 + 偏移」基准）
        {
            const d: Record<string, number> = {};
            for (let i = 0; i < 3; i++) {
                for (const pre of ['inter_tag_', 'inter_name_', 'inter_desc_']) {
                    const n = inter.getChildByName(pre + i);
                    if (n) d[pre + i] = n.getPosition().y;
                }
            }
            this.progression.defaultLabelPos = d;
        }

        // 物品面板（石头 / 道具 / 印记）
        const items = this.systemPanels['ItemPanel'];
        this.progression.itemMsg = this.mustLabel(this.mustNode(items, 'item_msg'));
        this.progression.itemSummary = this.mustLabel(this.mustNode(items, 'item_summary'));
        for (let i = 0; i < 3; i++) {
            this.progression.tabLabels[i] = this.mustLabel(
                this.mustNode(this.mustNode(items, 'item_tab_' + i), 'btnLabel'));
        }
        for (let i = 0; i < 8; i++) {
            this.progression.slotNodes[i] = this.mustNode(items, 'item_slot_' + i);
            this.progression.rowLabels[i] = this.mustLabel(this.mustNode(items, 'item_row_' + i));
        }

        // 新手教程提示条（独立于 systemPanels，不参与模态互斥）
        const tut = this.mustNode(root, 'TutorialPanel');
        this.progressionHud.tutorialPanel = tut;
        this.progressionHud.tutorialText = this.mustLabel(this.mustNode(tut, 'TutorialText'));
        this.progressionHud.tutorialHint = this.mustLabel(this.mustNode(tut, 'TutorialHint'));
        this.mustNode(tut, 'TutorialBg').on(Node.EventType.TOUCH_END, () => tutorialSystem.tap());
    }

    /** 交互一律绑到场景节点；按钮文字是独立 btnLabel 子节点（UIRenderer 单节点铁律） */
    private bindButtons(root: Node, panel: Node): void {
        const on = (parent: Node, name: string, cb: () => void): void => {
            this.mustNode(parent, name).on(Node.EventType.TOUCH_END, () => {
                this.playClip('click');
                cb();
            });
        };

        // 键盘快捷键：S = 激活一块石头（与物品面板 STONES 栏点击等价）
        input.on(Input.EventType.KEY_DOWN, (e: any) => {
            if (!e) return;
            // 原版 main.lua 13796-13857：F3 强制失败结算 / F4 强制通关结算（release 包屏蔽）
            if (e.keyCode === KeyCode.F3) { this.gameOver.force(false); return; }
            if (e.keyCode === KeyCode.F4) { this.gameOver.force(true); return; }
            // 原版 main.lua 13723-13733：ESC 优先关闭设置浮层（模态）
            if (e.keyCode === KeyCode.ESCAPE) {
                this.pause.onEsc();
                return;
            }
            if (e.keyCode !== KeyCode.KEY_S) return;
            const r = gameManager.useStone();
            if (r.ok) this.toast(t('ui_stone_armed') + ' ' + String(r.key || ''), new Color(255, 220, 120));
            else this.toast(t(r.reason === 'no_stone' ? 'ui_no_stone_item' : 'ui_stone_busy'), new Color(255, 120, 120));
        });

        on(root, 'spinstick', () => this.onSpin());
        for (let i = 0; i < 3; i++) {
            const col = i;
            on(root, 'nudge' + col, () => this.reel.onNudge(col));
        }
        on(root, 'btn_battle', () => this.onStartBattle());
        on(root, 'btn_units', () => this.togglePanel('units'));
        on(root, 'btn_quests', () => this.togglePanel('quest'));
        on(root, 'btn_marks', () => this.togglePanel('marks'));

        for (let i = 0; i < SYMBOLS.length; i++) {
            const sym = SYMBOLS[i];
            on(panel, 'unit_promote_' + i, () => this.onPromote(sym));
            on(panel, 'unit_evolve_' + i, () => this.onEvolve(sym));
        }
        on(panel, 'quest_claim', () => this.onClaim());
        on(panel, 'marks_unlock', () => this.onUnlockMark());

        // ---- 系统 UI 交互（全部绑到 main.scene 里的节点） ----
        const sys = this.mustNode(root, 'SysBar');
        on(sys, 'btn_menu', () => { menuSystem.open('menu'); });
        on(sys, 'btn_shop', () => this.shop.open());
        on(sys, 'btn_core', () => this.coreSelect.open());
        on(sys, 'btn_upgrade', () => this.progression.openUpgrade());
        on(sys, 'btn_settings', () => this.settings.open());

        const menu = this.systemPanels['MainMenu'];
        on(menu, 'menu_play', () => { this.showScreen('StageSelect'); this.hud.refreshStageInfo(); });
        on(menu, 'menu_upgrade', () => this.progression.openUpgrade());
        on(menu, 'menu_settings', () => this.settings.open());

        const stage = this.systemPanels['StageSelect'];
        on(stage, 'stage_easy', () => this.onDifficulty(1));
        on(stage, 'stage_normal', () => this.onDifficulty(2));
        on(stage, 'stage_hard', () => this.onDifficulty(3));
        on(stage, 'stage_prev', () => this.onStageStep(-1));
        on(stage, 'stage_next', () => this.onStageStep(1));
        on(stage, 'stage_start', () => { this.unitPosCache = {}; menuSystem.startRun(); this.menu.applyTestGold(); });
        on(stage, 'stage_back', () => menuSystem.open('menu'));

        const shop = this.systemPanels['ShopPanel'];
        for (let i = 0; i < 3; i++) {
            const idx = i;
            on(shop, 'shop_buy_' + i, () => this.shop.onBuy(idx));
        }
        on(shop, 'shop_reroll', () => this.shop.onReroll());
        on(shop, 'shop_back', () => this.shop.onBack());

        const core = this.systemPanels['CoreSelectPanel'];
        for (let i = 0; i < 3; i++) {
            const idx = i;
            on(core, 'core_pick_' + i, () => this.coreSelect.onPick(idx));
        }
        on(core, 'core_reroll', () => this.coreSelect.onReroll());
        on(core, 'core_back', () => this.coreSelect.onBack());

        const res = this.systemPanels['ResultPanel'];
        on(res, 'result_continue', () => this.showScreen(null));
        on(res, 'result_menu', () => menuSystem.open('menu'));

        const upg = this.systemPanels['UpgradePanel'];
        for (let i = 0; i < 6; i++) {
            const idx = i;
            on(upg, 'upgrade_buy_' + i, () => this.progression.onUpgradeBuy(idx));
        }
        on(upg, 'upgrade_prev', () => this.progression.onUpgradePage(-1));
        on(upg, 'upgrade_next', () => this.progression.onUpgradePage(1));
        on(upg, 'upgrade_back', () => this.showScreen(null));

        // 设置面板的交互由 settingsInput 全屏拦截器统一处理（见 buildSettingsView）

        const inter = this.systemPanels['IntermissionPanel'];
        for (let i = 0; i < 3; i++) {
            const idx = i;
            on(inter, 'inter_pick_' + i, () => this.progression.onPick(idx));
        }
        on(inter, 'inter_skip', () => this.progression.onSkip());

        // 物品面板：三栏切换 + 8 个条目点击 + 关闭；HUD 的精气数字也可打开
        const items = this.systemPanels['ItemPanel'];
        for (let i = 0; i < 3; i++) {
            const idx = i;
            on(items, 'item_tab_' + i, () => this.progression.onItemTab(idx));
        }
        for (let i = 0; i < 8; i++) {
            const idx = i;
            on(items, 'item_slot_' + i, () => this.progression.onItemRow(idx));
        }
        on(items, 'item_close', () => this.showScreen(null));

        // 模态背景吞掉点击，防止穿透到下层老虎机 / 摇杆按钮
        const panelKeys = Object.keys(this.systemPanels);
        for (let i = 0; i < panelKeys.length; i++) {
            const key = panelKeys[i];
            this.mustNode(this.systemPanels[key], key + 'Bg').on(
                Node.EventType.TOUCH_END, (e: any) => {
                    if (e) e.propagationStopped = true;
                });
        }
    }

    togglePanel(mode: PanelMode): void {
        if (!this.panelRoot) return;
        this.panelMode = (this.panelMode === mode) ? 'none' : mode;
        const show = this.panelMode !== 'none';
        this.panelRoot.active = show;
        if (!show) return;
        const isUnits = this.panelMode === 'units';
        const isQuest = this.panelMode === 'quest';
        const isMarks = this.panelMode === 'marks';
        for (let i = 0; i < this.panelRoot.children.length; i++) {
            const ch = this.panelRoot.children[i];
            const nm = ch.name;
            if (nm === 'panelBg') { ch.active = true; continue; }
            if (nm.indexOf('unit_') === 0) { ch.active = isUnits; continue; }
            if (nm.indexOf('quest_') === 0) { ch.active = isQuest; continue; }
            if (nm.indexOf('marks_') === 0) { ch.active = isMarks; continue; }
            ch.active = false;
        }
        if (isUnits) this.progressionHud.refreshProgression();
        if (isQuest) this.progressionHud.refreshQuests();
        if (isMarks) this.progressionHud.refreshMarks();
    }

    // ================= 系统 UI 逻辑（菜单 / 商店 / 核心 / 结算 / 升级 / 设置） =================

    /** 同一时刻只显示一个模态面板；传 null 回到可玩主画面 */
    showScreen(name: string | null): void {
        this.activePanel = name;
        fxSystem.releaseTooltip();   // 切面板时收起长按说明，避免卡片残留
        const keys = Object.keys(this.systemPanels);
        for (let i = 0; i < keys.length; i++) {
            this.systemPanels[keys[i]].active = (keys[i] === name);
        }
        if (name === 'StageSelect') {
            // 原版：选关叠加在仍在播放动画的主菜单背景上（0.65 黑遮罩压暗）
            this.systemPanels['MainMenu'].active = true;
            const p = this.systemPanels['StageSelect'].parent;
            if (p) this.systemPanels['StageSelect'].setSiblingIndex(p.children.length - 1);
            this.stageSelect.reset();
        }
        // 模态面板统一提到最上层：HUD 的区段图标 / 数字 / 教程条都画在 Content 靠后，
        // 不提层会被压在面板之上（核心三选一时会露出右上角图标和 X 按钮）。
        if (name) {
            const pnl = this.systemPanels[name];
            const p = pnl.parent;
            if (p) pnl.setSiblingIndex(p.children.length - 1);
        }
        this.hud.refreshSectionIcons();
    }

    // 顶栏数字刷新 / 关卡信息文案见 View/HudView.ts（refreshExtras / refreshStageInfo）

    private onDifficulty(d: number): void {
        menuSystem.selectStage(menuSystem.stage, d);
    }

    private onStageStep(delta: number): void {
        menuSystem.selectStage(menuSystem.stage + delta, menuSystem.difficulty);
    }

    onRunStart(p?: any): void {
        const mode: 'campaign' | 'endless' = (p && p.mode === 'endless') ? 'endless' : 'campaign';
        this.runMode = mode;
        gameManager.resetRun(menuSystem.stage, menuSystem.difficulty, mode);
        battleManager.resetArmy();
        this.gameOver.hide();
        this.pendingEnding = null;
        this.endingDelay = 0;
        this.pendingIntermission = null;
        this.progression.offers = [];
        this.coreSelect.resetRun();
        fxSystem.reset();         // 特效状态不跨 run 继承（含金币跳动基线 / baseHP）
        intermissionSystem.reset();
        stoneSystem.reset();
        effectSystem.clearRunEffects(); // 只清词条/印记，局外升级与核心保留
        conditionSystem.reset();       // 条件触发词条不跨 run 继承
        absorbSystem.reset();          // 吸收触发词条不跨 run 继承
        shopSystem.reset();            // 免费 reroll 标志不跨 run 继承
        gameManager.refreshModifiers();
        this.pendingBattle = null;
        this.battleIntroTimer = 0;
        this.armyFreeze = 0;
        this.simActive = false;
        this.battlefield.simFrames = [];
        this.battlefield.simTime = 0;
        this.battlefield.simFrameIdx = 0;
        this.battlefield.lastFxEventFrame = -1;
        this.battleLabel.string = '';
        this.showScreen(null);
        this.refreshEconomy();
        this.reel.refreshGrid();
        // 原版敌人只在开战时生成（battlefield.lua 11070 起 makeEnemy），准备阶段不显示敌军
        this.battlefield.hideEnemyPreview();
        this.playBgm('bgm_stage1');
        // 教程：仅 stage1 / difficulty1 且设置开启时启动
        if (gameManager.mode !== 'endless' &&
            tutorialSystem.beginForRun(gameManager.stage, gameManager.difficulty, menuSystem.tutorialEnabled)) {
            tutorialSystem.activatePending();
        }
    }

    // ---- 核心三选一 ----
    /** 倒计时归零后在空闲时弹出核心三选一（期间不打断教程 / 战斗回放） */
    private maybeOpenPendingCore(): void {
        if (!this.coreSelect.pending) return;
        if (this.activePanel || this.panelMode !== 'none' || this.simActive) return;
        if (gameManager.slot.spin.active || this.reel.winTimer > 0) return;
        if (gameManager.gameOver || gameManager.gameClear) { this.coreSelect.pending = false; return; }
        // 教程期间按剧本节奏弹核心（避免在 MORE_SPIN 等步骤提前打断）
        if (tutorialSystem.isRunning()) {
            const s = tutorialSystem.getStep();
            if (s !== TUTORIAL_STEP.CORE_SPIN && s !== TUTORIAL_STEP.CORE_SPINNING) return;
        }
        this.coreSelect.open();
    }

    // 三选一逐帧 / 卡片点击 / 重抽 / 返回见 View/CoreSelectView.ts

    // ---- 结算 ----
    private showResult(title: string, detail: string, reward: string): void {
        this.resultTitleLabel.string = title;
        this.resultDetailLabel.string = detail;
        this.resultRewardLabel.string = reward;
        this.showScreen('ResultPanel');
    }

    // ---- 升级树 / 波间三选一 / 物品面板见 View/ProgressionPanels.ts ----

    // ---- 设置 ----（视图 + 交互见 buildSettingsView 之后的实现）

    // ================= 资源加载 =================

    private makeWhiteFrame(): SpriteFrame {
        const tex = new Texture2D();
        tex.reset({ width: 2, height: 2, format: Texture2D.PixelFormat.RGBA8888 });
        const data = new Uint8Array(2 * 2 * 4);
        for (let i = 0; i < data.length; i++) data[i] = 255;
        tex.uploadData(data);
        const sf = new SpriteFrame();
        sf.texture = tex;
        return sf;
    }

    /**
     * 编辑器导入 PNG 默认 trimType:auto：会裁掉四边透明像素，spriteFrame.rect 只剩内容区。
     * 若 Sprite 用 SizeMode.CUSTOM（UITransform 写死设计尺寸），Cocos 会把「裁剪后的小区域」
     * 拉伸到整个节点尺寸 → 全屏背景被放大十倍、透明边丢失、布局全部错位。
     *
     * 这里用原始 Texture2D 重建一个「整图 rect / 零 offset」的干净 SpriteFrame，
     * 保证像素 1:1 对齐，且完全不依赖编辑器是否重新导入资源。
     */
    cleanFrame(f: SpriteFrame): SpriteFrame {
        const tex = f.texture;
        if (!tex) return f;
        const sf = new SpriteFrame();
        sf.texture = tex;                                        // reset: rect=全图, offset=0
        sf.rect = new Rect(0, 0, tex.width, tex.height);
        sf.originalSize = new Size(tex.width, tex.height);
        return sf;
    }

    private loadAssets(): void {
        // 1) 原版 32x32 符号图标
        const allSymbols: string[] = (SYMBOLS as string[]).concat(['Joker']);
        for (const s of allSymbols) {
            resources.load(`textures/icons/${ICON_FILES[s]}/spriteFrame`, SpriteFrame, (err, f) => {
                if (!err && f) {
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    this.frames[s] = this.cleanFrame(f);
                    this.reel.refreshGrid();
                    this.progressionHud.refreshProgressionIcons();
                }
            });
        }
        resources.load('textures/enemy/goblin/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f) {
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.frames['_goblin'] = this.cleanFrame(f);
            }
        });

        // 1b) 战场单位序列帧（unit_frame_manifest.json）：6 职业 x (4 idle + 1 attack) + goblin 5 帧。
        //     单帧 32x32，节点 64x64；全部过 cleanFrame 规避编辑器 trimType:auto 放大。
        this.battlefield.loadUnitFrames(SYMBOLS);

        // 2) 全屏背景层（节点名与 main.scene 一一对应）
        const bgNames = [
            'mainbackground', 'slotbackground', 'slotrope', 'monsterbody',
            'monsterheadshadow', 'monsterhead', 'slotleftbackground', 'slotshadow', 'wavecounter',
        ];
        for (const name of bgNames) {
            const sp = this.layerMap[name];
            if (!sp) continue;
            resources.load(`textures/bg/${name}/spriteFrame`, SpriteFrame, (err, f) => {
                if (!err && f && sp) {
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    sp.spriteFrame = this.cleanFrame(f);
                }
            });
        }
        resources.load('textures/bg/victory/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f) this.frames['_victory'] = this.cleanFrame(f);
        });
        resources.load('textures/bg/defeat/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f) this.frames['_defeat'] = this.cleanFrame(f);
        });

        // 3) 战场层：sky=0.png(cloud), sun=2.png(bf2), moon=2.5.png(bf25), ground=3(bf3), front=4(bf4)
        const bfMap: [string, string][] = [
            ['sky', 'cloud'], ['sun', 'bf2'], ['moon', 'bf25'], ['ground', 'bf3'], ['front', 'bf4'],
        ];
        for (const pair of bfMap) {
            const key = pair[0], file = pair[1];
            const sp = this.bfNodes[key];
            if (!sp) continue;
            resources.load(`textures/battlefield/${file}/spriteFrame`, SpriteFrame, (err, f) => {
                if (!err && f && sp) {
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    sp.spriteFrame = this.cleanFrame(f);
                }
            });
        }
        this.ambient.loadAssets();   // 云层 1.png 左半 quad(0,0,190,130)

        // 4) nudge 按钮（78x28：左半 idle / 右半按下态，各 39x28）与 spinstick（266x150，7 帧 38x150）
        this.reel.loadAssets();

        // 4b) 主菜单原版素材：背景 units/goblins 序列帧 + logo + 按钮贴图 + 角落图标
        this.menu.loadAssets();

        // 5) 原版像素字体（ark-pixel 10px，ASCII；所有 UI 文案已改英文）
        resources.load('fonts/ark-pixel-10px-monospaced-latin', Font, (err, font) => {
            if (!err && font) {
                this.pixelFont = font;
                if (this.content) this.applyFont(this.content, font);
                this.menu.refreshMainMenuAmount();
            }
        });

        // 6) 音效
        this.audio = this.node.addComponent(AudioSource);
        const audioPairs: [string, string][] = [
            ['lever', 'audio/lever'], ['stop', 'audio/reelstop'],
            ['win', 'audio/win'], ['big', 'audio/winbig'],
            ['winrare', 'audio/winrare'], ['winlegend', 'audio/winlegend'],
            ['winprism', 'audio/winprism'], ['battlestart', 'audio/battlestart'],
            ['victory', 'audio/victory'], ['defeat', 'audio/defeat'],
            ['absorb', 'audio/absorb'], ['classup', 'audio/classup'],
            ['hit', 'audio/hit'], ['click', 'audio/click'],
            ['hover', 'audio/hover'],
            ['stone', 'audio/stone'],
        ];
        for (const pair of audioPairs) {
            resources.load(pair[1], AudioClip, (err, clip) => {
                if (!err && clip) this.clips[pair[0]] = clip;
            });
        }
        // 背景音乐：独立循环 AudioSource（原版 soundtrack）
        this.bgm = this.node.addComponent(AudioSource);
        this.bgm.loop = true;
        this.bgm.volume = 0.55;
        const bgmPairs: [string, string][] = [
            ['bgm_stage1', 'audio/bgm_stage1'],
            ['bgm_battle', 'audio/bgm_battle'],
            ['bgm_boss', 'audio/bgm_boss'],
        ];
        for (const pair of bgmPairs) {
            resources.load(pair[1], AudioClip, (err, clip) => {
                if (!err && clip) this.clips[pair[0]] = clip;
            });
        }
    }

    /** 播放背景音乐（切歌时重置播放头；同一首不重复触发） */
    private playBgm(key: string): void {
        const clip = this.clips[key];
        if (!clip || !this.bgm) return;
        if (this.bgm.clip === clip && this.bgm.playing) return;
        this.bgm.stop();
        this.bgm.clip = clip;
        this.bgm.play();
    }

    /** 按当前语言给 Label 选字体：英文用原版像素字体，中日韩用系统字体（像素字体只有拉丁字形） */
    setUiFontLb(lb: Label): void {
        if (!lb) return;
        if (currentLang() === 'en' && this.pixelFont) {
            lb.useSystemFont = false;
            lb.font = this.pixelFont;
        } else {
            lb.font = null as any;
            lb.useSystemFont = true;
            lb.fontFamily = 'Arial';
        }
    }

    setUiFontRt(rt: RichText): void {
        if (!rt) return;
        if (currentLang() === 'en' && this.pixelFont) {
            rt.useSystemFont = false;
            rt.font = this.pixelFont as any;
        } else {
            rt.font = null as any;
            rt.useSystemFont = true;
            rt.fontFamily = 'Arial';
        }
    }

    private applyFont(node: Node, font: Font): void {
        const lb = node.getComponent(Label);
        // 原版像素字体只含拉丁字符；非英文语言 / 长描述标签一律回退系统字体
        if (lb) {
            if (currentLang() === 'en' && !this.needsSystemFont(node.name)) {
                lb.useSystemFont = false;
                lb.font = font;
            } else {
                lb.font = null as any;
                lb.useSystemFont = true;
                lb.fontFamily = 'Arial';
            }
        }
        // RichText（核心卡描述）同理
        const rt = node.getComponent(RichText);
        if (rt) {
            if (currentLang() === 'en') {
                rt.useSystemFont = false;
                rt.font = font as any;
            } else {
                rt.font = null as any;
                rt.useSystemFont = true;
                rt.fontFamily = 'Arial';
            }
        }
        for (let i = 0; i < node.children.length; i++) this.applyFont(node.children[i], font);
    }

    private needsSystemFont(name: string): boolean {
        return name.indexOf('shop_desc_') === 0 || name.indexOf('core_desc_') === 0;
    }

    /** 数据表文案来自韩文原版：名称统一取括号里的英文名，避免像素字体出现方块 */
    displayName(s: string): string {
        if (!s) return '';
        const m = /\(([A-Za-z0-9 .+%'/-]+)\)/.exec(s);
        return m ? m[1] : this.asciiOnly(s);
    }

    /** 描述里的 {hp.png} 是原版内联图标占位，Cocos 里无法渲染成图标，先去掉 */
    private displayDesc(s: string): string {
        if (!s) return '';
        return s.replace(/\{[^}]*\}/g, '').trim();
    }

    asciiOnly(s: string): string {
        // 系统字体（Arial）可渲染中日韩，只清理控制字符；原版「仅拉丁」限制已不适用。
        let out = '';
        for (let i = 0; i < s.length; i++) {
            const c = s.charCodeAt(i);
            out += (c >= 32 || c === 9 || c === 10 || c === 13) ? s.charAt(i) : ' ';
        }
        return out.replace(/[ \t]+/g, ' ').replace(/ *\n */g, '\n').trim();
    }

    // ================= 多语言 =================

    private walkLabels(root: Node, fn: (lb: Label, node: Node) => void): void {
        const lb = root.getComponent(Label);
        if (lb) fn(lb, root);
        const kids = root.children;
        for (let i = 0; i < kids.length; i++) this.walkLabels(kids[i], fn);
    }

    /** 启动时记录所有已有文案（英文原文），作为切换语言的翻译基线 */
    private captureSceneText(): void {
        this.walkLabels(this.node, (lb, node) => {
            const s = lb.string;
            if (s && !this.labelBaseline[node.uuid]) this.labelBaseline[node.uuid] = s;
        });
    }

    /** 按基线重译静态文案（动态文案随后由各 refresh 用 t() 覆写） */
    private translateSceneText(): void {
        this.walkLabels(this.node, (lb, node) => {
            const base = this.labelBaseline[node.uuid];
            if (!base) return;
            const tr = t(base);
            if (tr && lb.string !== tr) lb.string = tr;
        });
    }

    /** 语言切换 / 启动时：重译静态文案 + 刷新所有当前可见的动态视图 */
    applyLanguage(): void {
        // 先按语言切换 UI 字体（像素字体只有拉丁字形）
        if (this.content && this.pixelFont) this.applyFont(this.content, this.pixelFont);
        this.translateSceneText();
        this.refreshEconomy();
        if (this.armyLabel) this.armyLabel.string = tf('ui_army', this.armyCount, UNIT_SLOTS);
        this.hud.refreshStageInfo();
        this.progressionHud.refreshProgression();
        this.progressionHud.refreshQuests();
        this.progressionHud.refreshMarks();
        if (this.activePanel === 'ShopPanel') this.shop.refresh();
        if (this.activePanel === 'CoreSelectPanel') this.coreSelect.refresh();
        if (this.activePanel === 'UpgradePanel') this.progression.refreshUpgrade();
        if (this.activePanel === 'ItemPanel') this.progression.refreshItems();
        if (this.activePanel === 'IntermissionPanel') {
            this.progression.refreshHeader();
            this.progression.refresh();
        }
        this.settings.refreshLanguage();
        // 主菜单底部角落标签随语言刷新（命中框宽度跟着变）
        this.menu.refreshLanguage();
        this.stageSelect.refresh();
        this.progressionHud.lastTutorialText = '';
        this.fx.lastTooltipKey = '';
        this.progressionHud.refreshTutorialOverlay();
    }

    // ================= 事件与回调 =================

    private bindEvents(): void {
        eventBus.on('coinsChanged', () => this.refreshEconomy());
        eventBus.on('waveChanged', () => {
            this.refreshEconomy();
            // 新一波战备：重置 60s 倒计时（原版 waveTimer.t=0 / dur=getPrepTimerDuration()）
            this.battlefield.resetPrepTimer();
            // 开战演出期间保留上一波的对峙画面，等结算展示完再刷新下一波敌人
            if (this.battleIntroTimer > 0) return;
            // 新一波准备阶段：敌军尚未生成（原版开战才 makeEnemy）
            this.battlefield.hideEnemyPreview();
            this.onArmyChanged(battleManager.currentArmy);
        });
        eventBus.on('spinEnd', () => {
            this.reel.refreshGrid();
            this.playClip('stop');
            this.ensurePlayable();
        });
        eventBus.on('nudge', () => {
            this.reel.refreshGrid();
            fxSystem.shake(1.2, 0.12);
        });
        eventBus.on('win', (p: any) => {
            const g = battleManager.lastWinGrade;
            this.playClip(g === 'prism' ? 'winprism'
                : g === 'legendary' ? 'winlegend'
                    : g === 'rare' ? 'winrare' : 'win');
            // 原版 win 只召唤单位、不发金币（金币来自波次结算 settleWave），
            // 故 toast 不再显示 +N COINS，只报中奖连线数。
            const r = p && p.result;
            const lines = r && r.winningLines ? r.winningLines.length : 0;
            this.toast(lines > 1 ? tf('ui_win_lines', lines) : t('ui_win'), new Color(255, 220, 120, 255));
            this.reel.setWinHighlight(r);
            this.hud.refreshExtras();   // 单位数量 / 精气顶栏数字随中奖召唤即时更新
            // 中奖彩带 + 淡金闪光 + 轻震动（连线越多彩带越多）
            const c = this.ptPos(GRID_X + 1.5 * CELL, GRID_Y + 1.5 * CELL);
            fxSystem.win(lines, c.x, c.y);
        });
        // 原版经济/结局事件：HUD 补充 + 结局面板（延后到开战演出之后弹出）
        eventBus.on('baseHPChanged' as any, (v: any) => {
            this.hud.refreshExtras();
            this.toast(`${t('ui_base_hp')} ${v}`, new Color(235, 110, 110, 255));
        });
        eventBus.on('jungsuChanged' as any, () => this.hud.refreshExtras());
        eventBus.on('gameOver' as any, () => {
            this.pendingEnding = 'GAME OVER';
            this.endingDelay = BATTLE_INTRO_SEC + 0.15;
            this.toast('GAME OVER', new Color(235, 90, 90, 255));
            fxSystem.baseDamage();
        });
        eventBus.on('gameClear' as any, () => {
            this.pendingEnding = 'STAGE CLEAR!';
            this.endingDelay = BATTLE_INTRO_SEC + 0.15;
            this.toast('STAGE CLEAR!', new Color(255, 220, 120, 255));
            fxSystem.stageClear(0, 30);
        });
        // 系统模块事件 → 场景节点刷新（逻辑层不持有任何 cc 引用）
        eventBus.on('screenChanged' as any, (s: any) => {
            if (s === 'menu') this.showScreen('MainMenu');
        });
        eventBus.on('stageChanged' as any, () => this.hud.refreshStageInfo());
        eventBus.on('runStart' as any, (p: any) => this.onRunStart(p));
        // 任务完成：刷新任务栏 + 解锁任务石（原版任务→石头链路）
        eventBus.on('questChanged' as any, () => {
            stoneSystem.syncFromQuests(questManager.listCompleted());
            this.progressionHud.refreshQuests();
        });
        // 核心选择倒计时：每次 spin 开始扣 1，归零后弹三选一（原版 scrollIntroAnim）
        eventBus.on('spinStart', () => {
            // 新一旋立即收起 JACKPOT 横幅（原版 main.lua 2481-2485）
            this.jackpot.hide();
            this.coreSelect.tick();
        });
        // 核心 reroll 费用每波重置为 1
        eventBus.on('waveChanged' as any, () => this.coreSelect.resetRerollCost());
        eventBus.on('shopOpened' as any, () => this.shop.refresh());
        eventBus.on('shopOfferChanged' as any, () => this.shop.refresh());
        eventBus.on('itemPurchased' as any, () => this.shop.refresh());
        eventBus.on('coreOpened' as any, () => this.coreSelect.refresh());
        eventBus.on('coreOfferChanged' as any, () => this.coreSelect.refresh());
        eventBus.on('upgradePurchased' as any, () => this.progression.refreshUpgrade());
        eventBus.on('stonesChanged' as any, () => this.progression.refreshUpgrade());
        // 波间三选一：逻辑层只发事件；面板由 update() 延后到战斗回放结束后再弹
        eventBus.on('intermissionOpened' as any, (p: any) => {
            this.pendingIntermission = p;
            if (p && p.kind === 'growth') this.playClip('classup');
        });
        eventBus.on('stoneArmed' as any, () => this.playClip('stone'));
        eventBus.on('intermissionClosed' as any, () => this.showScreen(null));
        eventBus.on('stoneUnlocked' as any, (k: any) => {
            this.toast(tf('ui_stone_unlocked', String(k).toUpperCase()),
                new Color(235, 209, 115, 255));
        });
        eventBus.on('growthChanged' as any, () => this.progression.refresh());
        // 累积部队 → 战场友军实时刷新
        eventBus.on('armyChanged' as any, (p: any) => this.onArmyChanged(p));
        // 吸收 / 晋升改变单位属性 → 刷新已显示部队（结算冻结期不打断画面）
        eventBus.on('rosterChanged' as any, () => {
            if (this.armyFreeze > 0) return;
            this.onArmyChanged(battleManager.currentArmy);
        });
        eventBus.on('battleEnd' as any, (p: any) => {
            // 逻辑层同步跑完 60Hz 模拟并把逐帧快照放在 simulation 里；
            // 视图层在这里按真实战斗时长回放，而不是播固定 1.1s 的假攻击帧。
            const sim = p && p.simulation;
            this.pendingBattle = p;
            this.pendingArmy = null;
            let intro = BATTLE_INTRO_SEC;
            if (sim && Array.isArray(sim.frames) && sim.frames.length > 1) {
                this.battlefield.simFrames = sim.frames;
                this.simActive = true;
                this.battlefield.simTime = 0;
                this.battlefield.simFrameIdx = 0;
                this.battlefield.simLerpT = 0;
                this.battlefield.simEventCooldown = 0;
                this.battlefield.lastFxEventFrame = -1;
                this.battlefield.hpBarUntil = {};   // 单位 id 每场从 0 重排，必须清空防跨场串条
                this.battlefield.deathFade = {};
                this.battlefield.hitShakeUntil = {};
                // 原版战斗按真实时长播放（60Hz）；不做加速，否则观感明显偏快
                const dur = Math.max(0.1, Number(sim.durationSec) || 1);
                this.battlefield.simSpeed = 1;
                intro = Math.max(BATTLE_INTRO_SEC, dur) + 0.3;
            } else {
                this.simActive = false;
                this.battlefield.simFrames = [];
            }
            this.battleIntroTimer = intro;
            this.battlefield.attackTimer = intro;
            this.armyFreeze = intro + BATTLE_RESULT_SEC;
            if (p && p.result && p.result.win) {
                this.playClip('big');
                this.playClip('victory');
                fxSystem.flash(235, 209, 115, 0.14, 0.32);
            } else {
                this.playClip('defeat');
                fxSystem.shake(5, 0.36);
            }
            this.playBgm('bgm_stage1');
        });
        // 初始画面：只有我方部队（敌军在开战时才出现）
        this.battlefield.hideEnemyPreview();
        this.onArmyChanged(battleManager.currentArmy);
    }

    private onSpin(): void {
        // 原版：战斗进行中（battlefield.mode == 'battle' / 回放期间）老虎机不接受旋转输入
        if (this.simActive) return;
        this.playClip('lever');
        // 原版 main.lua 19194：即使 spin 被金币/状态拦截，按下动画也照常播一次
        this.reel.stickPlaying = true;
        this.reel.stickAnimT = 0;
        this.reel.stickFrame = 0;
        // 原版 win_seq 锁（main.lua 3161）：中奖演出 0.55s 内不接受新旋转，但按下动画照播
        if (this.reel.winTimer > 0) return;
        // 教程引导 spin：固定 3x3 布局，保证演示出的连线符号稳定
        const guide = tutorialSystem.getGuidedSpinKind();
        const opts: any = {};
        if (guide) {
            const cells = tutorialForceCells(guide);
            if (cells) opts.forceCells = cells;
        }
        if (!gameManager.spin(opts)) {
            // 原版 main.lua 2253-2257：金币不足拒绝 → spinGoldDenyFX（机身横抖 + 价格红脉冲）
            if (gameManager.spinDeniedForCoins) {
                this.hud.goldDenyT = 0.0001;
                gameManager.spinDeniedForCoins = false;
            } else if (gameManager.freeSpinsLeft <= 0) {
                // 原版 main.lua L2248：配额用尽同样拒绝付费 spin；原版随后自动开战收尾，
                // 此版本改为玩家点就绪图标 → 必须给出明确反馈，否则「有钱也抽不了」无从判断
                this.toast('NO SPINS LEFT - TAP THE READY ICON',
                    new Color(235, 180, 110, 255));
            } else {
                this.toast('NOT ENOUGH COINS', new Color(235, 110, 110, 255));
            }
        } else {
            tutorialSystem.onSpinStarted();
        }
    }

    // nudge 滑格回调见 View/ReelView.onNudge()

    /**
     * START BATTLE：原版链路 = 多次 spin 出连线召唤单位累积进部队，
     * 旋转次数用完后统一开战结算，再由 Bootstrap.onBattleEnd 落账并推进波次。
     * 这里不再直接 nextWave。
     */
    onStartBattle(): void {
        // 原版：战斗进行中不能重复开战（回放期间按钮无效）
        if (this.simActive) return;
        // 原版 main.lua 3161：win_seq 期间锁操作，中奖高亮未播完不能开战
        if (this.reel.winTimer > 0) return;
        const r = battleManager.startBattle();
        if (!r.ok) {
            this.ensurePlayable();
            this.toast(r.reason === 'no_army' ? 'NO ARMY - SPIN FIRST' : 'BATTLE FAILED',
                new Color(235, 180, 110, 255));
            return;
        }
        this.toast('BATTLE START', new Color(215, 180, 106, 255));
        this.playClip('battlestart');
        this.playBgm('bgm_battle');
        tutorialSystem.onBattleStarted();
    }

    /**
     * 波次收尾兜底。【用户需求改版】不再自动开战（原版 L4543-4562 的 spinsLeft 耗尽自动开战
     * 已随倒计时一并移除）：配额耗尽后停留在战备阶段，必须玩家点就绪图标开战。
     * 仅保留极端兜底：既买不起下一次旋转又没有部队时，补足一次旋转的金币。
     */
    private ensurePlayable(): void {
        if (gameManager.gameOver || gameManager.gameClear) return;
        if (gameManager.freeSpinsLeft <= 0) return;   // 等待玩家点击就绪图标
        if (battleManager.currentArmy.length > 0) return;
        const cost = gameManager.spinCost;
        if (gameManager.coins >= cost) return;
        gameManager.coins = cost;
        eventBus.emit('coinsChanged', gameManager.coins);
        this.toast('NO ARMY - FREE SPIN GRANTED', new Color(180, 220, 240, 255));
    }

    private onPromote(sym: SymbolKey): void {
        const res = progressionManager.tryPromote(sym);
        if (!res.ok) this.toast('CANNOT PROMOTE', new Color(235, 180, 110, 255));
        this.progressionHud.refreshProgression();
    }

    private onEvolve(sym: SymbolKey): void {
        const res = progressionManager.tryEvolve(sym);
        if (!res.ok) this.toast('NEED MAX PROMOTION', new Color(235, 180, 110, 255));
        this.progressionHud.refreshProgression();
    }

    private onClaim(): void {
        let totalCoins = 0;
        let totalSpins = 0;
        for (const n of questManager.listCompleted()) {
            const r = questManager.claim(n);
            if (r.ok && r.reward) {
                totalCoins += r.reward.coins || 0;
                totalSpins += r.reward.spins || 0;
            }
        }
        if (totalCoins > 0 || totalSpins > 0) {
            gameManager.coins += totalCoins;
            gameManager.freeSpinsLeft += totalSpins;
            eventBus.emit('coinsChanged', gameManager.coins);
            this.toast(tf('ui_claimed', totalCoins, totalSpins), new Color(130, 235, 140, 255));
        } else {
            this.toast('NO REWARDS READY', new Color(200, 200, 210, 255));
        }
        this.progressionHud.refreshQuests();
        this.refreshEconomy();
    }

    private onUnlockMark(): void {
        const locked = getAllMarks().filter((m) => !markManager.isUnlocked(m.id));
        if (locked.length === 0) {
            this.progressionHud.marksLabel.string = t('ui_all_marks');
            return;
        }
        const m = locked[Math.floor(Math.random() * locked.length)];
        markManager.unlock(m.id);
        this.progressionHud.refreshMarks();
        this.toast(tf('ui_unlocked', m.name), new Color(120, 220, 230, 255));
    }

    // ================= 界面刷新 =================

    // 中奖高亮 / 格子贴图刷新（setWinHighlight / updateWinHighlight / refreshGrid）见 View/ReelView.ts

    /** 当前难度的最后一波（原版 config.lua waveCounter.difficultyMaxWaves：10 / 20 / 30）；无尽模式无上限 */
    private maxWaveForDifficulty(): number {
        if (gameManager.mode === 'endless') return Infinity;
        const vw: any = GAME_CONFIG.economy.victoryWaves;
        const d = Math.max(1, Math.min(3, Math.floor(gameManager.difficulty) || 1));
        const w = Number(vw[d]);
        return w > 0 ? w : 10;
    }

    refreshEconomy(): void {
        // 金币数字交给 FxSystem 做缓动跳动（原版 goldDisplay 的 bump），变化量生成 +N 飘字
        const d = fxSystem.setCoins(gameManager.coins);
        this.hud.coinsLabel.string = fxSystem.coinText();
        if (d !== 0) {
            fxSystem.float((d > 0 ? '+' : '') + d,
                this.coinAnchor.x - 46, this.coinAnchor.y - 14,
                d > 0 ? FX_COLORS.coin : FX_COLORS.damage, 1.1);
        }
        this.hud.spinsLabel.string = gameManager.freeSpinsLeft > 0 ? `${gameManager.freeSpinsLeft}` : '-';
        const w = gameManager.wave;
        // 原版 render.lua 9968-9970：只显示 1..difficultyMaxWaves 的数字，超出范围留空。
        // 否则打到最后一波（10）时右侧会显示 11/12，让人误以为关卡还在往后推进。
        const maxWave = this.maxWaveForDifficulty();
        for (let i = 0; i < 5; i++) {
            const v = w + i - 2;
            this.hud.waveLabels[i].string = (v >= 1 && v <= maxWave) ? `${v}` : '';
        }
        this.hud.refreshExtras();
    }

    private refreshBattle(p: any): void {
        const r = p && p.result;
        if (!r) return;
        // 原版战场不打印诊断摘要（胜负由 result 立绘与结算窗承担）
        this.battleLabel.string = '';
        if (this.resultSprite) {
            // victory.png 60x12 / defeat.png 51x12：按原图尺寸显示，避免 CUSTOM 拉伸变形
            const rf = this.frames[r.win ? '_victory' : '_defeat'] || null;
            this.resultSprite.spriteFrame = rf;
            if (rf) {
                const ut = this.resultSprite.node.getComponent(UITransform);
                if (ut) ut.setContentSize(rf.originalSize.width, rf.originalSize.height);
            }
            this.resultSprite.node.active = !!rf;
            this.resultTimer = BATTLE_RESULT_SEC;
        }
        // 结算画面：只保留我方（原版 resolveWave 已把 enemies 清空）
        this.battlefield.showArmy((p.army as any[]) || []);
    }

    /** armyChanged 回调：结算冻结期只暂存，避免把结算画面立刻清空 */
    private onArmyChanged(army: any): void {
        const list: any[] = Array.isArray(army) ? army : [];
        if (this.armyFreeze > 0) {
            this.pendingArmy = list.slice();
            return;
        }
        this.battlefield.showArmy(list);
    }

    // ================= 动态单位槽位 / 序列帧 / 回放 / 拖拽摆位 =================
    // 单位槽位、敌人按 kind 帧、晋升阶帧、战备倒计时、拖拽吸收（原版 battlefield.lua L3517-4055）、
    // 血条与战斗回放全部见 View/BattlefieldView.ts（宿主只做编排：showArmy / updatePlayback 等）。

    // 左上角 ESC 按钮 / Esc 分级返回面板见 View/PauseOverlayView.ts

    // 火焰人按钮（原版 main.lua 19207 fireman）：点击切换吸收模式 / 序列帧动画见 View/FiremanButton.ts

    // 吸收模式开关与超员反馈（main.lua 15098-15128 slotOverBlink）见 View/AbsorbView.ts

    // ================= 角色 hover 属性面板（tooltip.lua 729-832 / 2135-2228）见 View/UnitTooltipView.ts =================

    /** 左对齐文本盒（Label 默认居中锚点，用「左缘 + 宽度/2」定位即可左对齐） */
    makeLabelBox(parent: Node, name: string, leftX: number, y: number,
        w: number, h: number, size: number): Label {
        const n = this.makeUINode(parent, name, w, h, leftX + w / 2, y);
        const lb = n.addComponent(Label);
        lb.string = '';
        lb.fontSize = size;
        lb.lineHeight = size + 1;
        lb.color = new Color(235, 228, 245, 255);
        lb.horizontalAlign = Label.HorizontalAlign.LEFT;
        lb.verticalAlign = Label.VerticalAlign.CENTER;
        lb.overflow = Label.Overflow.CLAMP;
        if (this.pixelFont) this.setUiFontLb(lb);
        return lb;
    }

    /** 执行吸收：飘字 + 音效 + 轻震；达到阈值弹职业选择 */
    performAbsorb(absorberIdx: number, victimIdx: number,
        plan?: { replaceSlot?: number; convert?: boolean; convertBonus?: number }): void {
        const absorber = rosterSystem.units[absorberIdx];
        const victim = rosterSystem.units[victimIdx];
        if (!absorber || !victim || absorberIdx === victimIdx) return;
        const r = rosterSystem.absorb(absorber, victim, plan);
        if (!r.ok) return;
        this.toast(tf('ui_absorb_lv', r.lvGain || 1), new Color(255, 220, 120, 255));
        const tgt = this.battlefield.allySlots[absorberIdx];
        if (tgt) {
            const tp = tgt.node.getPosition();
            fxSystem.float(tf('ui_absorb_lv', r.lvGain || 1),
                (this.bfOrigin ? this.bfOrigin.x : 0) + tp.x,
                (this.bfOrigin ? this.bfOrigin.y : 0) + tp.y + 26,
                FX_COLORS.gold, 1.1);
        }
        this.playClip('absorb');
        fxSystem.shake(2, 0.12);
        this.hud.refreshExtras();
        if (rosterSystem.hasPendingClassSelect()) {
            intermissionSystem.openClassSelect(() => gameManager.rng.next());
        }
    }

    // 吸收模式每帧（面板淡入 / 印记槽动效 / 火焰人动画 / 战场紫色描边）见 View/AbsorbView.ts

    /** 死亡淡出 / 逐帧战斗回放（playSimFrame / applyDeathFade）见 View/BattlefieldView.ts */

    // 单位阶级行 / 任务栏 / 印记栏 / 教程提示条刷新见 View/ProgressionHudView.ts

    toast(msg: string, color: Color): void {
        // 静态英文提示自动按当前语言翻译；已是本地化文本时 t() 原样返回
        this.toastLabel.string = t(msg);
        this.toastLabel.color = color;
    }

    playClip(key: string): void {
        const clip = this.clips[key];
        if (clip && this.audio) this.audio.playOneShot(clip, 0.9);
    }
}
