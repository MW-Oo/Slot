/**
 * 战场单位视图（复刻原版 battlefield.lua 的 roster 摆位 / 序列帧 / 战斗回放 / 头顶血条 /
 * 准备阶段拖拽摆位与吸收判定）。
 * 只负责单位槽位、逐帧回放与血条数据采集；场景节点、资源加载、结算编排等服务由宿主 Main 提供。
 */
import {
    Color, Graphics, Node, Sprite, SpriteFrame, Texture2D, UITransform, Vec3, ImageAsset, resources,
} from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { battleManager } from '../Game/Battle/BattleManager';
import { rosterSystem } from '../Game/Battle/RosterSystem';
import { gameManager } from '../Manager/GameManager';
import { BATTLE_W, BATTLE_H, spawnPosition } from '../Game/Battle/WaveFactory';
import { tutorialSystem } from '../Game/Systems/TutorialSystem';
import { fxSystem, FX_COLORS } from '../Game/Systems/FxSystem';
import { t, tf, imprintDisplayName } from '../Model/Language';

// src/ui/config.lua:1616 ui.battle.unitScale=2.0 / allySize32=64 → 32px 帧整数放大到 64x64
const UNIT_SIZE = 64;
export const UNIT_SLOTS = 10;                       // BattleManager.ARMY_CAP
const IDLE_FRAME_SEC = 0.15;                        // render/animation idle: 0.15s/帧 loop
const ATTACK_FRAME_SEC = 0.08;                      // attack: 0.08s/帧 non-loop
// 本项目每个职业只裁 1 张攻击帧，靠「攻击帧 / idle 帧」两拍交替模拟挥砍。
// 0.08s 一拍 → 12.5Hz 闪烁观感过快（用户反馈），改为 0.20s 一拍，接近原版一次挥砍的节奏。
const ATTACK_TOGGLE_SEC = 0.20;
/** 单次挥砍时攻击帧的显示时长（配合 sim atkCd 重置触发） */
const UNIT_SWING_SEC = 0.22;
export const BATTLE_INTRO_SEC = 1.1;                // 开战演出时长（攻击帧 + 前冲）之后才弹结算
// battlefield.lua 7241-7261 _posLerp { dur = 0.12 }：原版开战时单位从花名册站位
// lerp 到战斗阵型「to avoid teleport」——回放首 0.12s 同样从预览槽位平滑滑入 sim 阵型。
const SIM_POS_LERP_SEC = 0.12;

// 单位头顶血条（ui/render.lua 8082-8094 / 12769-12772 / 14752 _drawBar）
export const HPBAR_W = 20;                          // _BAR_W
export const HPBAR_H = 4;                           // _BAR_H
export const HPBAR_INSET = 1;                       // _FILL_INSET，前景四周内缩形成描边
const HPBAR_HEAD_OFF = 30;                          // 64px 单位头顶相对节点中心偏移（帧顶留白~2px）
const HPBAR_SHOW_HIT = 0.4;                         // battlefield.lua 2358：普通受击后显示 0.4s
const HPBAR_SHOW_CRIT = 1.0;                        // 重击显示更久（原版重击/技能 1.0~2.0s 档）

// 死亡淡出：原版死亡播 'death' 动画帧（max(0.18, frames*spd) + 0.10s grace，battlefield.lua
// 23446-23452/23464-23468）后才 alive=false；本项目没有 death 帧 → 原位淡出近似同时长。
const DEATH_FADE_SEC = 0.32;
// 受击抖动（battlefield.lua hitShake = { dur = 0.18, amp = 2 }）
const HIT_SHAKE_SEC = 0.18;
const HIT_SHAKE_AMP = 2;

// 准备阶段友军可摆放的地面带（Battlefield 局部坐标）。simToView 把 sim 地面带
// 映射到 y∈[-74,-22]、x∈[-158,158]；友军侧取左半 x∈[-176,-12]，略留余量避免边缘卡住。
const ALLY_X_MIN = -176, ALLY_X_MAX = -12, ALLY_Y_MIN = -74, ALLY_Y_MAX = -22;
// 拖拽命中半径：节点触控框 64x64 太大（阴影/血条区域也能抓），只认单位本体半径 24px
const DRAG_GRAB_R = 24;
// 吸收判定：压在一起即触发。原版判定是「不透明精灵像素实际相触」（battlefield.lua L3517
// areRosterSpritesTouching），64px 画布内不透明身体约 28~36px 宽 → 搭边时中心距可达 ~40px。
// 旧值 34 在「轻微搭边」的常见放法下不命中，表现为「拖到身上却不触发吸收」；放宽到 46。
const DRAG_ABSORB_FOOT_DIST = 46;

/** 单位 idle 帧的 alpha 位图（像素级命中，tooltip.lua hitTestImageAlpha 0.05 阈值；web 端读回） */
const unitAlphaBits: Record<string, { w: number; h: number; data: Uint8ClampedArray } | null> = {};

function loadUnitAlphaBits(sym: string): void {
    if (unitAlphaBits[sym] !== undefined) return;
    unitAlphaBits[sym] = null;
    if (typeof document === 'undefined') return;
    resources.load(`textures/units/${sym}_0`, ImageAsset, (err, img) => {
        if (err || !img) return;
        try {
            const w = img.width, h = img.height;
            const src: any = (img as any).data;
            const canvas = document.createElement('canvas');
            canvas.width = w; canvas.height = h;
            const ctx = canvas.getContext('2d');
            if (!ctx) return;
            ctx.drawImage(src, 0, 0);
            unitAlphaBits[sym] = { w, h, data: ctx.getImageData(0, 0, w, h).data };
        } catch (e) {
            unitAlphaBits[sym] = null;
        }
    });
}

/** 友军槽位（node 承载 Sprite；baseX/baseY 为节点本地基准位，fkey 为本帧使用的帧组键） */
interface AllySlot { node: Node; sp: Sprite; baseX: number; baseY: number; sym: string; fkey: string }
interface EnemySlot { node: Node; sp: Sprite; baseX: number; baseY: number; kind: string }
interface EnemyKindFrames {
    idle: (SpriteFrame | null)[];
    walk: (SpriteFrame | null)[];
    atk: SpriteFrame | null;
    loading: boolean;
}

export class BattlefieldView {
    /** 战场单位槽位（原版 unitScale=2 → 32x32 帧整数放大到 64x64，脚底锚定在地面带） */
    allySlots: AllySlot[] = [];
    enemySlots: EnemySlot[] = [];
    /** 敌人按 kind 的动画帧缓存（原版 assets.lua loadUnitSprite 按 kind 注册；惰性加载） */
    private enemyKindFrames: Record<string, EnemyKindFrames> = {};
    unitFrames: Record<string, SpriteFrame[]> = {};
    private unitAtkFrames: Record<string, SpriteFrame> = {};
    /** 晋升阶帧（rank2/rank3 子类立绘，{sym}{2|3} 键，如 W2/W3；转职后换装用） */
    unitTierFrames: Record<string, SpriteFrame[]> = {};
    private unitTierAtkFrames: Record<string, SpriteFrame> = {};
    private unitTierWalkFrames: Record<string, SpriteFrame[]> = {};
    private tierFramesRequested: Record<string, boolean> = {};
    /** 走路序列帧（原版 animations.walk：第 2 行 6 帧，0.10s/帧循环） */
    private unitWalkFrames: Record<string, SpriteFrame[]> = {};
    private goblinFrames: SpriteFrame[] = [];
    private goblinAtkFrame: SpriteFrame | null = null;
    private goblinWalkFrames: SpriteFrame[] = [];
    /** 逐单位上一帧 sim 位置：用于「真的在移动」时播 walk 帧（不依赖 anim 快照） */
    private unitPrevPos: Record<string, { x: number; y: number }> = {};
    private unitAnimT = 0;
    /** 当前 idle 帧序号（宿主结算/预览界面复用同一节拍） */
    unitFrameIdx = 0;
    private unitAtkT = 0;
    private unitAtkIdx = 0;
    /** 开战演出剩余时长（攻击帧节拍；battleEnd 时由宿主写入整场时长） */
    attackTimer = 0;

    // ---- 实时战斗逐帧回放：直接驱动 battleEnd.simulation.frames ----
    simFrames: any[] = [];
    simTime = 0;
    simSpeed = 1;
    simFrameIdx = 0;
    simEventCooldown = 0;
    lastFxEventFrame = -1;
    /** 开战回放首 SIM_POS_LERP_SEC 内从预览槽位 lerp 到 sim 阵型（原版 _posLerp，防瞬移） */
    simLerpT = 0;
    /** 当前模拟帧待绘制的单位血条（Content 坐标，playSimFrame 重建、宿主 renderFxGraphics 消费） */
    hpBars: { x: number; y: number; frac: number }[] = [];
    /** 当前模拟帧的空中投射物（远程箭矢 / Boss 弹道） */
    simProjectiles: any[] = [];
    /** 投射物上一帧的 sim 坐标（箭矢朝向用，id → 位置） */
    projTrail: Record<string, { x: number; y: number }> = {};
    /** 单位 id → 血条显示截止时刻（用 simTime 计时；battleEnd 时清空防跨场串 id） */
    hpBarUntil: Record<string, number> = {};
    /** 单位 id → 死亡淡出起始 simTime（死亡单位原位淡出 DEATH_FADE_SEC 后隐藏）；-1 = 已播完，保持隐藏 */
    deathFade: Record<string, number> = {};
    /** 单位 id → 受击抖动截止时刻（hitShake，命中后 0.18s 内位置小幅抖动） */
    hitShakeUntil: Record<string, number> = {};

    /** 单位脚下阴影层（放在单位之下，避免影子盖住角色） */
    unitShadowGfx: Graphics | null = null;
    /** 挥砍动画状态：剩余攻击帧时长 / 上一帧 atkCd（用于检测一次新的挥砍） */
    private unitSwingT: number[] = [];
    private unitPrevCd: number[] = [];
    private enemySwingT: number[] = [];
    private enemyPrevCd: number[] = [];
    /** 单位按 y 排序的缓存（避免每帧 setSiblingIndex） */
    private unitLayerSig = '';
    private shownEnemies = 0;

    // ---- 准备阶段拖拽吸收（原版 battlefield.lua L3517-4055） ----
    /** 当前拖拽中的槽位索引（宿主鼠标移动回调读取） */
    dragIndex = -1;
    private dragMoved = false;
    /** 按下点 → 单位中心的偏移（战场局部坐标）：保证抓住哪里就跟随哪里，不再「中心瞬移到光标」 */
    private dragOffX = 0;
    private dragOffY = 0;

    // ---- 战备就绪图标（main.lua waveTimer 949 / 951-954 / 17360-17411；render.lua readyIcon 7191-7395） ----
    private battleReadySprite: Sprite | null = null;
    private prepTimerT = 0;
    private prepTimerDur = 60;                 // getPrepTimerDuration：60 + 升级加成
    private prepTimerState: 'countdown' | 'fading' = 'countdown';
    private prepTimerFadeT = 0;
    private prepTimerAppearT = 0;              // 0.35s 淡入
    private prepTimerManual = false;
    private prepReadyCd = 0;
    private prepReadyOpenFrame: SpriteFrame | null = null;
    private prepReadyClosedFrame: SpriteFrame | null = null;

    constructor(private readonly main: Main) {}

    // ================= 场景绑定 / 资源 =================

    /** 战场单位槽位（场景 ally0..9 / enemy0..9）+ 拖拽吸收触摸事件 */
    bindSlots(bf: Node): void {
        for (let i = 0; i < UNIT_SLOTS; i++) {
            const an = this.main.mustNode(bf, 'ally' + i);
            const ap = an.getPosition();
            this.allySlots.push({
                node: an, sp: this.main.mustSprite(an), baseX: ap.x, baseY: ap.y, sym: 'W', fkey: '',
            });
            // 准备阶段拖拽吸收：把相邻单位拖到目标身上（原版 L3517-4055）
            const idx = i;
            an.on(Node.EventType.TOUCH_START, (e: any) => this.onAllyDragStart(idx, e));
            an.on(Node.EventType.TOUCH_MOVE, (e: any) => this.onAllyDragMove(idx, e));
            an.on(Node.EventType.TOUCH_END, (e: any) => this.onAllyDragEnd(idx, e));
            an.on(Node.EventType.TOUCH_CANCEL, () => this.onAllyDragCancel(idx));
            const en = this.main.mustNode(bf, 'enemy' + i);
            const ep = en.getPosition();
            // 敌人朝向：原版 enemy facing = -1（面向左侧友军），敌兵美术原生朝右，
            // 故水平镜像（scaleX = -1）使其面向左，对齐 battlefield.lua 10706-10711 的镜像逻辑。
            // 友军美术同样朝右、且位于左侧，正向朝右面向敌人，无需翻转。
            en.setScale(-1, 1, 1);
            this.enemySlots.push({
                node: en, sp: this.main.mustSprite(en), baseX: ep.x, baseY: ep.y, kind: '',
            });
        }
    }

    /** 战斗准备骷髅（战场右下：padX 8*0.8=6, padY 30*0.8=24；28x23 ×2）+ 睁眼/闭眼两态帧 */
    buildReadyIcon(root: Node): void {
        const readyX = 536 + 14 - LUA_W / 2;
        const readyY = LUA_H / 2 - (222 + 11);
        const ready = this.main.makeUISprite(root, 'battleReady', 28, 23, readyX, readyY);
        ready.node.setScale(2, 2, 1);
        // 战斗就绪图标第二态（倒计时走完 / fading 时睁眼，battleclock01）
        resources.load('textures/orig/icons/battlereadyicon/battleclock01/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.prepReadyOpenFrame = this.main.cleanFrame(f);
        });
        resources.load('textures/orig/icons/battlereadyicon/battleclock02/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.prepReadyClosedFrame = this.main.cleanFrame(f);
            // 【用户需求改版】无倒计时：默认睁眼（可点击）态，点击后 fading 期间才切闭眼帧
            if (!this.prepTimerManual) ready.spriteFrame = this.prepReadyOpenFrame || this.prepReadyClosedFrame;
        });
        ready.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.playClip('click');
            // 原版 19292-19306：手动点就绪图标 → 进入 fading（0.6s）后再开战，不是立即开战
            this.requestManualBattleStart();
        });
        this.battleReadySprite = ready;
    }

    /** 单位脚下阴影层：和角色同一个父节点（Battlefield），插在 ally0 之前 → 角色之下 */
    buildUnitShadowLayer(root: Node): void {
        const bf = this.main.battlefieldNode;
        if (!bf) return;
        const n = this.main.makeUINode(bf, 'unitShadowGfx', 1, 1, 0, 0);
        this.unitShadowGfx = n.addComponent(Graphics);
        const a0 = bf.getChildByName('ally0');
        if (a0) n.setSiblingIndex(a0.getSiblingIndex());
    }

    /**
     * 战场单位序列帧（unit_frame_manifest.json）：6 职业 x (4 idle + 1 attack) + goblin 5 帧。
     * 单帧 32x32，节点 64x64；全部过 cleanFrame 规避编辑器 trimType:auto 放大。
     */
    loadUnitFrames(symbols: string[]): void {
        for (const sym of symbols) {
            const idle: SpriteFrame[] = [];
            this.unitFrames[sym] = idle;
            for (let k = 0; k < 4; k++) {
                const idx = k;
                resources.load(`textures/units/${sym}_${idx}/spriteFrame`, SpriteFrame, (err, f) => {
                    if (err || !f) return;
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    idle[idx] = this.main.cleanFrame(f);
                    this.refreshUnitFrames();
                });
            }
            // idle 帧 alpha 位图：拖拽/悬浮命中做像素级 alpha 检测（原版 hitTestImageAlpha 阈值 0.05）
            loadUnitAlphaBits(sym);
            resources.load(`textures/units/${sym}_atk/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.unitAtkFrames[sym] = this.main.cleanFrame(f);
            });
            const walk: SpriteFrame[] = [];
            this.unitWalkFrames[sym] = walk;
            for (let k = 0; k < 6; k++) {
                const idx = k;
                resources.load(`textures/units/${sym}_walk_${idx}/spriteFrame`, SpriteFrame, (err, f) => {
                    if (err || !f) return;
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    walk[idx] = this.main.cleanFrame(f);
                });
            }
        }
        for (let k = 0; k < 6; k++) {
            const idx = k;
            resources.load(`textures/enemy/goblin_walk_${idx}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.goblinWalkFrames[idx] = this.main.cleanFrame(f);
            });
        }
        for (let k = 0; k < 4; k++) {
            const idx = k;
            resources.load(`textures/enemy/goblin_${idx}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.goblinFrames[idx] = this.main.cleanFrame(f);
                this.refreshUnitFrames();
            });
        }
        resources.load('textures/enemy/goblin_atk/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.goblinAtkFrame = this.main.cleanFrame(f);
        });
    }

    // ================= 晋升阶帧（原版 class select 后切 subclass 立绘） =================
    // 原版 battlefield 渲染优先 assets.units[ref.subclassKey]（MiniSwordMan02/03 等）。
    // 本项目把 rank2/rank3 的各职业变体表裁成 {sym}{tier} 帧组：rank2 → W2/A3…，rank1 → 基础帧。

    /** 异步加载晋升阶帧组（idle 4 帧 + walk 6 帧 + attack 1 帧），完成后刷新可见槽位 */
    ensureTierFrames(key: string): void {
        if (this.tierFramesRequested[key]) return;
        this.tierFramesRequested[key] = true;
        loadUnitAlphaBits(key);   // 晋升阶帧的像素 alpha 位图（拖拽/tooltip 命中用）
        const idle: SpriteFrame[] = [];
        this.unitTierFrames[key] = idle;
        for (let k = 0; k < 4; k++) {
            resources.load(`textures/units/${key}_${k}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                idle[k] = this.main.cleanFrame(f);
                this.refreshUnitFrames();
                // 转职面板开着时帧才到达：重刷让立绘立即补上（异步竞态兜底）
                if (this.main.activePanel === 'IntermissionPanel') this.main.progression.refresh();
            });
        }
        const walk: SpriteFrame[] = [];
        this.unitTierWalkFrames[key] = walk;
        for (let k = 0; k < 6; k++) {
            resources.load(`textures/units/${key}_walk_${k}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                walk[k] = this.main.cleanFrame(f);
            });
        }
        resources.load(`textures/units/${key}_atk/spriteFrame`, SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.unitTierAtkFrames[key] = this.main.cleanFrame(f);
        });
    }

    /** 帧组解析：晋升阶帧优先，未加载完成回退基础职业帧 */
    private idleFramesFor(fkey: string): SpriteFrame[] {
        const t = this.unitTierFrames[fkey];
        if (t && t.length > 0 && t[0]) return t;
        return this.unitFrames[fkey] || this.unitFrames[fkey.charAt(0)] || [];
    }

    private walkFramesFor(fkey: string): SpriteFrame[] {
        const t = this.unitTierWalkFrames[fkey];
        if (t && t.length > 0 && t[0]) return t;
        return this.unitWalkFrames[fkey] || this.unitWalkFrames[fkey.charAt(0)] || [];
    }

    private atkFrameFor(fkey: string): SpriteFrame | null {
        return this.unitTierAtkFrames[fkey] || this.unitAtkFrames[fkey]
            || this.unitAtkFrames[fkey.charAt(0)] || null;
    }

    /** 单位的帧键：rank>=3 → {sym}3，rank==2 → {sym}2，rank1 → {sym} */
    private tierFrameKeyOf(rank: any, sym: string): string {
        const r = Math.max(1, Math.floor(Number(rank) || 1));
        if (r >= 3) return sym + '3';
        if (r === 2) return sym + '2';
        return String(sym);
    }

    // ================= 动态单位槽位 / 敌人按 kind 帧 =================
    // 原版 rosterUnits 没有硬性上限（bf:spawn L5148-5286 不查 ui.maxUnit），战场预览
    // 会把每个 roster 单位都渲染出来（battlefield.lua 9501-9669）。场景里 ally0..9 /
    // enemy0..9 只有 10 个槽位，roster 超过 10 时按 ally0 的结构动态补建（64x64 CUSTOM）。

    /** 准备阶段隐藏所有敌军槽位（原版敌人在开战才生成） */
    hideEnemyPreview(): void {
        this.shownEnemies = 0;
        for (let i = 0; i < this.enemySlots.length; i++) {
            this.enemySlots[i].node.active = false;
        }
    }

    private ensureAllySlots(count: number): void {
        const bf = this.main.battlefieldNode;
        if (!bf) return;
        const proto = this.allySlots[0];
        for (let i = this.allySlots.length; i < count; i++) {
            const n = new Node('ally' + i);
            n.setParent(bf);
            if (proto) n.layer = proto.node.layer;
            n.active = false;
            const ut = n.addComponent(UITransform);
            ut.setContentSize(UNIT_SIZE, UNIT_SIZE);
            const sp = n.addComponent(Sprite);
            sp.sizeMode = Sprite.SizeMode.CUSTOM;
            const idx = i;
            n.on(Node.EventType.TOUCH_START, (e: any) => this.onAllyDragStart(idx, e));
            n.on(Node.EventType.TOUCH_MOVE, (e: any) => this.onAllyDragMove(idx, e));
            n.on(Node.EventType.TOUCH_END, (e: any) => this.onAllyDragEnd(idx, e));
            n.on(Node.EventType.TOUCH_CANCEL, () => this.onAllyDragCancel(idx));
            this.allySlots.push({ node: n, sp, baseX: 0, baseY: 0, sym: 'W', fkey: 'W' });
        }
    }

    private ensureEnemySlots(count: number): void {
        const bf = this.main.battlefieldNode;
        if (!bf) return;
        const proto = this.enemySlots[0];
        for (let i = this.enemySlots.length; i < count; i++) {
            const n = new Node('enemy' + i);
            n.setParent(bf);
            if (proto) n.layer = proto.node.layer;
            n.active = false;
            n.setScale(-1, 1, 1);   // 敌军面向左（对齐 ally0/enemy0 建槽时的镜像）
            const ut = n.addComponent(UITransform);
            ut.setContentSize(UNIT_SIZE, UNIT_SIZE);
            const sp = n.addComponent(Sprite);
            sp.sizeMode = Sprite.SizeMode.CUSTOM;
            this.enemySlots.push({ node: n, sp, baseX: 0, baseY: 0, kind: '' });
        }
    }

    /** kind → textures/enemy 帧前缀（assets.lua loadUnitSprite 的 kind→sheet 映射） */
    private enemyFramePrefix(kind: string): string {
        const k = String(kind || '');
        if (k === 'Goblin') return 'goblin';
        if (k === 'GoblinThief') return 'goblinthief';
        if (k === 'Orc') return 'orc';
        if (k === 'Orc Axe Raider') return 'orcaxe';
        if (k === 'Charge Orc') return 'chargeorc';
        if (k === 'Grimwolf Orc') return 'grimwolf';
        if (k === 'Howl Orc') return 'howlorc';
        if (k === 'Orc Arch Shaman') return 'orcarchshaman';
        if (k === 'Beholder') return 'beholder';
        if (k === 'Wolf' || k === '늑대') return 'wolf';   // Grimwolf Orc 召唤的狼（assets.lua 'Wolf'）
        return 'goblin';
    }

    /** 友方召唤物 kind → 帧前缀（assets.lua Boar/Bear/BlackPanther 召唤表） */
    private summonFramePrefix(kind: string): string {
        const k = String(kind || '');
        if (k.indexOf('Boar') >= 0 || k.indexOf('멧돼지') >= 0) return 'boar';
        if (k.indexOf('Bear') >= 0 || k.indexOf('곰') >= 0) return 'bear';
        if (k.indexOf('Panther') >= 0 || k.indexOf('표범') >= 0) return 'panther';
        return '';
    }

    private ensureEnemyKindFrames(kind: string): void {
        const key = this.enemyFramePrefix(kind);
        let e = this.enemyKindFrames[key];
        if (e) return;
        e = { idle: [], walk: [], atk: null, loading: true };
        this.enemyKindFrames[key] = e;
        for (let k2 = 0; k2 < 4; k2++) {
            resources.load(`textures/enemy/${key}_${k2}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f || !e) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                e.idle[k2] = this.main.cleanFrame(f);
            });
        }
        for (let k2 = 0; k2 < 6; k2++) {
            resources.load(`textures/enemy/${key}_walk_${k2}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f || !e) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                e.walk[k2] = this.main.cleanFrame(f);
            });
        }
        resources.load(`textures/enemy/${key}_atk/spriteFrame`, SpriteFrame, (err, f) => {
            if (err || !f || !e) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            e.atk = this.main.cleanFrame(f);
        });
    }

    /** kind 是否 boss（UnitData ENEMY_UNITS isBoss；boss 血条用） */
    private isBossKind(kind: string): boolean {
        const k = String(kind || '');
        return k === 'Grimwolf Orc' || k === 'Howl Orc' || k === 'Orc Arch Shaman' || k === 'Beholder';
    }

    // ================= 逐帧 =================

    /** 战场单位序列帧：idle 0.15s/帧 4 帧循环；攻击帧交替独立 0.08s 计时。
     *  （回放期间 attackTimer 覆盖整场战斗，若用它驱动 idle 会让所有待机动作一起变成 0.08s → 观感过快） */
    updateSpriteTimers(dt: number): void {
        this.unitAnimT += dt;
        if (this.unitAnimT >= IDLE_FRAME_SEC) {
            this.unitAnimT = 0;
            this.unitFrameIdx = (this.unitFrameIdx + 1) % 4;
        }
        this.unitAtkT += dt;
        if (this.unitAtkT >= ATTACK_TOGGLE_SEC) {
            this.unitAtkT = 0;
            this.unitAtkIdx = (this.unitAtkIdx + 1) % 2;
        }
        if (this.attackTimer > 0) this.attackTimer -= dt;
        // 战斗准备骷髅：仅准备/旋转阶段显示（原版 battlefield.mode ~= 'battle'，商店/石头模式也隐藏）
        if (this.battleReadySprite) {
            this.battleReadySprite.node.active =
                !this.main.simActive && this.main.battleIntroTimer <= 0 && this.main.activePanel !== 'ShopPanel';
        }
    }

    /** 有真实模拟帧时逐帧回放位置 / 动画 / 存活，否则回退到旧的固定节拍演出 */
    updatePlayback(dt: number): void {
        if (this.main.simActive) {
            this.simTime += dt;
            this.simLerpT += dt;
            this.playSimFrame(dt);
        } else {
            this.updateUnitAnim(this.attackTimer > 0);
            this.hpBars.length = 0;   // 回放已结束：立即停画血条，避免残留最后一帧的血条
            this.simProjectiles.length = 0;
            // 回放结束兜底：终结所有淡出/抖动状态（正常路径下淡出已在停留期内播完）
            this.deathFade = {};
            this.hitShakeUntil = {};
            this.unitPrevPos = {};
            // 回放结束兜底：战死淡出中的敌军节点可能停在半透明状态 → 下一关准备阶段
            // 会看到「尸体 + 影子」残留（用户反馈），这里强制收起并清掉它们的影子。
            for (const es of this.enemySlots) {
                if (es.node.active) es.node.active = false;
                if (es.sp.color.a !== 255) es.sp.color = new Color(255, 255, 255, 255);
            }
            this.main.fx.collectShadows();
        }
    }

    /** 按 y 排绘制层级：y 大（靠上/远）先画、索引小；y 小（靠下/近）后画、索引大 → 下方单位盖住上方 */
    sortUnitLayers(): void {
        const bf = this.main.battlefieldNode;
        if (!bf) return;
        const nodes: Node[] = [];
        for (let i = 0; i < this.allySlots.length; i++) {
            if (this.allySlots[i].node.active) nodes.push(this.allySlots[i].node);
        }
        for (let i = 0; i < this.enemySlots.length; i++) {
            if (this.enemySlots[i].node.active) nodes.push(this.enemySlots[i].node);
        }
        if (nodes.length < 2) return;
        nodes.sort((a, b) => b.getPosition().y - a.getPosition().y);
        let sig = '';
        for (let i = 0; i < nodes.length; i++) sig += nodes[i].name + ',';
        // 拖拽中的单位永远置顶：把 dragIndex 也纳入签名，切换拖拽对象时强制重排
        sig += '#' + this.dragIndex;
        if (sig === this.unitLayerSig) return;
        this.unitLayerSig = sig;
        let minIdx = Number.MAX_SAFE_INTEGER;
        for (let i = 0; i < nodes.length; i++) {
            minIdx = Math.min(minIdx, nodes[i].getSiblingIndex());
        }
        // 从最小索引起按排序结果依次落位，避免把单位挤到其它图层（标签/结果图）之上
        for (let i = 0; i < nodes.length; i++) {
            const want = minIdx + i;
            if (nodes[i].getSiblingIndex() !== want) nodes[i].setSiblingIndex(want);
        }
        // 正在拖拽的单位放在单位块最上层（不被其它单位遮挡）
        if (this.dragIndex >= 0) {
            const dn = this.allySlots[this.dragIndex];
            if (dn && dn.node.active) {
                const want = minIdx + nodes.length - 1;
                if (dn.node.getSiblingIndex() !== want) dn.node.setSiblingIndex(want);
            }
        }
    }

    /** 把部队映射到友军槽位；帧资源异步加载完时由 refreshUnitFrames 补齐贴图。
     *  摆位用 WaveFactory.spawnPosition（与 sim 出生阵型同一函数）：准备阶段的显示位
     *  就是开战后的战斗位，消除「开局我方角色位移」。army.length 可能 > 槽位数，
     *  total 必须传真实长度，否则 x 分布与 sim 错位。 */
    showArmy(army: any[]): void {
        this.ensureAllySlots(army.length);
        this.main.armyCount = Math.min(army.length, UNIT_SLOTS);
        const used: { x: number; y: number }[] = [];
        for (let i = 0; i < this.allySlots.length; i++) {
            const s = this.allySlots[i];
            const u = army[i];
            s.node.active = !!u;
            if (!u) continue;
            const sym: string = (u.symbol || 'W') as string;
            s.sym = sym;
            // 转职后换装：rank>=2 用晋升阶帧组（原版渲染优先 assets.units[subclassKey]）
            const fk = this.tierFrameKeyOf(u.rank, sym);
            s.fkey = fk;
            if (fk !== sym) this.ensureTierFrames(fk);
            const arr = this.idleFramesFor(fk);
            s.sp.spriteFrame = (arr && arr[this.unitFrameIdx % 4]) || this.main.frames[sym] || null;
            // 站位稳定：已有 formationX 或本局已分配过位置的单位绝不重排，
            // 新单位占用第一个空闲默认格（原版获得新角色不会挤动老角色）。
            const uid = String(u.id ?? u.uid ?? (sym + '#' + i));
            let pos: { x: number; y: number } | null = null;
            if (typeof u.formationX === 'number' && isFinite(u.formationX)) {
                pos = { x: u.formationX, y: Number(u.formationY) || 0 };
            } else if (this.main.unitPosCache[uid]) {
                pos = this.main.unitPosCache[uid];
            } else {
                for (let k = 0; k < UNIT_SLOTS; k++) {
                    const c = spawnPosition(k, UNIT_SLOTS, 'ally');
                    if (!used.some(p => Math.abs(p.x - c.x) < 8 && Math.abs(p.y - c.y) < 8)) { pos = c; break; }
                }
                if (!pos) pos = spawnPosition(i, army.length, 'ally');
                u.formationX = pos.x;
                u.formationY = pos.y;
            }
            used.push(pos);
            this.main.unitPosCache[uid] = pos;
            const v = this.simToView(pos.x, pos.y);
            s.baseX = v.cx;
            s.baseY = v.cy;
            s.node.setPosition(v.cx, v.cy, 0);
        }
        if (this.main.armyLabel) this.main.armyLabel.string = tf('ui_army', this.main.armyCount, UNIT_SLOTS);
    }

    /** 帧资源异步加载完成后补齐已激活槽位的贴图 */
    private refreshUnitFrames(): void {
        if (this.attackTimer > 0) return;
        for (let i = 0; i < this.allySlots.length; i++) {
            const s = this.allySlots[i];
            if (!s.node.active) continue;
            const arr = this.idleFramesFor(s.fkey);
            if (arr && arr[this.unitFrameIdx % 4]) s.sp.spriteFrame = arr[this.unitFrameIdx % 4];
        }
        for (let i = 0; i < this.enemySlots.length; i++) {
            const s = this.enemySlots[i];
            if (!s.node.active) continue;
            const ef = s.kind ? this.enemyKindFrames[s.kind] : null;
            const arr = (ef && ef.idle[0]) ? ef.idle : this.goblinFrames;
            const f = arr[this.unitFrameIdx % 4];
            if (f) s.sp.spriteFrame = f;
        }
    }

    /** 每帧推进单位序列帧：idle 0.15s/帧 4 帧循环；开战时切 attack 帧并前冲 */
    private updateUnitAnim(attacking: boolean): void {
        const t = Math.max(0, Math.min(1, (BATTLE_INTRO_SEC - this.attackTimer) / BATTLE_INTRO_SEC));
        const lunge = attacking ? 24 * Math.sin(t * Math.PI) : 0;
        const swing = (this.unitAtkIdx % 2) === 0;
        for (let i = 0; i < this.allySlots.length; i++) {
            const s = this.allySlots[i];
            if (!s.node.active) continue;
            if (attacking) {
                const arr = this.idleFramesFor(s.fkey);
                const f = swing ? (this.atkFrameFor(s.fkey) || (arr && arr[0])) : (arr && arr[0]);
                if (f) s.sp.spriteFrame = f;
            } else {
                const arr = this.idleFramesFor(s.fkey);
                const f = arr && arr[(this.unitFrameIdx + i) % 4];
                if (f) s.sp.spriteFrame = f;
            }
            s.node.setPosition(s.baseX + lunge, s.baseY, 0);
        }
        for (let i = 0; i < this.enemySlots.length; i++) {
            const s = this.enemySlots[i];
            if (!s.node.active) continue;
            if (attacking && swing && this.goblinAtkFrame) {
                s.sp.spriteFrame = this.goblinAtkFrame;
            } else {
                const f = this.goblinFrames[(this.unitFrameIdx + i) % 4];
                if (f) s.sp.spriteFrame = f;
            }
            s.node.setPosition(s.baseX - lunge, s.baseY, 0);
        }
    }

    // ================= 战备就绪 / 坐标映射 =================

    /** 战备阶段条件：无模态面板 / 非战斗回放 / 非结局面板（对应原版 modalActive 与 phase==='prep'） */
    prepTimerCanRun(): boolean {
        return !this.main.simActive && this.main.battleIntroTimer <= 0 && this.main.armyFreeze <= 0
            && !this.main.activePanel && this.main.panelMode === 'none'
            && !(this.main.absorb.confirmRoot && this.main.absorb.confirmRoot.active)
            && !gameManager.gameOver && !gameManager.gameClear;
    }

    resetPrepTimer(): void {
        this.prepTimerT = 0;
        this.prepTimerDur = 60;
        this.prepTimerState = 'countdown';
        this.prepTimerFadeT = 0;
        this.prepTimerAppearT = 0;
        this.prepTimerManual = false;
    }

    /** 每帧推进战备状态。【用户需求改版】移除 60s 倒计时自动开战：
     *  不再自动开战，必须玩家点击就绪图标（fading 0.6s 后开战）。 */
    updatePrepTimer(dt: number): void {
        if (this.prepReadyCd > 0) this.prepReadyCd = Math.max(0, this.prepReadyCd - dt);
        if (!this.prepTimerCanRun()) return;
        this.prepTimerAppearT = Math.min(0.35, this.prepTimerAppearT + dt);
        if (this.prepTimerState === 'fading') {
            this.prepTimerFadeT += dt;
            if (this.prepTimerFadeT >= 0.6) {
                this.prepTimerFadeT = 0;
                this.prepTimerState = 'countdown';
                this.prepTimerT = 0;
                this.prepTimerManual = false;
                if (battleManager.currentArmy.length > 0) {
                    this.main.onStartBattle();
                }
            }
        }
    }

    /** 就绪图标两态：fading 期间闭眼，其余时间睁眼（贴图未加载时保持原图） */
    syncReadyIcon(): void {
        if (!this.battleReadySprite) return;
        const open = this.prepTimerState === 'fading';
        const f = open ? this.prepReadyClosedFrame : this.prepReadyOpenFrame;
        if (f && this.battleReadySprite.spriteFrame !== f) this.battleReadySprite.spriteFrame = f;
    }

    /** 就绪图标点击（原版 19292-19306）：进入 fading，0.6s 后开战；fading 中/冷却中忽略 */
    private requestManualBattleStart(): void {
        if (this.main.simActive || this.main.battleIntroTimer > 0) return;
        if (this.prepTimerState === 'fading' || this.prepReadyCd > 0) return;
        if (battleManager.currentArmy.length <= 0) {
            this.main.toast('NO ARMY - SPIN FIRST', new Color(235, 180, 110, 255));
            return;
        }
        this.prepTimerState = 'fading';
        this.prepTimerFadeT = 0;
        this.prepTimerManual = true;
        this.prepReadyCd = 0.6;
    }

    /** sim 坐标（战场 380x260、左上原点 y 向下）→ Battlefield 局部坐标（中心原点 y 向上）。
     *  预览摆位与逐帧回放必须共用同一映射，否则开局会看到单位从预览位滑到战斗位。 */
    simToView(x: number, y: number): { cx: number; cy: number } {
        const groundTop = BATTLE_H * 0.45;
        const groundH = BATTLE_H * 0.52;
        return {
            cx: ((x / BATTLE_W) - 0.5) * 316,
            cy: -74 + ((y - groundTop) / groundH) * 52,
        };
    }

    /** simToView 的逆变换：准备阶段把节点局部坐标写回战斗世界坐标（站位持久化用） */
    private viewToSim(cx: number, cy: number): { x: number; y: number } {
        const groundTop = BATTLE_H * 0.45;
        const groundH = BATTLE_H * 0.52;
        return {
            x: ((cx / 316) + 0.5) * BATTLE_W,
            y: groundTop + ((cy + 74) / 52) * groundH,
        };
    }

    // ================= 准备阶段拖拽吸收（battlefield.lua L3517-4055） =================

    /** 只有准备阶段（无模态面板 / 非战斗回放）才能拖拽吸收 */
    canPrepDrag(): boolean {
        return !this.main.simActive && this.main.battleIntroTimer <= 0 && this.main.armyFreeze <= 0
            && !this.main.activePanel && this.main.panelMode === 'none'
            && !(this.main.absorb.confirmRoot && this.main.absorb.confirmRoot.active);
    }

    private touchToBattlefield(e: any): Vec3 | null {
        const bf = this.main.battlefieldNode;
        if (!bf) return null;
        if (!e || typeof e.getUILocation !== 'function') return null;
        const ui = e.getUILocation();
        if (!ui) return null;
        const ut = bf.getComponent(UITransform);
        if (!ut) return null;
        return ut.convertToNodeSpaceAR(new Vec3(ui.x, ui.y, 0));
    }

    /**
     * 统一交互对象挑选（拖拽 / tooltip 共用）：鼠标下有多个重叠单位时，
     * 按「单位脚底到触点距离」选最近者（原版 pickCandidate 语义：半径内 + 像素 alpha 命中）。
     * 之前的实现按槽位顺序取第一个命中，重叠时上排单位常被下排单位（绘制层级更高）
     * 拦截触摸/提示，表现为「上方的角色无法拖动 / 提示对象不符」。
     */
    pickAllyAt(p: Vec3, radius: number): number {
        let best = -1;
        let bestD = Infinity;
        const FOOT_OFF = UNIT_SIZE / 2 - 6;   // 脚底 ≈ 节点底部上 6px
        for (let j = 0; j < this.allySlots.length; j++) {
            const s = this.allySlots[j];
            if (!s.node.active) continue;
            if (j >= rosterSystem.units.length) continue;
            const dx = p.x - s.baseX;
            const dy = p.y - s.baseY;
            if (dx * dx + dy * dy > radius * radius) continue;
            // 像素 alpha 命中：帧内透明区不可抓/不可提示（晋升阶用对应帧的 alpha 位图）
            const bits = unitAlphaBits[s.fkey] !== undefined ? unitAlphaBits[s.fkey] : unitAlphaBits[s.sym];
            if (bits) {
                const fx = Math.floor((p.x - s.baseX + UNIT_SIZE / 2) / 2);
                const fy = Math.floor((UNIT_SIZE / 2 - (p.y - s.baseY)) / 2);
                if (fx < 0 || fx >= bits.w || fy < 0 || fy >= bits.h) continue;
                if (bits.data[(fy * bits.w + fx) * 4 + 3] <= 13) continue;
            }
            const fdx = p.x - s.baseX;
            const fdy = p.y - (s.baseY - FOOT_OFF);
            const d = fdx * fdx + fdy * fdy;
            if (d < bestD) { bestD = d; best = j; }
        }
        return best;
    }

    private onAllyDragStart(i: number, e: any): void {
        if (!this.canPrepDrag()) return;
        const p = this.touchToBattlefield(e);
        if (!p) return;
        // 统一挑选：重叠时取脚底离触点最近的单位（可能不是收到本事件的槽位）
        const pick = this.pickAllyAt(p, DRAG_GRAB_R);
        if (pick < 0) return;
        const s = this.allySlots[pick];
        if (!s || !rosterSystem.units[pick]) return;
        this.dragIndex = pick;
        this.dragMoved = false;
        // 记录「按下点 → 单位中心」偏移：拖拽时保持相对位置，避免单位中心瞬移到光标
        this.dragOffX = s.baseX - p.x;
        this.dragOffY = s.baseY - p.y;
        if (e) e.propagationStopped = true;
    }

    private onAllyDragMove(_i: number, e: any): void {
        if (this.dragIndex < 0) return;
        const p = this.touchToBattlefield(e);
        if (!p) return;
        this.applyDragPosition(this.dragIndex, p.x, p.y);
        if (e) e.propagationStopped = true;
    }

    /** 鼠标拖拽：Content 局部坐标 → Battlefield 局部坐标（bf 无缩放，直接减去原点） */
    dragAllyToContent(cx: number, cy: number): void {
        const i = this.dragIndex;
        const s = this.allySlots[i];
        if (!s) return;
        if (!this.canPrepDrag()) return;
        const ox = this.main.bfOrigin ? this.main.bfOrigin.x : 0;
        const oy = this.main.bfOrigin ? this.main.bfOrigin.y : 0;
        this.applyDragPosition(i, cx - ox, cy - oy);
    }

    /** 统一落点：光标（战场局部）+ 按下偏移，并限制在友军地面带内。
     *  站位实时写回 roster（formationX/formationY）：即使拖拽事件链被遮挡打断，
     *  战斗阵容（buildAllyUnits 的 spawnX/spawnY）与战后恢复也用同一份持久数据。 */
    private applyDragPosition(i: number, px: number, py: number): void {
        const s = this.allySlots[i];
        if (!s) return;
        this.dragMoved = true;
        const x = Math.max(ALLY_X_MIN, Math.min(ALLY_X_MAX, px + this.dragOffX));
        const y = Math.max(ALLY_Y_MIN, Math.min(ALLY_Y_MAX, py + this.dragOffY));
        // 同步 baseX/baseY，否则下一帧 updateUnitAnim 会按旧 base 覆盖位置
        s.baseX = x;
        s.baseY = y;
        s.node.setPosition(x, y, 0);
        const u: any = rosterSystem.units[i];
        if (u) {
            const sim = this.viewToSim(x, y);
            u.formationX = sim.x;
            u.formationY = sim.y;
            this.main.unitPosCache[String(u.id ?? (String(u.symbol) + '#' + i))] = { x: sim.x, y: sim.y };
        }
    }

    onAllyDragCancel(_i: number): void {
        if (this.dragIndex < 0) return;
        const s = this.allySlots[this.dragIndex];
        this.dragIndex = -1;
        this.dragMoved = false;
        if (s) s.node.setPosition(s.baseX, s.baseY, 0);
    }

    /** 松手：按「两个单位脚底」距离判定目标（不再用中心点 60px 的大范围） */
    onAllyDragEnd(_i: number, e: any): void {
        if (this.dragIndex < 0) return;
        const i = this.dragIndex;
        this.dragIndex = -1;
        const s = this.allySlots[i];
        if (!s) return;
        if (this.dragMoved) {
            const p = s.node.getPosition();
            const footY = p.y - UNIT_SIZE / 2;
            // 判定「压在一起」：单位半身重叠即算命中（中心距 ≤34 或脚底距 ≤34）。
            // 之前只认脚底 26px，正常拖动几乎不可能命中，导致玩家无法触发吸收。
            const ABSORB_HIT_DIST = DRAG_ABSORB_FOOT_DIST;
            let best = -1;
            let bestD = ABSORB_HIT_DIST;
            for (let j = 0; j < this.allySlots.length; j++) {
                if (j === i) continue;
                const o = this.allySlots[j];
                if (!o.node.active) continue;
                const q = o.node.getPosition();
                const dx = q.x - p.x;
                const dyC = q.y - p.y;
                const dyF = (q.y - UNIT_SIZE / 2) - footY;
                const dCenter = Math.sqrt(dx * dx + dyC * dyC);
                const dFoot = Math.sqrt(dx * dx + dyF * dyF);
                const d = Math.min(dCenter, dFoot);
                if (d < bestD) { bestD = d; best = j; }
            }
            // 只有显式开启「吸收模式」才吸收（原版 battlefield.lua 3473：非吸收模式只做站位），
            // 否则拖到一起只是调整站位 —— 避免想排阵型时被悄悄吞掉单位。
            if (!this.main.absorbMode) {
                this.placeAllyAt(i, p);
                if (best >= 0) {
                    this.main.toast(t('ui_absorb_need_mode'), new Color(200, 170, 240, 255));
                }
                return;
            }
            if (best >= 0) {
                // 落到目标脚底附近：先弹吸收确认界面，由玩家决定（不直接吞掉单位）
                this.placeAllyAt(i, p);
                this.main.absorb.ask(best, i);
                return;
            }
            // 吸收模式但没落到别人脚底：只是站位
            this.placeAllyAt(i, p);
            return;
        } else {
            // 点击（未拖动）：显示单位概要 + 印记（原版 tooltip 的精简版）
            const u: any = rosterSystem.units[i];
            if (u) {
                const imps: string[] = [];
                const arr: any[] = Array.isArray(u.imprints) ? u.imprints : [];
                for (let k = 0; k < arr.length; k++) {
                    imps.push(imprintDisplayName(String(arr[k].id || ''), String(arr[k].name || arr[k].id))
                        + ' L' + (arr[k].level || 1));
                }
                this.main.toast(
                    tf('ui_unit_stats', u.symbol, u.rank, u.absorbLv,
                        Math.round(u.hp), Math.round(u.atk)) +
                    (imps.length ? '  | ' + imps.join(', ') : ''),
                    new Color(210, 224, 240, 255));
            }
            tutorialSystem.onUnitInspected();
        }
        s.node.setPosition(s.baseX, s.baseY, 0);
        if (e) e.propagationStopped = true;
    }

    /** 把单位放到指定落点（限制在友军地面区），并写入 roster 的持久站位 */
    private placeAllyAt(i: number, p: Vec3): void {
        const s = this.allySlots[i];
        if (!s) return;
        const cx = Math.max(ALLY_X_MIN, Math.min(ALLY_X_MAX, Number(p.x) || 0));
        const cy = Math.max(ALLY_Y_MIN, Math.min(ALLY_Y_MAX, Number(p.y) || 0));
        s.node.setPosition(cx, cy, 0);
        s.baseX = cx;
        s.baseY = cy;
        const sim = this.viewToSim(cx, cy);
        const u: any = rosterSystem.units[i];
        if (u) {
            u.formationX = sim.x;
            u.formationY = sim.y;
        }
        tutorialSystem.onUnitMoved();
    }

    /** 步进单位挥砍计时：sim 的 atkCd 由 0 重置为攻击间隔的那一帧视为「挥出一次」 */
    private stepUnitSwing(i: number, cd: number, attacking: boolean, dt: number, enemy: boolean): number {
        const arrT = enemy ? this.enemySwingT : this.unitSwingT;
        const arrCd = enemy ? this.enemyPrevCd : this.unitPrevCd;
        const prev = arrCd[i] || 0;
        let sw = arrT[i] || 0;
        if (attacking && cd > prev + 0.01) sw = UNIT_SWING_SEC;
        else sw = Math.max(0, sw - dt);
        arrCd[i] = cd;
        arrT[i] = sw;
        return sw;
    }

    /** ui/render.lua 16889-16920：血量≤30% 常显；否则仅在受击窗口（hpBarUntil）内显示 */
    private collectHpBar(u: any, px: number, py: number): void {
        const maxHp = Number(u.maxHp) || 0;
        if (maxHp <= 0) return;
        const hp = Math.max(0, Number(u.hp) || 0);
        const frac = Math.max(0, Math.min(1, hp / maxHp));
        const until = this.hpBarUntil[String(u.id)] || 0;
        if (frac > 0.3 && this.simTime >= until) return;
        this.hpBars.push({
            x: this.main.bfOrigin.x + px - HPBAR_W / 2,
            y: this.main.bfOrigin.y + py + HPBAR_HEAD_OFF,
            frac: frac,
        });
    }

    /** 死亡淡出：原版死亡播 death 动画后才消失；无 death 帧 → 在阵亡位置原位淡出。
     *  淡出完成后必须置 -1 哨兵保持隐藏：后续模拟帧该单位仍以 !alive 进入本函数，
     *  若清掉记录会重新从头淡出（α 回 255、active=true）→ 死单位「诈尸」反复闪现，
     *  且贴图停留在死前的攻击帧上，表现为「死亡后仍然会攻击」。 */
    private applyDeathFade(s: AllySlot | EnemySlot, u: any, cx: number, cy: number, lerpK: number): void {
        const key = String(u.id);
        const start = this.deathFade[key];
        if (start === -1) { s.node.active = false; return; }   // 已完全消失：保持隐藏
        if (start === undefined) this.deathFade[key] = this.simTime;
        const prog = (this.simTime - (start === undefined ? this.simTime : start)) / DEATH_FADE_SEC;
        if (prog >= 1) {
            this.deathFade[key] = -1;   // 播完标记，绝不清记录（防诈尸）
            s.sp.color = new Color(255, 255, 255, 255);   // 复位透明度，供槽位后续复用
            s.node.active = false;
            return;
        }
        s.node.active = true;
        s.node.setPosition(s.baseX + (cx - s.baseX) * lerpK,
            s.baseY + (cy - s.baseY) * lerpK, 0);
        s.sp.color = new Color(255, 255, 255, Math.round(255 * (1 - prog)));
    }

    /**
     * 逐帧回放 60Hz 实时战斗快照（数据来自 BattleSimulator，不是代码编的假动画）。
     * 模拟坐标系：战场 380x260、左上原点 y 向下；Cocos Battlefield 局部坐标中心原点 y 向上。
     * 把 x 映射到 [-158,158]、地面带 y 映射到 [-74,-22]，与场景里 ally0..9 / enemy0..9 的基准站位一致。
     */
    private playSimFrame(dt: number): void {
        const frames = this.simFrames;
        if (!frames || frames.length === 0) { this.main.simActive = false; return; }
        const targetT = this.simTime * this.simSpeed;
        while (this.simFrameIdx < frames.length - 1 && frames[this.simFrameIdx + 1].t <= targetT) {
            this.simFrameIdx++;
        }
        const f = frames[this.simFrameIdx];
        if (!f) { this.main.simActive = false; return; }

        const units: any[] = f.units || [];
        // roster / 敌军可能超过场景槽位数：按本帧实际人数动态补建（原版无 10 上限）
        {
            let nA = 0, nE = 0;
            for (let i = 0; i < units.length; i++) {
                if (units[i].side === 'ally') nA++; else nE++;
            }
            this.ensureAllySlots(nA);
            this.ensureEnemySlots(nE);
        }
        // boss 血条数据（render.lua 9517-9527：汇总所有存活 boss 的 HP / maxHP）
        this.main.bossBarHp = 0;
        this.main.bossBarMax = 0;
        this.main.bossBarKind = '';
        for (let i = 0; i < units.length; i++) {
            const u = units[i];
            if (u.side !== 'enemy' || !u.alive || !this.isBossKind(String(u.kind || ''))) continue;
            this.main.bossBarHp += Number(u.hp) || 0;
            this.main.bossBarMax += Number(u.maxHp) || 0;
            if (!this.main.bossBarKind) this.main.bossBarKind = String(u.kind || '');
        }
        // 位置平滑（原版 battlefield.lua _posLerp）仅作兜底：预览摆位已与 sim 出生阵型
        // 对齐（showArmy/showEnemyCount 用同一 spawnPosition + simToView），正常开局
        // lerp 距离≈0、看不到位移；仅当军队员额与预览存在偏差时短暂平滑补齐。
        const lerpK = Math.min(1, this.simLerpT / SIM_POS_LERP_SEC);
        let ai = 0;
        let ei = 0;
        this.hpBars.length = 0;   // 每模拟帧重建血条列表（renderFxGraphics 消费）
        this.simProjectiles = Array.isArray(f.projectiles) ? f.projectiles : [];
        // 两趟遍历：sim 的召唤单位 append 在数组尾部（敌群之后），单趟会把友方召唤物
        // 错配到敌军槽位（表现为「召唤的小怪资源不对」）。先友军后敌军各一趟，
        // 召唤物天然落在各自阵营已有槽位之后，与原版「召唤物出现在召唤者身后」一致。
        for (let pass = 0; pass < 2; pass++) {
            for (let i = 0; i < units.length; i++) {
                const u = units[i];
                const isAlly = u.side === 'ally';
                if (pass === 0 ? !isAlly : isAlly) continue;
                const vc = this.simToView(u.x, u.y);
                const cx = vc.cx;
                const cy = vc.cy;
                if (isAlly) {
                    const s = this.allySlots[ai++];
                    if (!s) continue;
                    if (!u.alive) { this.applyDeathFade(s, u, cx, cy, lerpK); continue; }
                    s.node.active = true;
                    const ukey = String(u.id);
                    delete this.deathFade[ukey];   // 复活边缘：清除淡出记录
                    if (s.sp.color.a !== 255) s.sp.color = new Color(255, 255, 255, 255);
                    const px = s.baseX + (cx - s.baseX) * lerpK;
                    const py = s.baseY + (cy - s.baseY) * lerpK;
                    let jx = 0, jy = 0;
                    if (this.simTime < (this.hitShakeUntil[ukey] || 0)) {
                        jx = Math.sin(this.simTime * 55 + u.id * 13) * HIT_SHAKE_AMP;
                        jy = Math.cos(this.simTime * 47 + u.id * 7) * HIT_SHAKE_AMP * 0.5;
                    }
                    s.node.setPosition(px + jx, py + jy, 0);
                    this.collectHpBar(u, px, py);
                    // 帧组：召唤物（Boar/Bear 等）走召唤物帧组；普通友军走晋升阶帧组
                    // （原版渲染优先 assets.units[subclassKey]，转职后换装）。
                    const sump = this.summonFramePrefix(String(u.kind || ''));
                    const efS = sump ? this.enemyKindFrames[sump] : null;
                    if (sump) this.ensureEnemyKindFrames(sump);
                    let atk: SpriteFrame | null = null;
                    let idle: SpriteFrame[] = [];
                    let walkF: SpriteFrame[] = [];
                    if (sump) {
                        idle = (efS && efS.idle.length > 0 && efS.idle[0]) ? efS.idle : [];
                        walkF = (efS && efS.walk.length > 0 && efS.walk[0]) ? efS.walk : [];
                        atk = (efS && efS.atk) ? efS.atk : null;
                    } else {
                        idle = this.idleFramesFor(s.fkey);
                        walkF = this.walkFramesFor(s.fkey);
                        atk = this.atkFrameFor(s.fkey);
                    }
                    const idleIdx = (this.unitFrameIdx + i) % 4;
                    const idleF = idle[idleIdx] || this.main.frames[s.sym] || null;
                    // 挥砍动画：用 sim 的 atkCd 归零重置来识别「这一次真的打出去了」，
                    // 攻击帧只播 UNIT_SWING_SEC（并带一点前冲），其余时间回 idle 帧 —— 这样每个单位
                    // 的节奏跟随真实攻击间隔，而不是所有人同步闪烁。
                    const sw = this.stepUnitSwing(i, Number(u.atkCd) || 0, u.anim === 'attack', dt, false);
                    // 移动检测：sim 的 anim 可能在本帧仍是 idle（快照间隔 2 tick），
                    // 这里同时用「本帧 sim 位置是否变化」判定，保证走起来一定播 walk 帧。
                    const prevPos = this.unitPrevPos[ukey];
                    const moved = !!prevPos
                        && (Math.abs(prevPos.x - cx) + Math.abs(prevPos.y - cy)) > 0.25;
                    this.unitPrevPos[ukey] = { x: cx, y: cy };
                    const walking = (u.anim === 'walk' || moved);
                    let allyF = idleF;
                    if (u.anim === 'attack' && atk && sw > 0) {
                        allyF = atk;
                    } else if (walking && walkF && walkF.length > 0) {
                        // 原版 walk 动画：0.10s/帧循环（相位按单位错开，避免整齐同步）
                        const wi = Math.floor(this.simTime / 0.10 + i * 0.37) % walkF.length;
                        allyF = walkF[wi] || idleF;
                    }
                    s.sp.spriteFrame = allyF;
                    if (sw > 0) {
                        const ph = 1 - sw / UNIT_SWING_SEC;
                        s.node.setPosition(px + jx + 3 * Math.sin(Math.PI * ph), py + jy, 0);
                    }
                } else {
                    const s = this.enemySlots[ei++];
                    if (!s) continue;
                    if (!u.alive) { this.applyDeathFade(s, u, cx, cy, lerpK); continue; }
                    s.node.active = true;
                    const ukey = String(u.id);
                    delete this.deathFade[ukey];
                    if (s.sp.color.a !== 255) s.sp.color = new Color(255, 255, 255, 255);
                    const px = s.baseX + (cx - s.baseX) * lerpK;
                    const py = s.baseY + (cy - s.baseY) * lerpK;
                    let jx = 0, jy = 0;
                    if (this.simTime < (this.hitShakeUntil[ukey] || 0)) {
                        jx = Math.sin(this.simTime * 55 + u.id * 13) * HIT_SHAKE_AMP;
                        jy = Math.cos(this.simTime * 47 + u.id * 7) * HIT_SHAKE_AMP * 0.5;
                    }
                    s.node.setPosition(px + jx, py + jy, 0);
                    this.collectHpBar(u, px, py);
                    // 原版 assets.lua 按敌人 kind 注册独立精灵表：GoblinThief/Orc/Orc Axe Raider/
                    // Grimwolf Orc/Wolf（召唤狼）等各有 idle/walk/attack 帧；未覆盖的 kind 回退 goblin。
                    const kindStr = String(u.kind || 'Goblin');
                    this.ensureEnemyKindFrames(kindStr);
                    const ef = this.enemyKindFrames[this.enemyFramePrefix(kindStr)];
                    const eIdleArr = (ef && ef.idle.length > 0 && (ef.idle[0] || ef.idle[1])) ? ef.idle : this.goblinFrames;
                    const eWalkArr = (ef && ef.walk.length > 0 && ef.walk[0]) ? ef.walk : this.goblinWalkFrames;
                    const eAtkF = (ef && ef.atk) ? ef.atk : this.goblinAtkFrame;
                    if (s.kind !== this.enemyFramePrefix(kindStr)) s.kind = this.enemyFramePrefix(kindStr);
                    const gobIdleIdx = (this.unitFrameIdx + i) % 4;
                    const gobIdleF = eIdleArr[gobIdleIdx] || this.main.frames['_goblin'] || null;
                    const gprev = this.unitPrevPos[ukey];
                    const gmoved = !!gprev
                        && (Math.abs(gprev.x - cx) + Math.abs(gprev.y - cy)) > 0.25;
                    this.unitPrevPos[ukey] = { x: cx, y: cy };
                    const gsw = this.stepUnitSwing(i, Number(u.atkCd) || 0, u.anim === 'attack', dt, true);
                    if (u.anim === 'attack' && eAtkF && gsw > 0) {
                        s.sp.spriteFrame = eAtkF;
                    } else if ((u.anim === 'walk' || gmoved) && eWalkArr.length > 0) {
                        const wi = Math.floor(this.simTime / 0.10 + i * 0.37) % eWalkArr.length;
                        s.sp.spriteFrame = eWalkArr[wi] || gobIdleF;
                    } else {
                        s.sp.spriteFrame = gobIdleF;
                    }
                    if (gsw > 0) {
                        const ph = 1 - gsw / UNIT_SWING_SEC;
                        s.node.setPosition(px + jx - 3 * Math.sin(Math.PI * ph), py + jy, 0);
                    }
                }
            }
        }
        for (let i = ai; i < this.allySlots.length; i++) this.allySlots[i].node.active = false;
        for (let i = ei; i < this.enemySlots.length; i++) this.enemySlots[i].node.active = false;

        // 原版战场不显示诊断文字（存活数/基地 HP 已在顶部 HUD 与血条上），这里保持为空
        this.main.battleLabel.string = '';

        // 关键事件飘字（限流，避免每帧刷屏）
        if (this.simEventCooldown > 0) this.simEventCooldown -= dt;
        if (this.simEventCooldown <= 0) {
            const evs: any[] = f.events || [];
            for (let k = 0; k < evs.length; k++) {
                const e = evs[k];
                if (e.type === 'baseHit') {
                    this.main.toast('BASE HIT!', new Color(235, 110, 110, 255));
                    this.simEventCooldown = 0.6;
                    break;
                }
                if (e.type === 'hit' && e.text === 'CRIT') {
                    this.main.toast(tf('ui_critical', Math.round(e.value || 0)), new Color(255, 220, 120, 255));
                    this.simEventCooldown = 0.6;
                    break;
                }
            }
        }

        // 真实伤害飘字：每个模拟帧的事件只处理一次（同一帧可能跨多个 update 停留）。
        // 用 f.units 的 targetId 反查位置，坐标与单位槽位一致 → 换算到 Content 局部坐标。
        if (this.lastFxEventFrame !== this.simFrameIdx) {
            this.lastFxEventFrame = this.simFrameIdx;
            const evs: any[] = f.events || [];
            const pos: Record<string, { x: number; y: number }> = {};
            for (let i = 0; i < units.length; i++) {
                const u = units[i];
                const v = this.simToView(u.x, u.y);
                pos[String(u.id)] = {
                    x: this.main.bfOrigin.x + v.cx,
                    y: this.main.bfOrigin.y + v.cy + 22,
                };
            }
            let hits = 0;
            for (let k = 0; k < evs.length; k++) {
                const e = evs[k];
                const p = pos[String(e.targetId)];
                if (e.type === 'hit') {
                    const crit = e.text === 'CRIT';
                    if (this.main.hitSoundCd <= 0) {
                        this.main.playClip('hit');
                        this.main.hitSoundCd = 0.12;
                    }
                    // 受击血条窗口（battlefield.lua hpbarShowT）：所有命中都计时，不受飘字限流影响
                    this.hpBarUntil[String(e.targetId)] =
                        this.simTime + (crit ? HPBAR_SHOW_CRIT : HPBAR_SHOW_HIT);
                    // 受击抖动（battlefield.lua hitShake { dur=0.18, amp=2 }）
                    this.hitShakeUntil[String(e.targetId)] = this.simTime + HIT_SHAKE_SEC;
                    if (hits >= 3 || !p) continue;   // 每帧最多 3 条飘字，避免刷屏
                    fxSystem.hit(e.value, p.x, p.y, crit);
                    if (crit) fxSystem.shake(2.2, 0.14);
                    hits++;
                } else if (e.type === 'death' && p) {
                    fxSystem.float('KO', p.x, p.y + 10, FX_COLORS.info, 1.05);
                } else if (e.type === 'baseHit') {
                    fxSystem.float(t('ui_base_hit'), this.main.bfOrigin.x, this.main.bfOrigin.y - 78,
                        FX_COLORS.danger, 1.2);
                    fxSystem.shake(4, 0.25);
                }
            }
        }

        // 最后一帧多停留 DEATH_FADE_SEC：终结算击的死亡淡出也要播完
        //（原版死亡是 death 动画 + 0.10s grace 后才 alive=false）
        if (this.simFrameIdx >= frames.length - 1 && targetT >= (f.t || 0) + DEATH_FADE_SEC) {
            this.main.simActive = false;
        }
    }
}
