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
    Color, resources, Texture2D, AudioClip, AudioSource, Rect, Vec3, Vec2, Font, Size,
    profiler, Graphics, input, Input, KeyCode, UIOpacity, Mask, Material, EffectAsset,
    Camera, RenderTexture, view, ImageAsset,
} from 'cc';

const { ccclass } = _decorator;

import { gameManager } from './Manager/GameManager';
import { bootstrap } from './Manager/Bootstrap';
import { eventBus } from './Manager/EventBus';
import { battleManager } from './Game/Battle/BattleManager';
import type { SymbolKey } from './Model/Config/GameConfig';
import { SLOT_LINES } from './Game/Slot/SlotCore';
import { REEL_VMAX, REEL_ACCEL_SEC } from './Game/Slot/SlotMachine';
import { progressionManager } from './Game/Progression/ProgressionManager';
import { markManager } from './Game/Marks/MarkManager';
import { questManager } from './Game/Quest/QuestManager';
import { getAllMarks, getMark } from './Game/Marks/MarkRegistry';
import { menuSystem } from './Game/Systems/MenuSystem';
import { shopSystem } from './Game/Systems/ShopSystem';
import { coreSystem } from './Game/Systems/CoreSystem';
import { upgradeSystem } from './Game/Systems/UpgradeSystem';
import { intermissionSystem } from './Game/Systems/IntermissionSystem';
import { rosterSystem } from './Game/Battle/RosterSystem';
import { stoneSystem } from './Game/Systems/StoneSystem';
import { effectSystem } from './Game/Systems/EffectSystem';
import { conditionSystem } from './Game/Systems/ConditionSystem';
import { absorbSystem } from './Game/Systems/AbsorbSystem';
import { fxSystem, FX_COLORS, FX_FLOAT_SLOTS } from './Game/Systems/FxSystem';
import type { FxShadow } from './Game/Systems/FxSystem';
import { BATTLE_W, BATTLE_H, spawnPosition } from './Game/Battle/WaveFactory';
import { GAME_CONFIG } from './Model/Config/GameConfig';
import { getAllyPreset } from './Model/Config/UnitData';
import { STONES } from './Model/Config/StoneData';
import { ITEM_DEFS, getItemById, itemEffectEn } from './Model/Config/ItemData';
import {
    getCore, CORE_TEXT_EN, CORE_RARITY_EN, CORE_ICON_FILE,
} from './Model/Config/CoreData';
import { tutorialSystem, tutorialForceCells, STEP as TUTORIAL_STEP } from './Game/Systems/TutorialSystem';
import { metaProgress } from './Game/Systems/MetaProgress';
import {
    t, tf, currentLang, classDisplayName, itemDisplayName, itemEffectText,
    stoneDisplayName, stoneDisplayDesc, enemyDisplayName, imprintDisplayName,
    imprintShortDesc, imprintDesc,
    coreDisplayName, coreDisplayDesc, coreDisplayTrigger,
} from './Model/Language';

// ================= 原版布局常量（layout.lua @ scale=0.8） =================
const LUA_W = 640;
const LUA_H = 360;

// ui.slot: cellSize=floor(96*0.8*0.58)=44, gutter=2 => gridW=132
const GRID_X = 26;
const GRID_Y = 100;
const CELL = 44;
const SYMBOL_DRAW = 32;     // drawSymbol: 32x32 图标按 s=1 原尺寸居中

// 下列布局常量（MACHINE_DY=+4 / ROPE_DY=-28 / BF=(218,32,380,260) / nudge y=228 /
// spinstick (161,108) / 金币 (288,10) / 波次数字 (400,49)）已固化进 assets/main.scene，
// 由 .workbuddy/gen_scene.py 与原版 Lua 对齐；要改画面请在编辑器里改场景，不要改代码。
// 局内物品栏（config.lua ui.itemInventory / main.lua 9667-10250）：
// itempanel.png 46x56，锚定 battlefield-bottom-left（offsetX=5 / offsetY=-55 / gapX=0），
// 阴影 +4，drop 0.70s（-50→0），hover 下移 3px（冷却中上移 4px），click pop 10px/0.16s。
// ---- 全局后期（src/game/postprocess_v4.lua）----
// 主相机渲染到 RenderTexture，再由 PostCamera 把 RT 作为全屏 quad 走一遍 v4 shader。
// 后期专用层：主相机（DEFAULT|UI_2D|IGNORE_RAYCAST）不含这一位，看不到全屏 quad，避免自采样。
const POST_LAYER = 1 << 19;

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

// ================= 结算 / 失败画面（render.lua drawGameOverScreen 6123-6861 + config.lua ui.gameOver 999-1029） =================
// gamendscreen.png / gamendscreendefeat.png 均 640x360 全屏窗；整体上移 -20（windowOffsetY），
// 打开 0.2s 后 0.5s 淡入并自下 50px 滑入；各段依次落位 1.2 / 1.9 / 2.6 / 3.3s，按钮 4.0/4.2/4.4s。
// 每段落位用 impact 缩放：1 + 0.5 * exp(-15 * dt)（0.2s 内衰减到 1）。
const GO_WINDOW_OFFSET_Y = -20;
const GO_DIM_MAX = 0.65;
const GO_DIM_RATE = 2.0;
const GO_WIN_IN_DELAY = 0.2;
const GO_SLIDE_PX = 50;
const GO_TITLE_Y = 105;
const GO_LEFT_RATIO = 0.425;
const GO_RIGHT_RATIO = 0.580;
const GO_WAVE_Y = 148;
const GO_BEST_LABEL_Y = 150;
const GO_TIME_LABEL_Y = 185;
const GO_TIME_VALUE_Y = 205;
const GO_SHARED_INFO_Y = 241;
const GO_UNIT_NAME_Y = 237;
const GO_SPRITE_MUL = 2.15;         // 最强单位立绘 32px × 2.15
const GO_SPRITE_OFF_Y = -10;
const GO_BUTTON_Y_OFFSET = -95;
const GO_BUTTON_GAP = 14;
const GO_BTN_W = 44, GO_BTN_H = 48;
const GO_T_WAVE = 1.2, GO_T_TIME = 1.9, GO_T_UNIT = 2.6, GO_T_REWARD = 3.3;
const GO_T_BTN1 = 4.0, GO_T_BTN2 = 4.2, GO_T_BTN3 = 4.4;
const GO_IMPACT_AMP = 0.5, GO_IMPACT_DECAY = 15, GO_IMPACT_SEC = 0.2;
const GO_REWARD_COUNT_SEC = 1.0;
const GO_PRESS_SCALE = 0.95, GO_HOVER_SCALE = 1.15, GO_HOVER_RATE = 12, GO_PRESS_RATE = 20, GO_RELEASE_RATE = 10;
const GO_PENDING_SEC = 0.15;
const GO_TITLE_FONT = 22, GO_WAVE_FONT = 13, GO_BODY_FONT = 12;

const NUDGE_W = 39, NUDGE_H = 28;    // nudgebutton.png 左/右半各 39x28
const STICK_W = 38, STICK_H = 150;   // spinstick.png 7 帧，每帧 38x150

// ================= JACKPOT 横幅（main.lua 9480-9665 / 3004-3033 + config.lua ui.jackpotBanner） =================
// 触发条件：1-5 号基准线（3 行 + 2 对角）全部中奖时弹出，文案恒为 "JACKPOT"。
// 定位：slotPanel 中心 (113,186) + offset(-20,-25) → Cocos (-227,19)。
const JACKPOT_TEXT = 'JACKPOT';
const JACKPOT_X = -227, JACKPOT_Y = 19;
const JACKPOT_FADE_IN = 0.20, JACKPOT_HOLD = 4.00, JACKPOT_FADE_OUT = 0.50;
const JACKPOT_FONT = 11;             // max(8, floor(14*0.8))
// 逐字「钢琴」跳动：每个字母依次上弹 sin(pi*u)*amp，整像素
const JACKPOT_WAVE_AMP = 8, JACKPOT_WAVE_DELAY = 0.08, JACKPOT_WAVE_BOUNCE = 0.26;
// 连续缩放脉冲：mul = max(minMul, 1 + amp*sin(2πft))
const JACKPOT_PULSE_AMP = 0.80, JACKPOT_PULSE_HZ = 1.0, JACKPOT_PULSE_MIN = 1.50;
const JACKPOT_OUTLINE_W = 2;
const JACKPOT_OUTLINE_COLOR = new Color(0x34, 0x27, 0x30, 255);
const JACKPOT_SHADOW_COLOR = new Color(0, 0, 0, 140);       // 0.55 alpha
const JACKPOT_SHADOW_DX = 1, JACKPOT_SHADOW_DY = 1;
// 横幅可见期间整机垂直抖动（整形到整像素，乘横幅 alpha 包络）
const JACKPOT_SHAKE_AMP = 3.0, JACKPOT_SHAKE_HZ = 2.8;
// 怪物眼睛闪光（config.lua ui.monster.eyesShine）：0.10→1.60 缓出缩放 + 1.10..1.60 脉冲
const EYE_SCALE_FROM = 0.10, EYE_SCALE_TO = 1.60, EYE_SCALE_SEC = 0.45, EYE_FADE_SEC = 0.25;
const EYE_PULSE_MIN = 1.10, EYE_PULSE_MAX = 1.60, EYE_PULSE_HZ = 1.8;
const EYE_L_X = 101, EYE_L_Y = 24, EYE_R_X = 78, EYE_R_Y = 24;   // 相对 monsterhead.png 左上角

// ================= 主菜单背景尘埃（mainmenu.lua 300-304 / 1665-1678 / 2335-2346 / 3841-3890） =================
// 每个点 = 一个战场 texel ×2，按 360/720 换算后是 2 虚拟像素；原版用 1280×720 空间随机分布后缩到虚拟屏。
const MENU_DUST_MAX = 30;
const MENU_DUST_SIZE = 2;
const MENU_DUST_SPACE_W = 1280;
const MENU_DUST_SPACE_H = 720;

// src/ui/config.lua:1616 ui.battle.unitScale=2.0 / allySize32=64 → 32px 帧整数放大到 64x64
const UNIT_SIZE = 64;
const UNIT_SLOTS = 10;                              // BattleManager.ARMY_CAP
const IDLE_FRAME_SEC = 0.15;                        // render/animation idle: 0.15s/帧 loop
const ATTACK_FRAME_SEC = 0.08;                      // attack: 0.08s/帧 non-loop
// 本项目每个职业只裁 1 张攻击帧，靠「攻击帧 / idle 帧」两拍交替模拟挥砍。
// 0.08s 一拍 → 12.5Hz 闪烁观感过快（用户反馈），改为 0.20s 一拍，接近原版一次挥砍的节奏。
const ATTACK_TOGGLE_SEC = 0.20;
/** 单次挥砍时攻击帧的显示时长（配合 sim atkCd 重置触发） */
const UNIT_SWING_SEC = 0.22;
const BATTLE_INTRO_SEC = 1.1;                       // 开战演出时长（攻击帧 + 前冲）之后才弹结算
const BATTLE_RESULT_SEC = 2.6;                      // 结算画面停留时长
// battlefield.lua 7241-7261 _posLerp { dur = 0.12 }：原版开战时单位从花名册站位
// lerp 到战斗阵型「to avoid teleport」——回放首 0.12s 同样从预览槽位平滑滑入 sim 阵型。
const SIM_POS_LERP_SEC = 0.12;

// 单位头顶血条（ui/render.lua 8082-8094 / 12769-12772 / 14752 _drawBar）
const HPBAR_W = 20;                                 // _BAR_W
const HPBAR_H = 4;                                  // _BAR_H
const HPBAR_INSET = 1;                              // _FILL_INSET，前景四周内缩形成描边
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
// 吸收判定：压在一起即触发。原版判定是「不透明精灵像素实际相触」（battlefield.lua L3517
// areRosterSpritesTouching），64px 画布内不透明身体约 28~36px 宽 → 搭边时中心距可达 ~40px。
// 旧值 34 在「轻微搭边」的常见放法下不命中，表现为「拖到身上却不触发吸收」；放宽到 46。
const DRAG_ABSORB_FOOT_DIST = 46;
// 吸收预览面板（原版 imprint.lua 3341-4054 + config.lua ui.imprintPanel）：
// slotX=15 / slotY=96 / slotBg offset(4,11) / Imprintslot 152x46 / slotGap=-1
// → 行左上角 Lua (16,88)，行距 45；转 Cocos 后行中心 x=-228、首行 y=69。
const ABSORB_ROW_X = -228, ABSORB_ROW_TOP = 69, ABSORB_ROW_PITCH = 45;
const ABSORB_ICON_X = -295;                          // 图标中心（Lua 25，图标 14x14：floor(18*0.8)）
const ABSORB_ICON_SIZE = 14;
const ABSORB_TEXT_X = -270, ABSORB_TEXT_W = 103;      // 名称左缘（Lua 50 = slotX 12 + iconW 32 + 6）
const ABSORB_DESC_X = -270, ABSORB_DESC_W = 103;      // 描述左缘同名称，宽度到槽内右缘
const ABSORB_BTN_X = -135;                           // 行内动作按钮中心（Lua 185）
/** 印记 id → icons/imprinticons 里的贴图（原版命名：稀有度数字+英文名） */
const IMPRINT_ICON_FILE: Record<string, string> = {
    amplify: '01Amplify', brace: '01Brace', diffusion: '01Diffusion', fortify: '01Fortify',
    overdrive: '01Overdrive', pierce: '01Pierce', relentless: '01Relentless', volley: '01Volley',
    bash: '02Bash', blind: '02Blind', block: '02Block', knockback: '02Knockback',
    lifesteal: '02Lifesteal', poison: '02Poison',
    chain: '03Chain', chill: '03Chill', enlarge: '03Enlarge', execute: '03Execute',
    fear: '03Fear', self_destruct: '03SelfDestruct',
    annihilation: '04Annihilation', earthquake: '04Earthquake', meteor: '04Meteor',
    panther_fury: '04PantherFury', revival: '04Revival', shadow_clone: '04ShadowClone',
    colossus_descent: '05ColossusDescent', majesty: '05Majesty', overlord: '05Overlord',
    ruin: '05Ruin', timeless: '05Timeless', undying_soul: '05UndyingSoul',
};
/** 原版 getRomanNumeral：印记等级用罗马数字显示 */
const ROMAN_LEVEL = ['', 'I', 'II', 'III', 'IV', 'V', 'VI'];
/**
 * 印记槽按稀有度换色：原版 imprint.lua 260-400 用 3 组调色板重映射 shader
 * （advanced/rare/legendary 各一条，distance<0.05 的浮点容差匹配）。
 * Cocos 侧离线生成等价贴图（同一套容差），文件名追加稀有度后缀。
 * prism 是随时间流动的彩虹箔 shader，静态贴图无法等价，暂时保留原色。
 */
const IMPRINT_SLOT_TINT: Record<string, string> = {
    advanced: 'Imprintslot_advanced',
    rare: 'Imprintslot_rare',
    legendary: 'Imprintslot_legendary',
};
// 火焰人（吸收模式按钮）在 Battlefield 局部坐标的位置：原版 ui.fireman
// anchor=battlefield-bottom-left / offsetX=16 / offsetY=-200，20x20 帧 ×2 = 40x40。
const FIREMAN_X = -154, FIREMAN_Y = 90;

/** _colorForFrac：>60% 绿 / >30% 黄 / 其余红（render.lua 8086-8094 的 0~255 换算） */
function hpBarColor(frac: number): Color {
    if (frac > 0.6) return new Color(106, 210, 138, 255);
    if (frac > 0.3) return new Color(227, 198, 90, 255);
    return new Color(215, 107, 123, 255);
}
const NUDGE_SLIDE_SEC = 0.18;                       // nudge 滑格动画时长
const NUDGE_BTN_SEC = 0.12;                         // nudge 按钮按下态停留时长
const STICK_FRAME_SEC = 0.08;                       // config.lua ui.spinstick.animSpeedSecPerFrame

// 卷轴滚动（原版 src/game/slot.lua 527-538：vmax=18 格/秒，accelTime=0.15，settleTime=0.20）
// REEL_VMAX / REEL_ACCEL_SEC 由 SlotMachine 导出（时序以逻辑层为准），此处只留视图参数。
const REEL_COLS_PER_WINDOW = 5;                      // 每列裁剪窗口内的符号精灵数
const REEL_HIT_SEC = 0.50;                           // 落定回弹时长（slot.lua hit.dur）
const REEL_HIT_AMP_CELL = 0.20;                      // 落定回弹幅度（单位=格）

// 中奖高亮（render.lua drawGrid 3108-3217 / config.lua 1464-1481 / main.lua 5157 winSeq）
const WIN_SEQ_DUR = 0.55;                           // main.lua winSeq.dur，期间锁 spin
const WIN_HL_DUR = 0.35;                            // render.lua win.d，脉冲时长
const WIN_PULSE_AMP = 0.12;                         // config.lua ui.slot.winPulse.amp
const WIN_OUTLINE_PX = 2;                           // config.lua winOutlinePixelMul=2.0
const WIN_WOBBLE_AMP = 3.0;                         // config.lua winSymbolWobble.ampPx
const WIN_WOBBLE_HZ = 5.0;                          // config.lua winSymbolWobble.freq
const WIN_OUTLINE_RGB = { r: 235, g: 209, b: 115 }; // render.lua normal 品阶 {0.92,0.82,0.45}
// 中奖描边按品阶着色（render.lua 3188-3195：normal 淡金 / advanced 绿 / rare 蓝 / legendary 金 / prism 浅紫）
const WIN_GRADE_RGB: Record<string, { r: number; g: number; b: number }> = {
    normal:    { r: 235, g: 209, b: 115 },  // {0.92, 0.82, 0.45}
    advanced:  { r: 140, g: 217, b: 140 },  // {0.55, 0.85, 0.55}
    rare:      { r: 112, g: 173, b: 245 },  // {0.44, 0.68, 0.96}
    legendary: { r: 252, g: 204, b: 56 },   // {0.99, 0.80, 0.22}
    prism:     { r: 179, g: 166, b: 191 },  // 非 shader 兜底 {0.70, 0.65, 0.75}
};

// 旋转中机器抖动 + 启动冲击（config.lua 1451-1463 spinShake / spinImpact）
const SPIN_SHAKE_AMP = 4, SPIN_SHAKE_FA = 1.0, SPIN_SHAKE_FB = 1.6, SPIN_SHAKE_MIXA = 0.70, SPIN_SHAKE_PB = 0.8;
const SPIN_IMPACT_AMP = 3.6, SPIN_IMPACT_DUR = 0.18, SPIN_IMPACT_FREQ = 12;  // spinImpact 仅给 amp/dur，freq 取快速 thump

// 中奖逐线挤压 + 抖动 + 整屏微震（config.lua lineHitSquash / screenShake）
const WIN_SQUASH_AMP = 0.04, WIN_SQUASH_DUR = 0.40;
const WIN_LHSQUASH_SHAKE_AMP = 2.0, WIN_LHSQUASH_SHAKE_FREQ = 5;
const WIN_SCREEN_AMP = 0.7, WIN_SCREEN_DUR = 0.30, WIN_SCREEN_FREQ = 22;
const WIN_LHSQUASH_BYLINE: number[] = [0, 0.55, 0.75, 1.0, 1.5, 2.0];   // index by nLines(1..5)
const WIN_SCREEN_BYLINE: number[] = [0, 0.5, 0.7, 1.0, 1.25, 1.5];

// ================= 设置面板（main.lua 6537-8140 drawMenuSettingsOverlay / config.lua 2549-2866） =================
// optionwindow / pausebackground / optionpaperbackground / optionwindow_topbar / optionwindowrope 均 640x360；
// 按钮 44x52；整窗从 hiddenY=-360 弹簧滑入（k=90 d=14 maxV=2000），纸面延后 0.08s 再下坠 40px。
const SET_ROW_H = 26;
const SET_ROWS = 6;
const SET_LIST_X = 210;          // getSettingsListViewport：cx = contentX + 3
const SET_LIST_W = 236;
const SET_LIST_H = 108;          // min(contentH, 108)
const SET_CONTENT_DY = 154;      // contentY = paperY + padY(48) + extraTop(16) + offsetY(90)
const SET_VISIBLE_W = 216;       // 有滚动条时绘制列宽 = cw - 20
const SET_DROP_DELAY = 0.08;
const SET_DROP_DUR = 0.45;
const SET_DROP_PX = 40;
const SET_SPRING_K = 90;
const SET_SPRING_D = 14;
const SET_SPRING_MAXV = 2000;
const SET_BAR_X = 316;           // cx + cw - 100 - 10
const SET_BAR_W = 100;
const SET_CTL_CX = 348;          // (barX-36 + barX+100) / 2
const SET_FONT = 10;
const SET_ROPE_BACK = { x: 134, y: 50 };
const SET_ROPE_OPT = { x: 182, y: 45 };
const SET_ROPE_OFF_X = 8;
const SET_ROPE_OFF_Y = -3;
const SET_OSC_AMP = 2;
const SET_OSC_PERIOD = 4;
const SET_OSC_STEP = 0.8;
const SET_BTN_W = 44;
const SET_BTN_H = 52;
const SET_BTN_OFF_X = 22;
const SET_BTN_OFF_Y = 20;
const SET_HOVER_DROP = 6;
const SET_HOVER_RATE = 18;
// 行文案存语义键，绘制时用 t() 取当前语言（原版 settings_* 键）
const SET_ROW_LABELS = [
    'settings_display_mode', 'settings_bgm_volume', 'settings_sfx_volume',
    'settings_language', 'settings_tutorial', 'settings_reset',
];
const SET_DISPLAY_OPTIONS: [string, string][] = [
    ['windowed', 'settings_windowed'], ['borderless', 'settings_borderless'],
    ['fullscreen', 'settings_fullscreen'],
];
// 语言名始终用该语言自己的写法（原版 settings_korean / settings_english / ...）
const SET_LANG_OPTIONS: [string, string][] = [
    ['ko', 'settings_korean'], ['en', 'settings_english'],
    ['ja', 'settings_japanese'], ['zh', 'settings_chinese'],
];
// restartConfirm（config.lua 2868-2940）：messagewindow 310x94；中心 = (320, 180+120) → 左上 (165,253)
const SET_CONFIRM_W = 310, SET_CONFIRM_H = 94;
const SET_CONFIRM_X = 165, SET_CONFIRM_Y = 253;
const SET_CONFIRM_SPRING_K = 90, SET_CONFIRM_SPRING_D = 12, SET_CONFIRM_SPRING_MAXV = 2000;
// 字体行高按 8 计（Galmuri9W lineHeight=8）：prompt 顶部 = y+max(16, 94*0.24=22)
const SET_CONFIRM_LH = 8;
const SET_CONFIRM_PROMPT_Y = SET_CONFIRM_Y + 22;
const SET_CONFIRM_LABEL_Y = SET_CONFIRM_Y + SET_CONFIRM_H - SET_CONFIRM_LH - 10 - 10;
const SET_CONFIRM_YES_X = SET_CONFIRM_X + 88;
const SET_CONFIRM_NO_RIGHT = SET_CONFIRM_X + 222;
const SET_CONFIRM_YES_W = 18;    // "Yes"（10px 等宽约 6px/字符）
const SET_CONFIRM_NO_W = 12;     // "No"
const SET_CONFIRM_HIT_PADX = 12, SET_CONFIRM_HIT_PADY = 6;

const SYMBOLS: SymbolKey[] = ['W', 'A', 'S', 'M', 'H', 'D'];
const ROLL_SYMBOLS: string[] = ['W', 'A', 'S', 'M', 'H', 'D', 'Joker'];
const ICON_FILES: Record<string, string> = {
    W: 'warrior', A: 'archer', S: 'spear', M: 'mage', H: 'horse', D: 'duelist', Joker: 'joker',
};
const GRADE_NAMES: Record<string, string> = {
    normal: 'NORMAL', advanced: 'ADVANCED', rare: 'RARE', legendary: 'LEGEND', prism: 'PRISM',
};

type PanelMode = 'none' | 'units' | 'quest' | 'marks';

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

/** 核心三选一卡牌视图（render.lua drawCoreSelectModal） */
interface CoreCardView {
    root: Node;                 // 卡牌容器：顶端锚点，含翻卷抖动 / 悬浮上浮 / 拒绝抖动
    frame: Sprite;              // scrollscreenani 6 帧 94x133（scale 2）
    outlineNodes: Node[];       // 悬浮描边（8 向剪影副本，默认隐藏）
    outlineFrame: Sprite[];     // 与 frame 同步的副本 Sprite
    content: Node;              // 图标 + 文案（动画结束后才显示）
    icon: Sprite;
    name: Label;
    rarity: Label;
    desc: RichText;
    durLabel: Label;
    durValue: Label;
    baseX: number;              // 卡牌左上角（Lua 坐标）
    baseY: number;
}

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

/** 结算画面按钮（render.lua 6797-6857 + main.lua 16808-16845 的 hover/pressed 缩放） */
interface GameOverButton {
    root: Node;
    sprite: Sprite;
    kind: 'replay' | 'upgrade' | 'main';
    baseX: number;
    baseY: number;
    scale: number;
    hovered: boolean;
    pressed: boolean;
    opacity: UIOpacity;
}

/**
 * 主菜单底部角落条目（mainmenu.lua 359-444 / 4172-4282）：
 * upgrade / collection / achievement 三个「图标 + 标签」整组缩放，collection/achievement 锁定灰显。
 */
interface MenuCornerEntry {
    key: string;
    labelKey: string;
    root: Node;
    icon: Sprite;
    label: Label;
    hit: Node;
    baseX: number;
    baseY: number;
    hover: boolean;
    press: boolean;
    scale: number;
    shakeT: number;
    locked: boolean;
    baseFrame: SpriteFrame | null;
    openFrame: SpriteFrame | null;
    hintAlpha: number;
    hintGfx: Graphics | null;
    hintLabel: Label | null;
}

/** 主菜单背景尘埃（mainmenu.lua 1665-1678 / 2335-2346 / 3841-3890） */
interface MenuDustMote {
    x: number;
    y: number;
    glow: boolean;
    phase: number;
    speedX: number;
    speedY: number;
    alpha: number;
    t: number;
    cells: {
        node: Node;
        sprite: Sprite;
        color: Color;
        copy: number;
        ox: number;
        oy: number;
        kind: number;
    }[];
}

@ccclass('Main')
export class Main extends Component {

    // ---- UI 引用 ----
    private cellIcons: Sprite[] = [];
    private cellBaseY: number[] = [];
    // 卷轴连续滚动（原版 render.lua 2967 起：按 rc.pos 平滑位移 + 逐列裁剪）
    private reelCols: { root: Node; syms: Sprite[]; baseX: number; baseY: number }[] = [];
    private reelSeed: number[] = [0, 0, 0];
    private reelVisible: boolean[] = [false, false, false];
    /** 起转瞬间该列原来的三个符号：作为虚拟序列的「当前位置」，避免起步时符号突变 */
    private reelPrev: string[][] = [[], [], []];
    /** 旋转抖动施加在符号区（不是整机贴图）上的 Y 偏移 */
    private reelShakeY = 0;
    // 中奖连线高亮（render.lua drawGrid outline + winPulse）
    private winGfx: Graphics | null = null;
    private winCells: boolean[] = [];
    private winTimer = 0;
    // 中奖逐线分阶段揭示（config lineHitSquash 按揭示序取 ampByLine）
    private winLines: number[] = [];
    private winLineCells: number[][] = [];
    private winRevealT = 0;
    private winRevealed = 0;
    private winRevealStep = 0.09;
    private winColor: Color = new Color(WIN_OUTLINE_RGB.r, WIN_OUTLINE_RGB.g, WIN_OUTLINE_RGB.b, 255);
    private coinsLabel!: Label;
    private waveLabels: Label[] = [];
    private spinsLabel!: Label;
    private toastLabel!: Label;
    private battleLabel!: Label;
    private armyLabel!: Label;
    private resultSprite!: Sprite;
    private stickSprite: Sprite | null = null;

    /** 战场单位槽位（原版 unitScale=2 → 32x32 帧整数放大到 64x64，脚底锚定在地面带） */
    private allySlots: { node: Node; sp: Sprite; baseX: number; baseY: number; sym: string; fkey: string }[] = [];
    private enemySlots: { node: Node; sp: Sprite; baseX: number; baseY: number; kind: string }[] = [];
    /** 敌人按 kind 的动画帧缓存（原版 assets.lua loadUnitSprite 按 kind 注册；惰性加载） */
    private enemyKindFrames: Record<string, { idle: (SpriteFrame | null)[]; walk: (SpriteFrame | null)[]; atk: SpriteFrame | null; loading: boolean }> = {};
    private unitFrames: Record<string, SpriteFrame[]> = {};
    private unitAtkFrames: Record<string, SpriteFrame> = {};
    /** 晋升阶帧（rank2/rank3 子类立绘，{sym}{2|3} 键，如 W2/W3；转职后换装用） */
    private unitTierFrames: Record<string, SpriteFrame[]> = {};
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
    /** 局内单位站位缓存（按单位 id）：获得新角色时不挤动老角色 */
    private unitPosCache: Record<string, { x: number; y: number }> = {};
    /** 左上角 ESC 文本按钮（代替键盘 Esc） */
    private escButtonNode: Node | null = null;
    /** Esc 面板（继续 / 重开本局 / 退出主菜单） */
    private pauseRoot: Node | null = null;
    private pauseOpen = false;
    private unitAnimT = 0;
    private unitFrameIdx = 0;
    private unitAtkT = 0;
    private unitAtkIdx = 0;
    private attackTimer = 0;
    /** 结算展示期间冻结 armyChanged（startBattle 会紧接着 emit 空部队，不能立刻清掉结算画面） */
    private armyFreeze = 0;
    private pendingArmy: any[] | null = null;
    /** 开战演出：battleEnd 立即到达但结算延后显示，先播攻击动画 */
    private battleIntroTimer = 0;
    private pendingBattle: any = null;
    /** 实时战斗逐帧回放：直接驱动 battleEnd.simulation.frames，替代旧的固定时长假动画 */
    private simFrames: any[] = [];
    private simActive = false;
    private simTime = 0;
    private simSpeed = 1;
    private simFrameIdx = 0;
    private simEventCooldown = 0;
    private lastFxEventFrame = -1;
    /** 开战回放首 SIM_POS_LERP_SEC 内从预览槽位 lerp 到 sim 阵型（原版 _posLerp，防瞬移） */
    private simLerpT = 0;
    /** 当前模拟帧待绘制的单位血条（Content 坐标，playSimFrame 重建、renderFxGraphics 消费） */
    private hpBars: { x: number; y: number; frac: number }[] = [];
    /** 当前模拟帧的空中投射物（远程箭矢 / Boss 弹道） */
    private simProjectiles: any[] = [];
    /** 投射物上一帧的 sim 坐标（箭矢朝向用，id → 位置） */
    private projTrail: Record<string, { x: number; y: number }> = {};
    /** 单位 id → 血条显示截止时刻（用 simTime 计时；battleEnd 时清空防跨场串 id） */
    private hpBarUntil: Record<string, number> = {};
    /** 单位 id → 死亡淡出起始 simTime（死亡单位原位淡出 DEATH_FADE_SEC 后隐藏）；-1 = 已播完，保持隐藏 */
    private deathFade: Record<string, number> = {};
    /** 单位 id → 受击抖动截止时刻（hitShake，命中后 0.18s 内位置小幅抖动） */
    private hitShakeUntil: Record<string, number> = {};
    /** 当前打开的模态面板名（null=主画面）；FxLayer 在面板之上，打开面板时须停画单位阴影 */
    private activePanel: string | null = null;
    private shownEnemies = 0;
    private armyCount = 0;

    private panelRoot: Node | null = null;
    private panelMode: PanelMode = 'none';
    private unitRows: Label[] = [];
    private unitRowIcons: Sprite[] = [];
    private questLabel!: Label;
    private marksLabel!: Label;

    // ---- 系统 UI（完整复刻第 2 轮：7 组模态面板 + HUD 补充，全部来自 main.scene） ----
    private systemPanels: Record<string, Node> = {};
    private hudJungsu!: Label;
    private hudBaseHP!: Label;
    private hudSpinCost!: Label;
    private stageInfoLabel!: Label;
    private shopCoinsLabel!: Label;
    private shopMsgLabel!: Label;
    private shopNames: Label[] = [];
    private shopDescs: Label[] = [];
    private shopPrices: Label[] = [];
    private coreMsgLabel!: Label;
    private coreNames: Label[] = [];
    private coreDescs: Label[] = [];
    private resultTitleLabel!: Label;
    private resultDetailLabel!: Label;
    private resultRewardLabel!: Label;
    private upgradeStonesLabel!: Label;
    private upgradeBonusLabel!: Label;
    private upgradeRows: Label[] = [];
    private upgradePage = 0;
    private shopRerollCost = 5;
    /** 结局面板延后到开战演出之后再弹，避免盖住结算徽章动画 */
    private pendingEnding: string | null = null;
    private endingDelay = 0;

    // ---- 结算 / 失败画面（runtime 构建，原版 drawGameOverScreen） ----
    private gameOverRoot: Node | null = null;
    private gameOverDim: Sprite | null = null;
    private gameOverWindow: Node | null = null;
    private gameOverWinOpacity: UIOpacity | null = null;
    private gameOverBg: Sprite | null = null;
    private gameOverTitle: Label | null = null;
    private gameOverTitleGfx: Node | null = null;
    private gameOverWave: Label | null = null;
    private gameOverTimeLabel: Label | null = null;
    private gameOverTimeValue: Label | null = null;
    private gameOverUnitLabel: Label | null = null;
    private gameOverUnitSprite: Sprite | null = null;
    private gameOverUnitName: Label | null = null;
    private gameOverUnitShadow: Graphics | null = null;
    private gameOverRewardIcon: Sprite | null = null;
    private gameOverRewardPlus: Label | null = null;
    private gameOverRewardNum: Label | null = null;
    private gameOverWaveOpacity: UIOpacity | null = null;
    private gameOverTimeOpacity: UIOpacity | null = null;
    private gameOverUnitOpacity: UIOpacity | null = null;
    private gameOverRewardOpacity: UIOpacity | null = null;
    private gameOverBtns: GameOverButton[] = [];
    private gameOverFrames: Record<string, SpriteFrame> = {};
    private gameOverT = 0;
    private gameOverActive = false;
    private gameOverIsClear = false;
    private gameOverPendingAction: string | null = null;
    private gameOverPendingT = 0;
    private gameOverBestUnit: any = null;
    private gameOverRewardTotal = 0;

    // ---- 设置面板（原版 drawMenuSettingsOverlay 的 runtime 节点；仿 GameOverRoot） ----
    private settingsRoot: Node | null = null;
    private settingsWindow: Node | null = null;
    private settingsWindowBg: Sprite | null = null;
    private settingsDim: Sprite | null = null;
    private settingsPauseBg: Sprite | null = null;
    private settingsPaper: Sprite | null = null;
    private settingsTopbar: Sprite | null = null;
    private settingsRope: Sprite | null = null;
    private settingsTitle: Label | null = null;
    private settingsListRoot: Node | null = null;
    private settingsGfx: Graphics | null = null;
    private settingsGfxTop: Graphics | null = null;
    private settingsScrollGfx: Graphics | null = null;
    private settingsDropdownGfx: Graphics | null = null;
    private settingsRowLabels: Label[] = [];
    private settingsCtlLabels: Label[] = [];
    private settingsArrowL: Label[] = [];
    private settingsArrowR: Label[] = [];
    private settingsDropdownLabels: Label[] = [];
    private settingsBackDark: Sprite | null = null;
    private settingsBackLit: Sprite | null = null;
    private settingsOptDark: Sprite | null = null;
    private settingsOptLit: Sprite | null = null;
    private settingsRopeBack: Sprite | null = null;
    private settingsRopeOpt: Sprite | null = null;
    private settingsInput: Node | null = null;
    private settingsConfirmRoot: Node | null = null;
    private settingsConfirmBg: Sprite | null = null;
    private settingsConfirmGfx: Graphics | null = null;
    private settingsConfirmPrompt: Label | null = null;
    private settingsConfirmYes: Label | null = null;
    private settingsConfirmNo: Label | null = null;
    private settingsOpen = false;
    private settingsY = -LUA_H;
    private settingsV = 0;
    private settingsPaperT = 0;
    private settingsTime = 0;
    private settingsExtraY = -SET_DROP_PX;
    private settingsScrollY = 0;
    private settingsScrollMax = 0;
    private settingsDropdownOpen = false;
    private settingsDropBack = 0;
    private settingsDropOpt = 0;
    private settingsDragSlider = -1;
    private settingsDragGrabDx = 0;
    private settingsDragScroll = false;
    private settingsScrollGrabY = 0;
    private settingsMouse = new Vec3(-9999, -9999, 0);
    private settingsReturn: string | null = null;
    private settingsPrevPanel: string | null = null;
    private settingsInRun = false;
    private settingsConfirmActive = false;
    private settingsConfirmLeaving = false;
    private settingsConfirmY = LUA_H + 10;
    private settingsConfirmV = 0;
    private settingsUlYes = 0;
    private settingsUlNo = 0;

    // ---- 波间三选一（第 4 轮）：逻辑层在 battleEnd 时发事件，视图层延后到回放结束再弹 ----
    private interKindLabel!: Label;
    private interSummaryLabel!: Label;
    private interMsgLabel!: Label;
    private interTags: Label[] = [];
    private interNames: Label[] = [];
    /** class select 卡的晋升立绘（运行时子节点，growth 布局时显示） */
    private interPortraits: (Sprite | null)[] = [];
    /** 波间标签的场景原位 y（bindUI 时记录，growth 布局按「原位 + 偏移」计算） */
    private interDefaultLabelPos: Record<string, number> | null = null;
    private interDescs: Label[] = [];
    private interOffers: any[] = [];
    private pendingIntermission: any = null;
    private interWave = 0;
    private interStoneHint = '';
    private interIsGrowth = false;

    // ---- 物品面板（石头 / 道具 / 印记三栏，点击使用） ----
    private itemTab = 0;
    private itemRows: any[] = [];
    private itemSlotNodes: Node[] = [];
    private itemRowLabels: Label[] = [];
    private itemTabLabels: Label[] = [];
    private itemMsgLabel!: Label;
    private itemSummaryLabel!: Label;

    // ---- 局内物品栏（原版 itempanel 行，battlefield 左下） ----
    private itemBarRoot: Node | null = null;
    private itemBarSlots: ItemBarSlot[] = [];
    private itemBarFrames: Record<string, SpriteFrame> = {};
    private itemBarIconFrames: Record<string, SpriteFrame> = {};
    private itemBarKnown: Record<string, boolean> = {};
    private itemBarSig = '';
    private itemBarHoverIdx = -1;
    // ---- 道具提示（原版 ui.itemInfoOverlay：iteminformation.png + informationrope.png 从下方滑入） ----
    private itemInfoRoot: Node | null = null;
    private itemInfoBoard: Sprite | null = null;
    private itemInfoRope: Sprite | null = null;
    private itemInfoName: Label | null = null;
    private itemInfoBody: Label | null = null;
    private itemInfoY = -LUA_H;
    private itemInfoV = 0;
    private itemInfoKey = '';
    private itemInfoLastKey = '';
    private itemInfoTypeT = 0;

    // ---- 准备阶段拖拽吸收（原版 battlefield.lua L3517-4055） ----
    private dragIndex = -1;
    private dragMoved = false;
    /** 按下点 → 单位中心的偏移（战场局部坐标）：保证抓住哪里就跟随哪里，不再「中心瞬移到光标」 */
    private dragOffX = 0;
    private dragOffY = 0;
    /** 吸收模式开关（原版 main.lua 19207 fireman 按钮）：关闭时拖拽只调整站位 */
    private absorbMode = false;
    private absorbToggleCd = 0;
    private firemanSprite: Sprite | null = null;
    private firemanFrames: SpriteFrame[][] = [];     // [row][frame]，1-based 行：1=offidle 2=on 3=onidle 4=off
    private firemanAnim = { name: 'offidle', t: 0, frame: 0 };
    private firemanAnimT = 0;
    private absorbBorderGfx: Graphics | null = null;
    private absorbGlowT = 0;
    private absorbHintT = 0;
    /** 吸收预览/选择界面（原版 absorb preview + imprint modal） */
    private absorbConfirmRoot: Node | null = null;
    private absorbConfirmPrompt: Label | null = null;
    private absorbSlotNodes: Node[] = [];
    private absorbSlotLabels: Label[] = [];
    /** 每行：印记图标 / 描述 / 行内动作按钮（原版 icon + desc + upgrade|confirm|change） */
    private absorbSlotIcons: Sprite[] = [];
    private absorbSlotIconId: string[] = ['', '', '', '', ''];
    private absorbSlotDescs: Label[] = [];
    private absorbActionBtns: Sprite[] = [];
    /** 战场上方「获得印记」预览卡（Imprintgainbackground + Imprintslot + 图标/名称/描述） */
    private absorbIncomingSlot: Node | null = null;
    private absorbIncomingIcon: Sprite | null = null;
    private absorbIncomingName: Label | null = null;
    private absorbIncomingDesc: Label | null = null;
    private absorbIncomingIconId = '';
    private absorbConfirmYes: Node | null = null;
    /** 面板左上角：吸收者头像 / 名称 / 吸收 LV（原版 imprint.lua 2433-2625） */
    private absorbHeadIcon: Sprite | null = null;
    private absorbHeadName: Label | null = null;
    private absorbHeadLv: Label | null = null;
    /** 面板整体淡入（0.18s） */
    private absorbPanelOpacity: UIOpacity | null = null;
    /** 印记槽行容器（悬停缩放 / 弹入 impact / 浮动 float 的整体变换节点） */
    private absorbRowRoots: Node[] = [];
    private absorbRowBaseY: number[] = [];
    private absorbRowScale: number[] = [1, 1, 1, 1, 1];
    private absorbRowImpact: number[] = [0, 0, 0, 0, 0];
    private absorbRowFloat: number[] = [0, 0, 0, 0, 0];
    /** 悬停 tooltip（原版 tooltip.lua drawImprintSlotTooltip：黑底 0.95 + 0.14s 淡入 + 6px 上浮） */
    private absorbTipRoot: Node | null = null;
    private absorbTipOpacity: UIOpacity | null = null;
    private absorbTipGfx: Graphics | null = null;
    private absorbTipText: Label | null = null;
    private absorbTipKey = '';
    private absorbTipT = 0;
    /** 运行时按需加载的原版贴图缓存（印记图标等） */
    private origFrameCache: Record<string, SpriteFrame> = {};
    private slotBgPending: Record<string, boolean> = {};
    private absorbConvertNode: Node | null = null;
    private absorbConvertLabel: Label | null = null;
    private absorbYesLabel: Label | null = null;
    private absorbPreviewInfo: any = null;
    private absorbChoiceSlot = 1;
    private absorbChoiceConvert = false;
    /** 单位脚下阴影层（放在单位之下，避免影子盖住角色） */
    private unitShadowGfx: Graphics | null = null;
    /** 挥砍动画状态：剩余攻击帧时长 / 上一帧 atkCd（用于检测一次新的挥砍） */
    private unitSwingT: number[] = [];
    private unitPrevCd: number[] = [];
    private enemySwingT: number[] = [];
    private enemyPrevCd: number[] = [];
    private absorbPending: { absorber: any; victim: any; absorberIdx: number; victimIdx: number } | null = null;
    /** 单位按 y 排序的缓存（避免每帧 setSiblingIndex） */
    private unitLayerSig = '';

    // ---- 新手教程（TutorialSystem 逻辑状态机 + 底部提示条） ----
    private tutorialPanel: Node | null = null;
    private tutorialText!: Label;
    private tutorialHint!: Label;
    private lastTutorialText = '';

    // ---- 核心选择倒计时（main.lua L1415-1427：5/10/10/15/15/15/20/20/25 旋） ----
    private coreCountdown = 5;
    private coreSelections = 0;
    private corePending = false;
    /** 核心三选一 reroll 费用：每波从 1 开始，每次重抽 +1（原版 L18334-18365） */
    private coreRerollCost = 1;

    // ---- 局内商店（render.lua 11291-12505 itemShop + drawShopKeeper + main.lua shopMode） ----
    private shopRoot: Node | null = null;
    private shopKeeperSprite: Sprite | null = null;
    private shopKeeperFrames: SpriteFrame[] = [];
    private shopKeeperT = 0;
    private shopKeeperFrame = 0;
    private shopKeeperPause = false;
    private shopTitleRoot: Node | null = null;
    private shopTitleChars: Label[] = [];
    private shopTitleY = -LUA_H;
    private shopTitleV = 0;
    private shopSlotFrames: SpriteFrame[] = [];
    private shopIconFrames: Record<string, SpriteFrame> = {};
    private shopSlots: ShopSlotView[] = [];
    private shopDeleteSlot: ShopSlotView | null = null;
    private shopRerollSlot: ShopSlotView | null = null;
    private shopInfoName: Label | null = null;
    private shopInfoBody: Label | null = null;
    private shopHoverKind = '';
    private shopHoverIdx = -1;
    private shopHoverT = 0;
    private shopHoverShown = '';
    private shopPurchased: boolean[] = [false, false, false];
    private shopDeleteMode = false;
    private shopDenyShake: number[] = [0, 0, 0];
    private shopCycle = -1;
    /** 鼠标在 Content 局部坐标（未进入=(-9999,-9999)） */
    private shopMouse = new Vec3(-9999, -9999, 0);

    // ---- 核心三选一（render.lua drawCoreSelectModal 1641-2492 / config.lua ui.coreSelect） ----
    private coreCards: CoreCardView[] = [];
    private coreCardStart: number[] = [-1, -1, -1];   // 相对本面板打开时刻的动画起点
    private coreCardFrame: number[] = [1, 1, 1];
    private coreCardDone: boolean[] = [false, false, false];
    private coreHoverU: number[] = [0, 0, 0];
    private coreDenyWhich = -1;
    private coreDenyT = 0;
    private coreRerollDenyT = 0;
    private coreAnimT = 0;
    private coreBtnRoot: Node | null = null;
    private coreBtnFrame: Sprite | null = null;
    private coreBtnOutline: Sprite[] = [];
    private coreBtnOutlineNodes: Node[] = [];
    private coreBtnLift = 0;
    private coreBtnLabel: Label | null = null;
    private coreBtnPrice: Label | null = null;
    private coreBtnIcon: Sprite | null = null;
    private coreBtnIconFrame: SpriteFrame | null = null;
    private coreScrollFrames: SpriteFrame[] = [];
    private coreIconFrames: Record<string, SpriteFrame> = {};
    private coreBtnFrameData: SpriteFrame | null = null;
    private coreEssenceFrame: SpriteFrame | null = null;

    // ---- 资源 ----
    private frames: Record<string, SpriteFrame> = {};
    private clips: Record<string, AudioClip> = {};
    private whiteFrame: SpriteFrame | null = null;
    private audio: AudioSource | null = null;
    private bgm: AudioSource | null = null;
    /** 受击音效限流（避免每帧多次命中叠成噪音） */
    private hitSoundCd = 0;
    private layerMap: Record<string, Sprite> = {};

    private content: Node | null = null;
    /** 战场节点（拖拽吸收时把触摸点换算到它的局部坐标系） */
    private battlefieldNode: Node | null = null;

    // 云层：单节点固定在战场框内，靠 SpriteFrame.rect 的 UV 窗口滚动（原版 setScissor 等价，不会溢出）
    private cloudSprite: Sprite | null = null;
    private cloudFrame: SpriteFrame | null = null;
    private cloudOffset = 0;
    private bfNodes: Record<string, Sprite> = {};

    // 环境微动画（原版 headIdle / ropeMotion）：按虚拟像素偏移，基准坐标见 jackpotBasePos
    private ambientTime = 0;

    // 旋转触觉反馈：spinShake（整机垂直抖）/ spinImpact（启动整屏 thump）
    private prevSpinActive = false;
    private spinImpactT = 0;
    private spinImpactX = 0;
    private spinImpactY = 0;
    // 中奖逐线挤压/抖动/整屏微震（lineHitSquash / screenShake）
    private winFXT = 0;
    private winFXAmp = 0;
    private winFXJit = 0;
    private winScreenT = 0;
    private winScreenAmp = 0;
    private winScreenX = 0;
    private winScreenY = 0;
    private machineNodes: string[] = ['slotbackground', 'slotleftbackground', 'slotshadow'];
    private slotShakeBaseY: Record<string, number> = {};
    // 金币不足拒绝反馈（main.lua 15574-15589 spinGoldDenyFX / 11686-11701 价格红脉冲）
    private goldDenyT = 0;
    private goldDenyDX = 0;
    private hudSpinCostBaseColor: Color | null = null;

    // JACKPOT 横幅 / 眼睛闪光（main.lua 9480-9665 / 3004-3033 / 8810-8881）
    private jackpotActive = false;
    private jackpotT = 0;
    /** 横幅驱动的整机垂直抖动（Lua 系正=向下，整像素） */
    private jackpotShakeY = 0;
    private jackpotNode: Node | null = null;
    private jackpotOpacity: UIOpacity | null = null;
    private jackpotLetters: Label[] = [];
    private jackpotLetterX: number[] = [];
    /** 整机各层基准坐标（JACKPOT 抖动叠加用） */
    private jackpotBasePos: Record<string, { x: number, y: number }> = {};
    /** 环境微动画产生的 Y 偏移（呼吸 / 摆绳），由 applyJackpotShake 统一落位 */
    private headBreathY = 0;
    private ropeSwayY = 0;
    /** 中奖挤压产生的整机抖动偏移（由 updateWinHighlight 写入） */
    private winJitX = 0;
    private winJitY = 0;
    /** 本轮中奖序列是否已触发过 JACKPOT（每条胜利序列只触发一次） */
    private jackpotTriggered = false;
    private eyeRoot: Node | null = null;
    private eyeOpacity: UIOpacity | null = null;
    private eyeSprites: Sprite[] = [];
    private eyeT = 0;
    private eyePulseT = 0;
    private eyeActive = false;
    private eyeSeenBanner = false;
    private eyeSustain = false;

    private stickSheet: SpriteFrame[] = [];
    private stickAnimT = 0;
    private stickPlaying = false;                   // one-shot，不随 spin.active 循环
    private stickFrame = 0;

    // 列停止回弹动画（原版 slot.lua 787-832 hit：amp=0.20 格，dur=0.50，三段挤压回弹）
    private colImpact: number[] = [0, 0, 0];
    private colHitOff: number[] = [0, 0, 0];
    private colHitSx: number[] = [1, 1, 1];
    private colHitSy: number[] = [1, 1, 1];
    /** 本次旋转是否已触发落定回弹（原版在减速末段 0.15 格前触发） */
    private colHitStarted: boolean[] = [false, false, false];
    private colWasSpinning: boolean[] = [false, false, false];
    private nudgeSlide: number[] = [0, 0, 0];
    private nudgeSprites: Sprite[] = [];
    private nudgeIdleFrame: SpriteFrame | null = null;
    private nudgeDownFrame: SpriteFrame | null = null;
    private nudgeBtnAnim: number[] = [0, 0, 0];

    // ---- 主菜单（原版 mainmenu.lua 复刻）：背景双层视差 + logo 下落 + 按钮贴图 ----
    private pixelFont: Font | null = null;
    private menuUnitsSprite: Sprite | null = null;
    private menuGoblinsSprite: Sprite | null = null;
    private menuUnitsFrames: SpriteFrame[] = [];
    private menuGoblinFrames: SpriteFrame[] = [];
    private menuUnitsT = 0;
    private menuUnitsIdx = 0;
    private menuGoblinsT = 0;
    private menuGoblinIdx = 0;
    private menuLogoNode: Node | null = null;
    private menuLogoBaseY = 0;
    private menuLogoDropT = 0;
    private menuAmountLabel: Label | null = null;
    /** 底部角落三枚条目（upgrade / collection / achievement） */
    private menuCorners: MenuCornerEntry[] = [];
    private menuDustMotes: MenuDustMote[] = [];
    /** 主菜单调试开关：开启后每局初始金币 / 精气 = 99999 */
    private testGoldOn = false;
    private menuTestLabel: Label | null = null;
    private menuSprites: Record<string, Sprite> = {};

    // ---- 全局后期（原版 postprocess_v4：整屏暖色 + 中心提亮暗角 + 动态颗粒）----
    private postRT: RenderTexture | null = null;
    private postMainCam: Camera | null = null;
    private postCamera: Camera | null = null;
    private postQuad: Node | null = null;
    private postFrame: SpriteFrame | null = null;
    private postQuadW = 0;
    private postQuadH = 0;

    // ---- 局内 HUD（原版 render.lua：maxunit 顶栏 + 金币/基血/单位/精气/波次数字 + 区段图标） ----
    private hudUnitsLabel: Label | null = null;
    private hudWaveLabel: Label | null = null;
    private hudOverlayRoot: Node | null = null;
    private battleReadySprite: Sprite | null = null;
    // ---- 战备倒计时（main.lua waveTimer 949 / 951-954 / 17360-17411；render.lua readyIcon 7191-7395） ----
    private prepTimerT = 0;
    private prepTimerDur = 60;                 // getPrepTimerDuration：60 + 升级加成
    private prepTimerState: 'countdown' | 'fading' = 'countdown';
    private prepTimerFadeT = 0;
    private prepTimerAppearT = 0;              // 0.35s 淡入
    private prepTimerManual = false;
    private prepReadyCd = 0;
    private prepReadyOpenFrame: SpriteFrame | null = null;
    private prepReadyClosedFrame: SpriteFrame | null = null;
    private prepReadyLoaded = false;
    // ---- boss 血条（render.lua _drawBattlefieldBossHpOverlay 9494-9573） ----
    private bossBarLabel: Label | null = null;
    private bossBarHp = 0;
    private bossBarMax = 0;
    private bossBarKind = '';
    // ---- 角色 hover 属性面板（tooltip.lua infoFromRoster 729-832 / pickCandidate 2135-2228） ----
    private unitTipRoot: Node | null = null;
    private unitTipOpacity: UIOpacity | null = null;
    private unitTipGfx: Graphics | null = null;
    /** tooltip 结构化行（tooltip.lua buildLayout 1111-1820）：标题图标/标题/4 属性行 */
    private unitTipTitleIcon: Sprite | null = null;
    private unitTipTitle: Label | null = null;
    private unitTipStatIcons: Sprite[] = [];
    private unitTipStatVals: Label[] = [];
    private unitTipT = 0;
    private unitTipKey = '';
    private sectionSprites: Record<string, Sprite> = {};
    private shopSectionSprites: Record<string, Sprite> = {};
    /** 区段图标亮/暗两套贴图（原版 render.lua 1247-1264：当前页签亮，其余暗） */
    private sectionFrames: Record<string, { lit: SpriteFrame | null; dark: SpriteFrame | null }> = {};

    // ---- 选关界面（原版 mainmenu.lua drawStageSelectOverlay） ----
    private stageRoot: Node | null = null;
    private stageDiffRoot: Node | null = null;
    private stageCardArts: Sprite[] = [];
    private stageCardTitles: Label[] = [];
    private stageCardShake: number[] = [0, 0, 0];
    private stageDiffCards: Sprite[] = [];
    private stageDiffLocks: Sprite[] = [];
    private stageDiffTitle: Sprite | null = null;
    private stageDiffTitleFrames: (SpriteFrame | null)[] = [null, null, null];
    private stageBackSprite: Sprite | null = null;
    /** 选关界面的「无尽模式」入口（原版开始游戏第二项 ENDLESS） */
    private stageEndlessBtn: Sprite | null = null;
    private stageEndlessLabel: Label | null = null;
    /** 本局模式（campaign / endless），供 HUD 与结算判断 */
    private runMode: 'campaign' | 'endless' = 'campaign';
    private stageWinY = -360;
    private stageWinV = 0;
    private stageDiffY = 360;
    private stageDiffV = 0;
    private stageDiffActive = false;

    private resultTimer = 0;

    // ---- 表现层（第 7 轮）：全部载体来自 main.scene 的 FxLayer，代码只改属性 ----
    private fxGfx: Graphics | null = null;
    private fxFlashSprite: Sprite | null = null;
    private fxFloatNodes: Node[] = [];
    private fxFloatLabels: Label[] = [];
    private fxTooltipNode: Node | null = null;
    private fxTooltipTitle: Label | null = null;
    private fxTooltipBody: Label | null = null;
    private bfOrigin: Vec3 = new Vec3();       // Battlefield 在 Content 中的位置
    private coinAnchor: Vec3 = new Vec3();     // 金币数字位置，供 +N 飘字用
    private lastTooltipKey = '';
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
        this.setupScreenPostProcess();   // 全局后期（原版 postprocess_v4）
        this.captureSceneText(); // 记录静态英文原文，供切换语言时整体重译
        this.loadAssets();   // cleanFrame 统一规避 trimType:auto 放大
        this.bindEvents();   // 事件总线订阅

        this.refreshEconomy();
        this.refreshGrid();
        this.refreshProgression();
        this.refreshQuests();
        this.refreshMarks();
        // 原版启动进入主菜单（ui.screen='menu'），PLAY 后再进选关 / 开局
        if (menuSystem.screen === 'menu') this.showScreen('MainMenu');
        this.applyLanguage();
    }

    update(dt: number): void {
        gameManager.update(dt);
        if (this.hitSoundCd > 0) this.hitSoundCd = Math.max(0, this.hitSoundCd - dt);
        tutorialSystem.update(dt);
        this.refreshTutorialOverlay();
        this.maybeOpenPendingCore();
        if (this.activePanel === 'MainMenu' || this.activePanel === 'StageSelect') this.updateMainMenu(dt);
        if (this.activePanel === 'StageSelect') this.updateStageSelect(dt);
        if (this.activePanel === 'ShopPanel') this.updateShop(dt);
        if (this.activePanel === 'CoreSelectPanel') this.updateCoreSelect(dt);
        if (this.activePanel === 'SettingsPanel' || this.settingsOpen) this.updateSettings(dt);
        // ESC 文本按钮只在可玩的局内画面显示（任何模态/面板遮挡时都隐藏，不能盖在吸收界面上）
        if (this.escButtonNode) {
            const want = !this.activePanel && !this.settingsOpen && this.panelMode === 'none'
                && !this.pauseOpen
                && !(this.absorbConfirmRoot && this.absorbConfirmRoot.active);
            if (this.escButtonNode.active !== want) this.escButtonNode.active = want;
        }
        this.updateItemBar(dt);
        this.updateItemInfoOverlay(dt);
        // 窗口尺寸变化时同步后期 RT / 全屏 quad（只在尺寸真的变了才重排版）
        {
            const vs = view.getVisibleSize();
            if (vs.width !== this.postQuadW || vs.height !== this.postQuadH) this.layoutScreenPostProcess();
        }

        // 云层滚动：原版 speedPx=4；纹理 380x130 左右半完全相同，190 宽窗口滑动即无缝平铺
        this.cloudOffset = (this.cloudOffset + dt * 4) % 190;
        if (this.cloudFrame) {
            this.cloudFrame.rect = new Rect(Math.floor(this.cloudOffset), 0, 190, 130);
        }

        // 环境微动画：怪物头 idle 呼吸 + 绳子 sway
        // 原版 config.lua headIdle = { ampPx=1, freq=0.5 }；ropeMotion = { amplitudePx=2, periodSec=4, phaseStep=0.8 }
        // 主绳 index=0 → phase=basePhase(0.0)。偏移按虚拟像素整量化，与 1.5x 缩放下的像素感一致。
        this.ambientTime += dt;
        {
            const headAmp = 1, headFreq = 0.5;
            const ropeAmp = 2, ropePeriod = 4.0, ropePhase = 0.0;
            // 只算偏移，落位统一交给 applyJackpotShake（JACKPOT 抖动也在这里叠加）
            this.headBreathY = Math.round(headAmp * Math.sin(2 * Math.PI * headFreq * this.ambientTime));
            this.ropeSwayY = Math.round(ropeAmp * Math.sin((2 * Math.PI / ropePeriod) * this.ambientTime + ropePhase));
        }

        this.updateJackpot(dt);
        this.updateReels(dt);
        this.updateWinHighlight(dt);
        this.applyJackpotShake();

        // nudge 按钮按下态：0.12s 后切回 idle 帧（对应原版 nudgeBtnAnims）
        for (let i = 0; i < this.nudgeBtnAnim.length; i++) {
            if (this.nudgeBtnAnim[i] <= 0) continue;
            this.nudgeBtnAnim[i] += dt;
            if (this.nudgeBtnAnim[i] >= NUDGE_BTN_SEC) {
                this.nudgeBtnAnim[i] = 0;
                const sp = this.nudgeSprites[i];
                if (sp && this.nudgeIdleFrame) sp.spriteFrame = this.nudgeIdleFrame;
            }
        }

        // 战场单位序列帧：idle 0.15s/帧 4 帧循环；攻击帧交替独立 0.08s 计时
        // （回放期间 attackTimer 覆盖整场战斗，若用它驱动 idle 会让所有待机动作一起变成 0.08s → 观感过快）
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
                !this.simActive && this.battleIntroTimer <= 0 && this.activePanel !== 'ShopPanel';
        }
        // 有真实模拟帧时逐帧回放位置 / 动画 / 存活，否则回退到旧的固定节拍演出
        if (this.simActive) {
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
            this.collectShadows();
        }
        // 层级：站得越靠下（y 小）越靠前，盖住上方的单位（原版按 y 深度绘制）
        this.sortUnitLayers();
        // 吸收模式：火焰人按钮动画 + 边框呼吸 + 冷却
        this.updateAbsorbMode(dt);
        // 战备状态推进 + 就绪图标两态（闭眼/睁眼）。【用户需求改版】无倒计时：
        // 图标常显睁眼（可点击）态，点击后进入 fading 再开战。
        this.updatePrepTimer(dt);
        if (this.battleReadySprite) {
            const open = this.prepTimerState === 'fading';
            const f = open ? this.prepReadyClosedFrame : this.prepReadyOpenFrame;
            if (f && this.battleReadySprite.spriteFrame !== f) this.battleReadySprite.spriteFrame = f;
        }
        // 超员：slotbackground 红色闪烁 + 自动进入吸收模式（main.lua 15098-15128）
        this.updateOverCap(dt);
        // 金币不足拒绝反馈：机身横抖 + 价格数字酒红脉冲（main.lua 15574-15589 / 11686-11701）
        this.updateGoldDeny(dt);
        // 角色 hover 属性面板（tooltip.lua pickCandidate/infoFromRoster）
        this.updateUnitTooltip(dt);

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
                this.showArmy(this.pendingArmy || []);
                this.pendingArmy = null;
                this.hideEnemyPreview();
                this.battleLabel.string = '';
            }
        }

        // 拉杆 one-shot 动画（main.lua 16486 / 19194）：点击触发，7 帧 x 0.08s 播完立刻回 idle 帧。
        // 铁律：不能挂在 spin.active 上循环播放，否则一次旋转会循环 2~3 轮（表现为「播两次」）。
        if (this.stickSprite && this.stickSheet.length > 1) {
            if (this.stickPlaying) {
                this.stickAnimT += dt;
                while (this.stickAnimT >= STICK_FRAME_SEC) {
                    this.stickAnimT -= STICK_FRAME_SEC;
                    this.stickFrame++;
                    if (this.stickFrame >= this.stickSheet.length) {
                        this.stickPlaying = false;
                        this.stickFrame = 0;
                        this.stickAnimT = 0;
                        break;
                    }
                }
                this.stickSprite.spriteFrame = this.stickSheet[this.stickFrame];
            } else if (this.stickSprite.spriteFrame !== this.stickSheet[0]) {
                this.stickSprite.spriteFrame = this.stickSheet[0];
            }
        }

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
                this.showGameOver(gameManager.gameClear === true);
            }
        }

        // 波间三选一延后到 60Hz 战斗回放 + 开战演出都结束再弹，避免盖住结算徽章。
        // 通关 / 失败时结局面板优先，这一次波间奖励展示直接丢弃。
        if (this.pendingIntermission && !this.simActive &&
            this.battleIntroTimer <= 0 && this.endingDelay <= 0) {
            const p = this.pendingIntermission;
            this.pendingIntermission = null;
            if (!gameManager.gameOver && !gameManager.gameClear) this.showIntermission(p);
        }

        // 表现层最后统一推进 / 渲染，保证阴影跟随本帧战场单位位置
        this.updateGameOver(dt);
        this.updateFx(dt);
    }

    /**
     * 表现层每帧：推进纯逻辑状态 → 单向映射到 FxLayer 场景节点。
     * 不 new Node / addComponent；Graphics 每帧 clear() 后重画阴影、彩带与暗角。
     */
    private updateFx(dt: number): void {
        fxSystem.update(dt);

        // 1) 屏幕震动：只平移 Content（FxLayer 是其子节点，会一起抖），静止时归零
        //    spinImpact（旋转启动整屏冲击）+ winScreen（中奖整屏微震）叠加在 fxSystem 战斗震动之上，三者共存不互相覆盖
        if (this.content) this.content.setPosition(
            fxSystem.shakeX + this.spinImpactX + this.winScreenX,
            fxSystem.shakeY + this.spinImpactY + this.winScreenY, 0);

        // 2) 金币数字跳动 + 缩放脉冲
        this.coinsLabel.string = fxSystem.coinText();
        const cp = 1 + fxSystem.coinPop * 0.28;
        this.coinsLabel.node.setScale(cp, cp, 1);

        // 3) 全屏闪光
        if (this.fxFlashSprite) {
            const a = Math.round(255 * fxSystem.flashA);
            const on = a > 0;
            this.fxFlashSprite.node.active = on;
            if (on) {
                this.fxFlashSprite.color = new Color(
                    fxSystem.flashR, fxSystem.flashG, fxSystem.flashB, a);
            }
        }

        // 4) 飘字：12 个固定 Label 槽位
        for (let i = 0; i < FX_FLOAT_SLOTS; i++) {
            const f = fxSystem.floats[i];
            const n = this.fxFloatNodes[i];
            const lb = this.fxFloatLabels[i];
            if (!n || !lb) continue;
            if (!f || !f.active) { if (n.active) n.active = false; continue; }
            if (!n.active) n.active = true;
            n.setPosition(f.x, f.y, 0);
            const s = f.scale;
            n.setScale(s, s, 1);
            lb.string = f.text;
            const alpha = Math.round(255 * fxSystem.floatAlpha(f));
            lb.color = new Color(f.r, f.g, f.b, alpha);
        }

        // 5) 单位阴影：从当前可见槽位采集，Battlefield 局部坐标 → Content 坐标
        this.collectShadows();
        this.renderFxGraphics();

        // 6) 长按 tooltip
        this.renderFxTooltip();
    }

    /** 单位脚下椭圆阴影（原版 render.lua 的 unit shadow，用 Graphics.ellipse 近似） */
    private collectShadows(): void {
        // FxLayer 是 Content 的最后一个子节点，渲染在所有模态面板之上；
        // 面板（结算/波间/商店等）打开时若继续画阴影，暗色椭圆会叠在面板上
        //（用户报告「战斗结束后影子的显示在界面上方」）→ 打开面板期间停画。
        if (this.activePanel) {
            fxSystem.setShadows([]);
            if (this.unitShadowGfx) this.unitShadowGfx.clear();
            return;
        }
        const out: FxShadow[] = [];
        for (let i = 0; i < this.allySlots.length; i++) {
            const s = this.allySlots[i];
            if (!s.node.active) continue;
            if (s.sp && s.sp.color.a < 200) continue;   // 死亡淡出中不再投影
            const p = s.node.getPosition();
            out.push({
                x: this.bfOrigin.x + p.x,
                y: this.bfOrigin.y + p.y - 27,
                rx: 20, ry: 6, alpha: 0.85,
            });
        }
        for (let i = 0; i < this.enemySlots.length; i++) {
            const s = this.enemySlots[i];
            if (!s.node.active) continue;
            if (s.sp && s.sp.color.a < 200) continue;   // 战死淡出中的敌人不留影子
            const p = s.node.getPosition();
            out.push({
                x: this.bfOrigin.x + p.x,
                y: this.bfOrigin.y + p.y - 27,
                rx: 18, ry: 5.5, alpha: 0.8,
            });
        }
        fxSystem.setShadows(out);
        // 影子画在同父节点（Battlefield）的独立图层，坐标转成战场局部：保证在角色之下
        const sg = this.unitShadowGfx;
        if (sg) {
            sg.clear();
            const ox = this.bfOrigin ? this.bfOrigin.x : 0;
            const oy = this.bfOrigin ? this.bfOrigin.y : 0;
            for (let i = 0; i < out.length; i++) {
                const s = out[i];
                sg.fillColor = new Color(12, 8, 18, Math.round(95 * s.alpha));
                sg.ellipse(s.x - ox, s.y - oy, s.rx, s.ry);
                sg.fill();
            }
        }
    }

    private renderFxGraphics(): void {
        const g = this.fxGfx;
        if (!g) return;
        g.clear();


        // a2) 战斗单位血条（ui/render.lua _drawBar：20x4、前景内缩 1px、三档色、背景 α0.6）
        const bars = this.hpBars;
        for (let i = 0; i < bars.length; i++) {
            const b = bars[i];
            g.fillColor = new Color(34, 34, 34, 153);
            g.rect(b.x, b.y, HPBAR_W, HPBAR_H);
            g.fill();
            const fw = Math.max(0, Math.round(HPBAR_W * b.frac));
            if (fw > HPBAR_INSET * 2) {
                g.fillColor = hpBarColor(b.frac);
                g.rect(b.x + HPBAR_INSET, b.y + HPBAR_INSET,
                    fw - HPBAR_INSET * 2, HPBAR_H - HPBAR_INSET * 2);
                g.fill();
            }
        }

        // a3) 空中投射物：远程箭矢（沿飞行方向的短线） / Boss 弹道（更粗更亮）。
        // 高度基准与单位一致（原版投射物按单位中心 (x,y) 绘制，不加额外的抬高偏移）。
        const prs = this.simProjectiles;
        for (let i = 0; i < prs.length; i++) {
            const pr = prs[i];
            const v = this.simToView(pr.x, pr.y);
            const px = this.bfOrigin.x + v.cx;
            const py = this.bfOrigin.y + v.cy;
            if (pr.kind === 1) {
                g.fillColor = new Color(255, 180, 90, 255);
                g.circle(px, py, 3.5);
                g.fill();
                continue;
            }
            // 方向：用上一帧的投射物位置（sim 坐标）反推，缺少历史时按水平向右处理
            const prev = this.projTrail[String(pr.id)];
            let dx = 1, dy = 0;
            if (prev) {
                const pv = this.simToView(prev.x, prev.y);
                let ex = v.cx - pv.cx;
                let ey = v.cy - pv.cy;
                const len = Math.sqrt(ex * ex + ey * ey);
                if (len > 0.01) { dx = ex / len; dy = ey / len; }
            }
            // 对齐原版 stinger_needle / HumanArrow 渲染（render.lua 8693-8719）：
            // 杆线沿飞行方向、深绿箭头三角在飞行前端，尾部留白杆。
            const L = 11;
            const tipX = px + dx * L * 0.55, tipY = py + dy * L * 0.55;
            const tailX = px - dx * L * 0.45, tailY = py - dy * L * 0.45;
            const nx = -dy, ny = dx;
            g.fillColor = new Color(56, 107, 41, 255);      // (0.22,0.42,0.16) 箭头
            g.moveTo(tipX, tipY);
            g.lineTo(tailX + nx * 1.6, tailY + ny * 1.6);
            g.lineTo(tailX - nx * 1.6, tailY - ny * 1.6);
            g.close();
            g.fill();
            g.lineWidth = 1;
            g.strokeColor = new Color(219, 224, 211, 255);  // (0.86,0.88,0.83) 白杆
            g.moveTo(tailX, tailY);
            g.lineTo(tipX - dx * 2, tipY - dy * 2);
            g.stroke();
        }

        // 投射物历史位置（下一帧算飞行方向用）；不在本帧列表里的直接清掉
        const seen: Record<string, boolean> = {};
        for (let i = 0; i < prs.length; i++) {
            const pr = prs[i];
            const k = String(pr.id);
            seen[k] = true;
            this.projTrail[k] = { x: pr.x, y: pr.y };
        }
        for (const k in this.projTrail) {
            if (!seen[k]) delete this.projTrail[k];
        }

        // a4) boss 血条（render.lua _drawBattlefieldBossHpOverlay 9494-9573）：
        // 【用户需求改版】boss 波开战立即显示（去掉 waveLabel 5s 延迟），位置下移避免顶到战场边。
        // 长条 228x8 居中于战场上部，底 (26,26,26,0.70) / 红填充 / 名称在条上方 gap 10。
        {
            const showBoss = this.simActive && (gameManager.wave % 10) === 0 && this.bossBarMax > 0;
            if (this.bossBarLabel) this.bossBarLabel.node.active = showBoss;
            if (showBoss) {
                const W = Math.max(60, Math.floor(BATTLE_W * 0.60 + 0.5));   // area.w*0.60 = 228
                const H = 8;
                const cx = this.bfOrigin.x;
                const cy = this.bfOrigin.y + 95;    // 原版按 area 顶部下 10px；用户反馈过高，下移到 35px
                const frac = Math.max(0, Math.min(1, this.bossBarHp / this.bossBarMax));
                g.fillColor = new Color(26, 26, 26, 178);
                g.rect(cx - W / 2, cy - H / 2, W, H);
                g.fill();
                const fw = Math.max(0, Math.floor(W * frac + 0.5));
                if (fw > 2) {
                    g.fillColor = new Color(255, 0, 0, 255);
                    g.rect(cx - W / 2 + 1, cy - H / 2 + 1, fw - 2, H - 2);
                    g.fill();
                }
                this.bossBarLabel.node.setPosition(cx, cy + H / 2 + 12, 0);
                this.bossBarLabel.string = enemyDisplayName(this.bossBarKind);
            }
        }

        // a5) 【用户需求改版】战备倒计时红环已随倒计时一并移除（不再自动开战）。

        // b) 中奖彩带：翻滚用小矩形的长宽变化近似（Graphics.fillRect 不带旋转）
        const ps = fxSystem.particles;
        for (let i = 0; i < ps.length; i++) {
            const p = ps[i];
            if (!p.active) continue;
            const a = fxSystem.particleAlpha(p);
            const sz = fxSystem.particleSize(p);
            g.fillColor = new Color(p.r, p.g, p.b, Math.round(255 * a));
            g.fillRect(p.x - sz.w / 2, p.y - sz.h / 2, sz.w, sz.h);
        }

        // c0) 常驻微暗角（postprocess_v4 VIGNETTE_INTENSITY=0.15，全屏常驻，平滑径向渐变）
        //     原版对整屏做后处理：边框最暗（≈15%），向中心平滑升至 ≈1%。与受击红闪独立叠加。
        {
            const halfW = LUA_W / 2, halfH = LUA_H / 2;
            const maxInset = Math.min(halfW, halfH);
            const step = 3;
            const ringsD = Math.floor(maxInset / step);
            const baseA = 38;   // 0.15 * 255
            for (let k = 0; k < ringsD; k++) {
                const inset = k * step;
                const t = step;
                const x = -halfW + inset;
                const y = -halfH + inset;
                const w = LUA_W - 2 * inset;
                const h = LUA_H - 2 * inset;
                if (w <= 2 * t || h <= 2 * t) continue;
                // vig = sqrt(15 * sx*(1-sx)*sy*(1-sy))，取环形上最暗代表点（边中点 / 角）使角更暗
                const syE = halfH > 0 ? inset / halfH : 1;
                const vigEdge = Math.sqrt(Math.max(0, 15 * 0.25 * syE * (1 - syE)));
                const sxC = LUA_W > 0 ? inset / LUA_W : 1;
                const syC = halfH > 0 ? inset / halfH : 1;
                const vigCorner = Math.sqrt(Math.max(0, 15 * sxC * (1 - sxC) * syC * (1 - syC)));
                const vig = Math.min(vigEdge, vigCorner);
                const a = Math.round(baseA * (1 - vig));
                if (a <= 0) continue;
                g.fillColor = new Color(8, 6, 12, a);
                g.fillRect(x, y, w, t);                     // 上边框
                g.fillRect(x, y + h - t, w, t);             // 下边框
                g.fillRect(x, y + t, t, h - 2 * t);         // 左边框（中段，避开角落）
                g.fillRect(x + w - t, y + t, t, h - 2 * t); // 右边框（中段，避开角落）
            }
        }

        // c) 受击暗角：平滑径向渐变（多层矩形环无重叠平铺，近似后处理 v4 的 vignette）
        //    原版 6 圈硬边（t=8）可见带状分层；改为细环（step=2）+ 幂次衰减消除硬边。
        const v = fxSystem.vignette;
        if (v > 0) {
            const halfW = LUA_W / 2, halfH = LUA_H / 2;
            const maxInset = 60;        // 暗角向内厚度（与原 6×8=48 接近）
            const step = 2;             // 每环 2px，足够平滑
            const rings = Math.floor(maxInset / step);
            for (let k = 0; k < rings; k++) {
                const inset = k * step;
                const t = step;
                const x = -halfW + inset;
                const y = -halfH + inset;
                const w = LUA_W - 2 * inset;
                const h = LUA_H - 2 * inset;
                // 归一化距离：inset=0 在边缘（最暗），inset=maxInset 在中心（透明）
                const dn = inset / maxInset;
                const fall = (1 - dn) * (1 - dn);   // 平滑幂次衰减
                const a = Math.round(48 * v * fall);
                if (a <= 0) continue;
                g.fillColor = new Color(120, 20, 26, a);
                g.fillRect(x, y, w, t);                     // 上边框
                g.fillRect(x, y + h - t, w, t);             // 下边框
                g.fillRect(x, y + t, t, h - 2 * t);         // 左边框（中段，避开角落）
                g.fillRect(x + w - t, y + t, t, h - 2 * t); // 右边框（中段，避开角落）
            }
        }
    }

    private renderFxTooltip(): void {
        if (!this.fxTooltipNode || !this.fxTooltipTitle || !this.fxTooltipBody) return;
        const key = fxSystem.tooltipKey;
        const info = fxSystem.tooltip();
        const on = !!info;
        if (this.fxTooltipNode.active !== on) this.fxTooltipNode.active = on;
        if (!on) { this.lastTooltipKey = ''; return; }
        // 避免每帧重写 Label.string 触发重排
        if (this.lastTooltipKey !== key) {
            this.lastTooltipKey = key;
            this.fxTooltipTitle.string = t(info!.title);
            this.fxTooltipBody.string = t(info!.body);
        }
        // 卡片跟随长按节点，并夹在 640x360 内容区内
        const w = 216, h = 64;
        let x = fxSystem.tooltipX;
        let y = fxSystem.tooltipY + 44;
        x = Math.max(-LUA_W / 2 + w / 2 + 4, Math.min(LUA_W / 2 - w / 2 - 4, x));
        y = Math.max(-LUA_H / 2 + h / 2 + 4, Math.min(LUA_H / 2 - h / 2 - 4, y));
        this.fxTooltipNode.setPosition(x, y, 0);
    }

    /** 卷轴滚动：每列未停止时快速轮换符号，停止后显示 finalSymbols 并带回弹 */
    private updateReels(dt: number): void {
        const sm = gameManager.slot;
        const reels = sm.reels;
        // 旋转启动冲击检测：active 上升沿触发整屏 thump（config spinImpact）
        if (sm.spin.active && !this.prevSpinActive) {
            this.spinImpactT = SPIN_IMPACT_DUR;
        }
        this.prevSpinActive = sm.spin.active;
        // 旋转中垂直抖动（config spinShake：双频混合、vertical-only）——原版只抖动
        // 符号区（drawGrid 的 baseX/baseY 加 spinShake），老虎机贴图本身不跟着上下走。
        const spinT = sm.spin.t;
        let shakeY = 0;
        if (sm.spin.active) {
            shakeY = SPIN_SHAKE_AMP * (
                SPIN_SHAKE_MIXA * Math.sin(2 * Math.PI * SPIN_SHAKE_FA * spinT) +
                (1 - SPIN_SHAKE_MIXA) * Math.sin(2 * Math.PI * SPIN_SHAKE_FB * spinT + SPIN_SHAKE_PB)
            );
        }
        this.reelShakeY = shakeY;
        for (let c = 0; c < 3; c++) {
            const spinning = !!(reels[c] && reels[c].spinning && sm.spin.active);
            // 原版 slot.lua 1000-1015：减速剩余 <=0.15 格时就启动 hit 回弹（不是等停稳再弹）
            const rcCol: any = reels[c];
            if (spinning && rcCol && !this.colHitStarted[c]) {
                const oNow = this.reelPosAt(rcCol);
                const left = (Number(rcCol.target) || 0) - oNow;
                if (left <= 0.15) {
                    this.colImpact[c] = 0.0001;
                    this.colHitStarted[c] = true;
                }
            }
            // 本列刚停稳（兜底：若上面没触发，停稳瞬间也弹一次）
            if (this.colWasSpinning[c] && !spinning && !this.colHitStarted[c]) {
                this.colImpact[c] = 0.0001;
            }
            if (spinning && !this.colWasSpinning[c]) {
                this.reelSeed[c] = Math.floor(Math.random() * ROLL_SYMBOLS.length);
                this.colHitStarted[c] = false;
                // 记录起转前的三个符号（此刻 sm.grid 还是上一轮结果）
                this.reelPrev[c] = [
                    (sm.grid && sm.grid[0] && sm.grid[0][c]) || '',
                    (sm.grid && sm.grid[1] && sm.grid[1][c]) || '',
                    (sm.grid && sm.grid[2] && sm.grid[2][c]) || '',
                ];
            }
            this.colWasSpinning[c] = spinning;
            this.stepReelHit(c, dt);
            const hitOff = this.colHitOff[c];
            // nudge：applyNudge 把整列「下推」一格（row0 补新符号，原 row0→row1、row1→row2）。
            // Cocos y 向上，符号要从各自上方一格滑到新位置必须用 +CELL；
            // 写成 -CELL 会变成从下往上滚，与下推语义相反（用户反馈的「方向反了」）。
            let ny = 0;
            if (this.nudgeSlide[c] > 0) {
                this.nudgeSlide[c] += dt;
                if (this.nudgeSlide[c] >= NUDGE_SLIDE_SEC) {
                    this.nudgeSlide[c] = 0;
                } else {
                    const p2 = 1 - this.nudgeSlide[c] / NUDGE_SLIDE_SEC;
                    ny = CELL * p2 * p2;
                }
            }
            // 连续滚动：旋转期间由裁剪列接管该列符号，符号格隐藏（原版 scissor + rc.pos）
            this.updateReelScroll(c, spinning);
            const reelOn = this.reelVisible[c];
            for (let r = 0; r < 3; r++) {
                const sp = this.cellIcons[r * 3 + c];
                if (!sp) continue;
                if (sp.node.active === reelOn) sp.node.active = !reelOn;
                if (reelOn) continue;
                let sym: string | null;
                if (spinning) {
                    const k = Math.floor(sm.spin.t * 18 + r * 3 + c * 5) % ROLL_SYMBOLS.length;
                    sym = ROLL_SYMBOLS[k];
                } else if (sm.spin.active) {
                    // 本列已停、其他列还在转：显示本列最终结果
                    sym = (reels[c] && reels[c].finalSymbols[r]) || (sm.grid && sm.grid[r][c]) || null;
                } else {
                    // 完全停稳（含 nudge 之后）：一律以 grid 为准
                    sym = (sm.grid && sm.grid[r][c]) || null;
                }
                sp.spriteFrame = sym ? (this.frames[sym] || null) : null;
                sp.node.setPosition(sp.node.getPosition().x,
                    this.cellBaseY[r * 3 + c] - hitOff + ny + shakeY - this.jackpotShakeY, 0);
            }
        }

        // 旋转启动整屏冲击：衰减包络叠加到 Content（不覆盖 fxSystem 战斗震动通道）
        this.spinImpactX = 0;
        this.spinImpactY = 0;
        if (this.spinImpactT > 0) {
            this.spinImpactT -= dt;
            if (this.spinImpactT < 0) this.spinImpactT = 0;
            const k = this.spinImpactT / SPIN_IMPACT_DUR;     // 1 → 0
            const env = k * k;                                 // 衰减包络
            const osc = Math.sin(2 * Math.PI * SPIN_IMPACT_FREQ * (SPIN_IMPACT_DUR - this.spinImpactT));
            this.spinImpactY = SPIN_IMPACT_AMP * env * osc;
        }
    }

    /**
     * 每列一个裁剪窗口（Mask GRAPHICS_RECT）+ 5 个符号精灵：
     * 原版 drawGrid 用 scissor 裁列、用 rc.pos 连续位移，符号是「滚」过去的，
     * 而不是本项目旧实现的「原地换贴图」。窗口盖在 cell 行之上，旋转时接管该列。
     */
    private buildReelColumns(root: Node): void {
        const h = 3 * CELL;
        for (let c = 0; c < 3; c++) {
            const cellTop = this.cellIcons[c] ? this.cellIcons[c].node : null;
            const cellMid = this.cellIcons[3 + c] ? this.cellIcons[3 + c].node : null;
            if (!cellTop || !cellMid) continue;
            const node = this.makeUINode(root, 'reelCol' + c, CELL, h,
                cellTop.getPosition().x, cellMid.getPosition().y);
            const mask = node.addComponent(Mask);
            mask.type = Mask.Type.GRAPHICS_RECT;
            const syms: Sprite[] = [];
            for (let i = 0; i < REEL_COLS_PER_WINDOW; i++) {
                syms.push(this.makeUISprite(node, 'reelSym' + i, SYMBOL_DRAW, SYMBOL_DRAW, 0, 0));
            }
            node.active = false;
            // 与符号格同层（cell8 之后），不要盖住 HUD / 面板
            const lastCell = this.cellIcons[8] ? this.cellIcons[8].node : cellMid;
            node.setSiblingIndex(lastCell.getSiblingIndex() + 1);
            this.reelCols.push({
                root: node, syms: syms,
                baseX: cellTop.getPosition().x, baseY: cellMid.getPosition().y,
            });
        }
    }

    /** 原版 slot.lua 787-832：停稳 hit 回弹（落定下坠挤压 → 回弹横向 squash → 收平） */
    private stepReelHit(c: number, dt: number): void {
        const t = this.colImpact[c];
        if (t <= 0) {
            this.colHitOff[c] = 0;
            this.colHitSx[c] = 1;
            this.colHitSy[c] = 1;
            return;
        }
        const dur = REEL_HIT_SEC;
        const u = Math.min(1, t / dur);
        const amp = REEL_HIT_AMP_CELL * CELL;
        let off = 0, sx = 1, sy = 1;
        if (u < 0.3) {
            const k = u / 0.3;
            const e = k * k;
            off = amp * e;
            const sq = 0.20 * e;
            sx = 1 + sq * 0.5;
            sy = 1 - sq;
        } else if (u < 0.65) {
            const k = (u - 0.3) / 0.35;
            const e = 1 - Math.pow(1 - k, 3);
            const ov = Math.sin(k * Math.PI) * 0.15;
            off = amp * (1 - e) - ov * amp;
            const sq = 0.23 * (1 - k);
            sx = 1 - sq;
            sy = 1 + sq * 0.4;
        }
        this.colHitOff[c] = off;
        this.colHitSx[c] = sx;
        this.colHitSy[c] = sy;
        if (t >= dur) {
            this.colImpact[c] = 0;
            this.colHitOff[c] = 0;
            this.colHitSx[c] = 1;
            this.colHitSy[c] = 1;
        } else {
            this.colImpact[c] = t + dt;
        }
    }

    /** 推动列偏移并绘制窗口内符号（原版 slot.lua 916-1050：加速/匀速/匀减速/settle 的解析式位置） */
    private updateReelScroll(c: number, spinning: boolean): void {
        const col = this.reelCols[c];
        if (!col) return;
        const sm = gameManager.slot;
        const rc: any = (sm.reels && sm.reels[c]) ? sm.reels[c] : null;
        // 视觉上是否滚动完全由 SlotMachine 的 spinning 决定（它已包含「减速 + settle」整段）
        if (!spinning || !rc) {
            if (this.reelVisible[c]) {
                this.reelVisible[c] = false;
                if (col.root.active) col.root.active = false;
            }
            return;
        }
        this.reelVisible[c] = true;
        if (!col.root.active) col.root.active = true;
        col.root.setPosition(col.baseX, col.baseY + this.reelShakeY - this.jackpotShakeY, 0);
        const o = this.reelPosAt(rc);
        const target = Number(rc.target) || 0;
        const finals: string[] = (Array.isArray(rc.finalSymbols) && rc.finalSymbols.length >= 3)
            ? rc.finalSymbols
            : [(sm.grid && sm.grid[0] && sm.grid[0][c]) || 'W',
                (sm.grid && sm.grid[1] && sm.grid[1][c]) || 'W',
                (sm.grid && sm.grid[2] && sm.grid[2][c]) || 'W'];
        const hitOff = this.colHitOff[c] || 0;         // 落定回弹（原版 hit.offset，正=向下）
        const hsx = this.colHitSx[c] || 1;
        const hsy = this.colHitSy[c] || 1;
        // 原版 yRow=(k-1)+offset（Lua y 向下）→ Cocos y 向上用 CELL-(k+o)*CELL
        const baseK = -Math.ceil(o) - 1;
        for (let i = 0; i < col.syms.length; i++) {
            const k = baseK + i;
            const sp = col.syms[i];
            sp.node.setPosition(0, CELL - (k + o) * CELL - hitOff, 0);
            sp.node.setScale(hsx, hsy, 1);
            const sym = this.reelSymbolAt(c, k, target, finals);
            sp.spriteFrame = sym ? (this.frames[sym] || null) : null;
        }
    }

    /** 原版 slot.lua 916-1050 的偏移解析式：加速(easeOutQuad) → 匀速 → 匀减速 → 停在整格 target */
    private reelPosAt(rc: any): number {
        const t = (gameManager.slot && gameManager.slot.spin) ? (Number(gameManager.slot.spin.t) || 0) : 0;
        const vmax = REEL_VMAX;
        const accel = REEL_ACCEL_SEC;
        const accelDist = vmax * accel * (2 / 3);
        const stopAt = Number(rc.stopAt) || 0;
        const posAtDecel = (typeof rc.posAtDecel === 'number' && isFinite(rc.posAtDecel))
            ? rc.posAtDecel : accelDist + vmax * Math.max(0, stopAt - accel);
        const target = Number(rc.target) || 0;
        const decelSec = Number(rc.decelSec) || 0;
        if (t <= 0) return 0;
        if (t < accel) {
            const u = t / accel;
            return vmax * accel * (u * u - (u * u * u) / 3);
        }
        if (t < stopAt) return accelDist + vmax * (t - accel);
        const decelDist = Math.max(0.001, target - posAtDecel);
        if (t < stopAt + decelSec) {
            const a = (vmax * vmax) / (2 * decelDist);
            const st = t - stopAt;
            const p = posAtDecel + vmax * st - 0.5 * a * st * st;
            return Math.max(posAtDecel, Math.min(target, p));
        }
        return target;
    }

    /** 滚动中的符号：落点 target 附近显示 finalSymbols，其余取符号池 */
    private reelSymbolAt(c: number, k: number, target: number, finals: string[]): string | null {
        const idx = k + Math.round(target);
        if (idx >= 0 && idx < finals.length) return finals[idx];
        // 起转位置（idx = target..target+2）沿用上一轮符号，保证第一帧不跳变
        const prev = this.reelPrev[c];
        const pi = idx - Math.round(target);
        if (prev && prev.length === 3 && pi >= 0 && pi <= 2 && prev[pi]) return prev[pi];
        const n = ROLL_SYMBOLS.length;
        return ROLL_SYMBOLS[(((k + this.reelSeed[c]) % n) + n) % n];
    }

    // ================= 坐标换算（仅中奖描边需要，其余几何全部在场景里） =================
    private ptPos(lx: number, ly: number): Vec3 {
        return new Vec3(lx - LUA_W / 2, LUA_H / 2 - ly, 0);
    }

    // ================= 场景绑定（可视化 UI · FAIL FAST） =================
    // 节点树 / 层级 / 位置 / 尺寸 / 组件类型 / 颜色 / 文案全部写在 assets/main.scene，
    // 可直接在 Cocos 编辑器里调整；本文件只按节点名取引用，绝不 new Node / addComponent 拼 UI。
    // 缺节点或缺组件立即抛错，避免静默退化成「少一块画面」却查不出原因。

    private mustNode(parent: Node, name: string): Node {
        const n = parent.getChildByName(name);
        if (!n) throw new Error(`[Main] main.scene missing node "${name}" under "${parent.name}"`);
        return n;
    }

    private mustSprite(n: Node): Sprite {
        const sp = n.getComponent(Sprite);
        if (!sp) throw new Error(`[Main] main.scene node "${n.name}" missing cc.Sprite`);
        sp.type = Sprite.Type.SIMPLE;
        sp.sizeMode = Sprite.SizeMode.CUSTOM;   // 与场景 _sizeMode:0 一致，显式兜底
        return sp;
    }

    private mustLabel(n: Node): Label {
        const lb = n.getComponent(Label);
        if (!lb) throw new Error(`[Main] main.scene node "${n.name}" missing cc.Label`);
        return lb;
    }

    /** 场景里的纯色块 / 按钮底：颜色已在场景中，运行时只需补一张 2x2 白图作为贴图 */
    private solidSprite(n: Node): Sprite {
        const sp = this.mustSprite(n);
        sp.spriteFrame = this.whiteFrame;
        return sp;
    }

    // ================= 全局后期（src/game/postprocess_v4.lua） =================
    /**
     * 原版每帧把 masterCanvas（窗口物理尺寸）整屏过一次 v4 shader：极轻暖色 tint、
     * 中心 ~0.995 / 四角 0.85 的软暗角、动态颗粒（±0.01）。
     * 这里用 RenderTexture 复刻：主相机渲染到 RT，PostCamera（priority 更高）把 RT 当成全屏
     * quad，用 effects/postprocess-v4.effect 采样后输出到屏幕。
     */
    private setupScreenPostProcess(): void {
        const camNode = this.node.getChildByName('Camera');
        const mainCam = camNode ? camNode.getComponent(Camera) : null;
        if (!mainCam) return;
        this.postMainCam = mainCam;

        const frame = new SpriteFrame();
        frame.packable = false;      // RT 不能被动态合图收走
        this.postFrame = frame;

        // 全屏 quad：挂在 Canvas 下居中，尺寸 = visibleRect（layoutScreenPostProcess 里同步）
        const quad = new Node('PostQuad');
        quad.layer = POST_LAYER;
        this.node.addChild(quad);
        quad.setPosition(0, 0, 0);
        quad.addComponent(UITransform).setAnchorPoint(0.5, 0.5);
        const sp = quad.addComponent(Sprite);
        sp.sizeMode = Sprite.SizeMode.CUSTOM;
        this.postQuad = quad;

        // 后期相机：与主相机同位（Canvas 中心 z=1000），铺满屏幕。
        // 注意 visibility 必须带上主相机的层：主相机渲染到 RT 后 window 没有 swapchain，
        // 引擎 UITransform.hitTest 会跳过它（ui-transform.ts 里 `camera.window && !swapchain` 分支），
        // 只认这个带 swapchain 的相机，否则全屏 UI 点击/拖拽全部失效。
        // 多出来的重复绘制被最后绘制的全屏 quad 完全盖住（quad 是 Canvas 的最后一个子节点）。
        const postNode = new Node('PostCamera');
        postNode.layer = POST_LAYER;
        this.node.addChild(postNode);
        postNode.setPosition(0, 0, 1000);
        const pc = postNode.addComponent(Camera);
        pc.projection = Camera.ProjectionType.ORTHO;
        pc.priority = mainCam.priority + 1;
        pc.visibility = mainCam.visibility | POST_LAYER;
        pc.near = 0;
        pc.far = 2000;
        pc.clearFlags = Camera.ClearFlag.SOLID_COLOR;
        pc.clearColor = new Color(20, 15, 22, 255);   // 与主相机清屏色一致
        this.postCamera = pc;

        this.layoutScreenPostProcess();   // 建 RT 并挂到主相机 / spriteFrame
        sp.spriteFrame = frame;

        resources.load('effects/postprocess-v4', EffectAsset, (err, eff) => {
            if (err || !eff || !this.postQuad || !this.postQuad.isValid) return;
            const mat = new Material();
            mat.initialize({ effectAsset: eff });
            const spr = this.postQuad.getComponent(Sprite);
            if (spr) spr.customMaterial = mat;
        });
    }

    /** RT（屏幕像素）/ 全屏 quad（visibleRect）/ 后期相机 orthoHeight 同步；尺寸没变直接返回 */
    private layoutScreenPostProcess(): void {
        const vs = view.getVisibleSize();
        const w = Math.max(1, vs.width);
        const h = Math.max(1, vs.height);
        const px = view.getVisibleSizeInPixel();
        const rw = Math.max(1, Math.round(px.width));
        const rh = Math.max(1, Math.round(px.height));
        if (this.postRT && this.postRT.width === rw && this.postRT.height === rh
            && w === this.postQuadW && h === this.postQuadH) return;

        this.postQuadW = w;
        this.postQuadH = h;
        if (this.postQuad) {
            const ut = this.postQuad.getComponent(UITransform);
            if (ut) ut.setContentSize(w, h);
        }
        if (this.postCamera) this.postCamera.orthoHeight = h / 2;

        // 原版 masterCanvas = 窗口物理尺寸：RT 直接取屏幕像素，清晰度与原版一致
        if (!this.postRT || this.postRT.width !== rw || this.postRT.height !== rh) {
            const rt = new RenderTexture();
            rt.reset({ width: rw, height: rh });
            this.postRT = rt;
            if (this.postMainCam) this.postMainCam.targetTexture = rt;
            // 换贴图对象才会触发 SpriteFrame 重算 rect / uv（同一对象 reset 不会刷新）
            if (this.postFrame) this.postFrame.texture = rt;
        }
    }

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
            this.shopMouse.set(v.x, v.y, 0);
            // 准备阶段拖拽吸收：鼠标移动不走节点 TOUCH_MOVE，用全局鼠标位置驱动，保证跟手
            if (this.dragIndex >= 0) this.dragAllyToContent(v.x, v.y);
            // 设置面板：hover / 滑条拖拽（原版 love.mousemoved）
            if (this.settingsOpen && this.settingsRoot) {
                const lx = v.x + LUA_W / 2;
                const ly = LUA_H / 2 - v.y;
                this.settingsMouse.set(lx, ly, 0);
                this.settingsPointerMove(lx, ly);
            }
        });
        // 鼠标松开：结束角色拖拽（鼠标下的 TOUCH_END 不可靠）
        input.on(Input.EventType.MOUSE_UP, () => {
            if (this.dragIndex >= 0) this.onAllyDragEnd(this.dragIndex, null);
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
        for (let i = 0; i < this.machineNodes.length; i++) {
            const nm = this.machineNodes[i];
            if (this.layerMap[nm]) this.slotShakeBaseY[nm] = this.layerMap[nm].node.getPosition().y;
        }
        // JACKPOT 抖动会整体平移这些层（原版 getJackpotShakeY 参与 slotbackground / rope /
        // monster / nudge / spinstick 的绘制 Y），先缓存基准坐标
        for (const nm of ['slotbackground', 'slotleftbackground', 'slotshadow', 'monsterbody',
            'monsterheadshadow', 'monsterhead', 'slotrope', 'nudge0', 'nudge1', 'nudge2', 'spinstick']) {
            const nd = root.getChildByName(nm);
            if (nd) {
                const pp = nd.getPosition();
                this.jackpotBasePos[nm] = { x: pp.x, y: pp.y };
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
            if (bfNames[i] === 'clouds') this.cloudSprite = sp;   // 单节点 UV 窗口滚动
        }
        this.battleLabel = this.mustLabel(this.mustNode(bf, 'battle_label'));
        this.resultSprite = this.mustSprite(this.mustNode(bf, 'result'));
        this.armyLabel = this.mustLabel(this.mustNode(bf, 'army_count'));
        this.solidSprite(this.mustNode(bf, 'army_bg'));

        for (let i = 0; i < UNIT_SLOTS; i++) {
            const an = this.mustNode(bf, 'ally' + i);
            const ap = an.getPosition();
            this.allySlots.push({
                node: an, sp: this.mustSprite(an), baseX: ap.x, baseY: ap.y, sym: 'W',
            });
            // 准备阶段拖拽吸收：把相邻单位拖到目标身上（原版 L3517-4055）
            const idx = i;
            an.on(Node.EventType.TOUCH_START, (e: any) => this.onAllyDragStart(idx, e));
            an.on(Node.EventType.TOUCH_MOVE, (e: any) => this.onAllyDragMove(idx, e));
            an.on(Node.EventType.TOUCH_END, (e: any) => this.onAllyDragEnd(idx, e));
            an.on(Node.EventType.TOUCH_CANCEL, () => this.onAllyDragCancel(idx));
            const en = this.mustNode(bf, 'enemy' + i);
            const ep = en.getPosition();
            // 敌人朝向：原版 enemy facing = -1（面向左侧友军），敌兵美术原生朝右，
            // 故水平镜像（scaleX = -1）使其面向左，对齐 battlefield.lua 10706-10711 的镜像逻辑。
            // 友军美术同样朝右、且位于左侧，正向朝右面向敌人，无需翻转。
            en.setScale(-1, 1, 1);
            this.enemySlots.push({
                node: en, sp: this.mustSprite(en), baseX: ep.x, baseY: ep.y, kind: '',
            });
        }
        // 战斗就绪图标第二态（倒计时走完 / fading 时睁眼，battleclock01）
        resources.load('textures/orig/icons/battlereadyicon/battleclock01/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.prepReadyOpenFrame = this.cleanFrame(f);
        });

        // 3) 3x3 符号网格（场景唯一命名 cell0..cell8，回弹基准 y 取节点初始位置）
        for (let i = 0; i < 9; i++) {
            const n = this.mustNode(root, 'cell' + i);
            this.cellIcons[i] = this.mustSprite(n);
            this.cellBaseY[i] = n.getPosition().y;
        }
        this.buildReelColumns(root);
        // 火焰人（吸收模式开关）：原版 main.lua 19207 fireman 按钮
        this.buildFiremanButton();
        this.buildAbsorbConfirm();
        this.buildUnitTooltip();
        this.buildUnitShadowLayer(root);
        this.buildEscButton();
        this.buildPauseOverlay();
        this.buildJackpotFx(root);

        // 4) 中奖连线描边层
        const hl = this.mustNode(root, 'winHighlight');
        const g = hl.getComponent(Graphics);
        if (!g) throw new Error('[Main] main.scene node "winHighlight" missing cc.Graphics');
        this.winGfx = g;

        // 5) nudge 按钮 / 摇杆
        for (let i = 0; i < 3; i++) {
            this.nudgeSprites[i] = this.mustSprite(this.mustNode(root, 'nudge' + i));
        }
        this.stickSprite = this.mustSprite(this.mustNode(root, 'spinstick'));

        // 6) 数字与提示
        this.coinsLabel = this.mustLabel(this.mustNode(root, 'coins'));
        this.coinAnchor = this.coinsLabel.node.getPosition();
        for (let i = 0; i < 5; i++) {
            this.waveLabels[i] = this.mustLabel(this.mustNode(root, 'wave' + i));
        }
        this.spinsLabel = this.mustLabel(this.mustNode(root, 'spins'));
        this.toastLabel = this.mustLabel(this.mustNode(root, 'toast'));

        // 7) 功能条 + 功能面板（纯色底需要白图；图标 / 文字在场景中）
        const barNames = ['btn_battle', 'btn_units', 'btn_quests', 'btn_marks'];
        for (let i = 0; i < barNames.length; i++) this.solidSprite(this.mustNode(root, barNames[i]));

        const panel = this.mustNode(root, 'FuncPanel');
        this.panelRoot = panel;
        this.solidSprite(this.mustNode(panel, 'panelBg'));
        for (let i = 0; i < SYMBOLS.length; i++) {
            this.unitRowIcons[i] = this.mustSprite(this.mustNode(panel, 'unit_icon_' + i));
            this.unitRows[i] = this.mustLabel(this.mustNode(panel, 'unit_row_' + i));
            this.solidSprite(this.mustNode(panel, 'unit_promote_' + i));
            this.solidSprite(this.mustNode(panel, 'unit_evolve_' + i));
        }
        this.questLabel = this.mustLabel(this.mustNode(panel, 'quest_label'));
        this.marksLabel = this.mustLabel(this.mustNode(panel, 'marks_label'));
        this.solidSprite(this.mustNode(panel, 'quest_claim'));
        this.solidSprite(this.mustNode(panel, 'marks_unlock'));

        this.bindSystemUI(root);
        this.buildMainMenuView();
        this.buildMainHudView(root);
        this.buildStageSelectView();
        this.buildShopView();
        this.buildItemBarView();
        this.buildGameOverView();
        this.buildSettingsView();
        this.buildCoreSelectView();
        this.bindFxUI(root);
        this.bindButtons(root, panel);
    }

    // ================= 主菜单复刻（src/ui/mainmenu.lua drawUI / drawBackground） =================
    // 原版主菜单是像素画合成：units-sheet(左 353×286) + goblins-sheet(右 166×286) 组成 519×286
    // 等比铺满 640×360 的动态背景；logo 160×60 放大 2.3 顶部居中；中间石板上三枚按钮贴图
    // PLAY/OPTION/QUIT（各 *2）；底部角落三个 32×32 图标 + 英文标签；右上角 originite 货币。
    // 场景里的占位节点全部隐藏，改由本方法按原版坐标重建（Cocos 坐标 = lua - 中心）。
    private buildMainMenuView(): void {
        const menu = this.systemPanels['MainMenu'];
        if (!menu) return;
        // 隐藏场景占位 UI（保留节点避免影响其它绑定）
        for (let i = 0; i < menu.children.length; i++) menu.children[i].active = false;

        // 背景等比：scale = max(640/519, 360/286) = 360/286
        const scale = 360 / 286;

        // 全屏点击拦截（避免穿透到下层老虎机 / 摇杆）
        const blocker = this.makeUINode(menu, 'menuBlocker', LUA_W, LUA_H, 0, 0);
        blocker.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });

        // 全屏不透明底：即使背景贴图有透明边，也不会透出下层游戏画面
        const backdrop = this.makeUISprite(menu, 'menuBackdrop', LUA_W, LUA_H, 0, 0);
        if (this.whiteFrame) backdrop.spriteFrame = this.whiteFrame;
        backdrop.color = new Color(16, 13, 20, 255);

        // 统一用「自然尺寸 + scale」：避免 sizeMode 在某些情况下把节点重置成贴图原尺寸导致背景铺不满
        const put = (key: string, name: string, nw: number, nh: number, x: number, y: number, s: number): Sprite => {
            const sp = this.makeUISprite(menu, name, nw, nh, x, y);
            sp.node.setScale(s, s, 1);
            this.menuSprites[key] = sp;
            return sp;
        };
        this.menuUnitsSprite = put('bgUnits', 'menuBgUnits', 353, 286, -104, 0, scale);
        this.menuGoblinsSprite = put('bgGoblins', 'menuBgGoblins', 166, 286, 223, 0, scale);

        // 云影 + 区域暗角（原版 menuBgShadowShader 只作用在背景图层上）
        resources.load('effects/menu-bg-shadow', EffectAsset, (err, eff) => {
            if (err || !eff) return;
            for (const sp of [this.menuUnitsSprite, this.menuGoblinsSprite]) {
                if (!sp) continue;
                const mat = new Material();
                mat.initialize({ effectAsset: eff });
                sp.customMaterial = mat;
            }
        });
        // 环境尘埃（原版 drawMainMenuDustOverlay：additive 光点簇 + 单像素浮尘）
        this.buildMenuDust(menu);

        this.menuLogoNode = put('logo', 'menuLogo', 160, 60, 0, 95, 2.3).node;
        this.menuLogoBaseY = 95;

        put('plate', 'menuPlate', 150, 133, 0, -17, 1);
        put('play', 'menuPlay', 45, 12, 0, 20, 2);
        put('option', 'menuOption', 62, 15, 0, -17, 2);
        put('quit', 'menuQuit', 42, 13, 0, -54, 2);

        // 底部角落条目（mainmenu.lua 4172-4282）：图标 + 标签整组缩放；
        // collection / achievement 在原版恒为锁定态（M.collectionLocked/achievementLocked = true），
        // 灰显 0.55、悬停弹「完整版中可用」提示、点击只抖不打开。—— 原版没有对应界面，别自行补。
        this.makeMenuCornerEntry(menu, 'upgrade', 'menuUpgrade', 'Upgrade', 'ui_upgrade', -62, -118, false);
        this.makeMenuCornerEntry(menu, 'collection', 'menuCollection', 'Collection', 'menu_collection', 4, -118, true);
        this.makeMenuCornerEntry(menu, 'achievement', 'menuAchievement', 'Achievement', 'menu_achievement', 66, -118, true);

        put('originite', 'menuOriginite', 16, 16, 272, 148, 1.5);
        this.menuAmountLabel = this.makeMenuLabel(menu, 'menuAmount', '0', 300, 148, 11);
        this.menuAmountLabel.horizontalAlign = Label.HorizontalAlign.RIGHT;
        this.menuAmountLabel.node.getComponent(UITransform)!.setAnchorPoint(1, 0.5);

        // 交互：PLAY→选关；OPTION→设置；QUIT→无（网页端不可退出）
        this.bindMenuButton('play', () => { this.showScreen('StageSelect'); this.refreshStageInfo(); });
        this.bindMenuButton('option', () => this.openSettings());
        this.bindMenuButton('quit', () => { /* 原版退出确认，网页端忽略 */ });

        // 测试开关：初始金币/精气 99999（点击切换，仅本次运行有效）
        const testLb = this.makeMenuLabel(menu, 'menuTestGold', 'TEST 99999: OFF', -300, 166, 10);
        testLb.node.getComponent(UITransform)!.setContentSize(160, 14);
        testLb.horizontalAlign = Label.HorizontalAlign.LEFT;
        testLb.node.getComponent(UITransform)!.setAnchorPoint(0, 0.5);
        testLb.node.setPosition(-300, 166, 0);
        testLb.color = new Color(150, 150, 160, 255);
        testLb.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.testGoldOn = !this.testGoldOn;
            testLb.string = 'TEST 99999: ' + (this.testGoldOn ? 'ON' : 'OFF');
            testLb.color = this.testGoldOn ? new Color(140, 230, 150, 255) : new Color(150, 150, 160, 255);
            if (this.testGoldOn) this.applyTestGold();
        });
        this.menuTestLabel = testLb;
        this.refreshMainMenuAmount();
        // 保证主菜单在 Content 最上层，避免 SysBar / HudExtras 透出
        if (menu.parent) menu.setSiblingIndex(menu.parent.children.length - 1);
    }

    private makeUINode(parent: Node, name: string, w: number, h: number, x: number, y: number): Node {
        const n = new Node(name);
        n.layer = this.content ? this.content.layer : 33554432;
        parent.addChild(n);
        const ut = n.addComponent(UITransform);
        ut.setContentSize(w, h);
        n.setPosition(x, y, 0);
        return n;
    }

    private makeUISprite(parent: Node, name: string, w: number, h: number, x: number, y: number): Sprite {
        const n = this.makeUINode(parent, name, w, h, x, y);
        const sp = n.addComponent(Sprite);
        sp.type = Sprite.Type.SIMPLE;
        sp.sizeMode = Sprite.SizeMode.CUSTOM;
        return sp;
    }

    private makeMenuLabel(parent: Node, name: string, text: string, x: number, y: number, size: number): Label {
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

    private setMenuSprite(key: string, sf: SpriteFrame): void {
        const sp = this.menuSprites[key];
        if (sp) sp.spriteFrame = sf;
        for (const entry of this.menuCorners) {
            if (entry.key === key) entry.baseFrame = sf;
        }
    }

    private bindMenuButton(key: string, cb: () => void): void {
        const sp = this.menuSprites[key];
        if (!sp) return;
        const n = sp.node;
        n.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.playClip('click');
            cb();
        });
        const base = n.scale.x;
        n.on(Node.EventType.MOUSE_ENTER, () => {
            this.playClip('hover');
            n.setScale(base * 1.06, base * 1.06, 1);
        });
        n.on(Node.EventType.MOUSE_LEAVE, () => n.setScale(base, base, 1));
    }

    /**
     * 主菜单底部角落条目（mainmenu.lua 359-444 / 4172-4282）：
     * 图标 32×32 ×1.5 居中，标签在其下 3px（idleIconH/2 + labelGapPx）居中；
     * 整组以图标中心为原点缩放（hover 1.3/1.15、press 1.05/1.15、松开回 1）。
     * locked = 原版 M.collectionLocked / M.achievementLocked（恒 true）：整组 alpha×0.55、
     * 悬停弹「完整版中可用」提示、点击只横向抖 0.28s 不打开界面。
     */
    private makeMenuCornerEntry(menu: Node, key: string, iconKey: string, name: string,
        labelKey: string, x: number, y: number, locked: boolean): void {
        const root = this.makeUINode(menu, 'menuCorner' + name, 48, 63, x, y);
        const icon = this.makeUISprite(root, 'menuCorner' + name + 'Icon', 32, 32, 0, 0);
        icon.node.setScale(1.5, 1.5, 1);
        this.menuSprites[iconKey] = icon;
        const label = this.makeMenuLabel(root, 'menuCorner' + name + 'Label',
            t(labelKey).toUpperCase(), 0, -33, 11);
        if (locked) root.addComponent(UIOpacity).opacity = 140;   // 0.55

        // 命中框：图标顶边 → 标签底（原版 hitBlock = max(iconW,textW) × iconH+gap+labelH）
        const hit = this.makeUINode(root, 'menuCorner' + name + 'Hit', 48, 63, 0, 24);
        hit.getComponent(UITransform)!.setAnchorPoint(0.5, 1);

        const entry: MenuCornerEntry = {
            key, labelKey, root, icon, label, hit, baseX: x, baseY: y,
            hover: false, press: false, scale: 1, shakeT: -1, locked,
            baseFrame: null, openFrame: null, hintAlpha: 0,
            hintGfx: null, hintLabel: null,
        };
        this.menuCorners.push(entry);
        this.resizeMenuCornerHit(entry);

        hit.on(Node.EventType.TOUCH_START, (e: any) => {
            if (e) e.propagationStopped = true;
            entry.press = true;
        });
        hit.on(Node.EventType.TOUCH_CANCEL, () => { entry.press = false; });
        hit.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            entry.press = false;
            this.playClip('click');
            if (entry.locked) {
                entry.shakeT = 0;      // 原版：锁定只抖（0.28s / amp 2.5 / freq 58）
                return;
            }
            this.openUpgrade();
        });

        if (locked) this.makeMenuCornerHint(menu, entry);
    }

    /** 命中框宽度随语言文案变化（max(图标 48, 文本宽)） */
    private resizeMenuCornerHit(entry: MenuCornerEntry): void {
        const w = Math.max(48, this.menuTextWidth(entry.label.string, 11));
        entry.hit.getComponent(UITransform)!.setContentSize(Math.ceil(w), 63);
    }

    /** 像素字体文本宽度估算（命中框 / 提示框尺寸用；CJK 全角≈字号，其余≈0.55 字号） */
    private menuTextWidth(s: string, size: number): number {
        let w = 0;
        for (let i = 0; i < s.length; i++) {
            const c = s.charCodeAt(i);
            w += c >= 0x2e80 ? size : size * 0.55;
        }
        return w;
    }

    /** 锁定提示：条目上方黑底小框（mainmenu.lua drawCornerLockedHint 2524-2569） */
    private makeMenuCornerHint(menu: Node, entry: MenuCornerEntry): void {
        const gfx = this.makeUINode(menu, 'menuCornerHint_' + entry.key, LUA_W, LUA_H, 0, 0)
            .addComponent(Graphics);
        entry.hintGfx = gfx;
        const n = this.makeUINode(menu, 'menuCornerHintText_' + entry.key, 200, 14, 0, 0);
        const lb = n.addComponent(Label);
        lb.fontSize = 11;
        lb.lineHeight = 12;
        lb.horizontalAlign = Label.HorizontalAlign.LEFT;
        lb.verticalAlign = Label.VerticalAlign.TOP;
        lb.color = new Color(242, 230, 199, 255);
        if (this.pixelFont) this.setUiFontLb(lb);
        n.getComponent(UITransform)!.setAnchorPoint(0, 1);
        entry.hintLabel = lb;
        gfx.node.active = false;
        n.active = false;
    }

    /**
     * 主菜单背景尘埃（mainmenu.lua 1665-1678 / 3841-3890）：
     * 30 个点，42% 是 3×3 additive 光点簇（中心/上下左右/斜角三层亮度），其余是单格浮尘；
     * 位置在 1280×720 空间漂移、越界回绕，绘制时 ×0.5 缩到 640×360 并横向循环补第二份。
     */
    private buildMenuDust(menu: Node): void {
        this.menuDustMotes = [];
        const root = this.makeUINode(menu, 'menuDust', LUA_W, LUA_H, 0, 0);
        const glowSprites: Sprite[] = [];
        const rnd = (): number => Math.random();
        for (let i = 0; i < MENU_DUST_MAX; i++) {
            const glow = rnd() < 0.42;
            const mote: MenuDustMote = {
                x: rnd() * MENU_DUST_SPACE_W,
                y: rnd() * MENU_DUST_SPACE_H,
                glow,
                phase: rnd() * Math.PI * 2,
                speedX: (glow ? (rnd() * 70 - 35) : (rnd() * 100 - 50)) / 10,
                speedY: (glow ? (rnd() * 30 - 15) : (rnd() * 40 - 20)) / 10,
                alpha: rnd() * 0.45 + (glow ? 0.35 : 0.22),
                t: rnd() * 100,
                cells: [],
            };
            // 原版 while(drawX < w)：startX-640 与 startX 两份
            const offs: Array<[number, number, number]> = glow
                ? [[0, 0, 0], [1, 0, 1], [-1, 0, 1], [0, 1, 1], [0, -1, 1],
                    [1, 1, 2], [-1, 1, 2], [1, -1, 2], [-1, -1, 2]]
                : [[0, 0, 0]];
            for (let copy = 0; copy < 2; copy++) {
                for (const o of offs) {
                    const n = this.makeUINode(root, 'dust', MENU_DUST_SIZE, MENU_DUST_SIZE, 0, 0);
                    n.getComponent(UITransform)!.setAnchorPoint(0, 1);
                    const sp = n.addComponent(Sprite);
                    sp.sizeMode = Sprite.SizeMode.CUSTOM;
                    sp.spriteFrame = this.whiteFrame;
                    if (glow) glowSprites.push(sp);
                    mote.cells.push({
                        node: n, sprite: sp, color: new Color(255, 255, 255, 255),
                        copy, ox: o[0], oy: o[1], kind: o[2],
                    });
                }
            }
            this.menuDustMotes.push(mote);
        }
        // 光点簇用加色材质（原版 blend 'add'）：effect 自带 blendState，运行时无需改 pipeline
        resources.load('effects/dust-add', EffectAsset, (err, eff) => {
            if (err || !eff) return;
            const mat = new Material();
            mat.initialize({ effectAsset: eff });
            for (const sp of glowSprites) sp.customMaterial = mat;
        });
    }

    private updateMenuDust(dt: number): void {
        if (!this.menuDustMotes.length) return;
        const A = MENU_DUST_SIZE;
        for (const mote of this.menuDustMotes) {
            mote.x += mote.speedX * dt;
            mote.y += mote.speedY * dt;
            mote.t += dt;
            if (mote.x < 0) mote.x = MENU_DUST_SPACE_W;
            else if (mote.x > MENU_DUST_SPACE_W) mote.x = 0;
            if (mote.y < 0) mote.y = MENU_DUST_SPACE_H;
            else if (mote.y > MENU_DUST_SPACE_H) mote.y = 0;

            const vx = Math.floor(mote.x);
            const vy = Math.floor(mote.y);
            const startX = (vx * 0.5) % LUA_W;
            const pY = Math.floor(vy * 0.5 + 0.5);
            const pulse = 0.52 + 0.48 * Math.sin(mote.t * 2.6 + mote.phase);
            const baseA = mote.glow ? Math.max(0.08, Math.min(1, mote.alpha * pulse)) : 0;
            const flatA = mote.glow ? 0
                : Math.max(0.06, Math.min(1, mote.alpha + Math.sin(mote.t * 2.0) * 0.1));

            for (const cell of mote.cells) {
                const dx = Math.floor(startX + cell.copy * LUA_W - LUA_W + 0.5);
                cell.node.setPosition(dx + cell.ox * A - LUA_W / 2,
                    LUA_H / 2 - (pY + cell.oy * A), 0);
                if (mote.glow) {
                    const al = cell.kind === 0 ? baseA * 0.50
                        : (cell.kind === 1 ? baseA * 0.27 : baseA * 0.13);
                    if (cell.kind === 0) { cell.color.r = 255; cell.color.g = 242; cell.color.b = 209; }
                    else if (cell.kind === 1) { cell.color.r = 255; cell.color.g = 199; cell.color.b = 107; }
                    else { cell.color.r = 255; cell.color.g = 184; cell.color.b = 97; }
                    cell.color.a = Math.round(255 * al);
                } else {
                    cell.color.r = 255; cell.color.g = 242; cell.color.b = 204;
                    cell.color.a = Math.round(255 * flatA);
                }
                cell.sprite.color = cell.color;
            }
        }
    }

    /** 每帧：角落条目缩放 / 抖动 / 打开图标 / 锁定提示（原版 updateMainMenuCornerHover + drawUI） */
    private updateMenuCorners(dt: number): void {
        // hover 判定用全局鼠标位置（等价原版 love.mousemoved），比节点 MOUSE_ENTER 更接近原版，
        // 命中框 = 图标顶边向下到标签底，随当前缩放同步放大。
        const mx = this.shopMouse.x;
        const my = this.shopMouse.y;
        const canHover = this.activePanel === 'MainMenu';
        for (const entry of this.menuCorners) {
            const hw = Math.max(48, this.menuTextWidth(entry.label.string, 11)) * entry.scale;
            const hh = 63 * entry.scale;
            const top = entry.baseY + 24 * entry.scale;
            const left = entry.baseX - hw / 2;
            const hovered = canHover && mx >= left && mx <= left + hw && my <= top && my >= top - hh;
            if (hovered && !entry.hover) this.playClip('hover');
            entry.hover = hovered;
            const target = entry.press ? 1.05 / 1.15 : (entry.hover ? 1.3 / 1.15 : 1);
            const rate = entry.press ? 20 : (entry.hover ? 12 : 10);
            entry.scale += (target - entry.scale) * Math.min(1, dt * rate);

            let shakeX = 0;
            if (entry.shakeT >= 0) {
                entry.shakeT += dt;
                const p = Math.min(1, entry.shakeT / 0.28);
                shakeX = Math.sin(entry.shakeT * 58) * 2.5 * (1 - p);
                if (p >= 1) entry.shakeT = -1;
            }
            entry.root.setScale(entry.scale, entry.scale, 1);
            entry.root.setPosition(Math.round(entry.baseX + shakeX), entry.baseY, 0);

            // 悬停/按下换打开图标（collectionopen.png；achievementopen 原版资源缺失）
            if ((entry.hover || entry.press) && entry.openFrame) entry.icon.spriteFrame = entry.openFrame;
            else if (entry.baseFrame) entry.icon.spriteFrame = entry.baseFrame;

            const hintTarget = (entry.locked && entry.hover) ? 1 : 0;
            entry.hintAlpha += (hintTarget - entry.hintAlpha) * Math.min(1, dt * 14);
            if (entry.locked) this.drawMenuCornerHint(entry);
        }
    }

    /** 锁定提示框：宽度随文案，位于条目上方 8px，0.14s 级的 alpha 渐显由 hintAlpha 驱动 */
    private drawMenuCornerHint(entry: MenuCornerEntry): void {
        const gfx = entry.hintGfx;
        const lb = entry.hintLabel;
        if (!gfx || !lb) return;
        const a = entry.hintAlpha;
        const on = a > 0.02;
        if (gfx.node.active !== on) gfx.node.active = on;
        if (lb.node.active !== on) lb.node.active = on;
        if (!on) return;

        const hintKey = entry.key === 'collection'
            ? 'menu_collection_locked_hint' : 'menu_achievement_locked_hint';
        lb.string = t(hintKey);
        const pad = 6, gap = 8, textScale = 0.95;
        const tw = this.menuTextWidth(lb.string, 11) * textScale;
        const boxW = Math.ceil(tw + pad * 2);
        const boxH = Math.ceil(13 * textScale + pad * 2);
        let boxX = Math.round(entry.baseX - boxW / 2);
        boxX = Math.max(-LUA_W / 2 + 6, Math.min(boxX, LUA_W / 2 - 6 - boxW));
        const bottom = entry.baseY + 24 * entry.scale + gap;
        let top = bottom + boxH;
        top = Math.min(top, LUA_H / 2 - 6);

        const fillA = Math.round(255 * 0.92 * a);
        gfx.clear();
        gfx.fillColor = new Color(15, 13, 20, fillA);
        // 6px 圆角用 2px 阶梯近似（同 tooltip drawPixelRoundedBox）
        gfx.rect(boxX + 2, top - 2, boxW - 4, 2);
        gfx.rect(boxX + 1, top - 4, boxW - 2, 2);
        gfx.rect(boxX, top - boxH + 4, boxW, boxH - 8);
        gfx.rect(boxX + 1, top - boxH + 2, boxW - 2, 2);
        gfx.rect(boxX + 2, top - boxH, boxW - 4, 2);
        gfx.fill();

        lb.color = new Color(242, 230, 199, Math.round(255 * a));
        const nudge = entry.key === 'collection' ? -1 : -2;
        lb.node.setPosition(Math.round(boxX + (boxW - tw) / 2), top - pad + nudge, 0);
    }

    /** 调试：主菜单开关打开时把本局初始金币/精气设为 99999 */
    private applyTestGold(): void {
        // resetRun 可能晚于 stage_start 才执行 → 把开关同步给 GameManager，让它在重置时兜底覆盖
        (globalThis as any).__slotTestGold = this.testGoldOn;
        if (!this.testGoldOn) return;
        gameManager.coins = 99999;
        gameManager.jungsu = 99999;
        eventBus.emit('jungsuChanged' as any, gameManager.jungsu);
        eventBus.emit('coinsChanged' as any, gameManager.coins);
        if (this.shopCoinsLabel) this.shopCoinsLabel.string = String(gameManager.jungsu);
    }

    private refreshMainMenuAmount(): void {
        if (!this.menuAmountLabel) return;
        this.menuAmountLabel.string = '0';
        if (this.pixelFont) this.setUiFontLb(this.menuAmountLabel);
    }

    /** 主菜单动态：背景两套序列帧 + logo 下落（原版 loadLayers / logoAnim） */
    private updateMainMenu(dt: number): void {
        this.updateMenuCorners(dt);
        this.updateMenuDust(dt);
        if (!this.menuUnitsSprite && !this.menuGoblinsSprite) return;
        if (this.menuUnitsFrames.length > 0) {
            this.menuUnitsT += dt;
            if (this.menuUnitsT >= 0.26) {
                this.menuUnitsT = 0;
                this.menuUnitsIdx = (this.menuUnitsIdx + 1) % this.menuUnitsFrames.length;
                if (this.menuUnitsSprite) this.menuUnitsSprite.spriteFrame = this.menuUnitsFrames[this.menuUnitsIdx];
            }
        }
        if (this.menuGoblinFrames.length > 0) {
            this.menuGoblinsT += dt;
            if (this.menuGoblinsT >= 0.15) {
                this.menuGoblinsT = 0;
                this.menuGoblinIdx = (this.menuGoblinIdx + 1) % this.menuGoblinFrames.length;
                if (this.menuGoblinsSprite) this.menuGoblinsSprite.spriteFrame = this.menuGoblinFrames[this.menuGoblinIdx];
            }
        }
        if (this.menuLogoNode && this.menuLogoDropT < 0.6) {
            this.menuLogoDropT = Math.min(0.6, this.menuLogoDropT + dt);
            const u = this.menuLogoDropT / 0.6;
            const ease = 1 - Math.pow(1 - u, 3);
            const y = -138 + (this.menuLogoBaseY + 138) * ease;
            this.menuLogoNode.setPosition(0, y, 0);
        }
    }

    // ================= 局内 HUD 复刻（render.lua drawGoldDisplay / drawJungsuDisplay / maxunit） =================
    // 原版顶栏：maxunit.png + maxuniticon.png（均 640x360 覆盖层），数字全部落在 y=10：
    //   金币 x=288(右, #d7b46a) / 基血 x=318(中, #ff8585) / 单位 N/M x=369(右) / 精气 x=400(中, #9dcaf0) / 波次 N/M x=445(中)
    // 机器：剩余旋转数（slot 面板左上 +28,-24）；单次价格（面板底中心 -21, +面板高 -191），随机器抖动。
    // 战场右侧：battlefield/shop 区段图标（40x32，x=376/382, y=230/194）；战场右下：战斗准备骷髅（28x23 ×2）。
    // 原版没有顶部菜单条与底部 BATTLE/UNITS/QUESTS/MARKS 文字条 —— 全部隐藏。
    private buildMainHudView(root: Node): void {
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
        this.hudOverlayRoot = overlay;

        const loadFull = (name: string, path: string, luaX: number): Sprite => {
            // 640x360 全屏图：draw(x,0) 的中心 = lua(x+320,180) = cocos(x,0)
            const sp = this.makeUISprite(overlay, name, LUA_W, LUA_H, luaX, 0);
            resources.load(path + '/spriteFrame', SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                sp.spriteFrame = this.cleanFrame(f);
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
            if (this.pixelFont) this.setUiFontLb(lb);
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
            this.playClip('click');
            this.showScreen(null);
        });
        shopIcon.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.playClip('click');
            this.openShop();
        });

        // 战斗准备骷髅（战场右下：padX 8*0.8=6, padY 30*0.8=24；28x23 ×2）
        const readyX = 536 + 14 - LUA_W / 2;
        const readyY = LUA_H / 2 - (222 + 11);
        const ready = this.makeUISprite(root, 'battleReady', 28, 23, readyX, readyY);
        ready.node.setScale(2, 2, 1);
        resources.load('textures/orig/icons/battlereadyicon/battleclock02/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.prepReadyClosedFrame = this.cleanFrame(f);
            // 【用户需求改版】无倒计时：默认睁眼（可点击）态，点击后 fading 期间才切闭眼帧
            if (!this.prepTimerManual) ready.spriteFrame = this.prepReadyOpenFrame || this.prepReadyClosedFrame;
        });
        ready.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.playClip('click');
            // 原版 19292-19306：手动点就绪图标 → 进入 fading（0.6s）后再开战，不是立即开战
            this.requestManualBattleStart();
        });
        this.battleReadySprite = ready;

        // boss 血条名称（render.lua 9550-9568：条上方白字 + gap 10；Graphics 只画条，文字用 Label）
        const bossLb = this.makeLabelBox(root, 'bossBarName', 0, 67, 260, 14, 12);
        bossLb.node.active = false;
        this.bossBarLabel = bossLb;

        this.coinAnchor = this.coinsLabel.node.getPosition();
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
        if (this.pixelFont) this.setUiFontLb(lb);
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

    private makeSectionIcon(parent: Node, name: string, path: string, luaX: number, luaY: number): Sprite {
        // luaX/luaY 是图标左上角；40x32 → 中心 = 左上 + (20,16)
        const sp = this.makeUISprite(parent, name, 40, 32, luaX + 20 - LUA_W / 2, LUA_H / 2 - (luaY + 16));
        resources.load(path + '/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            sp.spriteFrame = this.cleanFrame(f);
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
                    set(this.cleanFrame(f));
                    this.refreshSectionIcons();
                });
        };
        load(base, (sf) => { entry.lit = sf; });
        load(base + '_dark', (sf) => { entry.dark = sf; });
    }

    /** 商店打开时 shop 亮 / battlefield 暗；回到战斗时相反 */
    private refreshSectionIcons(): void {
        const shopMode = this.activePanel === 'ShopPanel';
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
        const panel = this.shopSectionSprites;
        const bfPanel = pick('battlefieldsection', false);
        const shPanel = pick('shopsection', true);
        if (panel['battlefield'] && bfPanel) panel['battlefield'].spriteFrame = bfPanel;
        if (panel['shop'] && shPanel) panel['shop'].spriteFrame = shPanel;
    }

    // ================= 选关界面（mainmenu.lua drawStageSelectOverlay 1:1） =================
    // stagewindow.png(640x360) + stagewindowrope.png；3 张 stagecard.png(91x220)，中心 x=210.5/319.5/428.5，中心 y=227；
    // 卡面 stage1/2/3.png 在卡框下层；卡名 yPx=194（卡片底边上方）scale 1.15；
    // 标题 stagetitle.png 顶部居中 y=64-37=27 scale 1.15；返回按钮 44x48×0.9 中心(60,60)；
    // 难度层：stagecard_easy/normal/hard(98x82) 中心 x=204/320/436, y=227；标题图 stage1title/stage2title/titlebackground 顶部 y=25。
    private buildStageSelectView(): void {
        const panel = this.systemPanels['StageSelect'];
        if (!panel) return;
        for (const c of panel.children.slice()) c.active = false;

        const blocker = this.makeUINode(panel, 'stageBlocker', LUA_W, LUA_H, 0, 0);
        blocker.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });

        const dim = this.makeUISprite(panel, 'stageDim', LUA_W, LUA_H, 0, 0);
        if (this.whiteFrame) dim.spriteFrame = this.whiteFrame;
        dim.color = new Color(0, 0, 0, 166);

        // 选关主体（整体随 stageWinY 上下滑动）
        const root = this.makeUINode(panel, 'stageWindowRoot', LUA_W, LUA_H, 0, 360);
        this.stageRoot = root;

        const win = this.makeUISprite(root, 'stageWindow', 640, 360, 0, 0);
        this.loadOrigFrame(win, 'textures/orig/mainmenu/stagewindow');

        const cardX = [-109.5, -0.5, 108.5];
        const cardY = -47;
        const stageNames = ['Open Forest', 'Deep Cave', 'Wasteland'];
        for (let i = 0; i < 3; i++) {
            const art = this.makeUISprite(root, 'stageArt' + i, 91, 220, cardX[i], cardY);
            this.loadOrigFrame(art, 'textures/orig/mainmenu/stage' + (i + 1));
            this.stageCardArts[i] = art;

            const frame = this.makeUISprite(root, 'stageFrame' + i, 91, 220, cardX[i], cardY);
            this.loadOrigFrame(frame, 'textures/orig/mainmenu/stagecard');

            // 卡名：原版 relY = (yPx*scale + offY) - cardH*scale*0.5 = (194-4)*0.8-88 = 64
            // → 顶部 lua y = 卡中心 227 + 64 = 291（cocos -111），旧值 -131 偏下 20px
            const lb = this.makeMenuLabel(root, 'stageTitle' + i, stageNames[i], cardX[i], -111, 10);
            lb.node.getComponent(UITransform)!.setAnchorPoint(0.5, 1);
            lb.node.getComponent(UITransform)!.setContentSize(120, 14);
            lb.node.setScale(1.15, 1.15, 1);
            this.stageCardTitles[i] = lb;

            const idx = i + 1;
            frame.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.onStageCardClick(idx);
            });
            const baseScale = 1;
            frame.node.on(Node.EventType.MOUSE_ENTER, () => frame.node.setScale(baseScale * 1.08, baseScale * 1.08, 1));
            frame.node.on(Node.EventType.MOUSE_LEAVE, () => frame.node.setScale(baseScale, baseScale, 1));
        }

        const title = this.makeUISprite(root, 'stageTitleBanner', 85, 24, 0, 139);
        title.node.setScale(1.15, 1.15, 1);
        this.loadOrigFrame(title, 'textures/orig/mainmenu/stagetitle');

        // 无尽模式入口（原版开始游戏的第二个选项 ENDLESS）：以当前关卡/难度直接开无尽，
        // 波次不封顶、不触发通关，直到基地被破才结算。
        const endlessBg = this.makeUISprite(root, 'stageEndlessBg', 150, 20, 0, -166);
        if (this.whiteFrame) endlessBg.spriteFrame = this.whiteFrame;
        endlessBg.color = new Color(52, 38, 62, 235);
        this.stageEndlessBtn = endlessBg;
        const endlessLb = this.makeMenuLabel(root, 'stageEndlessLabel', t('menu_endless'), 0, -166, 10);
        if (this.pixelFont) this.setUiFontLb(endlessLb);
        this.stageEndlessLabel = endlessLb;
        endlessBg.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.playClip('click');
            this.unitPosCache = {};
            this.stageDiffActive = false;
            menuSystem.startRun('endless');
            this.applyTestGold();
        });
        endlessBg.node.on(Node.EventType.MOUSE_ENTER, () => endlessBg.node.setScale(1.06, 1.06, 1));
        endlessBg.node.on(Node.EventType.MOUSE_LEAVE, () => endlessBg.node.setScale(1, 1, 1));
        // 提到窗口最上层，避免被 stagewindowrope 前景图盖住
        endlessBg.node.setSiblingIndex(root.children.length - 1);
        endlessLb.node.setSiblingIndex(root.children.length - 1);

        const rope = this.makeUISprite(root, 'stageRope', 640, 360, 0, 0);
        this.loadOrigFrame(rope, 'textures/orig/mainmenu/stagewindowrope');

        // 难度层（整体随 stageDiffY 从下方滑入）
        const diff = this.makeUINode(panel, 'stageDiffRoot', LUA_W, LUA_H, 0, 360);
        diff.active = false;
        this.stageDiffRoot = diff;

        const dt = this.makeUISprite(diff, 'stageDiffTitle', 100, 24, 0, 180 - (25 + 12));
        this.stageDiffTitle = dt;
        const diffX = [-116, 0, 116];
        const diffFiles = ['stagecard_easy', 'stagecard_normal', 'stagecard_hard'];
        for (let i = 0; i < 3; i++) {
            const card = this.makeUISprite(diff, 'stageDiffCard' + i, 98, 82, diffX[i], -47);
            this.loadOrigFrame(card, 'textures/orig/mainmenu/' + diffFiles[i]);
            this.stageDiffCards[i] = card;
            const lock = this.makeUISprite(diff, 'stageDiffLock' + i, 22, 24, diffX[i], -50);
            lock.node.setScale(2.2, 2.2, 1);
            lock.node.active = false;
            this.loadOrigFrame(lock, 'textures/orig/icons/stoneicon/000lock');
            this.stageDiffLocks[i] = lock;

            const idx = i + 1;
            card.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.onStageDifficultyClick(idx);
            });
            card.node.on(Node.EventType.MOUSE_ENTER, () => card.node.setScale(1.08, 1.08, 1));
            card.node.on(Node.EventType.MOUSE_LEAVE, () => card.node.setScale(1, 1, 1));
        }

        // 返回按钮（两种状态共用：难度层→选关；选关→主菜单）
        const back = this.makeUISprite(panel, 'stageBack', 44, 48, -260, 120);
        back.node.setScale(0.9, 0.9, 1);
        this.loadOrigFrame(back, 'textures/orig/mainmenu/backbutton');
        back.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            if (this.stageDiffActive) {
                this.playClip('click');
                this.stageDiffActive = false;
                this.refreshStageSelect();
            } else {
                this.playClip('click');
                this.showScreen('MainMenu');
            }
        });
        this.stageBackSprite = back;

        // 预载难度标题图（stage1title / stage2title / titlebackground）
        const titles = ['stage1title', 'stage2title', 'titlebackground'];
        for (let i = 0; i < 3; i++) {
            resources.load('textures/orig/mainmenu/' + titles[i] + '/spriteFrame', SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.stageDiffTitleFrames[i] = this.cleanFrame(f);
            });
        }

        this.applyStageSelectPositions();
    }

    // ================= 局内商店（原版 render.lua 11291-12505 / main.lua shopMode） =================
    // 布局：ui.itemShop.slots baseX=254 / baseY=185 / spacing=6 / deleteGap=30 / rerollGap=6 / scale=1；
    // itemslot.png 52x75（U/R 用 itemslot_uncommon/rare），图标 32x32 居中上移，价格在 y+54；
    // 悬浮：上浮 4px + 描边 + 右侧 info 框显示名称/效果（打字机 70cps，数字高亮 #ffd65a）。
    private buildShopView(): void {
        const panel = this.systemPanels['ShopPanel'];
        if (!panel) return;
        for (const c of panel.children.slice()) c.active = false;

        const blocker = this.makeUINode(panel, 'shopBlocker', LUA_W, LUA_H, 0, 0);
        blocker.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });

        // 背景三张全屏图（main.lua 10264-10289 的绘制顺序）
        const bg = this.makeUISprite(panel, 'shopBg', LUA_W, LUA_H, 0, 0);
        this.loadOrigFrame(bg, 'textures/orig/background/mainbackground/shopbackground');
        const inven = this.makeUISprite(panel, 'shopInvenBg', LUA_W, LUA_H, 0, 0);
        this.loadOrigFrame(inven, 'textures/orig/background/mainbackground/shopbackgroundinvenbackground');
        const info = this.makeUISprite(panel, 'shopInfoBg', LUA_W, LUA_H, 0, 0);
        this.loadOrigFrame(info, 'textures/orig/background/mainbackground/shopbackgroundinfobackground');

        // 店主：shopkeeper.png 4 帧 63x68，lua(247,54)，scale 2（config ui.shopKeeper）
        const keeper = this.makeUISprite(panel, 'shopKeeper', 63, 68,
            247 + 31.5 - LUA_W / 2, LUA_H / 2 - (54 + 34));
        keeper.node.setScale(2, 2, 1);
        this.shopKeeperSprite = keeper;
        resources.load('textures/orig/background/mainbackground/shopkeeper/spriteFrame', SpriteFrame,
            (err, f) => {
                if (err || !f || !f.texture) return;
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.shopKeeperFrames = [];
                for (let i = 0; i < 4; i++) {
                    const sf = new SpriteFrame();
                    sf.texture = f.texture;
                    sf.rect = new Rect(i * 63, 0, 63, 68);
                    this.shopKeeperFrames.push(sf);
                }
                if (this.shopKeeperSprite) this.shopKeeperSprite.spriteFrame = this.shopKeeperFrames[0];
            });

        // 顶部招牌（ui.shopOverlay：hiddenY=-360，弹簧 k=64/c=12，bob 3px @0.45Hz，SHOP 逐字弹跳）
        const titleRoot = this.makeUINode(panel, 'shopTitleRoot', LUA_W, LUA_H, 0, 0);
        titleRoot.active = false;
        this.shopTitleRoot = titleRoot;
        const rope = this.makeUISprite(titleRoot, 'shopRope', LUA_W, LUA_H, 0, 0);
        this.loadOrigFrame(rope, 'textures/orig/background/mainbackground/shoprope');
        const plaque = this.makeUISprite(titleRoot, 'shopPlaque', LUA_W, LUA_H, 0, 0);
        this.loadOrigFrame(plaque, 'textures/orig/background/mainbackground/shoptitle');
        this.shopTitleChars = [];
        const shopChars = ['S', 'H', 'O', 'P'];
        for (let i = 0; i < shopChars.length; i++) {
            const n = this.makeUINode(titleRoot, 'shopTitleChar' + i, 12, 14,
                385 + i * 10 - LUA_W / 2, LUA_H / 2 - 82);
            n.getComponent(UITransform)!.setAnchorPoint(0, 1);
            const lb = n.addComponent(Label);
            lb.string = shopChars[i];
            lb.fontSize = 10;
            lb.lineHeight = 12;
            lb.color = new Color(255, 255, 255, 255);
            lb.horizontalAlign = Label.HorizontalAlign.LEFT;
            if (this.pixelFont) this.setUiFontLb(lb);
            this.shopTitleChars.push(lb);
        }

        // 三个出售槽 + 删除槽 + 重抽槽（原版从左到右，命中/绘制同一几何）
        const mk = (name: string, luaX: number, counter: boolean): ShopSlotView => {
            const root = this.makeUINode(panel, name, 52, 75,
                luaX + 26 - LUA_W / 2, LUA_H / 2 - (185 + 37.5));
            // 描边放在独立子节点上（Graphics 若挂在 root 会把整个槽位节点 active=false）
            const outlineNode = this.makeUINode(root, 'outline', 52, 75, 0, 0);
            const outline = outlineNode.addComponent(Graphics);
            outline.lineWidth = 2;
            outline.strokeColor = counter ? new Color(193, 59, 59, 255) : new Color(237, 230, 243, 255);
            outline.roundRect(-27, -38.5, 54, 77, 3);
            outline.stroke();
            outlineNode.active = false;
            const frame = this.makeUISprite(root, 'frame', 52, 75, 0, 0);
            const icon = this.makeUISprite(root, 'icon', 32, 32, 0, 11.5);
            icon.node.active = false;
            const pn = this.makeUINode(root, 'price', 52, 12, 10, -21.5);
            const price = pn.addComponent(Label);
            price.string = '';
            price.fontSize = 10;
            price.lineHeight = 12;
            price.color = new Color(157, 202, 240, 255);
            price.horizontalAlign = Label.HorizontalAlign.CENTER;
            this.setUiFontLb(price);
            return { root, frame, icon, price, outline, lift: 0, hovered: false, baseX: luaX, baseY: 185 };
        };

        this.shopSlots = [];
        for (let i = 0; i < 3; i++) {
            const v = mk('shopSlot' + i, 254 + i * 58, false);
            const idx = i;
            v.root.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.playClip('click');
                this.buyShopOffer(idx);
            });
            this.shopSlots.push(v);
        }

        const del = mk('shopSlotDelete', 452, true);
        del.root.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.playClip('click');
            this.shopDeleteMode = !this.shopDeleteMode;
            this.refreshShopView();
        });
        this.shopDeleteSlot = del;

        const rer = mk('shopSlotReroll', 510, false);
        rer.root.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.playClip('click');
            this.rerollShop();
        });
        this.shopRerollSlot = rer;

        // 右侧 info 框文字（lua 471/51 名称，470/76 效果，宽 95 自动换行，行距 5）
        const nameN = this.makeUINode(panel, 'shopInfoName', 100, 14,
            471 - LUA_W / 2, LUA_H / 2 - 51);
        nameN.getComponent(UITransform)!.setAnchorPoint(0, 1);
        const nameLb = nameN.addComponent(Label);
        nameLb.fontSize = 10;
        nameLb.lineHeight = 12;
        nameLb.color = new Color(255, 255, 255, 255);
        nameLb.horizontalAlign = Label.HorizontalAlign.LEFT;
        nameLb.overflow = Label.Overflow.CLAMP;
        this.setUiFontLb(nameLb);
        nameLb.node.active = false;
        this.shopInfoName = nameLb;

        const bodyN = this.makeUINode(panel, 'shopInfoBody', 96, 60,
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
        this.setUiFontLb(bodyLb);
        bodyLb.node.active = false;
        this.shopInfoBody = bodyLb;

        // 区段图标（原版 shop 模式下 battlefield 图标用于退出商店）
        const bfIcon = this.makeSectionIcon(panel, 'shopSecBattlefield',
            'textures/orig/background/button/battlefieldsection', 594, 262);
        bfIcon.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.playClip('click');
            this.showScreen(null);
        });
        const shopIcon = this.makeSectionIcon(panel, 'shopSecShop',
            'textures/orig/background/button/shopsection', 600, 226);
        this.shopSectionSprites['battlefield'] = bfIcon;
        this.shopSectionSprites['shop'] = shopIcon;
        shopIcon.node.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });

        // 预载三种槽位底图
        const slotFiles = ['itemslot', 'itemslot_uncommon', 'itemslot_rare'];
        this.shopSlotFrames = [];
        for (let i = 0; i < slotFiles.length; i++) {
            resources.load('textures/orig/background/button/' + slotFiles[i] + '/spriteFrame', SpriteFrame,
                (err, f) => {
                    if (err || !f) return;
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    this.shopSlotFrames[i] = this.cleanFrame(f);
                    this.refreshShopView();
                });
        }
        resources.load('textures/orig/icons/item/delete/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.shopIconFrames['delete'] = this.cleanFrame(f);
            if (this.shopDeleteSlot) this.shopDeleteSlot.icon.spriteFrame = this.shopIconFrames['delete'];
        });
        resources.load('textures/orig/icons/item/reroll/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.shopIconFrames['reroll'] = this.cleanFrame(f);
            if (this.shopRerollSlot) this.shopRerollSlot.icon.spriteFrame = this.shopIconFrames['reroll'];
        });
        resources.load('textures/orig/icons/item/upgrade/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.shopIconFrames['upgrade'] = this.cleanFrame(f);
        });
    }

    // ================= 局内物品栏（原版 main.lua 9667-10250 / 18100-18315） =================
    // config.lua ui.itemInventory.panel：anchor=battlefield-bottom-left / offsetX=5 / offsetY=-55 /
    // gapX=0 / scale=1 / shadowOffsetY=4 / drop -50→0 @0.70s / hover 下移3px（冷却上移4px）/
    // clickPop 10px。命中判定用面板矩形（原版像素 alpha 掩码，形状为 46x56 近似满矩形）。
    private buildItemBarView(): void {
        if (!this.content) return;
        const root = this.makeUINode(this.content, 'ItemBar', LUA_W, LUA_H, 0, 0);
        // 战场之上、符号网格 / HUD 之下
        const bf = this.battlefieldNode;
        if (bf && bf.parent === this.content) root.setSiblingIndex(bf.getSiblingIndex() + 1);
        this.itemBarRoot = root;

        const cx0 = ITEM_BAR_LUA_X + ITEM_PANEL_W / 2 - LUA_W / 2;
        const cy = LUA_H / 2 - (ITEM_BAR_LUA_Y + ITEM_PANEL_H / 2);
        for (let i = 0; i < 8; i++) {
            const slotRoot = this.makeUINode(root, 'itemBarSlot' + i,
                ITEM_PANEL_W, ITEM_PANEL_H, cx0 + i * ITEM_BAR_STEP, cy);
            const panel = this.makeUISprite(slotRoot, 'panel', ITEM_PANEL_W, ITEM_PANEL_H, 0, 0);
            const shadow = this.makeUISprite(slotRoot, 'shadow', ITEM_PANEL_W, ITEM_PANEL_H, 0, -4);
            const icon = this.makeUISprite(slotRoot, 'icon', 32, 32, 0, -1);
            const greyNode = this.makeUINode(slotRoot, 'grey', ITEM_PANEL_W, ITEM_PANEL_H, 0, 0);
            const grey = greyNode.addComponent(Sprite);
            grey.type = Sprite.Type.SIMPLE;
            grey.sizeMode = Sprite.SizeMode.CUSTOM;
            grey.spriteFrame = this.whiteFrame;
            grey.color = new Color(0, 0, 0, 102);   // cooldown.baseAlpha 0.40
            greyNode.active = false;
            panel.node.active = false;
            shadow.node.active = false;
            icon.node.active = false;
            const idx = i;
            slotRoot.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.onItemBarClick(idx);
            });
            this.itemBarSlots.push({
                root: slotRoot, panel, shadow, icon, grey, key: '', kind: 'empty', stoneKey: '',
                dropT: ITEM_DROP_SEC, hoverU: 0, popPhase: 'none', popT: 0, denyT: 0, pendingIcon: '',
            });
        }

        const load = (key: string, path: string): void => {
            resources.load(path + '/spriteFrame', SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.itemBarFrames[key] = this.cleanFrame(f);
            });
        };
        load('panel', 'textures/orig/background/button/itempanel');
        load('panelU', 'textures/orig/background/button/itempanel_uncommon');
        load('panelStone', 'textures/orig/background/button/itempanel_stone');
        load('broken', 'textures/orig/background/button/itempanelbroken');
        load('shadow', 'textures/orig/background/button/itempanelshadow');
        load('shadowU', 'textures/orig/background/button/itempanelshadowuncommon');

        this.buildItemInfoOverlay();
    }

    /**
     * 道具提示浮层（原版 render.lua 11017-11200 drawItemInfoOverlay）：
     * informationrope 先画（ropeYOffsetPx=-10），iteminformation 板在下，整体从 hiddenY=-360
     * 以弹簧 k=90/d=14 滑到 0；文字：名称 lua(478,79) 暖白，效果 lua(478,93) 宽 345 自动换行。
     */
    private buildItemInfoOverlay(): void {
        if (!this.content) return;
        const root = this.makeUINode(this.content, 'ItemInfoOverlay', LUA_W, LUA_H, 0, 0);
        root.active = false;
        this.itemInfoRoot = root;
        const board = this.makeUISprite(root, 'infoBoard', LUA_W, LUA_H, 0, 0);
        this.itemInfoBoard = board;
        this.loadOrigFrame(board, 'textures/orig/background/mainbackground/iteminformation');
        const rope = this.makeUISprite(root, 'infoRope', LUA_W, LUA_H, 0, 10);
        this.itemInfoRope = rope;
        this.loadOrigFrame(rope, 'textures/orig/background/mainbackground/informationrope');

        const mkLabel = (name: string, x: number, y: number, w: number, h: number, size: number,
            color: Color, wrap: boolean): Label => {
            const n = this.makeUINode(root, name, w, h, x - LUA_W / 2, LUA_H / 2 - y);
            n.getComponent(UITransform)!.setAnchorPoint(0, 1);
            const lb = n.addComponent(Label);
            lb.fontSize = size;
            lb.lineHeight = size + 4;
            lb.color = color;
            lb.horizontalAlign = Label.HorizontalAlign.LEFT;
            lb.verticalAlign = Label.VerticalAlign.TOP;
            lb.overflow = wrap ? Label.Overflow.CLAMP : Label.Overflow.NONE;
            lb.enableWrapText = wrap;
            if (this.pixelFont) this.setUiFontLb(lb);
            return lb;
        };
        // 板面内宽约 112px（iteminformation.png 的可见面板在 x≈468..592），
        // 原版 cfg.text.w=345 会把文字溢出板外，这里按板宽换行。
        const INFO_TEXT_W = 100;
        this.itemInfoName = mkLabel('infoName', 478, 79, INFO_TEXT_W, 14, 10,
            new Color(242, 230, 201, 255), false);
        this.itemInfoBody = mkLabel('infoBody', 478, 93, INFO_TEXT_W, 100, 10,
            new Color(229, 226, 240, 255), true);
        // 层级：紧贴 HUD 覆盖层之上（低于各功能面板），避免盖在对话框/设置窗上
        const hudIdx = this.hudOverlayRoot ? this.hudOverlayRoot.getSiblingIndex() : -1;
        if (hudIdx >= 0) root.setSiblingIndex(hudIdx + 1);
        else root.setSiblingIndex(this.content.children.length - 1);
    }

    /** 每帧：根据当前悬浮槽位驱动提示浮层滑入/滑出 + 打字机（原版 70cps） */
    private updateItemInfoOverlay(dt: number): void {
        const root = this.itemInfoRoot;
        if (!root) return;
        const hoverSlot = this.itemBarHoverIdx >= 0 ? this.itemBarSlots[this.itemBarHoverIdx] : null;
        const key = (hoverSlot && (hoverSlot.kind === 'item' || hoverSlot.kind === 'stone'))
            ? hoverSlot.key : '';
        if (key !== this.itemInfoKey) {
            this.itemInfoKey = key;
            this.itemInfoTypeT = 0;
            if (key !== '') {
                this.itemInfoLastKey = key;
                this.refreshItemInfoText(key);
            }
        }
        const show = this.itemInfoKey !== '' && !this.activePanel;
        const target = show ? 0 : -LUA_H;
        let v = this.itemInfoV + ((target - this.itemInfoY) * 90 - 14 * this.itemInfoV) * dt;
        v = Math.max(-2000, Math.min(2000, v));
        this.itemInfoV = v;
        this.itemInfoY += v * dt;
        if (Math.abs(v) < 0.02 && Math.abs(target - this.itemInfoY) < 0.5) {
            this.itemInfoY = target;
            this.itemInfoV = 0;
        }
        const oy = Math.round(this.itemInfoY);
        root.active = show || oy > -LUA_H + 0.5;
        if (!root.active) return;
        if (this.itemInfoBoard) this.itemInfoBoard.node.setPosition(0, -oy, 0);
        if (this.itemInfoRope) this.itemInfoRope.node.setPosition(0, -oy + 10, 0);
        if (this.itemInfoName) this.itemInfoName.node.setPosition(478 - LUA_W / 2, LUA_H / 2 - (79 + oy), 0);
        if (this.itemInfoBody) {
            this.itemInfoBody.node.setPosition(478 - LUA_W / 2, LUA_H / 2 - (93 + oy), 0);
            this.itemInfoTypeT += dt;
            const text = this.itemInfoBodyText;
            this.itemInfoBody.string = text.slice(0, Math.max(0, Math.floor(this.itemInfoTypeT * 70)));
        }
    }

    private itemInfoBodyText = '';

    /** 悬浮道具/石头的名称与效果（原版 lang.getItemName / getItemEffect） */
    private refreshItemInfoText(key: string): void {
        let name = '';
        let effect = '';
        if (key.indexOf('item:') === 0) {
            const id = key.substring(5);
            const def = getItemById(id);
            if (def) {
                name = itemDisplayName(def.id, this.displayName(def.name));
                const owned = this.shopOwnedCount(def.id);
                const lv = Math.min(def.maxLevel || 3, owned + 1);
                effect = itemEffectText(def.id, lv, def.maxLevel || 3)
                    || itemEffectEn(def, owned + 1).replace(/\{[^}]*\}/g, '');
            }
        } else if (key.indexOf('stone:') === 0) {
            const sk = key.substring(6);
            const def = STONES.find((s) => s.key === sk || s.id === sk);
            if (def) {
                name = stoneDisplayName(sk, this.displayName(def.name));
                effect = stoneDisplayDesc(sk, t('ui_ready_click_arm'));
            }
        }
        if (this.itemInfoName) this.itemInfoName.string = name;
        this.itemInfoBodyText = effect;
        if (this.itemInfoBody) this.itemInfoBody.string = '';
    }

    /** 道具图标（道具 id.png / 石头的 stoneicon 源路径），统一清洗成整图 SpriteFrame */
    private itemBarIconFrame(key: string, resPath: string, onReady: (sf: SpriteFrame) => void): void {
        const cached = this.itemBarIconFrames[key];
        if (cached) { onReady(cached); return; }
        resources.load(resPath + '/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.itemBarIconFrames[key] = this.cleanFrame(f);
            onReady(this.itemBarIconFrames[key]);
        });
    }

    /** 每帧重建显示列表（道具去重=等级；石头按解锁顺序排在道具之后） */
    private refreshItemBar(): void {
        const capacity = this.shopCapacity();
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
        for (let i = 0; i < this.itemBarSlots.length; i++) {
            const slot = this.itemBarSlots[i];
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
                    if (this.itemBarFrames['broken']) slot.panel.spriteFrame = this.itemBarFrames['broken'];
                    if (this.itemBarFrames['shadow']) slot.shadow.spriteFrame = this.itemBarFrames['shadow'];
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
                slot.dropT = this.itemBarKnown[it.key] ? ITEM_DROP_SEC : 0;
                slot.pendingIcon = '';
            }
            slot.panel.node.active = true;
            slot.shadow.node.active = true;
            slot.icon.node.active = true;
            slot.grey.node.active = false;
            const pKey = it.kind === 'stone' ? 'panelStone' : (it.rarity === 'U' ? 'panelU' : 'panel');
            const sKey = it.kind === 'item' && it.rarity === 'U' ? 'shadowU' : 'shadow';
            if (this.itemBarFrames[pKey]) slot.panel.spriteFrame = this.itemBarFrames[pKey];
            if (this.itemBarFrames[sKey]) slot.shadow.spriteFrame = this.itemBarFrames[sKey];

            const iconKey = it.kind === 'stone' ? 'stone:' + it.stoneKey : 'item:' + it.id;
            if (slot.pendingIcon !== iconKey) {
                slot.pendingIcon = iconKey;
                const resPath = it.kind === 'stone'
                    ? 'textures/orig/icons/stoneicon/' + this.stoneIconFile(it.stoneKey)
                    : 'textures/orig/icons/item/' + it.id;
                this.itemBarIconFrame(iconKey, resPath, (sf) => {
                    if (slot.pendingIcon === iconKey) slot.icon.spriteFrame = sf;
                });
            }
        }
        this.itemBarKnown = nextKnown;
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

    private itemBarDeny(index: number): void {
        const s = this.itemBarSlots[index];
        if (s) s.denyT = 0.0001;
    }

    /** 点击：只有 stone_* 面板可激活（原版非石头面板点击直接 break） */
    private onItemBarClick(index: number): void {
        if (this.activePanel) return;
        const s = this.itemBarSlots[index];
        if (!s || s.kind !== 'stone') return;
        if (this.simActive || this.battleIntroTimer > 0) return;   // 原版战斗中禁止
        if (stoneSystem.pendingKey) { this.itemBarDeny(index); return; }
        this.playClip('click');
        const r = gameManager.useStone();
        if (!r.ok) { this.itemBarDeny(index); return; }
        s.popPhase = 'wait';
        s.popT = 0;
        this.toast('STONE ARMED', new Color(255, 220, 120, 255));
    }

    private updateItemBar(dt: number): void {
        if (!this.itemBarRoot) return;
        this.refreshItemBar();
        const blocked = this.activePanel !== null || this.panelMode !== 'none';
        const mx = this.shopMouse.x, my = this.shopMouse.y;
        const pending = stoneSystem.pendingKey;
        const inBattle = this.simActive || this.battleIntroTimer > 0;

        let hitIdx = -1;
        if (!blocked) {
            for (let i = 0; i < this.itemBarSlots.length; i++) {
                const s = this.itemBarSlots[i];
                if (s.kind !== 'item' && s.kind !== 'stone') continue;
                const p = s.root.getPosition();
                if (Math.abs(mx - p.x) <= ITEM_PANEL_W / 2 && Math.abs(my - p.y) <= ITEM_PANEL_H / 2) {
                    hitIdx = i;
                    break;
                }
            }
        }
        this.itemBarHoverIdx = hitIdx;

        for (let i = 0; i < this.itemBarSlots.length; i++) {
            const s = this.itemBarSlots[i];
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

    // ================= 结算 / 失败画面（原版 render.lua drawGameOverScreen 6123-6861） =================
    // 结构：全屏 0.65 黑遮罩 + gamendscreen(. defeat) 全屏窗（上移 20 / 自下 50px 滑入）+
    // 标题渐变条 + 波次 / 时长 / 最强单位 / 精气奖励 + 三枚 44x48 按钮，全部按原版时间轴落位。
    private buildGameOverView(): void {
        if (!this.content) return;
        const root = this.makeUINode(this.content, 'GameOverRoot', LUA_W, LUA_H, 0, 0);
        root.active = false;
        this.gameOverRoot = root;

        // 遮罩：同时吞掉点击，避免穿透到下方的拉杆 / 单位槽
        const dim = this.makeUISprite(root, 'goDim', LUA_W, LUA_H, 0, 0);
        dim.spriteFrame = this.whiteFrame;
        dim.color = new Color(0, 0, 0, 0);
        dim.node.on(Node.EventType.TOUCH_START, (e: any) => { if (e) e.propagationStopped = true; });
        dim.node.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });
        this.gameOverDim = dim;

        const win = this.makeUINode(root, 'goWindow', LUA_W, LUA_H, 0, -GO_WINDOW_OFFSET_Y);
        this.gameOverWindow = win;
        const winOp = win.addComponent(UIOpacity);
        winOp.opacity = 0;
        this.gameOverWinOpacity = winOp;

        const bg = this.makeUISprite(win, 'goBg', LUA_W, LUA_H, 0, 0);
        this.gameOverBg = bg;

        // 标题背后的横向渐变条（左右透明 → 中间 0.8 黑）+ 上下 1px #625565 渐隐细线
        // 子节点局部 y = 180 - off：off 为相对窗口顶边(drawY)的原版偏移，窗口节点在世界 y=20
        const grad = this.makeUINode(win, 'goTitleGrad', 128, 42, 0, 180 - (GO_TITLE_Y + 13.5));
        this.gameOverTitleGfx = grad;
        const gradW = 128, nStrip = 8, stripH = 42;
        for (let i = 0; i < nStrip; i++) {
            const u = (i + 0.5) / nStrip;
            const a = 1 - Math.abs(u - 0.5) * 2;      // 0（边缘）→ 1（中间）
            const sx = -gradW / 2 + gradW * (i + 0.5) / nStrip;
            const fill = this.makeUISprite(grad, 'goGrad' + i, gradW / nStrip + 0.5, stripH, sx, 0);
            fill.spriteFrame = this.whiteFrame;
            fill.color = new Color(0, 0, 0, Math.round(0.8 * a * 255));
            const top = this.makeUISprite(grad, 'goBarT' + i, gradW / nStrip + 0.5, 1, sx, stripH / 2 - 0.5);
            top.spriteFrame = this.whiteFrame;
            top.color = new Color(98, 85, 101, Math.round(a * 255));
            const bot = this.makeUISprite(grad, 'goBarB' + i, gradW / nStrip + 0.5, 1, sx, -stripH / 2 + 0.5);
            bot.spriteFrame = this.whiteFrame;
            bot.color = new Color(98, 85, 101, Math.round(a * 255));
        }

        const mkLabel = (nm: string, size: number, color: Color, x: number, y: number): Label => {
            const n = this.makeUINode(win, nm, 240, size + 4, x, y);
            n.getComponent(UITransform)!.setAnchorPoint(0.5, 0.5);
            const lb = n.addComponent(Label);
            lb.fontSize = size;
            lb.lineHeight = size + 2;
            lb.color = color;
            lb.horizontalAlign = Label.HorizontalAlign.CENTER;
            lb.verticalAlign = Label.VerticalAlign.CENTER;
            lb.overflow = Label.Overflow.NONE;
            if (this.pixelFont) this.setUiFontLb(lb);
            return lb;
        };

        this.gameOverTitle = mkLabel('goTitle', GO_TITLE_FONT, new Color(204, 102, 115, 255),
            0, 180 - (GO_TITLE_Y + GO_TITLE_FONT / 2));

        const leftX = LUA_W * GO_LEFT_RATIO - LUA_W / 2;
        const rightX = LUA_W * GO_RIGHT_RATIO - LUA_W / 2;

        this.gameOverWave = mkLabel('goWave', GO_WAVE_FONT, new Color(204, 204, 204, 255),
            leftX, 180 - (GO_WAVE_Y + GO_WAVE_FONT / 2));
        this.gameOverWaveOpacity = this.gameOverWave.node.addComponent(UIOpacity);
        this.gameOverTimeLabel = mkLabel('goTimeLabel', GO_BODY_FONT, new Color(179, 179, 179, 255),
            leftX, 180 - (GO_TIME_LABEL_Y + GO_BODY_FONT / 2));
        this.gameOverTimeOpacity = this.gameOverTimeLabel.node.addComponent(UIOpacity);
        this.gameOverTimeValue = mkLabel('goTimeValue', GO_BODY_FONT, new Color(255, 255, 255, 255),
            leftX, 180 - (GO_TIME_VALUE_Y + GO_BODY_FONT / 2));
        this.gameOverUnitLabel = mkLabel('goUnitLabel', GO_BODY_FONT, new Color(255, 217, 102, 255),
            rightX, 180 - (GO_BEST_LABEL_Y + GO_BODY_FONT / 2));
        this.gameOverUnitLabel.string = t('ui_best_unit');
        this.gameOverUnitOpacity = this.gameOverUnitLabel.node.addComponent(UIOpacity);
        this.gameOverUnitName = mkLabel('goUnitName', GO_BODY_FONT, new Color(255, 255, 255, 255),
            rightX, 180 - (GO_UNIT_NAME_Y + GO_BODY_FONT / 2));
        this.gameOverUnitName.string = '-';

        // 最强单位立绘：32x32 idle 帧 × 2.15
        const spriteH = 32 * GO_SPRITE_MUL;
        const spriteCenterY = 180 - (GO_UNIT_NAME_Y + GO_SPRITE_OFF_Y) + spriteH / 2;
        const usp = this.makeUISprite(win, 'goUnitSprite', spriteH, spriteH, rightX, spriteCenterY);
        this.gameOverUnitSprite = usp;

        // 脚底阴影（原版 Shadow.draw：宽 25 × 高 10 的椭圆）
        const shNode = this.makeUINode(win, 'goUnitShadow', 40, 20,
            rightX, 180 - (GO_UNIT_NAME_Y + GO_SPRITE_OFF_Y));
        const sh = shNode.addComponent(Graphics);
        sh.fillColor = new Color(0, 0, 0, 120);
        sh.ellipse(0, 0, 12.5, 5);
        sh.fill();
        this.gameOverUnitShadow = sh;

        // 奖励块（originite 图标 1.5x + "+N"）：整体居中对齐左列
        const reward = this.makeUINode(win, 'goReward', 200, 24, leftX, 180 - (GO_SHARED_INFO_Y + 6));
        const icon = this.makeUISprite(reward, 'goRewardIcon', 24, 24, 0, -4);
        this.gameOverRewardIcon = icon;
        const plus = this.makeUINode(reward, 'goRewardPlus', 20, 16, 0, 0);
        plus.getComponent(UITransform)!.setAnchorPoint(0, 0.5);
        const plusLb = plus.addComponent(Label);
        plusLb.fontSize = GO_BODY_FONT;
        plusLb.lineHeight = GO_BODY_FONT + 2;
        plusLb.color = new Color(255, 255, 255, 255);
        plusLb.overflow = Label.Overflow.NONE;
        plusLb.string = '+';
        this.setUiFontLb(plusLb);
        this.gameOverRewardPlus = plusLb;
        const num = this.makeUINode(reward, 'goRewardNum', 120, 16, 0, 0);
        num.getComponent(UITransform)!.setAnchorPoint(0, 0.5);
        const numLb = num.addComponent(Label);
        numLb.fontSize = GO_BODY_FONT;
        numLb.lineHeight = GO_BODY_FONT + 2;
        numLb.color = new Color(255, 255, 255, 255);
        numLb.overflow = Label.Overflow.NONE;
        numLb.string = '0';
        this.setUiFontLb(numLb);
        this.gameOverRewardNum = numLb;

        // 按钮（gamendscreenagain / upgrade / next，44x48）
        const btnY = 180 - (360 + GO_BUTTON_Y_OFFSET + GO_BTN_H / 2);
        const kinds: ('replay' | 'upgrade' | 'main')[] = ['replay', 'upgrade', 'main'];
        for (let i = 0; i < 3; i++) {
            const sp = this.makeUISprite(win, 'goBtn' + i, GO_BTN_W, GO_BTN_H, 0, btnY);
            sp.node.active = false;
            const op = sp.node.addComponent(UIOpacity);
            op.opacity = 0;
            const btn: GameOverButton = {
                root: sp.node, sprite: sp, kind: kinds[i], baseX: 0, baseY: btnY,
                scale: 1, hovered: false, pressed: false, opacity: op,
            };
            sp.node.on(Node.EventType.MOUSE_ENTER, () => { btn.hovered = true; });
            sp.node.on(Node.EventType.MOUSE_LEAVE, () => { btn.hovered = false; });
            sp.node.on(Node.EventType.TOUCH_START, (e: any) => {
                if (e) e.propagationStopped = true;
                if (this.gameOverT < GO_T_BTN1 || this.gameOverPendingAction) return;
                btn.pressed = true;
            });
            sp.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                if (this.gameOverT < GO_T_BTN1 || this.gameOverPendingAction) { btn.pressed = false; return; }
                this.onGameOverButton(btn.kind);
            });
            sp.node.on(Node.EventType.TOUCH_CANCEL, () => { btn.pressed = false; });
            this.gameOverBtns.push(btn);
        }

        // 资源：窗背景 / 三按钮 / 精气图标
        const load = (key: string, path: string): void => {
            resources.load(path + '/spriteFrame', SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.gameOverFrames[key] = this.cleanFrame(f);
                if (!this.gameOverActive) return;
                if (key === 'clear' && this.gameOverIsClear && this.gameOverBg) {
                    this.gameOverBg.spriteFrame = this.gameOverFrames[key];
                } else if (key === 'defeat' && !this.gameOverIsClear && this.gameOverBg) {
                    this.gameOverBg.spriteFrame = this.gameOverFrames[key];
                } else if (key === 'icon' && this.gameOverRewardIcon) {
                    this.gameOverRewardIcon.spriteFrame = this.gameOverFrames[key];
                }
            });
        };
        load('clear', 'textures/orig/background/menu/gamendscreen');
        load('defeat', 'textures/orig/background/menu/gamendscreendefeat');
        load('again', 'textures/orig/background/menu/gamendscreenagain');
        load('upgrade', 'textures/orig/background/menu/gamendscreenupgrade');
        load('next', 'textures/orig/background/menu/gamendscreennext');
        load('icon', 'textures/orig/icons/menu/originite');
        if (this.gameOverRewardIcon) this.gameOverRewardIcon.spriteFrame = this.gameOverFrames['icon'] || null;
    }

    /** 标题 / 波次 / 时长 / 最强单位 / 奖励 一次性写入（原版 drawGameOverScreen 静态部分） */
    private showGameOver(isClear: boolean): void {
        if (!this.gameOverRoot || this.gameOverActive) return;
        this.gameOverActive = true;
        this.gameOverIsClear = isClear;
        this.gameOverT = 0;
        this.gameOverPendingAction = null;
        this.gameOverPendingT = 0;
        this.showScreen(null);
        this.activePanel = 'GameOver';
        this.gameOverRoot.active = true;
        if (this.content) this.gameOverRoot.setSiblingIndex(this.content.children.length - 1);

        if (this.gameOverBg) this.gameOverBg.spriteFrame = this.gameOverFrames[isClear ? 'clear' : 'defeat'] || null;

        if (this.gameOverTitle) {
            this.gameOverTitle.string = t(isClear ? 'ui_victory' : 'ui_defeat');
            this.gameOverTitle.color = isClear
                ? new Color(122, 209, 143, 255)      // 0.48 / 0.82 / 0.56
                : new Color(204, 102, 115, 255);     // 0.80 / 0.40 / 0.45
        }
        if (this.gameOverWave) this.gameOverWave.string = tf('ui_wave_fmt', gameManager.wave);
        const sec = Math.max(0, Math.floor(gameManager.runTimeSec));
        const mm = Math.floor(sec / 60), ss = sec % 60;
        if (this.gameOverTimeLabel) this.gameOverTimeLabel.string = t('ui_play_time');
        if (this.gameOverTimeValue) {
            this.gameOverTimeValue.string = (mm < 10 ? '0' : '') + mm + ':' + (ss < 10 ? '0' : '') + ss;
        }

        // 最强单位 = 战力最高的 roster 单位（原版 Power.powerSimple 取 max）
        let best: any = null, bestPower = -1;
        const units = rosterSystem.units || [];
        for (let i = 0; i < units.length; i++) {
            const u = units[i];
            const pw = Number(u && u.power) || 0;
            if (pw > bestPower) { bestPower = pw; best = u; }
        }
        this.gameOverBestUnit = best;
        if (this.gameOverUnitSprite) {
            const arr = best ? this.unitFrames[String(best.symbol)] : null;
            this.gameOverUnitSprite.spriteFrame = (arr && arr[0]) || null;
            this.gameOverUnitSprite.node.active = !!best && !!arr;
        }
        if (this.gameOverUnitShadow) {
            this.gameOverUnitShadow.node.active = !!best;
        }
        if (this.gameOverUnitName) {
            this.gameOverUnitName.string = best ? this.gameOverUnitNameEn(best) : '-';            this.gameOverUnitName.color = this.gameOverGradeColor(best);
        }

        this.gameOverRewardTotal = Math.max(0, Math.floor(Number(gameManager.jungsuEarnedThisRun) || 0));
        if (this.gameOverRewardNum) this.gameOverRewardNum.string = '0';
        if (this.gameOverRewardIcon) this.gameOverRewardIcon.spriteFrame = this.gameOverFrames['icon'] || null;

        // 按钮布局：失败三枚（重开 / 升级 / 主菜单），通关两枚（升级 / 主菜单，整体居中）
        const bw = GO_BTN_W, gap = GO_BUTTON_GAP;
        for (let i = 0; i < this.gameOverBtns.length; i++) {
            const b = this.gameOverBtns[i];
            let x = 0, active = true;
            if (isClear) {
                // 通关只有升级 / 主菜单两枚，整体居中（btn2X = -bw-gap/2，btn3X = +gap/2 → 中心 ±(bw/2+gap/2)）
                if (b.kind === 'replay') active = false;
                else x = b.kind === 'upgrade' ? -(bw / 2 + gap / 2) : (bw / 2 + gap / 2);
            } else {
                // 失败三枚：btn1X=-1.5bw-gap / btn2X=-bw/2 / btn3X=+bw/2+gap（均为左边，中心再加 bw/2）
                x = b.kind === 'replay' ? -(bw + gap) : (b.kind === 'upgrade' ? 0 : (bw + gap));
            }
            b.root.active = active;
            b.baseX = x;
            b.root.setPosition(x, b.baseY, 0);
            b.scale = 1;
            b.hovered = false;
            b.pressed = false;
            b.root.setScale(1, 1, 1);
            b.opacity.opacity = 0;
            const key = b.kind === 'replay' ? 'again' : (b.kind === 'upgrade' ? 'upgrade' : 'next');
            b.sprite.spriteFrame = this.gameOverFrames[key] || null;
        }
        this.layoutGameOverReward(0);
    }

    /** 结算奖励块居中（图标 + "+" + 数字），随计数变化重排 */
    private layoutGameOverReward(value: number): void {
        if (!this.gameOverRewardIcon || !this.gameOverRewardPlus || !this.gameOverRewardNum) return;
        const iconW = 24;
        const plusW = this.gameOverLabelWidth(this.gameOverRewardPlus);
        const numW = this.gameOverLabelWidth(this.gameOverRewardNum);
        const totalW = iconW + 5 + plusW + 1 + numW;
        const blockX = -totalW / 2 - 2;      // config.lua rewardBlockOffsetX = -2
        this.gameOverRewardIcon.node.setPosition(blockX + iconW / 2, 2, 0);
        this.gameOverRewardPlus.node.setPosition(blockX + iconW + 5, 0, 0);
        this.gameOverRewardNum.node.setPosition(blockX + iconW + 5 + plusW + 1, 0, 0);
        if (this.gameOverRewardNum.string !== String(value)) this.gameOverRewardNum.string = String(value);
    }

    private gameOverLabelWidth(lb: Label): number {
        try { (lb as any).updateRenderData(true); } catch (e) { /* 老版本无该 API */ }
        const ut = lb.node.getComponent(UITransform);
        return ut ? ut.contentSize.width : 0;
    }

    /** 单位显示名（原版 lang.translateUnitName + rank 派生名；按当前语言本地化） */
    private gameOverUnitNameEn(u: any): string {
        if (!u) return '-';
        const sc = String(u.subclassName || u.subclass || '');
        if (sc) return classDisplayName(sc);
        const BY_SYM: Record<string, string> = {
            W: '전사', A: '궁수', S: '창병', M: '마법사', H: '기병', D: '결투사',
        };
        return classDisplayName(BY_SYM[String(u.symbol)] || '유닛');
    }

    /** 名字颜色随品阶（render.lua getBestUnitNameColor） */
    private gameOverGradeColor(u: any): Color {
        if (!u) return new Color(255, 255, 255, 255);
        const g = String(u.grade || 'normal');
        if (g === 'prism') return new Color(190, 176, 204, 255);
        if (g === 'advanced') return new Color(133, 224, 158, 255);
        if (g === 'rare') return new Color(112, 173, 245, 255);
        if (g === 'legendary') return new Color(252, 204, 82, 255);
        return new Color(255, 255, 255, 255);
    }

    /** 每帧时间轴：遮罩 / 窗体滑入 / 分段落位 / 奖励计数 / 按钮 hover-press 缩放 */
    private updateGameOver(dt: number): void {
        if (!this.gameOverActive || !this.gameOverWindow) return;
        this.gameOverT += dt;
        const t = this.gameOverT;
        const winAlpha = Math.min(1, Math.max(0, (t - GO_WIN_IN_DELAY) * 2.0));

        if (this.gameOverDim) {
            const a = Math.min(GO_DIM_MAX, t * GO_DIM_RATE);
            this.gameOverDim.color = new Color(0, 0, 0, Math.round(a * 255));
        }
        if (this.gameOverWinOpacity) this.gameOverWinOpacity.opacity = Math.round(winAlpha * 255);
        const yOff = Math.floor((1 - winAlpha) * GO_SLIDE_PX);
        this.gameOverWindow.setPosition(0, -GO_WINDOW_OFFSET_Y - yOff, 0);

        const seg = (start: number): { alpha: number; scale: number } => {
            const d = t - start;
            if (d < 0) return { alpha: 0, scale: 1 };
            // 原版 getImpact：alpha 直接取 winAlpha（不做逐段淡入），只有缩放冲击
            const s = d < GO_IMPACT_SEC ? 1 + GO_IMPACT_AMP * Math.exp(-GO_IMPACT_DECAY * d) : 1;
            return { alpha: winAlpha, scale: s };
        };

        const apply = (node: Node | null, op: UIOpacity | null, st: { alpha: number; scale: number }): void => {
            if (!node) return;
            node.active = st.alpha > 0.001;
            node.setScale(st.scale, st.scale, 1);
            if (op) op.opacity = Math.round(Math.max(0, Math.min(1, st.alpha)) * 255);
        };

        // 波次 1.2s / 时长 1.9s / 最强单位 2.6s / 奖励 3.3s
        apply(this.gameOverWave ? this.gameOverWave.node : null, this.gameOverWaveOpacity, seg(GO_T_WAVE));
        apply(this.gameOverTimeLabel ? this.gameOverTimeLabel.node : null, this.gameOverTimeOpacity, seg(GO_T_TIME));
        if (this.gameOverTimeValue) {
            this.gameOverTimeValue.node.active = t >= GO_T_TIME;
            this.gameOverTimeValue.node.setScale(seg(GO_T_TIME).scale, seg(GO_T_TIME).scale, 1);
        }
        const unitSt = seg(GO_T_UNIT);
        apply(this.gameOverUnitLabel ? this.gameOverUnitLabel.node : null, this.gameOverUnitOpacity, unitSt);
        if (this.gameOverUnitName) {
            this.gameOverUnitName.node.active = unitSt.alpha > 0.001;
            this.gameOverUnitName.node.setScale(unitSt.scale, unitSt.scale, 1);
        }
        if (this.gameOverUnitSprite) {
            this.gameOverUnitSprite.node.active = unitSt.alpha > 0.001 && !!this.gameOverBestUnit;
            this.gameOverUnitSprite.node.setScale(unitSt.scale, unitSt.scale, 1);
            const arr = this.gameOverBestUnit ? this.unitFrames[String(this.gameOverBestUnit.symbol)] : null;
            if (arr && arr.length > 0) this.gameOverUnitSprite.spriteFrame = arr[this.unitFrameIdx % arr.length];
        }

        const rw = seg(GO_T_REWARD);
        if (this.gameOverRewardIcon) {
            this.gameOverRewardIcon.node.parent!.active = rw.alpha > 0.001;
            this.gameOverRewardIcon.node.parent!.setScale(rw.scale, rw.scale, 1);
            const ac = this.gameOverRewardIcon.color;
            this.gameOverRewardIcon.color = new Color(ac.r, ac.g, ac.b, Math.round(rw.alpha * 255));
        }
        if (t >= GO_T_REWARD) {
            const countT = t - GO_T_REWARD;
            let p = Math.min(1, countT / GO_REWARD_COUNT_SEC);
            p = 1 - Math.pow(1 - p, 4);      // easeOutQuart
            this.layoutGameOverReward(Math.floor(this.gameOverRewardTotal * p));
        }

        // 按钮 4.0 / 4.2 / 4.4 依次淡入
        for (let i = 0; i < this.gameOverBtns.length; i++) {
            const b = this.gameOverBtns[i];
            if (!b.root.active) continue;
            const startIdx = b.kind === 'replay' ? GO_T_BTN1 : (b.kind === 'upgrade' ? GO_T_BTN2 : GO_T_BTN3);
            const d = t - startIdx;
            const a = d < 0 ? 0 : Math.min(1, d * 2) * winAlpha;
            b.opacity.opacity = Math.round(a * 255);
            const canHover = t >= GO_T_BTN1 && !this.gameOverPendingAction;
            const target = b.pressed ? GO_PRESS_SCALE : (canHover && b.hovered ? GO_HOVER_SCALE : 1);
            const rate = b.pressed ? GO_PRESS_RATE : (b.hovered ? GO_HOVER_RATE : GO_RELEASE_RATE);
            b.scale += (target - b.scale) * Math.min(1, dt * rate);
            b.root.setScale(b.scale, b.scale, 1);
        }

        // 待执行动作（原版 pendingGameOverTimer 0.15s → 复位按钮态再切场景）
        if (this.gameOverPendingAction) {
            this.gameOverPendingT -= dt;
            if (this.gameOverPendingT <= 0) {
                const action = this.gameOverPendingAction;
                this.gameOverPendingAction = null;
                for (let i = 0; i < this.gameOverBtns.length; i++) this.gameOverBtns[i].pressed = false;
                this.hideGameOver();
                if (action === 'restart') {
                    menuSystem.startRun();
                } else if (action === 'upgrade') {
                    this.openUpgrade();
                } else {
                    menuSystem.open('menu');
                }
            }
        }
    }

    private onGameOverButton(kind: string): void {
        if (this.gameOverPendingAction) return;
        this.playClip('click');
        for (let i = 0; i < this.gameOverBtns.length; i++) {
            const b = this.gameOverBtns[i];
            if (b.kind === kind) b.pressed = true;
        }
        this.gameOverPendingAction = kind === 'replay' ? 'restart' : (kind === 'upgrade' ? 'upgrade' : 'menu');
        this.gameOverPendingT = GO_PENDING_SEC;
    }

    private hideGameOver(): void {
        if (!this.gameOverActive) return;
        this.gameOverActive = false;
        this.gameOverT = 0;
        this.gameOverPendingAction = null;
        this.gameOverPendingT = 0;
        if (this.gameOverRoot) this.gameOverRoot.active = false;
        if (this.activePanel === 'GameOver') this.activePanel = null;
    }

    /** 原版 F3/F4 开发键：直接进入失败 / 通关结算（只用于开发调试构建） */
    private forceGameOverScreen(isClear: boolean): void {
        this.simActive = false;
        this.pendingEnding = null;
        this.endingDelay = 0;
        if (isClear) {
            gameManager.gameOver = true;
            gameManager.gameClear = true;
            gameManager.baseHP = Math.max(1, gameManager.baseHP);
            if (gameManager.wave < 10) gameManager.wave = 10;
        } else {
            gameManager.baseHP = 0;
            gameManager.gameOver = true;
            gameManager.gameClear = false;
        }
        this.showGameOver(isClear);
    }


    // ================= 设置面板（原版 main.lua drawMenuSettingsOverlay 7896-8140 / 6537-6818） =================
    // 层序（自底向上）：dim(0.65, 仅 open) → optionwindow(随弹簧) → pausebackground(-20) →
    // optionpaperbackground → 列表(236x108 裁剪) → 语言下拉浮层 → 滚动条 → 标题(暂停背景 0.22 处) →
    // back/option 双态按钮 + 小绳扣 → optionwindow_topbar → optionwindowrope(-8) → reset 确认窗。
    // 坐标：窗口内一律按 oy=0 设计（整窗由 settingsY 平移），lua x → local x-320、lua y → local 180-y。
    private buildSettingsView(): void {
        const panel = this.systemPanels['SettingsPanel'];
        if (!panel) return;
        for (const c of panel.children.slice()) c.active = false;

        const root = this.makeUINode(panel, 'setRoot', LUA_W, LUA_H, 0, 0);
        this.settingsRoot = root;

        const dim = this.makeUISprite(root, 'setDim', LUA_W, LUA_H, 0, 0);
        dim.spriteFrame = this.whiteFrame;
        dim.color = new Color(0, 0, 0, 166);
        this.settingsDim = dim;

        const win = this.makeUINode(root, 'setWindow', LUA_W, LUA_H, 0, 0);
        this.settingsWindow = win;
        this.settingsWindowBg = this.makeUISprite(win, 'setWindowBg', LUA_W, LUA_H, 0, 0);
        this.settingsPauseBg = this.makeUISprite(win, 'setPauseBg', LUA_W, LUA_H, -20, 0);
        this.settingsPaper = this.makeUISprite(win, 'setPaper', LUA_W, LUA_H, 0, 0);

        const mkLabel = (parent: Node, name: string, x: number, anchorX: number,
            width: number, align: number): Label => {
            const n = this.makeUINode(parent, name, width, SET_FONT + 2, x, 0);
            const ut = n.getComponent(UITransform)!;
            ut.setAnchorPoint(anchorX, 0.5);
            const lb = n.addComponent(Label);
            lb.fontSize = SET_FONT;
            lb.lineHeight = SET_FONT + 2;
            lb.color = new Color(0, 0, 0, 235);
            lb.overflow = Label.Overflow.NONE;
            lb.horizontalAlign = align;
            lb.verticalAlign = Label.VerticalAlign.CENTER;
            if (this.pixelFont) this.setUiFontLb(lb);
            return lb;
        };

        // 列表裁剪区（stencil replace）：只显示 108px 视口内的行
        const list = this.makeUINode(win, 'setList', SET_LIST_W, SET_LIST_H, 8, -28);
        this.settingsListRoot = list;
        const mask = list.addComponent(Mask);
        mask.type = Mask.Type.GRAPHICS_RECT;

        const gfxN = this.makeUINode(list, 'setGfx', SET_LIST_W, SET_LIST_H, 0, 0);
        this.settingsGfx = gfxN.addComponent(Graphics);

        for (let i = 0; i < SET_ROWS; i++) {
            this.settingsRowLabels[i] = mkLabel(list, 'setRowLabel' + i, -118, 0, 140,
                Label.HorizontalAlign.LEFT);
        }

        // 按钮行（Reset）的盒子绘制在行文字之上（原版先画 label 再画控件，盒子会盖住左列文字）
        const gfxTopN = this.makeUINode(list, 'setGfxTop', SET_LIST_W, SET_LIST_H, 0, 0);
        this.settingsGfxTop = gfxTopN.addComponent(Graphics);

        // 控件文字与箭头在盒子之上（原版 drawSettingsWidgets 在盒子后绘制文字）
        for (let i = 0; i < SET_ROWS; i++) {
            let ctlX = 20, ctlAnchor = 0.5, ctlW = 112;
            if (i === 1 || i === 2) { ctlX = -48; ctlAnchor = 0; ctlW = 40; }
            else if (i === 3) { ctlX = -32; ctlAnchor = 0; ctlW = 90; }
            else if (i === 5) { ctlX = -10; ctlAnchor = 0.5; ctlW = 164; }
            this.settingsCtlLabels[i] = mkLabel(list, 'setCtl' + i, ctlX, ctlAnchor, ctlW,
                Label.HorizontalAlign.CENTER);
            this.settingsArrowL[i] = mkLabel(list, 'setArrowL' + i, -46, 0, 20,
                Label.HorizontalAlign.LEFT);
            this.settingsArrowR[i] = mkLabel(list, 'setArrowR' + i, 84, 0, 20,
                Label.HorizontalAlign.LEFT);
        }

        // 语言下拉浮层（不参与裁剪，盖在列表之上；节点随纸面下坠一起移动）
        const dd = this.makeUINode(win, 'setDropdown', LUA_W, LUA_H, 0, 0);
        this.settingsDropdownGfx = dd.addComponent(Graphics);
        for (let i = 0; i < SET_LANG_OPTIONS.length; i++) {
            this.settingsDropdownLabels[i] = mkLabel(dd, 'setDropLabel' + i, -24, 0, 100,
                Label.HorizontalAlign.LEFT);
        }

        const sb = this.makeUINode(win, 'setScrollbar', LUA_W, LUA_H, 0, 0);
        this.settingsScrollGfx = sb.addComponent(Graphics);

        // 标题（pausebackground 垂直 22% + offsetY 15，水平居中于背景中心 +106）
        const title = mkLabel(win, 'setTitle', 86, 0.5, 200, Label.HorizontalAlign.CENTER);
        title.string = t('settings_title');
        title.color = new Color(46, 34, 47, 255);
        this.settingsTitle = title;

        // 顶部绳扣按钮（44x52）：左=back（暗底，hover 亮）/ 右=option（暗底+亮面常显）
        const mkBtn = (name: string, x: number, y: number): Sprite =>
            this.makeUISprite(win, name, SET_BTN_W, SET_BTN_H, x, y);
        this.settingsBackDark = mkBtn('setBackDark', -156, 87);
        this.settingsBackLit = mkBtn('setBackLit', -156, 87);
        this.settingsOptDark = mkBtn('setOptDark', -108, 92);
        this.settingsOptLit = mkBtn('setOptLit', -108, 92);
        this.settingsRopeBack = mkBtn('setRopeBack', -156, 107);
        this.settingsRopeOpt = mkBtn('setRopeOpt', -108, 112);
        this.settingsTopbar = this.makeUISprite(win, 'setTopbar', LUA_W, LUA_H, 0, 0);
        this.settingsRope = this.makeUISprite(win, 'setRopeOverlay', LUA_W, LUA_H, 0, 8);

        // reset 确认窗（messagewindow 310x94，中心 (320,300)；弹簧上下滑）
        const cf = this.makeUINode(win, 'setConfirm', LUA_W, LUA_H, 0, 0);
        cf.active = false;
        this.settingsConfirmRoot = cf;
        this.settingsConfirmBg = this.makeUISprite(cf, 'setConfirmBg', SET_CONFIRM_W, SET_CONFIRM_H, 0, -120);
        const cg = this.makeUINode(cf, 'setConfirmGfx', LUA_W, LUA_H, 0, 0);
        this.settingsConfirmGfx = cg.addComponent(Graphics);
        const cprompt = mkLabel(cf, 'setConfirmPrompt', 0, 0.5, 300, Label.HorizontalAlign.CENTER);
        cprompt.string = t('settings_confirm_reset');
        cprompt.color = new Color(229, 226, 240, 255);
        cprompt.node.setPosition(0, 180 - (SET_CONFIRM_PROMPT_Y + SET_FONT / 2), 0);
        this.settingsConfirmPrompt = cprompt;
        const cyes = mkLabel(cf, 'setConfirmYes', SET_CONFIRM_YES_X - LUA_W / 2, 0, 60,
            Label.HorizontalAlign.LEFT);
        cyes.string = t('menu_yes');
        cyes.color = new Color(242, 230, 201, 255);
        cyes.node.setPosition(SET_CONFIRM_YES_X - LUA_W / 2,
            180 - (SET_CONFIRM_LABEL_Y + SET_FONT / 2), 0);
        this.settingsConfirmYes = cyes;
        const cno = mkLabel(cf, 'setConfirmNo', SET_CONFIRM_NO_RIGHT - LUA_W / 2, 1, 40,
            Label.HorizontalAlign.RIGHT);
        cno.string = t('menu_no');
        cno.color = new Color(242, 230, 201, 255);
        cno.node.setPosition(SET_CONFIRM_NO_RIGHT - LUA_W / 2,
            180 - (SET_CONFIRM_LABEL_Y + SET_FONT / 2), 0);
        this.settingsConfirmNo = cno;

        // 全屏输入拦截层（最上层）：所有点击 / 拖拽 / 滚轮都在这里换算成 lua 坐标处理
        const inpN = this.makeUINode(root, 'setInput', LUA_W, LUA_H, 0, 0);
        const inp = inpN.addComponent(Sprite);
        inp.type = Sprite.Type.SIMPLE;
        inp.sizeMode = Sprite.SizeMode.CUSTOM;
        inp.spriteFrame = this.whiteFrame;
        inp.color = new Color(255, 255, 255, 0);
        this.settingsInput = inpN;
        inpN.on(Node.EventType.TOUCH_START, (e: any) => {
            if (e) e.propagationStopped = true;
            const v = this.settingsUIXY(e);
            this.settingsPointerDown(v.x, v.y);
        });
        inpN.on(Node.EventType.TOUCH_MOVE, (e: any) => {
            const v = this.settingsUIXY(e);
            this.settingsMouse.set(v.x, v.y, 0);
            this.settingsPointerMove(v.x, v.y);
        });
        inpN.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.settingsPointerUp();
        });
        inpN.on(Node.EventType.TOUCH_CANCEL, () => this.settingsPointerUp());
        inpN.on(Node.EventType.MOUSE_MOVE, (e: any) => {
            const v = this.settingsUIXY(e);
            this.settingsMouse.set(v.x, v.y, 0);
        });
        inpN.on(Node.EventType.MOUSE_WHEEL, (e: any) => {
            if (!this.settingsOpen) return;
            const dy = e && typeof e.getScrollY === 'function' ? Number(e.getScrollY()) : 0;
            if (!dy) return;
            this.settingsScrollY = Math.max(0, Math.min(this.settingsScrollMax,
                this.settingsScrollY + (-dy) * 24));
        });

        // 贴图（原版 uiAssets：optionwindow / pausebackground / optionpaperbackground / ...）
        const load = (file: string, apply: (sf: SpriteFrame) => void): void => {
            resources.load('textures/orig/background/menu/' + file + '/spriteFrame',
                SpriteFrame, (err, f) => {
                    if (err || !f) return;
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    apply(this.cleanFrame(f));
                });
        };
        load('optionwindow', (sf) => { if (this.settingsWindowBg) this.settingsWindowBg.spriteFrame = sf; });
        load('pausebackground', (sf) => { if (this.settingsPauseBg) this.settingsPauseBg.spriteFrame = sf; });
        load('optionpaperbackground', (sf) => { if (this.settingsPaper) this.settingsPaper.spriteFrame = sf; });
        load('optionwindow_topbar', (sf) => { if (this.settingsTopbar) this.settingsTopbar.spriteFrame = sf; });
        load('optionwindowrope', (sf) => { if (this.settingsRope) this.settingsRope.spriteFrame = sf; });
        load('optionbutton', (sf) => { if (this.settingsOptLit) this.settingsOptLit.spriteFrame = sf; });
        load('optionbutton_dark', (sf) => { if (this.settingsOptDark) this.settingsOptDark.spriteFrame = sf; });
        load('pausebackbutton', (sf) => { if (this.settingsBackLit) this.settingsBackLit.spriteFrame = sf; });
        load('pausebackbutton_dark', (sf) => { if (this.settingsBackDark) this.settingsBackDark.spriteFrame = sf; });
        load('optionbuttonrope', (sf) => {
            if (this.settingsRopeBack) this.settingsRopeBack.spriteFrame = sf;
            if (this.settingsRopeOpt) this.settingsRopeOpt.spriteFrame = sf;
        });
        load('messagewindow', (sf) => { if (this.settingsConfirmBg) this.settingsConfirmBg.spriteFrame = sf; });
    }

    private openSettings(): void {
        if (!this.settingsRoot) return;
        if (this.activePanel === 'SettingsPanel') return;
        // 原版设置浮层是叠加在当前菜单之上的（main.lua drawMenuSettingsOverlay），
        // 因此这里不能 showScreen（会把 MainMenu 一起隐藏 → 背后露出局内画面）。
        // 记住来源屏，关闭动画结束后再把它恢复为 activePanel。
        const prev = this.activePanel;
        this.settingsPrevPanel = prev;
        this.settingsReturn = (prev === 'MainMenu' || prev === 'StageSelect') ? prev : null;
        this.settingsInRun = this.settingsReturn === null;
        this.settingsOpen = true;
        this.settingsPaperT = 0;
        this.settingsScrollY = 0;
        this.settingsScrollMax = SET_ROWS * SET_ROW_H - SET_LIST_H;
        this.settingsDropdownOpen = false;
        this.settingsDragSlider = -1;
        this.settingsDragScroll = false;
        this.settingsMouse.set(-9999, -9999, 0);
        this.settingsConfirmActive = false;
        this.settingsConfirmLeaving = false;
        this.settingsRoot.active = true;
        // 面板置顶但不隐藏来源屏（原版设置浮层叠加在菜单之上）
        this.activePanel = 'SettingsPanel';
        const pnl = this.systemPanels['SettingsPanel'];
        if (pnl) {
            pnl.active = true;
            const p = pnl.parent;
            if (p) pnl.setSiblingIndex(p.children.length - 1);
        }
    }

    /** 开始关闭：整窗弹簧滑回 hiddenY，滑完才切回来源屏（原版 closeMenuSettingsOverlay） */
    private closeSettings(): void {
        if (!this.settingsOpen) return;
        this.settingsOpen = false;
        this.settingsDropdownOpen = false;
        this.settingsDragSlider = -1;
        this.settingsDragScroll = false;
        this.settingsConfirmActive = false;
        this.settingsConfirmLeaving = false;
        if (this.settingsConfirmRoot) this.settingsConfirmRoot.active = false;
    }

    private updateSettings(dt: number): void {
        if (!this.settingsRoot || !this.settingsWindow) return;
        this.settingsTime += dt;

        // 弹簧（k=90 d=14 maxV=2000 snapEps=0.5）
        const target = this.settingsOpen ? 0 : -LUA_H;
        let v = this.settingsV + ((target - this.settingsY) * SET_SPRING_K - SET_SPRING_D * this.settingsV) * dt;
        if (v > SET_SPRING_MAXV) v = SET_SPRING_MAXV;
        if (v < -SET_SPRING_MAXV) v = -SET_SPRING_MAXV;
        this.settingsV = v;
        this.settingsY += v * dt;
        if (Math.abs(v) < 0.02 && Math.abs(target - this.settingsY) < 0.5) {
            this.settingsY = target;
            this.settingsV = 0;
        }
        if (this.settingsOpen) this.settingsPaperT += dt;

        // 关闭动画播完 → 收起面板并恢复来源屏（来源屏从未被隐藏）
        if (!this.settingsOpen && this.settingsY <= -LUA_H + 0.5) {
            this.settingsRoot.active = false;
            const pnl = this.systemPanels['SettingsPanel'];
            if (pnl) pnl.active = false;
            this.activePanel = this.settingsPrevPanel;
            this.settingsPrevPanel = null;
            this.settingsReturn = null;
            return;
        }

        const oy = Math.round(this.settingsY);
        this.settingsWindow.setPosition(0, -oy, 0);

        // 纸面下坠：0.08s 后 0.45s easeOutCubic 从 -40 落到 0
        const tPaper = this.settingsPaperT;
        const paperActive = tPaper >= SET_DROP_DELAY;
        let extraY = -SET_DROP_PX;
        if (paperActive) {
            let p = Math.min(1, (tPaper - SET_DROP_DELAY) / SET_DROP_DUR);
            p = 1 - Math.pow(1 - p, 3);
            extraY = -SET_DROP_PX * (1 - p);
        }
        this.settingsExtraY = extraY;

        if (this.settingsDim) this.settingsDim.node.active = this.settingsOpen;
        if (this.settingsPauseBg) {
            this.settingsPauseBg.node.active = paperActive;
            this.settingsPauseBg.node.setPosition(-20, -extraY, 0);
        }
        if (this.settingsPaper) {
            this.settingsPaper.node.active = paperActive;
            this.settingsPaper.node.setPosition(0, -extraY, 0);
        }
        if (this.settingsListRoot) {
            this.settingsListRoot.active = paperActive;
            this.settingsListRoot.setPosition(8, -28 - extraY, 0);
        }
        if (this.settingsDropdownGfx) {
            this.settingsDropdownGfx.node.setPosition(0, -extraY, 0);
        }
        if (this.settingsTitle) {
            this.settingsTitle.node.active = paperActive;
            this.settingsTitle.node.setPosition(86, 81 - extraY, 0);
        }

        // 顶部绳扣：hover → 绳扣下坠 6px（速率 18）
        const rxBack = SET_ROPE_BACK.x + SET_ROPE_OFF_X;
        const rxOpt = SET_ROPE_OPT.x + SET_ROPE_OFF_X;
        const oscBack = this.settingsOsc(1);
        const oscOpt = this.settingsOsc(2);
        const ryBackHit = Math.floor(SET_ROPE_BACK.y + SET_ROPE_OFF_Y + oy + oscBack + this.settingsDropBack);
        const ryOptHit = Math.floor(SET_ROPE_OPT.y + SET_ROPE_OFF_Y + oy + oscOpt + this.settingsDropOpt);
        const mx = this.settingsMouse.x, my = this.settingsMouse.y;
        let hoverBack = false, hoverOpt = false;
        if (this.settingsOpen) {
            hoverBack = mx >= rxBack && mx < rxBack + SET_BTN_W
                && my >= ryBackHit + SET_BTN_OFF_Y && my < ryBackHit + SET_BTN_OFF_Y + SET_BTN_H;
            hoverOpt = mx >= rxOpt && mx < rxOpt + SET_BTN_W
                && my >= ryOptHit + SET_BTN_OFF_Y && my < ryOptHit + SET_BTN_OFF_Y + SET_BTN_H;
        }
        const dropRate = Math.min(1, dt * SET_HOVER_RATE);
        this.settingsDropBack += ((hoverBack ? SET_HOVER_DROP : 0) - this.settingsDropBack) * dropRate;
        this.settingsDropOpt += ((hoverOpt ? SET_HOVER_DROP : 0) - this.settingsDropOpt) * dropRate;

        // 按钮 / 小绳扣位置（local y 与 oy 无关：180 - luaY + oy）
        const yBackBtn = 87 - oscBack - this.settingsDropBack;
        const yOptBtn = 92 - oscOpt - this.settingsDropOpt;
        const setSprite = (sp: Sprite | null, x: number, y: number, on: boolean): void => {
            if (!sp) return;
            sp.node.active = on;
            sp.node.setPosition(x, y, 0);
        };
        setSprite(this.settingsBackDark, -156, yBackBtn, !hoverBack);
        setSprite(this.settingsBackLit, -156, yBackBtn, hoverBack);
        setSprite(this.settingsOptDark, -108, yOptBtn, true);
        setSprite(this.settingsOptLit, -108, yOptBtn, true);
        setSprite(this.settingsRopeBack, -156, 107 - oscBack - this.settingsDropBack, true);
        setSprite(this.settingsRopeOpt, -108, 112 - oscOpt - this.settingsDropOpt, true);

        this.drawSettingsRows(paperActive, extraY);
        this.updateSettingsConfirm(dt);

        // 音量即时生效（原版 slider set → setVolume；BGM 保留 0.55 基准）
        if (this.audio) this.audio.volume = Math.max(0, Math.min(1, menuSystem.sfxVolume));
        if (this.bgm) this.bgm.volume = 0.55 * Math.max(0, Math.min(1, menuSystem.bgmVolume));
    }

    /** 绳扣轻摆：amp=2 period=4s phaseStep=0.8（原版 ropeOsc，按位置索引 1..4） */
    private settingsOsc(idx: number): number {
        return SET_OSC_AMP * Math.sin((this.settingsTime / SET_OSC_PERIOD) * 2 * Math.PI
            + idx * SET_OSC_STEP);
    }

    /** 列表 6 行（文字 + Graphics 控件）+ 语言下拉 + 滚动条 */
    private drawSettingsRows(paperActive: boolean, extraY: number): void {
        const scrollY = this.settingsScrollY;
        const g = this.settingsGfx;
        if (g) g.clear();
        const gt = this.settingsGfxTop;
        if (gt) gt.clear();

        const fill = (x: number, top: number, w: number, h: number, c: Color): void => {
            if (!g) return;
            g.fillColor = c;
            g.rect(x, top - h, w, h);
            g.fill();
        };
        const box = (x: number, top: number, w: number, h: number, fc: Color, bc: Color): void => {
            fill(x + 1, top, w - 2, h, fc);
            fill(x, top - 1, w, h - 2, fc);
            fill(x + 1, top, w - 2, 1, bc);
            fill(x + 1, top - h + 1, w - 2, 1, bc);
            fill(x, top - h + 1, 1, h - 2, bc);
            fill(x + w - 1, top - h + 1, 1, h - 2, bc);
        };
        const COL_FILL = new Color(187, 183, 153, 255);
        const COL_BORDER = new Color(62, 53, 70, 255);
        const COL_TRACK = new Color(162, 158, 133, 255);
        const COL_HANDLE = new Color(238, 233, 195, 255);

        const dispLabel = this.settingsDisplayLabel();
        const langLabel = this.settingsLangLabel();
        const tutorialLabel = t(menuSystem.tutorialEnabled ? 'settings_enabled' : 'settings_disabled');
        const pctBgm = Math.floor(menuSystem.bgmVolume * 100 + 0.5) + '%';
        const pctSfx = Math.floor(menuSystem.sfxVolume * 100 + 0.5) + '%';

        for (let i = 0; i < SET_ROWS; i++) {
            const rowTop = 54 - i * SET_ROW_H + scrollY;
            const visible = paperActive && rowTop > -54 - SET_ROW_H && rowTop - SET_ROW_H < 54;
            const y = rowTop - 13;
            const lb = this.settingsRowLabels[i];
            if (lb) {
                lb.node.active = visible;
                if (visible) { lb.node.setPosition(-118, y, 0); lb.string = t(SET_ROW_LABELS[i]); }
            }
            const ctl = this.settingsCtlLabels[i];
            const al = this.settingsArrowL[i];
            const ar = this.settingsArrowR[i];
            if (ctl) {
                ctl.node.active = visible;
                if (visible) ctl.node.setPosition(i === 0 || i === 4 ? 20
                    : (i === 1 || i === 2) ? -48 : i === 3 ? -32 : -10, y, 0);
            }
            if (al) al.node.active = visible && (i === 0 || i === 4);
            if (ar) ar.node.active = visible && (i === 0 || i === 3 || i === 4);
            if (visible) {
                if (al) { al.node.setPosition(-46, y, 0); al.string = '<'; }
                if (ar) { ar.node.setPosition(i === 3 ? 68 : 84, y, 0); ar.string = i === 3 ? 'v' : '>'; }
            }

            if (visible) {
                if (i === 0 && ctl) ctl.string = dispLabel;
                else if (i === 1 && ctl) ctl.string = pctBgm;
                else if (i === 2 && ctl) ctl.string = pctSfx;
                else if (i === 3 && ctl) ctl.string = langLabel;
                else if (i === 4 && ctl) ctl.string = tutorialLabel;
                else if (i === 5 && ctl) {
                    ctl.string = t(SET_ROW_LABELS[5]);
                    const disabled = this.settingsInRun;
                    ctl.color = disabled ? new Color(86, 82, 76, 199) : new Color(163, 58, 58, 255);
                }
                if (i !== 5 && ctl) ctl.color = new Color(0, 0, 0, 235);
            }

            if (!visible) continue;
            if (i === 1 || i === 2) {
                const t = Math.max(0, Math.min(1, i === 1 ? menuSystem.bgmVolume : menuSystem.sfxVolume));
                fill(-12, rowTop - 8, SET_BAR_W, 2, COL_TRACK);
                const kx = -12 + Math.floor(t * (SET_BAR_W - 8) + 0.5);
                box(kx, rowTop - 6, 8, 14, COL_HANDLE, COL_BORDER);
            } else if (i === 3) {
                box(-40, rowTop - 4, 120, 18, COL_HANDLE, COL_BORDER);
            } else if (i === 5 && gt) {
                const fillT = (x: number, top: number, w: number, h: number, c: Color): void => {
                    gt.fillColor = c;
                    gt.rect(x, top - h, w, h);
                    gt.fill();
                };
                const boxT = (x: number, top: number, w: number, h: number, fc: Color, bc: Color): void => {
                    fillT(x + 1, top, w - 2, h, fc);
                    fillT(x, top - 1, w, h - 2, fc);
                    fillT(x + 1, top, w - 2, 1, bc);
                    fillT(x + 1, top - h + 1, w - 2, 1, bc);
                    fillT(x, top - h + 1, 1, h - 2, bc);
                    fillT(x + w - 1, top - h + 1, 1, h - 2, bc);
                };
                if (this.settingsInRun) {
                    fillT(-94, rowTop - 4, 168, 18, new Color(173, 169, 145, 217));
                    fillT(-95, rowTop - 3, 170, 16, new Color(173, 169, 145, 217));
                    fillT(-94, rowTop - 4, 168, 1, new Color(122, 116, 104, 242));
                    fillT(-94, rowTop - 21, 168, 1, new Color(122, 116, 104, 242));
                    fillT(-95, rowTop - 3, 1, 16, new Color(122, 116, 104, 242));
                    fillT(74, rowTop - 3, 1, 16, new Color(122, 116, 104, 242));
                } else {
                    boxT(-95, rowTop - 4, 170, 18, COL_FILL, COL_BORDER);
                }
            }
        }

        // 语言下拉浮层（展开时画在列表之上；每项 26 高，侧边框连续）
        // 窗口级坐标：语言行顶 = 54-3*26 = -24（list 局部）+ list 中心偏移 -28 → -52；展开起点再 -22
        const dg = this.settingsDropdownGfx;
        if (dg) dg.clear();
        const ddOpen = paperActive && this.settingsDropdownOpen;
        if (ddOpen && dg) {
            const listTop3 = -52 + scrollY;
            const boxTop = listTop3 - 22;
            for (let i = 0; i < SET_LANG_OPTIONS.length; i++) {
                const optTop = boxTop - i * SET_ROW_H;
                dg.fillColor = COL_HANDLE;
                dg.rect(-31, optTop - SET_ROW_H, 118, SET_ROW_H); dg.fill();
                dg.rect(-32, optTop - SET_ROW_H + 1, 120, SET_ROW_H - 2); dg.fill();
                dg.fillColor = COL_BORDER;
                dg.rect(-31, optTop - 1, 118, 1); dg.fill();
                dg.rect(-31, optTop - SET_ROW_H, 118, 1); dg.fill();
                dg.rect(-32, optTop - SET_ROW_H + 1, 1, SET_ROW_H - 2); dg.fill();
                dg.rect(87, optTop - SET_ROW_H + 1, 1, SET_ROW_H - 2); dg.fill();
                const lb2 = this.settingsDropdownLabels[i];
                if (lb2) {
                    lb2.node.active = true;
                    lb2.node.setPosition(-24, optTop - 13, 0);
                    lb2.string = t(SET_LANG_OPTIONS[i][1]);
                }
            }
        } else {
            for (let i = 0; i < this.settingsDropdownLabels.length; i++) {
                this.settingsDropdownLabels[i].node.active = false;
            }
        }

        // 滚动条（track 5x96 @ x=438；thumb 7 宽）
        const sg = this.settingsScrollGfx;
        if (sg) sg.clear();
        const maxY = this.settingsScrollMax;
        if (sg && paperActive && maxY > 0) {
            const trackTop = 20 - extraY;
            const trackH = SET_LIST_H - 12;
            const totalH = SET_LIST_H + maxY;
            let thumbH = Math.max(16, Math.floor(trackH * (SET_LIST_H / Math.max(1, totalH)) + 0.5));
            if (thumbH > trackH) thumbH = trackH;
            const travel = Math.max(1, trackH - thumbH);
            const t = Math.max(0, Math.min(1, scrollY / maxY));
            const thumbTop = trackTop - Math.floor(t * travel + 0.5);
            sg.fillColor = new Color(50, 43, 56, 102);
            sg.rect(118, trackTop - trackH, 5, trackH); sg.fill();
            sg.fillColor = new Color(184, 173, 131, 242);
            sg.rect(118, thumbTop - thumbH, 5, thumbH); sg.fill();
            sg.rect(117, thumbTop - 1 - (thumbH - 2), 7, thumbH - 2); sg.fill();
            sg.fillColor = new Color(58, 49, 66, 250);
            sg.rect(118, thumbTop - 1, 5, 1); sg.fill();
            sg.rect(118, thumbTop - thumbH, 5, 1); sg.fill();
            sg.rect(117, thumbTop - 1 - (thumbH - 2), 1, thumbH - 2); sg.fill();
            sg.rect(123, thumbTop - 1 - (thumbH - 2), 1, thumbH - 2); sg.fill();
            if (thumbH >= 14) {
                const gripTop = thumbTop - Math.floor(thumbH * 0.5 - 2 + 0.5);
                sg.fillColor = new Color(91, 74, 95, 242);
                sg.rect(119, gripTop - 1, 3, 1); sg.fill();
                sg.rect(119, gripTop - 5, 3, 1); sg.fill();
            }
        }
    }

    private updateSettingsConfirm(dt: number): void {
        if (!this.settingsConfirmRoot) return;
        this.settingsConfirmRoot.active = this.settingsConfirmActive;
        if (!this.settingsConfirmActive) return;
        if (this.settingsConfirmPrompt) this.settingsConfirmPrompt.node.active = true;

        // 打开 y = 370 → 253；关闭滑到 370 后隐藏（原版 k=90 d=12）
        const target = this.settingsConfirmLeaving ? LUA_H + 10 : SET_CONFIRM_Y;
        let v = this.settingsConfirmV
            + ((target - this.settingsConfirmY) * SET_CONFIRM_SPRING_K
                - SET_CONFIRM_SPRING_D * this.settingsConfirmV) * dt;
        if (v > SET_CONFIRM_SPRING_MAXV) v = SET_CONFIRM_SPRING_MAXV;
        if (v < -SET_CONFIRM_SPRING_MAXV) v = -SET_CONFIRM_SPRING_MAXV;
        this.settingsConfirmV = v;
        this.settingsConfirmY += v * dt;
        if (this.settingsConfirmLeaving) {
            if (this.settingsConfirmY >= LUA_H + 9) {
                this.settingsConfirmActive = false;
                this.settingsConfirmLeaving = false;
                this.settingsConfirmRoot.active = false;
                return;
            }
        } else if (Math.abs(v) < 0.02 && Math.abs(target - this.settingsConfirmY) < 0.5) {
            this.settingsConfirmY = target;
            this.settingsConfirmV = 0;
        }
        this.settingsConfirmRoot.setPosition(0, SET_CONFIRM_Y - this.settingsConfirmY, 0);

        // YES / NO hover 下划线（0.20s 展开 / 0.10s 收回）
        const mx = this.settingsMouse.x, my = this.settingsMouse.y;
        const yes = this.settingsConfirmRectYes();
        const no = this.settingsConfirmRectNo();
        const over = (r: number[]): boolean =>
            mx >= r[0] && mx <= r[0] + r[2] && my >= r[1] && my <= r[1] + r[3];
        const hoverYes = !this.settingsConfirmLeaving && over(yes);
        const hoverNo = !this.settingsConfirmLeaving && over(no);
        const grow = dt / 0.20, shrink = dt / 0.10;
        this.settingsUlYes = Math.max(0, Math.min(1,
            this.settingsUlYes + (hoverYes ? grow : -shrink)));
        this.settingsUlNo = Math.max(0, Math.min(1,
            this.settingsUlNo + (hoverNo ? grow : -shrink)));

        const cg = this.settingsConfirmGfx;
        if (!cg) return;
        cg.clear();
        cg.fillColor = new Color(242, 166, 94, 255);
        const ulTop = 180 - (SET_CONFIRM_LABEL_Y + SET_CONFIRM_LH + 8);
        if (this.settingsUlYes > 0) {
            const w = Math.max(1, Math.floor((SET_CONFIRM_YES_W + SET_CONFIRM_HIT_PADX * 2) * this.settingsUlYes + 0.5));
            cg.rect(yes[0] - LUA_W / 2, ulTop, w, 1); cg.fill();
        }
        if (this.settingsUlNo > 0) {
            const w = Math.max(1, Math.floor((SET_CONFIRM_NO_W + SET_CONFIRM_HIT_PADX * 2) * this.settingsUlNo + 0.5));
            cg.rect(no[0] - LUA_W / 2, ulTop, w, 1); cg.fill();
        }
    }

    /** YES / NO 命中矩形（lua 坐标，含 pad） */
    private settingsConfirmRectYes(): number[] {
        return [SET_CONFIRM_YES_X - SET_CONFIRM_HIT_PADX,
            SET_CONFIRM_LABEL_Y - SET_CONFIRM_HIT_PADY,
            SET_CONFIRM_YES_W + SET_CONFIRM_HIT_PADX * 2,
            SET_CONFIRM_LH + SET_CONFIRM_HIT_PADY * 2];
    }

    private settingsConfirmRectNo(): number[] {
        const noX = SET_CONFIRM_NO_RIGHT - SET_CONFIRM_NO_W;
        return [noX - SET_CONFIRM_HIT_PADX,
            SET_CONFIRM_LABEL_Y - SET_CONFIRM_HIT_PADY,
            SET_CONFIRM_NO_W + SET_CONFIRM_HIT_PADX * 2,
            SET_CONFIRM_LH + SET_CONFIRM_HIT_PADY * 2];
    }

    private settingsUIXY(e: any): Vec3 {
        const out = new Vec3(-9999, -9999, 0);
        if (!e || !this.settingsRoot) return out;
        const p = e.getUILocation ? e.getUILocation() : null;
        if (!p) return out;
        const ut = this.settingsRoot.getComponent(UITransform);
        if (!ut) return out;
        const v = ut.convertToNodeSpaceAR(new Vec3(p.x, p.y, 0));
        out.set(v.x + LUA_W / 2, LUA_H / 2 - v.y, 0);
        return out;
    }

    private settingsPointerDown(mx: number, my: number): void {
        if (!this.settingsOpen) return;
        if (this.settingsConfirmActive) {
            if (this.settingsConfirmLeaving) return;
            const yes = this.settingsConfirmRectYes();
            const no = this.settingsConfirmRectNo();
            if (mx >= yes[0] && mx <= yes[0] + yes[2] && my >= yes[1] && my <= yes[1] + yes[3]) {
                this.playClip('click');
                this.settingsConfirmActive = false;
                this.settingsConfirmLeaving = false;
                if (this.settingsConfirmRoot) this.settingsConfirmRoot.active = false;
                this.resetAllSaveData();
                return;
            }
            if (mx >= no[0] && mx <= no[0] + no[2] && my >= no[1] && my <= no[1] + no[3]) {
                this.playClip('click');
                this.settingsConfirmLeaving = true;
                return;
            }
            return;
        }

        // 顶部绳扣按钮
        const oy = Math.round(this.settingsY);
        const rxBack = SET_ROPE_BACK.x + SET_ROPE_OFF_X;
        const ryBack = Math.floor(SET_ROPE_BACK.y + SET_ROPE_OFF_Y + oy
            + this.settingsOsc(1) + this.settingsDropBack);
        if (mx >= rxBack && mx < rxBack + SET_BTN_W
            && my >= ryBack + SET_BTN_OFF_Y && my < ryBack + SET_BTN_OFF_Y + SET_BTN_H) {
            this.playClip('click');
            this.closeSettings();
            return;
        }
        const rxOpt = SET_ROPE_OPT.x + SET_ROPE_OFF_X;
        const ryOpt = Math.floor(SET_ROPE_OPT.y + SET_ROPE_OFF_Y + oy
            + this.settingsOsc(2) + this.settingsDropOpt);
        if (mx >= rxOpt && mx < rxOpt + SET_BTN_W
            && my >= ryOpt + SET_BTN_OFF_Y && my < ryOpt + SET_BTN_OFF_Y + SET_BTN_H) {
            this.playClip('click');   // 已在设置页：吞掉点击
            return;
        }

        if (this.settingsPaperT < SET_DROP_DELAY) return;

        // 下拉展开时优先命中浮层（不受视口限制）
        if (this.settingsDropdownOpen && this.settingsDropdownOptionHit(mx, my)) return;

        const cy = this.settingsY + this.settingsExtraY + SET_CONTENT_DY;
        if (mx < SET_LIST_X || mx > SET_LIST_X + SET_LIST_W) return;
        if (my < cy || my > cy + SET_LIST_H) return;

        if (this.settingsScrollbarBegin(mx, my, cy)) return;
        this.settingsRowHit(mx, my, cy);
    }

    private settingsPointerMove(mx: number, my: number): void {
        if (!this.settingsOpen) return;
        if (this.settingsDragScroll) {
            const cy = this.settingsY + this.settingsExtraY + SET_CONTENT_DY;
            const trackTop = cy + 6;
            const trackH = SET_LIST_H - 12;
            const totalH = SET_LIST_H + this.settingsScrollMax;
            let thumbH = Math.max(16, Math.floor(trackH * (SET_LIST_H / Math.max(1, totalH)) + 0.5));
            if (thumbH > trackH) thumbH = trackH;
            const travel = Math.max(1, trackH - thumbH);
            const thumbY = my - this.settingsScrollGrabY;
            const t = Math.max(0, Math.min(1, (thumbY - trackTop) / travel));
            this.settingsScrollY = t * this.settingsScrollMax;
            return;
        }
        if (this.settingsDragSlider >= 0) {
            const cy = this.settingsY + this.settingsExtraY + SET_CONTENT_DY;
            const rowY = cy + this.settingsDragSlider * SET_ROW_H - this.settingsScrollY;
            const barX = SET_BAR_X;
            const desired = mx - this.settingsDragGrabDx;
            const t = Math.max(0, Math.min(1,
                (desired - (barX + 4)) / Math.max(1, SET_BAR_W - 8)));
            this.settingsSetVolume(this.settingsDragSlider, t);
        }
    }

    private settingsPointerUp(): void {
        this.settingsDragSlider = -1;
        this.settingsDragScroll = false;
        this.persistMeta();
    }

    /** 语言下拉展开列表命中（浮层 120x104，起点 = 语言行 +22） */
    private settingsDropdownOptionHit(mx: number, my: number): boolean {
        const cy = this.settingsY + this.settingsExtraY + SET_CONTENT_DY;
        const rowTop3 = cy + 3 * SET_ROW_H - this.settingsScrollY;
        const boxTop = rowTop3 + 22;
        if (mx < 288 || mx > 408) return false;
        for (let i = 0; i < SET_LANG_OPTIONS.length; i++) {
            const optY = boxTop + i * SET_ROW_H;
            if (my >= optY && my <= optY + SET_ROW_H) {
                menuSystem.language = SET_LANG_OPTIONS[i][0] as any;
                this.settingsDropdownOpen = false;
                this.playClip('click');
                this.persistMeta();
                // 切换后立即重绘全部可见文案（原版 language 变更即刻生效）
                this.applyLanguage();
                return true;
            }
        }
        return false;
    }

    /** 滚动条拖拽起始（原版 beginSettingsScrollbarDrag：track 左右各 5px 容差） */
    private settingsScrollbarBegin(mx: number, my: number, cy: number): boolean {
        if (this.settingsScrollMax <= 0) return false;
        const trackX = SET_LIST_X + SET_LIST_W - 8;
        const trackY = cy + 6;
        const trackH = SET_LIST_H - 12;
        const totalH = SET_LIST_H + this.settingsScrollMax;
        let thumbH = Math.max(16, Math.floor(trackH * (SET_LIST_H / Math.max(1, totalH)) + 0.5));
        if (thumbH > trackH) thumbH = trackH;
        const travel = Math.max(1, trackH - thumbH);
        const thumbY = trackY + Math.floor((this.settingsScrollY / this.settingsScrollMax) * travel + 0.5);
        const pad = 5;
        if (mx < trackX - pad || mx > trackX + 5 + pad) return false;
        if (my < trackY || my > trackY + trackH) return false;
        const onThumb = my >= thumbY && my <= thumbY + thumbH;
        this.settingsScrollGrabY = onThumb ? (my - thumbY) : thumbH * 0.5;
        this.settingsDragScroll = true;
        if (!onThumb) {
            const t = Math.max(0, Math.min(1, (my - this.settingsScrollGrabY - trackY) / travel));
            this.settingsScrollY = t * this.settingsScrollMax;
        }
        return true;
    }

    /** 列表行命中与切换（radio 左右箭头/值区循环；slider 拖动；dropdown 展开；button 确认） */
    private settingsRowHit(mx: number, my: number, cy: number): boolean {
        const localY = (my - cy) + this.settingsScrollY;
        if (localY < 0 || localY >= SET_ROWS * SET_ROW_H) return false;
        const idx = Math.floor(localY / SET_ROW_H);
        const rowY = cy + idx * SET_ROW_H - this.settingsScrollY;

        if (idx === 0 || idx === 4) {
            const leftX = 278, valueX = 292, valueW = 112, rightArrowX = 404;
            if (my < rowY || my > rowY + SET_ROW_H) return false;
            let delta = 0;
            if (mx >= leftX && mx <= leftX + 14) delta = -1;
            else if (mx >= valueX && mx <= valueX + valueW) delta = 1;
            else if (mx >= rightArrowX && mx <= rightArrowX + 14) delta = 1;
            if (delta === 0) return false;
            if (idx === 0) this.settingsCycleDisplay(delta);
            else menuSystem.toggleTutorial();
            this.playClip('click');
            this.persistMeta();
            return true;
        }

        if (idx === 1 || idx === 2) {
            const barX = SET_BAR_X;
            const barY = rowY + 8;
            if (mx < barX || mx > barX + SET_BAR_W) return false;
            if (my < barY - 6 || my > barY + 16) return false;
            const cur = idx === 1 ? menuSystem.bgmVolume : menuSystem.sfxVolume;
            const handleLeft = Math.floor(barX + cur * (SET_BAR_W - 8) + 0.5);
            if (mx >= handleLeft && mx <= handleLeft + 8) {
                this.settingsDragGrabDx = mx - (handleLeft + 4);
            } else {
                this.settingsDragGrabDx = 0;
                this.settingsSetVolume(idx, (mx - (barX + 4)) / (SET_BAR_W - 8));
            }
            this.settingsDragSlider = idx;
            this.playClip('click');
            return true;
        }

        if (idx === 3) {
            const boxY = rowY + 4;
            if (mx >= 288 && mx <= 408 && my >= boxY && my <= boxY + 18) {
                this.settingsDropdownOpen = !this.settingsDropdownOpen;
                this.playClip('click');
                return true;
            }
            return false;
        }

        if (idx === 5) {
            const boxY = rowY + 4;
            if (mx >= 233 && mx <= 403 && my >= boxY && my <= boxY + 18) {
                if (this.settingsInRun) return true;
                this.playClip('click');
                this.settingsOpenConfirm();
                return true;
            }
        }
        return false;
    }

    private settingsSetVolume(idx: number, t: number): void {
        const v = Math.max(0, Math.min(1, t));
        if (idx === 1) menuSystem.bgmVolume = v;
        else menuSystem.sfxVolume = v;
    }

    private settingsCycleDisplay(delta: number): void {
        let cur = 0;
        for (let i = 0; i < SET_DISPLAY_OPTIONS.length; i++) {
            if (SET_DISPLAY_OPTIONS[i][0] === menuSystem.displayMode) { cur = i; break; }
        }
        cur = (cur + delta + SET_DISPLAY_OPTIONS.length) % SET_DISPLAY_OPTIONS.length;
        menuSystem.displayMode = SET_DISPLAY_OPTIONS[cur][0] as any;
    }

    private settingsDisplayLabel(): string {
        for (let i = 0; i < SET_DISPLAY_OPTIONS.length; i++) {
            if (SET_DISPLAY_OPTIONS[i][0] === menuSystem.displayMode) return t(SET_DISPLAY_OPTIONS[i][1]);
        }
        return t(SET_DISPLAY_OPTIONS[0][1]);
    }

    private settingsLangLabel(): string {
        for (let i = 0; i < SET_LANG_OPTIONS.length; i++) {
            if (SET_LANG_OPTIONS[i][0] === menuSystem.language) return t(SET_LANG_OPTIONS[i][1]);
        }
        return t(SET_LANG_OPTIONS[1][1]);
    }

    private settingsOpenConfirm(): void {
        this.settingsDropdownOpen = false;
        this.settingsConfirmActive = true;
        this.settingsConfirmLeaving = false;
        this.settingsConfirmY = LUA_H + 10;
        this.settingsConfirmV = 0;
        this.settingsUlYes = 0;
        this.settingsUlNo = 0;
        if (this.settingsConfirmRoot) {
            this.settingsConfirmRoot.active = true;
            this.settingsConfirmRoot.setPosition(0, SET_CONFIRM_Y - this.settingsConfirmY, 0);
        }
    }

    /** 原版 resetSavedDataFromSettings：设置回默认 + 升级/核心/通关记录全部清空 */
    private resetAllSaveData(): void {
        coreSystem.owned = [];
        upgradeSystem.stones = 0;
        upgradeSystem.ownedKeys = [];
        menuSystem.tutorialEnabled = true;
        menuSystem.cleared = [];
        menuSystem.displayMode = 'windowed';
        menuSystem.bgmVolume = 1;
        menuSystem.sfxVolume = 1;
        menuSystem.language = 'en';
        metaProgress.reset();
        metaProgress.apply();
        this.refreshEconomy();
        this.refreshProgression();
        this.refreshQuests();
        this.refreshMarks();
        this.toast('SAVE DATA RESET', new Color(235, 209, 115, 255));
        this.closeSettings();
    }

    private persistMeta(): void {
        metaProgress.harvest();
        metaProgress.save();
    }

    // config.lua ui.coreSelect：scale=2 / gap=8 / yOffsetPx=-30 / 0.07s 每帧；
    // scrollscreenani 6 帧 94x133 → 单卡 188x266；三卡总宽 580 居中 x=30/226/422，
    // y=floor((360-266)/2)-30=17；左→中→右依次翻卷（各帧期间 1px 抖动）。
    // 卡面内容（全部像素单位，卡内左上原点）：pad 16；图标 32 居中 y+50；名称 y+25；
    // 稀有度 y+110；描述 x+28 y+120 宽 110 行距 4；触发信息 y+220。
    // 底部按钮 corescrollbutton 34x18 scale2，距卡底 20，非详情模式只有 REROLL。
    private buildCoreSelectView(): void {
        const panel = this.systemPanels['CoreSelectPanel'];
        if (!panel) return;
        for (const c of panel.children.slice()) c.active = false;

        // 全屏 0.65 黑遮罩（同时拦截点击，避免穿透到下层老虎机）
        const dimRoot = this.makeUINode(panel, 'coreDim', LUA_W, LUA_H, 0, 0);
        dimRoot.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });
        const dim = this.makeUISprite(dimRoot, 'coreDimFill', LUA_W, LUA_H, 0, 0);
        dim.spriteFrame = this.whiteFrame;
        dim.color = new Color(0, 0, 0, 166);   // 0.65 * 255

        const FW = 94, FH = 133, SCALE = 2, CW = FW * SCALE, CH = FH * SCALE, GAP = 8;
        const totalW = CW * 3 + GAP * 2;                       // 580
        const cx = Math.floor((LUA_W - totalW) / 2 + 0.5);     // 30
        let cy = Math.floor((LUA_H - CH) / 2 + 0.5);           // 47
        cy += -30;                                             // yOffsetPx → 17

        const mkLabel = (parent: Node, nm: string, w: number, h: number, x: number, y: number,
            size: number, color: Color): Label => {
            const n = this.makeUINode(parent, nm, w, h, x, y);
            n.getComponent(UITransform)!.setAnchorPoint(0, 1);
            const lb = n.addComponent(Label);
            lb.fontSize = size;
            lb.lineHeight = size + 2;
            lb.color = color;
            lb.horizontalAlign = Label.HorizontalAlign.CENTER;
            lb.overflow = Label.Overflow.CLAMP;
            if (this.pixelFont) this.setUiFontLb(lb);
            return lb;
        };

        this.coreCards = [];
        for (let i = 0; i < 3; i++) {
            const bx = cx + i * (CW + GAP);
            const root = this.makeUINode(panel, 'coreCardRoot' + i, CW, CH,
                bx - LUA_W / 2, LUA_H / 2 - cy);
            root.getComponent(UITransform)!.setAnchorPoint(0, 1);

            // 悬浮描边：8 向剪影副本（原版 shader outline radius 2px）
            const outlineNodes: Node[] = [];
            const outlineFrame: Sprite[] = [];
            const offs: number[][] = [[-2, 0], [2, 0], [0, -2], [0, 2], [-2, -2], [2, -2], [-2, 2], [2, 2]];
            for (let k = 0; k < offs.length; k++) {
                const on = this.makeUISprite(root, 'coreOutline' + k, FW, FH, offs[k][0], offs[k][1]);
                on.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
                on.node.setScale(SCALE, SCALE, 1);
                on.color = new Color(237, 230, 243, 255);
                on.node.active = false;
                outlineNodes.push(on.node);
                outlineFrame.push(on);
            }

            const frame = this.makeUISprite(root, 'coreFrame', FW, FH, 0, 0);
            frame.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
            frame.node.setScale(SCALE, SCALE, 1);
            frame.sizeMode = Sprite.SizeMode.CUSTOM;

            const content = this.makeUINode(root, 'coreContent', CW, CH, 0, 0);
            content.getComponent(UITransform)!.setAnchorPoint(0, 1);
            content.active = false;

            const icon = this.makeUISprite(content, 'coreIcon', 32, 32, (CW - 32) / 2, -66);
            icon.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
            icon.node.active = false;

            // 名称 y=innerY(16)+25=41，居中，色 #6C4C2B
            const name = mkLabel(content, 'coreName', CW, 12, 2, -41, 10, new Color(108, 76, 43, 255));
            // 稀有度 y=110（boxY+110），填充 #2E2A24，描边取稀有度色
            const rarity = mkLabel(content, 'coreRarity', CW, 12, 0, -110, 10, new Color(46, 42, 36, 255));
            rarity.enableOutline = true;
            rarity.outlineWidth = 1;

            // 描述 x=28 y=innerY+120=136，宽 110，数字紫色 #704CB4
            const descN = this.makeUINode(content, 'coreDesc', 110, 90, 28, -136);
            descN.getComponent(UITransform)!.setAnchorPoint(0, 1);
            const desc = descN.addComponent(RichText);
            desc.fontSize = 10;
            desc.lineHeight = 14;
            desc.maxWidth = 110;
            desc.fontColor = new Color(46, 42, 36, 255);
            desc.horizontalAlign = RichText.HorizontalAlign.LEFT;
            desc.verticalAlign = RichText.VerticalAlign.TOP;
            this.setUiFontRt(desc);

            // 触发行 y=220：标签 #8A7A5F + 值 #4F4537，整体居中（宽度在 refresh 里量）
            const durLabel = mkLabel(content, 'coreDurLabel', 60, 12, 2, -220, 10, new Color(138, 122, 95, 255));
            durLabel.horizontalAlign = Label.HorizontalAlign.LEFT;
            durLabel.overflow = Label.Overflow.NONE;
            const durValue = mkLabel(content, 'coreDurValue', 120, 12, 2, -220, 10, new Color(79, 69, 55, 255));
            durValue.horizontalAlign = Label.HorizontalAlign.LEFT;
            durValue.overflow = Label.Overflow.NONE;

            root.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.onCoreCardClick(i);
            });

            this.coreCards.push({
                root, frame, outlineNodes, outlineFrame, content, icon, name, rarity, desc,
                durLabel, durValue, baseX: bx, baseY: cy,
            });
        }

        // 重抽按钮：只有 REROLL（原版非详情模式单按钮居中）
        const bw = 34 * 2, bh = 18 * 2;
        const btnRoot = this.makeUINode(panel, 'coreRerollBtn', bw, bh,
            (LUA_W - bw) / 2 - LUA_W / 2, LUA_H / 2 - (cy + CH + 20));
        btnRoot.getComponent(UITransform)!.setAnchorPoint(0, 1);
        this.coreBtnRoot = btnRoot;
        this.coreBtnOutline = [];
        this.coreBtnOutlineNodes = [];
        for (let k = 0; k < 8; k++) {
            const o = this.makeUISprite(btnRoot, 'coreBtnOutline' + k, 34, 18, 0, 0);
            o.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
            o.node.setScale(2, 2, 1);
            o.color = new Color(237, 230, 243, 255);
            o.node.active = false;
            this.coreBtnOutlineNodes.push(o.node);
            this.coreBtnOutline.push(o);
        }
        const btnFrame = this.makeUISprite(btnRoot, 'coreBtnFrame', 34, 18, 0, 0);
        btnFrame.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
        btnFrame.node.setScale(2, 2, 1);
        this.coreBtnFrame = btnFrame;
        this.coreBtnLabel = mkLabel(btnRoot, 'coreBtnLabel', 30, 12, 0, -10, 10, new Color(31, 31, 31, 255));
        this.coreBtnLabel.horizontalAlign = Label.HorizontalAlign.LEFT;
        this.coreBtnLabel.overflow = Label.Overflow.NONE;
        const iconSpr = this.makeUISprite(btnRoot, 'coreBtnIcon', 10, 10, 0, -14);
        iconSpr.node.getComponent(UITransform)!.setAnchorPoint(0, 1);
        iconSpr.node.active = false;
        this.coreBtnIcon = iconSpr;
        this.coreBtnPrice = mkLabel(btnRoot, 'coreBtnPrice', 24, 12, 0, -10, 10, new Color(31, 31, 31, 255));
        this.coreBtnPrice.horizontalAlign = Label.HorizontalAlign.LEFT;
        this.coreBtnPrice.overflow = Label.Overflow.NONE;
        btnRoot.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.playClip('click');
            this.onCoreReroll();
        });

        // 关闭按钮（右上角 X）：自动弹出的三选一必须始终有退出路径，
        // 否则点击被未知层挡住时整个流程卡死（旧场景 core_back 节点已被本视图隐藏，绑定失效）
        const closeBtn = this.makeUISprite(panel, 'coreClose', 22, 22, LUA_W / 2 - 24, LUA_H / 2 - 24);
        closeBtn.spriteFrame = this.whiteFrame;
        closeBtn.color = new Color(58, 48, 44, 255);
        closeBtn.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.playClip('click');
            this.onCoreBack();
        });
        const closeX = this.makeMenuLabel(panel, 'coreCloseX', 'X', LUA_W / 2 - 24, LUA_H / 2 - 24, 12);
        closeX.color = new Color(235, 228, 220, 255);

        // 素材：翻卷序列帧 + 按钮底 + essence 图标
        resources.load('textures/orig/background/button/scrollscreenani/spriteFrame', SpriteFrame,
            (err, f) => {
                if (err || !f || !f.texture) return;
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.coreScrollFrames = [];
                for (let i = 0; i < 6; i++) {
                    const sf = new SpriteFrame();
                    sf.texture = f.texture;
                    sf.rect = new Rect(i * 94, 0, 94, 133);
                    this.coreScrollFrames.push(sf);
                }
                for (let i = 0; i < this.coreCards.length; i++) {
                    this.coreCards[i].frame.spriteFrame = this.coreScrollFrames[0];
                    for (const o of this.coreCards[i].outlineFrame) o.spriteFrame = this.coreScrollFrames[0];
                }
            });
        resources.load('textures/orig/background/button/corescrollbutton/spriteFrame', SpriteFrame,
            (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.coreBtnFrameData = this.cleanFrame(f);
                if (this.coreBtnFrame) this.coreBtnFrame.spriteFrame = this.coreBtnFrameData;
                for (const o of this.coreBtnOutline) o.spriteFrame = this.coreBtnFrameData;
            });
        resources.load('textures/orig/icons/tooltip/essence/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.coreEssenceFrame = this.cleanFrame(f);
        });

        this.refreshCoreView();
    }

    /** 核心图标按 id 从原版素材加载（先 spriteFrame，失败再退回 texture 重建） */
    private loadCoreIcon(id: string, cb: (sf: SpriteFrame) => void): void {
        const key = String(id);
        const cached = this.coreIconFrames[key];
        if (cached) { cb(cached); return; }
        const file = CORE_ICON_FILE[key];
        if (!file) return;
        const base = 'textures/orig/icons/relics icon/core icons/' + file;
        resources.load(base + '/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f) {
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                const sf = this.cleanFrame(f);
                this.coreIconFrames[key] = sf;
                cb(sf);
                return;
            }
            resources.load(base + '/texture', Texture2D, (e2, tex) => {
                if (e2 || !tex) return;
                tex.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                const sf = new SpriteFrame();
                sf.texture = tex;
                sf.rect = new Rect(0, 0, tex.width, tex.height);
                sf.originalSize = new Size(tex.width, tex.height);
                this.coreIconFrames[key] = sf;
                cb(sf);
            });
        });
    }

    /** 把 {essence.png} 等内联图标占位替换成英文单词（Cocos 文本无内联图标） */
    private coreDescText(desc: string): string {
        return String(desc || '')
            .replace(/\{essence\.png\}/g, 'Essence')
            .replace(/\{gold\.png\}/g, 'Gold')
            .replace(/\{pwr\.png\}/g, 'Power')
            .replace(/\{joker_tooltip\.png\}/g, 'Joker')
            .replace(/\{[^}]*\}/g, '')
            .replace(/\s+/g, ' ')
            .trim();
    }

    /** 数字高亮为紫色（#704CB4），其余为基础色 #2E2A24 */
    private coreDescRich(desc: string): string {
        const text = this.coreDescText(desc);
        const esc = text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
        // 空格放进着色段内：RichText 会吞掉标签前的空格，否则 "contains 4" 会粘成 "contains4"
        return esc.replace(/(\s?[+\-]?\d[\d,.]*%?)/g, '<color=#704CB4>$1</color>');
    }

    /** 按当前 offers 刷新三张卡的文字 / 图标 / 按钮价格 */
    private refreshCoreView(): void {
        for (let i = 0; i < 3; i++) {
            const v = this.coreCards[i];
            if (!v) continue;
            const offer = coreSystem.offers[i];
            const def = offer ? getCore(offer.id) : undefined;
            if (!def) {
                v.name.string = '';
                v.rarity.string = '';
                v.desc.string = '';
                v.durLabel.string = '';
                v.durValue.string = '';
                v.icon.node.active = false;
                continue;
            }
            const en = CORE_TEXT_EN[def.key];
            const rar = CORE_RARITY_EN[def.rarity] || CORE_RARITY_EN.C;
            v.name.string = coreDisplayName(def.key, en ? en.name : this.displayName(def.name));
            v.rarity.string = t(rar.label);
            v.rarity.outlineColor = new Color(rar.color[0], rar.color[1], rar.color[2], 255);
            v.desc.string = this.coreDescRich(coreDisplayDesc(def.key, en ? en.desc : def.desc));
            v.durLabel.string = t('ui_use');
            v.durValue.string = coreDisplayTrigger(def.key,
                en ? en.trigger : (def.triggerText || t('passive_label')));
            v.icon.node.active = true;
            this.loadCoreIcon(def.id, (sf) => {
                const cur = coreSystem.offers[i];
                if (cur && cur.id === def.id) v.icon.spriteFrame = sf;
            });
        }

        // 按钮价格（原版 drawRerollLabel：文字 + essence 图标 + 数字，整体居中）
        const cost = Math.max(0, Math.floor(this.coreRerollCost));
        if (this.coreBtnLabel) this.coreBtnLabel.string = t('ui_reroll');
        if (this.coreBtnPrice) this.coreBtnPrice.string = String(cost);
        if (this.coreBtnLabel) this.coreBtnLabel.updateRenderData(true);
        if (this.coreBtnPrice) this.coreBtnPrice.updateRenderData(true);
        const tw = this.coreBtnLabel ? this.coreBtnLabel.node.getComponent(UITransform)!.contentSize.width : 0;
        const pw = this.coreBtnPrice ? this.coreBtnPrice.node.getComponent(UITransform)!.contentSize.width : 0;
        const gap = 4;
        const iconW = this.coreEssenceFrame ? 10 : 0;
        const total = tw + gap + iconW + (iconW > 0 ? 3 : 0) + pw;
        const startX = (68 - total) / 2;
        if (this.coreBtnLabel) this.coreBtnLabel.node.setPosition(startX, -12, 0);
        if (this.coreBtnIcon) {
            this.coreBtnIcon.node.active = !!this.coreEssenceFrame;
            if (this.coreEssenceFrame) this.coreBtnIcon.spriteFrame = this.coreEssenceFrame;
            this.coreBtnIcon.node.setPosition(startX + tw + gap, -13, 0);
        }
        if (this.coreBtnPrice) {
            const poor = gameManager.jungsu < cost;
            this.coreBtnPrice.node.setPosition(startX + tw + gap + iconW + (iconW > 0 ? 3 : 0), -12, 0);
            this.coreBtnPrice.color = poor ? new Color(138, 46, 51, 255) : new Color(31, 31, 31, 255);
        }
    }

    private clearShopHover(): void {
        this.shopHoverKind = '';
        this.shopHoverIdx = -1;
        this.shopHoverT = 0;
        if (this.shopInfoName) this.shopInfoName.node.active = false;
        if (this.shopInfoBody) this.shopInfoBody.node.active = false;
    }

    private shopOwnedCount(id: string): number {
        let n = 0;
        const inv = shopSystem.inventory || [];
        for (let i = 0; i < inv.length; i++) if (String(inv[i]) === id) n++;
        return n;
    }

    private shopCapacity(): number {
        return Math.min(8, 6 + upgradeSystem.totalBonus().itemInventoryAdd);
    }

    /** 原版 getItemPurchasePrice：已拥有 → prices[level]（升级价），否则 prices[0] */
    private shopOfferPrice(def: any, alreadyBought: boolean): number {
        const owned = this.shopOwnedCount(def.id);
        const lv = alreadyBought ? Math.max(1, owned) : owned + 1;
        const prices: number[] = Array.isArray(def.prices) ? def.prices : [];
        if (prices.length > 0) {
            return prices[Math.min(lv - 1, prices.length - 1)] ?? prices[prices.length - 1];
        }
        return Number(def.price) || 0;
    }

    private shopIconFrame(id: string, onReady: (sf: SpriteFrame) => void): void {
        const key = String(id);
        const cached = this.shopIconFrames[key];
        if (cached) { onReady(cached); return; }
        resources.load('textures/orig/icons/item/' + key + '/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            const sf = this.cleanFrame(f);
            this.shopIconFrames[key] = sf;
            onReady(sf);
        });
    }

    /** 依据当前 offers / 购买态 / 删除模式刷新槽位贴图与价格 */
    private refreshShopView(): void {
        // 商店余额显示精气（原版商店顶部显示 jungsu，不是金币）
        if (this.shopCoinsLabel) this.shopCoinsLabel.string = String(gameManager.jungsu);
        for (let i = 0; i < 3; i++) {
            const v = this.shopSlots[i];
            if (!v) continue;
            const offer = shopSystem.offers[i];
            const def = offer ? getItemById(offer.id) : undefined;
            const bought = !!this.shopPurchased[i];
            let idx = 0;
            if (def && def.rarity === 'U') idx = 1;
            else if (def && def.rarity === 'R') idx = 2;
            const sf = this.shopSlotFrames[idx] || this.shopSlotFrames[0];
            if (sf) v.frame.spriteFrame = sf;
            if (this.shopDeleteMode) v.frame.color = new Color(128, 128, 128, 255);
            else if (bought) v.frame.color = new Color(153, 153, 153, 255);
            else v.frame.color = new Color(255, 255, 255, 255);

            if (def) {
                v.icon.node.active = true;
                this.shopIconFrame(def.id, (f) => {
                    // 异步回来时槽位可能已重 roll，核对仍是同一商品
                    const cur = shopSystem.offers[i];
                    if (cur && cur.id === def.id) v.icon.spriteFrame = f;
                });
                if (this.shopDeleteMode) v.icon.color = new Color(64, 64, 64, 255);
                else if (bought) v.icon.color = new Color(140, 140, 140, 255);
                else v.icon.color = new Color(255, 255, 255, 255);
                const price = this.shopOfferPrice(def, bought);
                v.price.string = String(price);
                if (this.shopDeleteMode) v.price.color = new Color(94, 121, 144, 255);
                else if (bought) v.price.color = new Color(94, 121, 144, 255);
                else v.price.color = new Color(157, 202, 240, 255);
            } else {
                v.icon.node.active = false;
                v.price.string = '';
            }
        }
        // 删除槽：固定价格 0，删除模式亮起
        if (this.shopDeleteSlot) {
            const d = this.shopDeleteSlot;
            if (this.shopSlotFrames[0]) d.frame.spriteFrame = this.shopSlotFrames[0];
            d.frame.color = new Color(255, 255, 255, 255);
            d.icon.node.active = true;
            d.icon.color = new Color(255, 255, 255, 255);
            d.price.string = '0';
            d.price.color = new Color(157, 202, 240, 255);
            d.outline.strokeColor = new Color(193, 59, 59, 255);
        }
        // 重抽槽：价格 = 当前重抽费；免费时为绿色 0
        if (this.shopRerollSlot) {
            const r = this.shopRerollSlot;
            if (this.shopSlotFrames[0]) r.frame.spriteFrame = this.shopSlotFrames[0];
            r.frame.color = this.shopDeleteMode
                ? new Color(128, 128, 128, 255) : new Color(255, 255, 255, 255);
            r.icon.node.active = true;
            r.icon.color = this.shopDeleteMode
                ? new Color(140, 140, 140, 255) : new Color(255, 255, 255, 255);
            const free = shopSystem.freeRerollPending === true;
            r.price.string = free ? '0' : String(this.shopRerollCost);
            if (free) r.price.color = new Color(51, 191, 77, 255);
            else if (this.shopDeleteMode) r.price.color = new Color(94, 121, 144, 255);
            else r.price.color = new Color(157, 202, 240, 255);
        }
        this.clearShopHover();
    }

    private buyShopOffer(i: number): void {
        if (this.shopPurchased[i]) return;
        const offer = shopSystem.offers[i];
        if (!offer) return;
        const def = getItemById(offer.id);
        if (!def) return;
        const owned = this.shopOwnedCount(def.id);
        if (owned === 0 && (shopSystem.inventory || []).length >= this.shopCapacity()) {
            this.shopDenyShake[i] = 0.0001;   // 原版：背包满 → 槽位抖动
            this.showShopMsg(t('ui_inventory_full'), new Color(235, 110, 110, 255));
            return;
        }
        const price = this.shopOfferPrice(def, false);
        if (gameManager.jungsu < price) {
            // 精气不足：抖动 + 面板内提示 + toast（原版靠槽位抖动提示，太不明显）
            this.shopDenyShake[i] = 0.0001;
            this.showShopMsg(tf('ui_need_jungsu', price, gameManager.jungsu),
                new Color(235, 110, 110, 255));
            this.toast(t('ui_not_enough_jungsu'), new Color(235, 110, 110, 255));
            return;
        }
        const r = shopSystem.purchaseOffer(i, price);
        if (!r.ok) {
            this.showShopMsg(t('ui_cannot_buy_reason'), new Color(235, 110, 110, 255));
            return;
        }
        this.shopPurchased[i] = true;
        this.showShopMsg('', new Color(157, 202, 240, 255));
        gameManager.jungsu = shopSystem.coins;
        eventBus.emit('jungsuChanged' as any, gameManager.jungsu);
        this.refreshEconomy();
        this.refreshHudExtras();
        this.refreshShopView();
    }

    private rerollShop(): void {
        if (this.shopDeleteMode) return;
        const wasFree = shopSystem.freeRerollPending === true;
        const cost = wasFree ? 0 : this.shopRerollCost;
        if (!wasFree && gameManager.jungsu < cost) {
            this.shopDenyShake[2] = 0.0001;
            this.showShopMsg(tf('ui_need_jungsu', cost, gameManager.jungsu),
                new Color(235, 110, 110, 255));
            this.toast(t('ui_not_enough_jungsu'), new Color(235, 110, 110, 255));
            return;
        }
        const r = shopSystem.reroll(cost);
        if (!r.ok) {
            this.shopDenyShake[2] = 0.0001;
            this.showShopMsg(t('ui_cannot_buy_reason'), new Color(235, 110, 110, 255));
            return;
        }
        this.showShopMsg('', new Color(157, 202, 240, 255));
        if (!wasFree) this.shopRerollCost = cost + 1;
        this.shopPurchased = [false, false, false];
        gameManager.jungsu = shopSystem.coins;
        eventBus.emit('jungsuChanged' as any, gameManager.jungsu);
        this.refreshEconomy();
        this.refreshShopView();
    }

    /** 商店面板底部提示行（原版 shopMsg：购买失败原因常驻显示） */
    private showShopMsg(text: string, color: Color): void {
        if (!this.shopMsgLabel) return;
        this.shopMsgLabel.string = text;
        this.shopMsgLabel.color = color;
    }

    /** 商店逐帧：店主动画、招牌弹簧/晃动、槽位悬浮上浮、抖动、悬浮说明打字机 */
    private updateShop(dt: number): void {
        // 店主 4 帧：0.5s/帧，播完停 1.4s 在首帧
        if (this.shopKeeperSprite && this.shopKeeperFrames.length > 0) {
            this.shopKeeperT += dt;
            if (this.shopKeeperPause) {
                if (this.shopKeeperT >= 1.4) { this.shopKeeperT = 0; this.shopKeeperPause = false; this.shopKeeperFrame = 0; }
            } else {
                while (this.shopKeeperT >= 0.5) {
                    this.shopKeeperT -= 0.5;
                    this.shopKeeperFrame++;
                    if (this.shopKeeperFrame >= this.shopKeeperFrames.length) {
                        this.shopKeeperPause = true;
                        this.shopKeeperFrame = 0;
                        this.shopKeeperT = 0;
                        break;
                    }
                }
            }
            this.shopKeeperSprite.spriteFrame =
                this.shopKeeperFrames[Math.max(0, Math.min(this.shopKeeperFrame, this.shopKeeperFrames.length - 1))];
        }
        // 招牌：k=64 c=12 maxVel=1500 弹簧 + 3px @0.45Hz 晃动
        const targetTitle = 0;
        const a = (targetTitle - this.shopTitleY) * 64 - 12 * this.shopTitleV;
        this.shopTitleV = Math.max(-1500, Math.min(1500, this.shopTitleV + a * dt));
        this.shopTitleY += this.shopTitleV * dt;
        if (Math.abs(this.shopTitleV) < 0.02 && Math.abs(targetTitle - this.shopTitleY) < 0.5) {
            this.shopTitleY = targetTitle;
            this.shopTitleV = 0;
        }
        if (this.shopTitleRoot) {
            this.shopTitleRoot.active = true;
            const bob = Math.sin(2 * Math.PI * 0.45 * this.ambientTime) * 3;
            this.shopTitleRoot.setPosition(-4, -(this.shopTitleY + bob), 0);
        }
        // SHOP 逐字钢琴弹跳（0.35s 间隔 / 0.26s 时长 / 3px 量化为整像素）
        if (this.shopTitleChars.length > 0) {
            const delay = 0.35, dur = 0.26, amp = 3;
            const cycle = (this.shopTitleChars.length - 1) * delay + dur;
            const t0 = this.ambientTime % cycle;
            for (let i = 0; i < this.shopTitleChars.length; i++) {
                const lb = this.shopTitleChars[i];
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
        const mx = this.shopMouse.x, my = this.shopMouse.y;
        let hitKind = '', hitIdx = -1;
        for (let i = 0; i < this.shopSlots.length; i++) {
            if (this.shopPurchased[i] || this.shopDeleteMode) continue;
            const p = this.shopSlots[i].root.getPosition();
            if (Math.abs(mx - p.x) <= 26 && Math.abs(my - p.y) <= 37.5) { hitKind = 'sell'; hitIdx = i; break; }
        }
        if (hitKind === '' && this.shopDeleteSlot) {
            const p = this.shopDeleteSlot.root.getPosition();
            if (Math.abs(mx - p.x) <= 26 && Math.abs(my - p.y) <= 37.5) { hitKind = 'delete'; hitIdx = 0; }
        }
        if (hitKind === '' && this.shopRerollSlot && !this.shopDeleteMode) {
            const p = this.shopRerollSlot.root.getPosition();
            if (Math.abs(mx - p.x) <= 26 && Math.abs(my - p.y) <= 37.5) { hitKind = 'reroll'; hitIdx = 0; }
        }
        const all: ShopSlotView[] = this.shopSlots.slice();
        if (this.shopDeleteSlot) all.push(this.shopDeleteSlot);
        if (this.shopRerollSlot) all.push(this.shopRerollSlot);
        for (let i = 0; i < all.length; i++) all[i].hovered = false;
        if (hitKind !== '') {
            const hv = hitKind === 'sell' ? this.shopSlots[hitIdx]
                : (hitKind === 'delete' ? this.shopDeleteSlot : this.shopRerollSlot);
            if (hv) hv.hovered = true;
            if (this.shopHoverKind !== hitKind || this.shopHoverIdx !== hitIdx) {
                this.shopHoverKind = hitKind;
                this.shopHoverIdx = hitIdx;
                this.shopHoverT = 0;
            }
        } else if (this.shopHoverKind !== '') {
            this.clearShopHover();
        }

        // 槽位悬浮上浮 + 描边显隐 + 拒绝抖动
        for (let i = 0; i < all.length; i++) {
            const v = all[i];
            const target = v.hovered ? 4 : 0;
            v.lift += (target - v.lift) * (1 - Math.exp(-15 * dt));
            let ox = 0;
            const denyIdx = i < 3 ? i : 2;
            if (this.shopDenyShake[denyIdx] > 0) {
                this.shopDenyShake[denyIdx] += dt;
                const t = this.shopDenyShake[denyIdx];
                if (t >= 0.4) this.shopDenyShake[denyIdx] = 0;
                else ox = Math.sin(t * 13 * Math.PI * 2) * 2 * (1 - t / 0.4);
            }
            const up = Math.round(v.lift);
            v.root.setPosition(v.baseX + 26 - LUA_W / 2 + ox, LUA_H / 2 - (v.baseY + 37.5) + up, 0);
            v.outline.node.active = v.lift > 0.05;
        }

        // 悬浮说明：名称 + 效果（打字机 70 字符/秒）
        if (this.shopHoverKind === '') { this.clearShopHover(); return; }
        this.shopHoverT += dt;
        let title = '';
        let body = '';
        if (this.shopHoverKind === 'sell') {
            const offer = shopSystem.offers[this.shopHoverIdx];
            const def = offer ? getItemById(offer.id) : undefined;
            if (!def) { this.clearShopHover(); return; }
            title = itemDisplayName(def.id, this.displayName(def.name));
            const owned = this.shopOwnedCount(def.id);
            const lv = Math.min(def.maxLevel || 3, owned + 1);
            body = itemEffectText(def.id, lv, def.maxLevel || 3)
                || itemEffectEn(def, owned + 1).replace(/\{[^}]*\}/g, '');
        } else if (this.shopHoverKind === 'delete') {
            title = t('delete_mode_name');
            body = t('delete_mode_desc');
        } else if (this.shopHoverKind === 'reroll') {
            title = t('reroll_name');
            body = t('reroll_desc');
        }
        if (this.shopInfoName) {
            this.shopInfoName.node.active = true;
            this.shopInfoName.string = title;
        }
        if (this.shopInfoBody) {
            this.shopInfoBody.node.active = true;
            const shown = Math.floor(this.shopHoverT * 70);
            this.shopInfoBody.string = body.slice(0, Math.max(0, shown));
        }
    }


    private loadOrigFrame(sp: Sprite, path: string): void {
        resources.load(path + '/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            sp.spriteFrame = this.cleanFrame(f);
        });
    }

    /** 打开面板时：窗口从上方滑入，难度层归位隐藏 */
    private resetStageSelectView(): void {
        this.stageWinY = -LUA_H;
        this.stageWinV = 0;
        this.stageDiffY = LUA_H;
        this.stageDiffV = 0;
        this.stageDiffActive = false;
        if (this.stageDiffRoot) this.stageDiffRoot.active = false;
        this.refreshStageSelect();
        this.applyStageSelectPositions();
    }

    private refreshStageSelect(): void {
        for (let i = 0; i < 3; i++) {
            const idx = i + 1;
            const unlocked = menuSystem.isStageUnlocked(idx);
            const art = this.stageCardArts[i];
            if (art) art.color = unlocked ? new Color(255, 255, 255, 255) : new Color(115, 77, 158, 255);
            const lb = this.stageCardTitles[i];
            if (lb) {
                lb.string = unlocked
                    ? t(['menu_stage_name_1', 'menu_stage_name_2', 'menu_stage_name_3'][i]) : '???';
                if (this.pixelFont) this.setUiFontLb(lb);
            }
            const dcard = this.stageDiffCards[i];
            if (dcard) {
                const locked = !menuSystem.isDifficultyUnlocked(menuSystem.stage, idx);
                dcard.color = locked ? new Color(102, 102, 102, 255) : new Color(255, 255, 255, 255);
                const lk = this.stageDiffLocks[i];
                if (lk) lk.node.active = locked;
            }
        }
        // 难度层标题：stage1/2 用图片，stage3 用 titlebackground + 文本由图自带
        if (this.stageDiffTitle) {
            const s = menuSystem.stage;
            const fr = this.stageDiffTitleFrames[Math.max(1, Math.min(3, s)) - 1];
            if (fr) this.stageDiffTitle.spriteFrame = fr;
            const ut = this.stageDiffTitle.node.getComponent(UITransform)!;
            ut.setContentSize(s === 3 ? 94 : (s === 2 ? 108 : 100), s === 3 ? 40 : 24);
            this.stageDiffTitle.node.setPosition(0, 180 - (25 + ut.contentSize.height / 2), 0);
        }
        if (this.stageEndlessLabel) {
            this.stageEndlessLabel.string = t('menu_endless');
            if (this.pixelFont) this.setUiFontLb(this.stageEndlessLabel);
        }
    }

    private onStageCardClick(idx: number): void {
        if (!menuSystem.isStageUnlocked(idx)) {
            this.stageCardShake[idx - 1] = 0.28;
            this.playClip('click');
            return;
        }
        // 保留当前难度（若在目标关卡不可用则回落到 EASY）
        const d = menuSystem.isDifficultyUnlocked(idx, menuSystem.difficulty) ? menuSystem.difficulty : 1;
        menuSystem.selectStage(idx, d);
        this.playClip('click');
        this.stageDiffActive = true;
        this.refreshStageSelect();
        if (this.stageDiffRoot) this.stageDiffRoot.active = true;
    }

    private onStageDifficultyClick(idx: number): void {
        if (!menuSystem.isDifficultyUnlocked(menuSystem.stage, idx)) {
            this.playClip('click');
            return;
        }
        this.playClip('click');
        menuSystem.selectStage(menuSystem.stage, idx);
        this.onRunStart();
    }

    private applyStageSelectPositions(): void {
        if (this.stageRoot) this.stageRoot.setPosition(0, -this.stageWinY, 0);
        if (this.stageDiffRoot) this.stageDiffRoot.setPosition(0, -this.stageDiffY, 0);
    }

    /** 窗口/难度层弹簧动画（原版 k=90 c=14 / k=110 c=16，最大速度 2000） */
    private updateStageSelect(dt: number): void {
        if (!this.stageRoot || !this.stageDiffRoot) return;
        const target = this.stageDiffActive ? -LUA_H : 0;
        const targetD = this.stageDiffActive ? 0 : LUA_H;
        const a = (target - this.stageWinY) * 90 - this.stageWinV * 14;
        this.stageWinV = Math.max(-2000, Math.min(2000, this.stageWinV + a * dt));
        this.stageWinY += this.stageWinV * dt;
        if (Math.abs(target - this.stageWinY) < 0.5 && Math.abs(this.stageWinV) < 5) {
            this.stageWinY = target;
            this.stageWinV = 0;
        }
        const ad = (targetD - this.stageDiffY) * 110 - this.stageDiffV * 16;
        this.stageDiffV = Math.max(-2000, Math.min(2000, this.stageDiffV + ad * dt));
        this.stageDiffY += this.stageDiffV * dt;
        if (Math.abs(targetD - this.stageDiffY) < 0.5 && Math.abs(this.stageDiffV) < 5) {
            this.stageDiffY = targetD;
            this.stageDiffV = 0;
        }
        this.applyStageSelectPositions();

        // 未解锁卡片点击抖动（原版 0.28s，amp 2.5，freq 58）
        for (let i = 0; i < 3; i++) {
            if (this.stageCardShake[i] <= 0) continue;
            this.stageCardShake[i] = Math.max(0, this.stageCardShake[i] - dt);
            const t = 0.28 - this.stageCardShake[i];
            const off = Math.sin(t * 58) * 2.5 * (1 - Math.min(1, t / 0.28));
            const art = this.stageCardArts[i];
            const frame = this.stageRoot.getChildByName('stageFrame' + i);
            if (art) art.node.setPosition([-109.5, -0.5, 108.5][i] + off, -47, 0);
            if (frame) frame.setPosition([-109.5, -0.5, 108.5][i] + off, -47, 0);
        }
    }

    /**
     * 表现层绑定：把 FxLayer 的场景节点取成引用，全部 FAIL FAST。
     * 节点树 / 尺寸 / 颜色在 assets/main.scene 里可视化编辑，这里绝不 new Node / addComponent。
     */
    private bindFxUI(root: Node): void {        const layer = this.mustNode(root, 'FxLayer');
        const gx = this.mustNode(layer, 'fxGraphics');
        const g = gx.getComponent(Graphics);
        if (!g) throw new Error('[Main] main.scene node "fxGraphics" missing cc.Graphics');
        this.fxGfx = g;
        // 全屏闪光 / tooltip 底都是纯色块，运行时补 2x2 白图（场景 spriteFrame 恒为 null）
        this.fxFlashSprite = this.solidSprite(this.mustNode(layer, 'fxFlash'));

        for (let i = 0; i < FX_FLOAT_SLOTS; i++) {
            const n = this.mustNode(layer, 'fx_float_' + i);
            this.fxFloatNodes.push(n);
            this.fxFloatLabels.push(this.mustLabel(n));
        }

        const tt = this.mustNode(layer, 'FxTooltip');
        this.fxTooltipNode = tt;
        this.solidSprite(this.mustNode(tt, 'fxTooltipBg'));
        this.fxTooltipTitle = this.mustLabel(this.mustNode(tt, 'fxTooltipTitle'));
        this.fxTooltipBody = this.mustLabel(this.mustNode(tt, 'fxTooltipBody'));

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
        this.hudJungsu = this.mustLabel(this.mustNode(hud, 'jungsu'));
        this.hudBaseHP = this.mustLabel(this.mustNode(hud, 'base_hp'));
        this.hudSpinCost = this.mustLabel(this.mustNode(hud, 'spin_cost'));

        // 选关
        this.stageInfoLabel = this.mustLabel(this.mustNode(this.systemPanels['StageSelect'], 'stageInfo'));

        // 商店三选一
        this.shopCoinsLabel = this.mustLabel(this.mustNode(shop, 'shopCoins'));
        this.shopMsgLabel = this.mustLabel(this.mustNode(shop, 'shopMsg'));
        for (let i = 0; i < 3; i++) {
            this.shopNames[i] = this.mustLabel(this.mustNode(shop, 'shop_name_' + i));
            this.shopDescs[i] = this.mustLabel(this.mustNode(shop, 'shop_desc_' + i));
            this.shopPrices[i] = this.mustLabel(this.mustNode(shop, 'shop_price_' + i));
        }

        // 核心三选一
        this.coreMsgLabel = this.mustLabel(this.mustNode(core, 'coreMsg'));
        for (let i = 0; i < 3; i++) {
            this.coreNames[i] = this.mustLabel(this.mustNode(core, 'core_name_' + i));
            this.coreDescs[i] = this.mustLabel(this.mustNode(core, 'core_desc_' + i));
        }

        // 结算
        const res = this.systemPanels['ResultPanel'];
        this.resultTitleLabel = this.mustLabel(this.mustNode(res, 'ResultPanelTitle'));
        this.resultDetailLabel = this.mustLabel(this.mustNode(res, 'resultDetail'));
        this.resultRewardLabel = this.mustLabel(this.mustNode(res, 'resultReward'));

        // 升级树
        const upg = this.systemPanels['UpgradePanel'];
        this.upgradeStonesLabel = this.mustLabel(this.mustNode(upg, 'upgradeStones'));
        this.upgradeBonusLabel = this.mustLabel(this.mustNode(upg, 'upgradeBonus'));
        for (let i = 0; i < 6; i++) {
            this.upgradeRows[i] = this.mustLabel(this.mustNode(upg, 'upgrade_row_' + i));
        }

        // 设置（占位节点全部隐藏，视图由 buildSettingsView 运行时构建）

        // 波间三选一（随机词条 / 晋升·印记吸收 共用卡片）
        const inter = this.systemPanels['IntermissionPanel'];
        this.interKindLabel = this.mustLabel(this.mustNode(inter, 'intermissionKind'));
        this.interSummaryLabel = this.mustLabel(this.mustNode(inter, 'intermissionSummary'));
        this.interMsgLabel = this.mustLabel(this.mustNode(inter, 'intermissionMsg'));
        for (let i = 0; i < 3; i++) {
            solid(inter, 'inter_card_' + i);
            this.interTags[i] = this.mustLabel(this.mustNode(inter, 'inter_tag_' + i));
            this.interNames[i] = this.mustLabel(this.mustNode(inter, 'inter_name_' + i));
            this.interDescs[i] = this.mustLabel(this.mustNode(inter, 'inter_desc_' + i));
            // class select 立绘（原版卡片上半是子类 idle 立绘；运行时子节点，growth 布局时启用）
            const cardNode = this.mustNode(inter, 'inter_card_' + i);
            const port = this.makeUISprite(cardNode, 'inter_portrait_' + i, 48, 48, 0, 55);
            port.node.active = false;
            this.interPortraits[i] = port;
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
            this.interDefaultLabelPos = d;
        }

        // 物品面板（石头 / 道具 / 印记）
        const items = this.systemPanels['ItemPanel'];
        this.itemMsgLabel = this.mustLabel(this.mustNode(items, 'item_msg'));
        this.itemSummaryLabel = this.mustLabel(this.mustNode(items, 'item_summary'));
        for (let i = 0; i < 3; i++) {
            this.itemTabLabels[i] = this.mustLabel(
                this.mustNode(this.mustNode(items, 'item_tab_' + i), 'btnLabel'));
        }
        for (let i = 0; i < 8; i++) {
            this.itemSlotNodes[i] = this.mustNode(items, 'item_slot_' + i);
            this.itemRowLabels[i] = this.mustLabel(this.mustNode(items, 'item_row_' + i));
        }

        // 新手教程提示条（独立于 systemPanels，不参与模态互斥）
        const tut = this.mustNode(root, 'TutorialPanel');
        this.tutorialPanel = tut;
        this.tutorialText = this.mustLabel(this.mustNode(tut, 'TutorialText'));
        this.tutorialHint = this.mustLabel(this.mustNode(tut, 'TutorialHint'));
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
            if (e.keyCode === KeyCode.F3) { this.forceGameOverScreen(false); return; }
            if (e.keyCode === KeyCode.F4) { this.forceGameOverScreen(true); return; }
            // 原版 main.lua 13723-13733：ESC 优先关闭设置浮层（模态）
            if (e.keyCode === KeyCode.ESCAPE) {
                this.onEscPressed();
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
            on(root, 'nudge' + col, () => this.onNudge(col));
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
        on(sys, 'btn_shop', () => this.openShop());
        on(sys, 'btn_core', () => this.openCoreSelect());
        on(sys, 'btn_upgrade', () => this.openUpgrade());
        on(sys, 'btn_settings', () => this.openSettings());

        const menu = this.systemPanels['MainMenu'];
        on(menu, 'menu_play', () => { this.showScreen('StageSelect'); this.refreshStageInfo(); });
        on(menu, 'menu_upgrade', () => this.openUpgrade());
        on(menu, 'menu_settings', () => this.openSettings());

        const stage = this.systemPanels['StageSelect'];
        on(stage, 'stage_easy', () => this.onDifficulty(1));
        on(stage, 'stage_normal', () => this.onDifficulty(2));
        on(stage, 'stage_hard', () => this.onDifficulty(3));
        on(stage, 'stage_prev', () => this.onStageStep(-1));
        on(stage, 'stage_next', () => this.onStageStep(1));
        on(stage, 'stage_start', () => { this.unitPosCache = {}; menuSystem.startRun(); this.applyTestGold(); });
        on(stage, 'stage_back', () => menuSystem.open('menu'));

        const shop = this.systemPanels['ShopPanel'];
        for (let i = 0; i < 3; i++) {
            const idx = i;
            on(shop, 'shop_buy_' + i, () => this.onShopBuy(idx));
        }
        on(shop, 'shop_reroll', () => this.onShopReroll());
        on(shop, 'shop_back', () => this.onShopBack());

        const core = this.systemPanels['CoreSelectPanel'];
        for (let i = 0; i < 3; i++) {
            const idx = i;
            on(core, 'core_pick_' + i, () => this.onCorePick(idx));
        }
        on(core, 'core_reroll', () => this.onCoreReroll());
        on(core, 'core_back', () => this.onCoreBack());

        const res = this.systemPanels['ResultPanel'];
        on(res, 'result_continue', () => this.showScreen(null));
        on(res, 'result_menu', () => menuSystem.open('menu'));

        const upg = this.systemPanels['UpgradePanel'];
        for (let i = 0; i < 6; i++) {
            const idx = i;
            on(upg, 'upgrade_buy_' + i, () => this.onUpgradeBuy(idx));
        }
        on(upg, 'upgrade_prev', () => this.onUpgradePage(-1));
        on(upg, 'upgrade_next', () => this.onUpgradePage(1));
        on(upg, 'upgrade_back', () => this.showScreen(null));

        // 设置面板的交互由 settingsInput 全屏拦截器统一处理（见 buildSettingsView）

        const inter = this.systemPanels['IntermissionPanel'];
        for (let i = 0; i < 3; i++) {
            const idx = i;
            on(inter, 'inter_pick_' + i, () => this.onIntermissionPick(idx));
        }
        on(inter, 'inter_skip', () => this.onIntermissionSkip());

        // 物品面板：三栏切换 + 8 个条目点击 + 关闭；HUD 的精气数字也可打开
        const items = this.systemPanels['ItemPanel'];
        for (let i = 0; i < 3; i++) {
            const idx = i;
            on(items, 'item_tab_' + i, () => this.onItemTab(idx));
        }
        for (let i = 0; i < 8; i++) {
            const idx = i;
            on(items, 'item_slot_' + i, () => this.onItemRowClick(idx));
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

    private togglePanel(mode: PanelMode): void {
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
        if (isUnits) this.refreshProgression();
        if (isQuest) this.refreshQuests();
        if (isMarks) this.refreshMarks();
    }

    // ================= 系统 UI 逻辑（菜单 / 商店 / 核心 / 结算 / 升级 / 设置） =================

    /** 同一时刻只显示一个模态面板；传 null 回到可玩主画面 */
    private showScreen(name: string | null): void {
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
            this.resetStageSelectView();
        }
        // 模态面板统一提到最上层：HUD 的区段图标 / 数字 / 教程条都画在 Content 靠后，
        // 不提层会被压在面板之上（核心三选一时会露出右上角图标和 X 按钮）。
        if (name) {
            const pnl = this.systemPanels[name];
            const p = pnl.parent;
            if (p) pnl.setSiblingIndex(p.children.length - 1);
        }
        this.refreshSectionIcons();
    }

    // ---- 波间三选一 UI（第 4 轮：随机词条 / 晋升·印记吸收） ----

    /** 把逻辑层统一报价写进场景节点并显示面板（由 update() 在回放结束后调用） */
    private showIntermission(p: any): void {
        this.interOffers = (p && Array.isArray(p.offers)) ? p.offers : [];
        this.interWave = p ? Number(p.wave) || 0 : 0;
        this.interIsGrowth = !!(p && p.kind === 'growth');
        const hintKey = p && p.stoneHint && String(p.stoneHint).indexOf('STONE ') === 0
            ? String(p.stoneHint).substring(6) : '';
        this.interStoneHint = hintKey ? tf('ui_stone_hint', hintKey) : t('ui_no_stone_hint');
        this.refreshIntermissionHeader();
        // 先显示面板再刷新：立绘帧异步加载的回填回调需要面板处于激活层级
        this.showScreen('IntermissionPanel');
        this.refreshIntermission();
    }

    /** 面板头：标题 + 波次说明（语言切换时也要重刷） */
    private refreshIntermissionHeader(): void {
        this.interKindLabel.string = t(this.interIsGrowth ? 'class_select_title' : 'ui_random_option');
        this.interMsgLabel.string = tf('ui_wave_choose', this.interWave, this.interStoneHint);
    }

    /** class select 卡的属性预览文本（目标 rank 的 PWR 倍率换算 + 技能名）。
     *  最终结算走 RosterUnit.applyClassSelection（同一倍率口径），预览仅展示用。 */
    private classPreviewText(i: number): string {
        const cs = intermissionSystem.classPending;
        const o = this.interOffers[i];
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
        const skillName = opt && opt.skillName ? this.asciiOnly(String(opt.skillName)) : '';
        let s = t('tip_stat_hp') + ' ' + hp + '  ' + t('tip_stat_atk') + ' ' + atk + '\n'
            + t('tip_stat_aspd') + ' ' + aspd;
        if (skillName) s += '\n' + t('tip_stat_skill') + ': ' + skillName;
        return s;
    }

    /** 三张卡片 + 成长摘要。文案走多语言（系统字体可渲染中日韩）。 */
    private refreshIntermission(): void {
        const growth = this.interIsGrowth && this.interOffers.length > 0;
        for (let i = 0; i < 3; i++) {
            const o = this.interOffers[i];
            if (!o) {
                this.interTags[i].string = '-';
                this.interNames[i].string = t('ui_empty');
                this.interDescs[i].string = '';
                this.setInterCardGrowth(i, false, '');
                continue;
            }
            const isClass = o.tag === 'CLASS';
            this.interTags[i].string = o.available
                ? (isClass ? t('ui_class_tag') : t(String(o.tag))) : t('ui_locked');
            const title = isClass
                ? classDisplayName(String(o.nameKo || ''), String(o.asset || ''))
                : t(String(o.title));
            this.interNames[i].string = this.asciiOnly(title);
            const desc = isClass
                ? this.classPreviewText(i)
                : t(String(o.desc));
            this.interDescs[i].string = this.asciiOnly(desc);
            // 立绘：rank2/3 晋升阶帧（原版卡片上半是子类 idle 立绘）
            let portKey = '';
            if (isClass) {
                const tier = (o.rank || 2) >= 3 ? '3' : '2';
                portKey = String(o.symbol || 'W') + tier;
                this.ensureTierFrames(portKey);
            }
            this.setInterCardGrowth(i, isClass && o.available, portKey);
        }
        let maxRank = 1, maxLv = 1;
        for (let i = 0; i < rosterSystem.units.length; i++) {
            const u = rosterSystem.units[i];
            if (u.rank > maxRank) maxRank = u.rank;
            if (u.absorbLv > maxLv) maxLv = u.absorbLv;
        }
        this.interSummaryLabel.string = tf('ui_army_summary', rosterSystem.units.length, maxRank, maxLv) +
            '   ' + t('ui_stones') + ' ' + stoneSystem.availableCount();
    }

    /** class select 卡布局：立绘占卡片上半，标签下移（默认布局恢复原位） */
    private setInterCardGrowth(i: number, on: boolean, portKey: string): void {
        const port = this.interPortraits[i];
        if (port) {
            port.node.active = on && !!portKey;
            if (on && portKey) {
                const arr = this.unitTierFrames[portKey];
                const f = (arr && arr[0]) || null;
                port.spriteFrame = f;
                if (!f) {
                    // 帧异步加载中：加载完成后由 ensureTierFrames 回调刷新本卡
                    const idx = i;
                    const key = portKey;
                    resources.load(`textures/units/${key}_0/spriteFrame`, SpriteFrame, (err, f2) => {
                        if (err || !f2 || !port) return;
                        if (port.node.isActiveInHierarchy && this.interOffers[idx]
                            && this.interOffers[idx].tag === 'CLASS') {
                            port.spriteFrame = this.cleanFrame(f2);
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
            const d = this.interDefaultLabelPos;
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

    private onIntermissionPick(index: number): void {
        const ret = intermissionSystem.select(index);
        if (!ret.ok) {
            this.toast(t('ui_not_available'), new Color(235, 110, 110, 255));
            return;
        }
        const pick = ret.pick as any;
        const nm = pick
            ? (pick.tag === 'CLASS'
                ? classDisplayName(String(pick.nameKo || ''), String(pick.asset || ''))
                : t(String(pick.title)))
            : '';
        this.toast(tf('ui_picked', this.asciiOnly(nm)),
            new Color(235, 209, 115, 255));
        this.refreshHudExtras();
        this.interOffers = [];
        // intermissionClosed 事件负责 showScreen(null)
    }

    private onIntermissionSkip(): void {
        intermissionSystem.skip();
        this.interOffers = [];
    }

    private refreshHudExtras(): void {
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

    private refreshStageInfo(): void {
        const dKey = ['', 'ui_easy', 'ui_normal', 'ui_hard'][menuSystem.difficulty] || 'ui_easy';
        this.stageInfoLabel.string =
            `${t('menu_stage')} ${menuSystem.stage}\n${t('ui_difficulty')}: ${t(dKey)}\n` +
            tf('ui_clear_at_wave', menuSystem.getVictoryWave());
    }

    private onDifficulty(d: number): void {
        menuSystem.selectStage(menuSystem.stage, d);
    }

    private onStageStep(delta: number): void {
        menuSystem.selectStage(menuSystem.stage + delta, menuSystem.difficulty);
    }

    private onRunStart(p?: any): void {
        const mode: 'campaign' | 'endless' = (p && p.mode === 'endless') ? 'endless' : 'campaign';
        this.runMode = mode;
        gameManager.resetRun(menuSystem.stage, menuSystem.difficulty, mode);
        battleManager.resetArmy();
        this.hideGameOver();
        this.pendingEnding = null;
        this.endingDelay = 0;
        this.pendingIntermission = null;
        this.interOffers = [];
        this.coreCountdown = 5;
        this.coreSelections = 0;
        this.corePending = false;
        this.coreRerollCost = 1;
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
        this.simFrames = [];
        this.simTime = 0;
        this.simFrameIdx = 0;
        this.lastFxEventFrame = -1;
        this.battleLabel.string = '';
        this.showScreen(null);
        this.refreshEconomy();
        this.refreshGrid();
        // 原版敌人只在开战时生成（battlefield.lua 11070 起 makeEnemy），准备阶段不显示敌军
        this.hideEnemyPreview();
        this.playBgm('bgm_stage1');
        // 教程：仅 stage1 / difficulty1 且设置开启时启动
        if (gameManager.mode !== 'endless' &&
            tutorialSystem.beginForRun(gameManager.stage, gameManager.difficulty, menuSystem.tutorialEnabled)) {
            tutorialSystem.activatePending();
        }
    }

    // ---- 商店 ----
    private openShop(): void {
        // 原版：每 2 波共享同一批报价；购买/重抽状态在周期切换时重置
        const cycle = Math.max(0, Math.floor((gameManager.wave - 1) / 2));
        if (this.shopCycle !== cycle || shopSystem.offers.length === 0) {
            // 原版商店消费的是精气（main.lua 18756-18763 / 18811-18826 用 jungsu），不是金币
            shopSystem.open(gameManager.wave, gameManager.jungsu, shopSystem.inventory || []);
            this.shopCycle = cycle;
            this.shopPurchased = [false, false, false];
            const discount = Math.max(0, Math.floor(upgradeSystem.totalBonus().shopFirstRerollDiscount || 0));
            this.shopRerollCost = Math.max(0, 2 - discount);
            shopSystem.freeRerollPending = false;
        } else {
            shopSystem.coins = gameManager.jungsu;
        }
        this.shopDeleteMode = false;
        this.shopTitleY = -LUA_H;
        this.shopTitleV = 0;
        this.showShopMsg('', new Color(157, 202, 240, 255));
        if (this.shopTitleRoot) this.shopTitleRoot.active = true;
        this.refreshShopView();
        this.showScreen('ShopPanel');
    }

    private refreshShop(): void {
        this.refreshShopView();
    }

    private onShopBuy(i: number): void {
        this.buyShopOffer(i);
    }

    private onShopReroll(): void {
        this.rerollShop();
    }

    private onShopBack(): void {
        shopSystem.close();
        this.showScreen(null);
    }

    // ---- 物品面板（石头 / 道具 / 印记三栏，点击使用） ----
    private openItemPanel(): void {
        this.itemTab = 0;
        this.refreshItemPanel();
        this.showScreen('ItemPanel');
    }

    private onItemTab(i: number): void {
        this.itemTab = Math.max(0, Math.min(2, Math.floor(Number(i) || 0)));
        this.refreshItemPanel();
    }

    private refreshItemPanel(): void {
        const rows: any[] = [];
        let imprintTotal = 0;
        for (let i = 0; i < rosterSystem.units.length; i++) {
            const u: any = rosterSystem.units[i];
            if (Array.isArray(u.imprints)) imprintTotal += u.imprints.length;
        }

        if (this.itemTab === 0) {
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
                    title: def ? stoneDisplayName(key, this.displayName(def.name)) : key,
                    desc: t('ui_ready_click_arm'),
                });
            }
            this.itemMsgLabel.string = rows.length
                ? t('ui_click_stone_arm') : t('ui_no_stone_yet');
        } else if (this.itemTab === 1) {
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
                    title: def ? itemDisplayName(id, this.displayName(def.name)) : id,
                    desc: tf('ui_owned_x', counts[id]),
                });
            }
            this.itemMsgLabel.string = rows.length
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
            this.itemMsgLabel.string = rows.length ? t('ui_imprints_on_units') : t('ui_no_imprints');
        }

        this.itemRows = rows.slice(0, 8);
        for (let i = 0; i < 8; i++) {
            const r = this.itemRows[i];
            if (r) {
                this.itemRowLabels[i].string = this.asciiOnly(`${r.title}   ${r.desc}`);
                this.itemRowLabels[i].color = new Color(228, 224, 236, 255);
            } else {
                this.itemRowLabels[i].string = '';
            }
            if (this.itemSlotNodes[i]) this.itemSlotNodes[i].active = !!r;
        }

        const tabs = [t('ui_stones'), t('ui_items'), t('ui_imprints')];
        for (let i = 0; i < 3; i++) {
            const active = i === this.itemTab;
            this.itemTabLabels[i].string = (active ? '> ' : '') + tabs[i];
            this.itemTabLabels[i].color = active
                ? new Color(255, 220, 120, 255) : new Color(178, 172, 196, 255);
        }
        this.itemSummaryLabel.string =
            tf('ui_stones_items_imprints', stoneSystem.availableCount(), shopSystem.inventory.length, imprintTotal);
    }

    private onItemRowClick(index: number): void {
        const r = this.itemRows[index];
        if (!r) return;
        if (this.itemTab === 0) {
            const ret = gameManager.useStone();
            if (ret.ok) {
                this.toast(tf('ui_stone_armed') + ' ' + String(ret.key || ''), new Color(255, 220, 120));
                this.refreshItemPanel();
            } else {
                this.toast(t(ret.reason === 'no_stone' ? 'ui_no_stone_item' : 'ui_stone_busy'),
                    new Color(255, 120, 120));
            }
            return;
        }
        this.toast(this.asciiOnly(String(r.title)) + '   ' + this.asciiOnly(String(r.desc)),
            new Color(200, 220, 240));
    }

    // ---- 核心三选一 ----
    /** 原版 getCoreSpinIntervalForOrder：{5,10,10,15,15,15,20,20}，之后 25 */
    private coreIntervalFor(order: number): number {
        const table = [5, 10, 10, 15, 15, 15, 20, 20];
        const i = Math.max(1, Math.floor(Number(order) || 1));
        return table[i - 1] || 25;
    }

    /** 每次 spinStart 扣 1；归零后置 pending，由 update 在空闲时弹核心三选一 */
    private tickCoreCountdown(): void {
        if (this.corePending) return;
        this.coreCountdown -= 1;
        if (this.coreCountdown <= 0) this.corePending = true;
    }

    private maybeOpenPendingCore(): void {
        if (!this.corePending) return;
        if (this.activePanel || this.panelMode !== 'none' || this.simActive) return;
        if (gameManager.slot.spin.active || this.winTimer > 0) return;
        if (gameManager.gameOver || gameManager.gameClear) { this.corePending = false; return; }
        // 教程期间按剧本节奏弹核心（避免在 MORE_SPIN 等步骤提前打断）
        if (tutorialSystem.isRunning()) {
            const s = tutorialSystem.getStep();
            if (s !== TUTORIAL_STEP.CORE_SPIN && s !== TUTORIAL_STEP.CORE_SPINNING) return;
        }
        this.corePending = false;
        this.openCoreSelect();
    }

    private openCoreSelect(): void {
        this.corePending = false;
        coreSystem.open();
        this.resetCoreCards();
        if (this.coreMsgLabel) this.coreMsgLabel.string = '';
        this.showScreen('CoreSelectPanel');
        this.refreshCoreView();
    }

    /** 重置三张卡的翻卷动画状态（打开 / 重抽共用） */
    private resetCoreCards(): void {
        this.coreAnimT = 0;
        this.coreDenyWhich = -1;
        this.coreDenyT = 0;
        this.coreRerollDenyT = 0;
        for (let i = 0; i < 3; i++) {
            this.coreCardStart[i] = i === 0 ? 0 : -1;
            this.coreCardFrame[i] = 1;
            this.coreCardDone[i] = false;
            this.coreHoverU[i] = 0;
            const v = this.coreCards[i];
            if (!v) continue;
            v.content.active = false;
            for (const o of v.outlineNodes) o.active = false;
            if (this.coreScrollFrames.length > 0) v.frame.spriteFrame = this.coreScrollFrames[0];
        }
    }

    /** 三选一逐帧：依次翻卷 + 1px 抖动、悬浮上浮 10px + 描边、核心满 8 个时拒绝抖动 */
    private updateCoreSelect(dt: number): void {
        this.coreAnimT += dt;
        const t = this.coreAnimT;
        const SPEED = 0.07;                 // config.lua animationFrameSec
        const FRAMES = 6;
        const SALT = [0.61, 1.73, 2.47];
        // 左卡先翻；左卡完成才开始中卡；中卡完成才启动右卡
        if (this.coreCardStart[1] < 0 && this.coreCardDone[0]) this.coreCardStart[1] = t;
        if (this.coreCardStart[2] < 0 && this.coreCardDone[1]) this.coreCardStart[2] = t;

        const mx = this.shopMouse.x, my = this.shopMouse.y;
        const lx = mx + LUA_W / 2;          // 换回原版 Lua 坐标做命中
        const ly = LUA_H / 2 - my;
        const maxCap = 8;                   // ui.coreCountDisplay.max

        for (let i = 0; i < 3; i++) {
            const v = this.coreCards[i];
            if (!v) continue;
            const st = this.coreCardStart[i];
            if (st < 0) {
                this.coreCardDone[i] = false;
                continue;
            }
            const el = Math.max(0, t - st);
            const f = Math.min(FRAMES, Math.floor(el / SPEED) + 1);
            const wasDone = this.coreCardDone[i];
            this.coreCardFrame[i] = f;
            this.coreCardDone[i] = f >= FRAMES;
            if (this.coreScrollFrames.length >= FRAMES) {
                v.frame.spriteFrame = this.coreScrollFrames[f - 1];
                for (const o of v.outlineFrame) o.spriteFrame = this.coreScrollFrames[f - 1];
            }
            v.content.active = this.coreCardDone[i];
            // 翻卷完成的那一帧才做文本量宽（内容节点此前 inactive，无法排版）
            if (!wasDone && this.coreCardDone[i]) this.layoutCoreDur(i);

            // 悬浮判定（完成 + 未满核心；进入内缩 6px / 离开外扩 2px）
            const CW = 188, CH = 266;
            let hovered = false;
            if (this.coreCardDone[i] && coreSystem.owned.length < maxCap) {
                const was = this.coreHoverU[i] > 0.5;
                const inset = was ? -2 : 6;
                hovered = lx >= v.baseX + inset && lx < v.baseX + CW - inset
                    && ly >= v.baseY + inset && ly < v.baseY + CH - inset;
            }
            const targetU = (hovered && this.coreCardDone[i]) ? 1 : 0;
            this.coreHoverU[i] += (targetU - this.coreHoverU[i]) * 0.25;
            const u = this.coreHoverU[i];

            // 翻卷期间 1px 自然抖动（整像素量化）
            let ox = 0, oy = 0;
            if (st >= 0 && !this.coreCardDone[i]) {
                ox = Math.round(Math.sin(2 * Math.PI * 2.2 * t + SALT[i]));
                oy = Math.round(Math.sin(2 * Math.PI * 3.3 * t + SALT[i] * 0.7));
            }
            // 满核心点击拒绝抖动（dur 0.35 / amp 3 / freq 14，随时间衰减）
            if (this.coreDenyWhich === i && this.coreDenyT > 0) {
                const dEl = t - this.coreDenyT;
                if (dEl <= 0.35) {
                    const amp = 3 * (1 - dEl / 0.35);
                    ox += Math.round(Math.sin(2 * Math.PI * 14 * dEl) * amp);
                } else {
                    this.coreDenyWhich = -1;
                }
            }
            const lift = Math.round(10 * u);   // config.lua hover.liftPx = 10
            v.root.setPosition(v.baseX + ox - LUA_W / 2, (LUA_H / 2 - (v.baseY + oy)) + lift, 0);
            const showOutline = u > 0.01;
            for (const o of v.outlineNodes) o.active = showOutline;

            // 悬浮描边位置跟随（8 向 2px）
            const offs: number[][] = [[-2, 0], [2, 0], [0, -2], [0, 2], [-2, -2], [2, -2], [-2, 2], [2, 2]];
            for (let k = 0; k < v.outlineNodes.length && k < offs.length; k++) {
                v.outlineNodes[k].setPosition(offs[k][0], offs[k][1], 0);
            }
        }

        // ---- 重抽按钮：悬浮上浮 4px + 描边 + 精气不足红色脉冲 ----
        if (this.coreBtnRoot) {
            const bx = 286, by = this.coreCards.length > 0 ? (this.coreCards[0].baseY + 266 + 20) : 303;
            const bw = 68, bh = 36;
            const hov = coreSystem.owned.length < maxCap
                && lx >= bx + 6 && lx < bx + bw - 6 && ly >= by + 6 && ly < by + bh - 6;
            this.coreBtnLift += ((hov ? 1 : 0) - this.coreBtnLift) * 0.25;
            const lift = Math.round(4 * this.coreBtnLift);
            this.coreBtnRoot.setPosition(bx - LUA_W / 2, (LUA_H / 2 - by) + lift, 0);
            const showOutline = this.coreBtnLift > 0.01;
            const offs: number[][] = [[-2, 0], [2, 0], [0, -2], [0, 2], [-2, -2], [2, -2], [-2, 2], [2, 2]];
            for (let k = 0; k < this.coreBtnOutlineNodes.length; k++) {
                this.coreBtnOutlineNodes[k].active = showOutline;
                if (k < offs.length) this.coreBtnOutlineNodes[k].setPosition(offs[k][0], offs[k][1], 0);
            }
            // 价格：贫穷即红；点击未能支付时 0.35s 红色脉冲
            if (this.coreBtnPrice) {
                const cost = Math.max(0, Math.floor(this.coreRerollCost));
                const poor = gameManager.jungsu < cost;
                let col = poor ? new Color(138, 46, 51, 255) : new Color(31, 31, 31, 255);
                if (this.coreRerollDenyT > 0) {
                    const dEl = t - this.coreRerollDenyT;
                    if (dEl <= 0.35) {
                        const p = (0.35 - dEl) / 0.35;
                        col = new Color(Math.floor((0.54 + 0.22 * p) * 255), 46, 51, 255);
                    } else {
                        this.coreRerollDenyT = 0;
                    }
                }
                this.coreBtnPrice.color = col;
            }
        }
    }

    /** 触发行 "Use: <值>" 整体居中（内容节点 active 后量宽） */
    private layoutCoreDur(i: number): void {
        const v = this.coreCards[i];
        if (!v) return;
        v.durLabel.updateRenderData(true);
        v.durValue.updateRenderData(true);
        const lw = v.durLabel.node.getComponent(UITransform)!.contentSize.width;
        const vw = v.durValue.node.getComponent(UITransform)!.contentSize.width;
        v.durLabel.node.setPosition(94 - (lw + vw) / 2, -220, 0);
        v.durValue.node.setPosition(94 - (lw + vw) / 2 + lw, -220, 0);
    }

    /** 卡片点击：仅完成态可点；核心满 8 个时只抖动 */
    private onCoreCardClick(i: number): void {
        // 防重入 / 防陈旧事件：面板已关（或刚被本次点击关闭）时忽略后续 TOUCH_END
        if (this.activePanel !== 'CoreSelectPanel') return;
        if (!this.coreCardDone[i]) return;
        if (coreSystem.owned.length >= 8) {
            this.coreDenyWhich = i;
            this.coreDenyT = this.coreAnimT;
            return;
        }
        this.playClip('click');
        this.onCorePick(i);
    }

    private onCorePick(i: number): void {
        const r = coreSystem.select(i);
        if (!r.ok) return;
        coreSystem.close();
        this.showScreen(null);
        // 选择成功：按已选次数重置倒计时（原版 resetCoreSpinCountdownAfterSelection）
        this.coreSelections += 1;
        this.coreCountdown = this.coreIntervalFor(this.coreSelections + 1);
        this.coreRerollCost = 1;            // 原版选择后 _coreSelectRerollCost = nil
        const def = r.offer ? getCore(r.offer.id) : undefined;
        const en = def ? CORE_TEXT_EN[def.key] : undefined;
        const nm = def ? coreDisplayName(def.key, en ? en.name : this.displayName(r.offer ? r.offer.name : '')) : '';
        this.toast(tf('ui_core_picked', nm), new Color(180, 220, 240, 255));
    }

    private onCoreReroll(): void {
        if (coreSystem.offers.length === 0) return;
        const cost = Math.max(0, Math.floor(this.coreRerollCost));
        if (gameManager.jungsu < cost || !gameManager.spendJungsu(cost)) {
            this.coreRerollDenyT = this.coreAnimT;
            return;
        }
        if (!coreSystem.rerollPaid()) return;
        this.coreRerollCost = cost + 1;
        this.refreshHudExtras();
        this.resetCoreCards();              // 原版：重抽后重播翻卷动画
        this.refreshCoreView();
    }

    private onCoreBack(): void {
        coreSystem.close();
        this.showScreen(null);
        // 手动关闭视为放弃本次核心：重置倒计时，避免 countdown 残留 ≤0
        // 导致下一次 spin 结束后立刻重新弹出（旧实现关了又弹，玩家以为关不掉）
        this.coreCountdown = this.coreIntervalFor(this.coreSelections + 1);
    }

    // ---- 结算 ----
    private showResult(title: string, detail: string, reward: string): void {
        this.resultTitleLabel.string = title;
        this.resultDetailLabel.string = detail;
        this.resultRewardLabel.string = reward;
        this.showScreen('ResultPanel');
    }

    // ---- 升级树 ----
    private openUpgrade(): void {
        this.upgradePage = 0;
        this.showScreen('UpgradePanel');
        this.refreshUpgrade();
    }

    private refreshUpgrade(): void {
        const b = upgradeSystem.totalBonus();
        this.upgradeStonesLabel.string = `${t('ui_stones')} ${upgradeSystem.stones}`;
        this.upgradeBonusLabel.string =
            `+${t('ui_coins')} ${b.startGold}  +${t('ui_base_hp')} ${b.baseHP}` +
            `  +${t('ui_units')} ${b.maxUnit}  +INT ${b.maxInterest}`;
        const all = upgradeSystem.list();
        for (let i = 0; i < 6; i++) {
            const n = all[this.upgradePage * 6 + i];
            this.upgradeRows[i].string = n
                ? `${t(n.nameKey)}  ${t(n.descKey)}  [${n.cost}]${n.owned ? '  ' + t('ui_owned') : ''}`
                : '';
        }
    }

    private onUpgradeBuy(i: number): void {
        const all = upgradeSystem.list();
        const n = all[this.upgradePage * 6 + i];
        if (!n) return;
        const r = upgradeSystem.buy(n.key);
        if (!r.ok) this.toast(tf('ui_cannot_buy', r.reason), new Color(235, 180, 110, 255));
        else this.toast(t('ui_upgrade_purchased'), new Color(130, 235, 140, 255));
        this.refreshUpgrade();
    }

    private onUpgradePage(delta: number): void {
        const pages = Math.max(1, Math.ceil(upgradeSystem.list().length / 6));
        this.upgradePage = (this.upgradePage + delta + pages) % pages;
        this.refreshUpgrade();
    }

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
    private cleanFrame(f: SpriteFrame): SpriteFrame {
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
                    this.refreshGrid();
                    this.refreshProgressionIcons();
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
        for (const sym of SYMBOLS) {
            const idle: SpriteFrame[] = [];
            this.unitFrames[sym] = idle;
            for (let k = 0; k < 4; k++) {
                const idx = k;
                resources.load(`textures/units/${sym}_${idx}/spriteFrame`, SpriteFrame, (err, f) => {
                    if (err || !f) return;
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    idle[idx] = this.cleanFrame(f);
                    this.refreshUnitFrames();
                });
            }
            // idle 帧 alpha 位图：拖拽/悬浮命中做像素级 alpha 检测（原版 hitTestImageAlpha 阈值 0.05）
            loadUnitAlphaBits(sym);
            resources.load(`textures/units/${sym}_atk/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.unitAtkFrames[sym] = this.cleanFrame(f);
            });
            const walk: SpriteFrame[] = [];
            this.unitWalkFrames[sym] = walk;
            for (let k = 0; k < 6; k++) {
                const idx = k;
                resources.load(`textures/units/${sym}_walk_${idx}/spriteFrame`, SpriteFrame, (err, f) => {
                    if (err || !f) return;
                    if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                    walk[idx] = this.cleanFrame(f);
                });
            }
        }
        for (let k = 0; k < 6; k++) {
            const idx = k;
            resources.load(`textures/enemy/goblin_walk_${idx}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.goblinWalkFrames[idx] = this.cleanFrame(f);
            });
        }
        for (let k = 0; k < 4; k++) {
            const idx = k;
            resources.load(`textures/enemy/goblin_${idx}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.goblinFrames[idx] = this.cleanFrame(f);
                this.refreshUnitFrames();
            });
        }
        resources.load('textures/enemy/goblin_atk/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.goblinAtkFrame = this.cleanFrame(f);
        });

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
        // 云层：1.png 左半 quad(0,0,190,130)，双份共用同一 SpriteFrame
        resources.load('textures/battlefield/bf1/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f && f.texture) {
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                const cloudSf = new SpriteFrame();
                cloudSf.texture = f.texture;
                cloudSf.rect = new Rect(0, 0, 190, 130);
                this.cloudFrame = cloudSf;
                if (this.cloudSprite) this.cloudSprite.spriteFrame = cloudSf;
            }
        });

        // 4) nudge 按钮（78x28：左半 idle / 右半按下态，各 39x28）与 spinstick（266x150，7 帧 38x150）
        resources.load('textures/button/nudgebutton/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f && f.texture) {
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                const idle = new SpriteFrame();
                idle.texture = f.texture;
                idle.rect = new Rect(0, 0, NUDGE_W, NUDGE_H);
                const down = new SpriteFrame();
                down.texture = f.texture;
                down.rect = new Rect(NUDGE_W, 0, NUDGE_W, NUDGE_H);
                this.nudgeIdleFrame = idle;
                this.nudgeDownFrame = down;
                for (let i = 0; i < this.nudgeSprites.length; i++) {
                    const sp = this.nudgeSprites[i];
                    if (sp) sp.spriteFrame = idle;
                }
            }
        });
        resources.load('textures/button/spinstick/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f && f.texture) {
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.stickSheet = [];
                for (let i = 0; i < 7; i++) {
                    const sf = new SpriteFrame();
                    sf.texture = f.texture;
                    sf.rect = new Rect(i * STICK_W, 0, STICK_W, STICK_H);
                    this.stickSheet.push(sf);
                }
                if (this.stickSprite && this.stickSheet.length > 0) this.stickSprite.spriteFrame = this.stickSheet[0];
            }
        });

        // 4b) 主菜单原版素材：背景 units/goblins 序列帧 + logo + 按钮贴图 + 角落图标
        resources.load('textures/orig/mainmenu/mainbackground/units-sheet/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f || !f.texture) return;
            f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.menuUnitsFrames = [];
            for (let i = 0; i < 9; i++) {
                const sf = new SpriteFrame();
                sf.texture = f.texture;
                sf.rect = new Rect(i * 353, 0, 353, 286);
                this.menuUnitsFrames.push(sf);
            }
            if (this.menuUnitsSprite) this.menuUnitsSprite.spriteFrame = this.menuUnitsFrames[0];
        });
        resources.load('textures/orig/mainmenu/mainbackground/goblins-sheet/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f || !f.texture) return;
            f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.menuGoblinFrames = [];
            for (let i = 0; i < 9; i++) {
                const sf = new SpriteFrame();
                sf.texture = f.texture;
                sf.rect = new Rect(i * 166, 0, 166, 286);
                this.menuGoblinFrames.push(sf);
            }
            if (this.menuGoblinsSprite) this.menuGoblinsSprite.spriteFrame = this.menuGoblinFrames[0];
        });
        const menuTex: [string, (sf: SpriteFrame) => void][] = [
            ['textures/orig/mainmenu/logo', (sf) => { if (this.menuLogoNode) this.menuLogoNode.getComponent(Sprite)!.spriteFrame = sf; }],
            ['textures/orig/mainmenu/menubuttonbackground', (sf) => this.setMenuSprite('plate', sf)],
            ['textures/orig/mainmenu/playbutton', (sf) => this.setMenuSprite('play', sf)],
            ['textures/orig/mainmenu/optionbutton', (sf) => this.setMenuSprite('option', sf)],
            ['textures/orig/mainmenu/quitbutton', (sf) => this.setMenuSprite('quit', sf)],
            ['textures/orig/icons/menu/upgrade', (sf) => this.setMenuSprite('upgrade', sf)],
            ['textures/orig/icons/menu/collection', (sf) => this.setMenuSprite('collection', sf)],
            ['textures/orig/icons/menu/achievement', (sf) => this.setMenuSprite('achievement', sf)],
            ['textures/orig/icons/menu/originite', (sf) => this.setMenuSprite('originite', sf)],
        ];
        for (const pair of menuTex) {
            resources.load(pair[0] + '/spriteFrame', SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                pair[1](this.cleanFrame(f));
            });
        }
        // 图鉴条目悬停/按下换用打开态图标（原版 collectionopen.png）
        resources.load('textures/orig/icons/menu/collectionopen/spriteFrame', SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            const sf = this.cleanFrame(f);
            for (const entry of this.menuCorners) {
                if (entry.key === 'collection') entry.openFrame = sf;
            }
        });

        // 5) 原版像素字体（ark-pixel 10px，ASCII；所有 UI 文案已改英文）
        resources.load('fonts/ark-pixel-10px-monospaced-latin', Font, (err, font) => {
            if (!err && font) {
                this.pixelFont = font;
                if (this.content) this.applyFont(this.content, font);
                this.refreshMainMenuAmount();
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
    private setUiFontLb(lb: Label): void {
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

    private setUiFontRt(rt: RichText): void {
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
    private displayName(s: string): string {
        if (!s) return '';
        const m = /\(([A-Za-z0-9 .+%'/-]+)\)/.exec(s);
        return m ? m[1] : this.asciiOnly(s);
    }

    /** 描述里的 {hp.png} 是原版内联图标占位，Cocos 里无法渲染成图标，先去掉 */
    private displayDesc(s: string): string {
        if (!s) return '';
        return s.replace(/\{[^}]*\}/g, '').trim();
    }

    private asciiOnly(s: string): string {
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
    private applyLanguage(): void {
        // 先按语言切换 UI 字体（像素字体只有拉丁字形）
        if (this.content && this.pixelFont) this.applyFont(this.content, this.pixelFont);
        this.translateSceneText();
        this.refreshEconomy();
        if (this.armyLabel) this.armyLabel.string = tf('ui_army', this.armyCount, UNIT_SLOTS);
        this.refreshStageInfo();
        this.refreshProgression();
        this.refreshQuests();
        this.refreshMarks();
        if (this.activePanel === 'ShopPanel') this.refreshShopView();
        if (this.activePanel === 'CoreSelectPanel') this.refreshCoreView();
        if (this.activePanel === 'UpgradePanel') this.refreshUpgrade();
        if (this.activePanel === 'ItemPanel') this.refreshItemPanel();
        if (this.activePanel === 'IntermissionPanel') {
            this.refreshIntermissionHeader();
            this.refreshIntermission();
        }
        if (this.settingsTitle) this.settingsTitle.string = t('settings_title');
        if (this.settingsConfirmPrompt) this.settingsConfirmPrompt.string = t('settings_confirm_reset');
        if (this.settingsConfirmYes) this.settingsConfirmYes.string = t('menu_yes');
        if (this.settingsConfirmNo) this.settingsConfirmNo.string = t('menu_no');
        // 主菜单底部角落标签随语言刷新（命中框宽度跟着变）
        for (const entry of this.menuCorners) {
            entry.label.string = t(entry.labelKey).toUpperCase();
            this.resizeMenuCornerHit(entry);
        }
        this.lastTutorialText = '';
        this.lastTooltipKey = '';
        this.refreshTutorialOverlay();
    }

    // ================= 事件与回调 =================

    private bindEvents(): void {
        eventBus.on('coinsChanged', () => this.refreshEconomy());
        eventBus.on('waveChanged', () => {
            this.refreshEconomy();
            // 新一波战备：重置 60s 倒计时（原版 waveTimer.t=0 / dur=getPrepTimerDuration()）
            this.resetPrepTimer();
            // 开战演出期间保留上一波的对峙画面，等结算展示完再刷新下一波敌人
            if (this.battleIntroTimer > 0) return;
            // 新一波准备阶段：敌军尚未生成（原版开战才 makeEnemy）
            this.hideEnemyPreview();
            this.onArmyChanged(battleManager.currentArmy);
        });
        eventBus.on('spinEnd', () => {
            this.refreshGrid();
            this.playClip('stop');
            this.ensurePlayable();
        });
        eventBus.on('nudge', () => {
            this.refreshGrid();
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
            this.setWinHighlight(r);
            this.refreshHudExtras();   // 单位数量 / 精气顶栏数字随中奖召唤即时更新
            // 中奖彩带 + 淡金闪光 + 轻震动（连线越多彩带越多）
            const c = this.ptPos(GRID_X + 1.5 * CELL, GRID_Y + 1.5 * CELL);
            fxSystem.win(lines, c.x, c.y);
        });
        // 原版经济/结局事件：HUD 补充 + 结局面板（延后到开战演出之后弹出）
        eventBus.on('baseHPChanged' as any, (v: any) => {
            this.refreshHudExtras();
            this.toast(`${t('ui_base_hp')} ${v}`, new Color(235, 110, 110, 255));
        });
        eventBus.on('jungsuChanged' as any, () => this.refreshHudExtras());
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
        eventBus.on('stageChanged' as any, () => this.refreshStageInfo());
        eventBus.on('runStart' as any, (p: any) => this.onRunStart(p));
        // 任务完成：刷新任务栏 + 解锁任务石（原版任务→石头链路）
        eventBus.on('questChanged' as any, () => {
            stoneSystem.syncFromQuests(questManager.listCompleted());
            this.refreshQuests();
        });
        // 核心选择倒计时：每次 spin 开始扣 1，归零后弹三选一（原版 scrollIntroAnim）
        eventBus.on('spinStart', () => {
            // 新一旋立即收起 JACKPOT 横幅（原版 main.lua 2481-2485）
            this.hideJackpotBanner();
            this.tickCoreCountdown();
        });
        // 核心 reroll 费用每波重置为 1
        eventBus.on('waveChanged' as any, () => { this.coreRerollCost = 1; });
        eventBus.on('shopOpened' as any, () => this.refreshShop());
        eventBus.on('shopOfferChanged' as any, () => this.refreshShop());
        eventBus.on('itemPurchased' as any, () => this.refreshShop());
        eventBus.on('coreOpened' as any, () => this.refreshCoreView());
        eventBus.on('coreOfferChanged' as any, () => this.refreshCoreView());
        eventBus.on('upgradePurchased' as any, () => this.refreshUpgrade());
        eventBus.on('stonesChanged' as any, () => this.refreshUpgrade());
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
        eventBus.on('growthChanged' as any, () => this.refreshIntermission());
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
                this.simFrames = sim.frames;
                this.simActive = true;
                this.simTime = 0;
                this.simFrameIdx = 0;
                this.simLerpT = 0;
                this.simEventCooldown = 0;
                this.lastFxEventFrame = -1;
                this.hpBarUntil = {};   // 单位 id 每场从 0 重排，必须清空防跨场串条
                this.deathFade = {};
                this.hitShakeUntil = {};
                // 原版战斗按真实时长播放（60Hz）；不做加速，否则观感明显偏快
                const dur = Math.max(0.1, Number(sim.durationSec) || 1);
                this.simSpeed = 1;
                intro = Math.max(BATTLE_INTRO_SEC, dur) + 0.3;
            } else {
                this.simActive = false;
                this.simFrames = [];
            }
            this.battleIntroTimer = intro;
            this.attackTimer = intro;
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
        this.hideEnemyPreview();
        this.onArmyChanged(battleManager.currentArmy);
    }

    private onSpin(): void {
        // 原版：战斗进行中（battlefield.mode == 'battle' / 回放期间）老虎机不接受旋转输入
        if (this.simActive) return;
        this.playClip('lever');
        // 原版 main.lua 19194：即使 spin 被金币/状态拦截，按下动画也照常播一次
        this.stickPlaying = true;
        this.stickAnimT = 0;
        this.stickFrame = 0;
        // 原版 win_seq 锁（main.lua 3161）：中奖演出 0.55s 内不接受新旋转，但按下动画照播
        if (this.winTimer > 0) return;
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
                this.goldDenyT = 0.0001;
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

    private onNudge(col: number): void {
        // 原版：战斗中不接受滑格输入
        if (this.simActive) return;
        // 原版 nudge_anim 锁（main.lua 3160）：滑格/中奖演出期间不接受下一次 nudge
        if (this.winTimer > 0 || this.nudgeSlide[col] > 0) return;
        const r = gameManager.nudge(col);
        if (!r.ok) {
            this.toast('NUDGE UNAVAILABLE', new Color(235, 180, 110, 255));
            return;
        }
        this.refreshGrid();
        this.nudgeSlide[col] = 0.001;
        // 按钮按下态（原版 nudgeBtnAnims）：0.12s 后恢复 idle 帧
        this.nudgeBtnAnim[col] = 0.001;
        if (this.nudgeDownFrame && this.nudgeSprites[col]) {
            this.nudgeSprites[col].spriteFrame = this.nudgeDownFrame;
        }
        this.toast('NUDGE!', new Color(180, 220, 240, 255));
    }

    /**
     * START BATTLE：原版链路 = 多次 spin 出连线召唤单位累积进部队，
     * 旋转次数用完后统一开战结算，再由 Bootstrap.onBattleEnd 落账并推进波次。
     * 这里不再直接 nextWave。
     */
    private onStartBattle(): void {
        // 原版：战斗进行中不能重复开战（回放期间按钮无效）
        if (this.simActive) return;
        // 原版 main.lua 3161：win_seq 期间锁操作，中奖高亮未播完不能开战
        if (this.winTimer > 0) return;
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
        this.refreshProgression();
    }

    private onEvolve(sym: SymbolKey): void {
        const res = progressionManager.tryEvolve(sym);
        if (!res.ok) this.toast('NEED MAX PROMOTION', new Color(235, 180, 110, 255));
        this.refreshProgression();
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
        this.refreshQuests();
        this.refreshEconomy();
    }

    private onUnlockMark(): void {
        const locked = getAllMarks().filter((m) => !markManager.isUnlocked(m.id));
        if (locked.length === 0) {
            this.marksLabel.string = t('ui_all_marks');
            return;
        }
        const m = locked[Math.floor(Math.random() * locked.length)];
        markManager.unlock(m.id);
        this.refreshMarks();
        this.toast(tf('ui_unlocked', m.name), new Color(120, 220, 230, 255));
    }

    // ================= 界面刷新 =================

    /** 由 win 事件的 winningLines（1-based 线索引）算出中奖格，并按线索引分阶段揭示 */
    private setWinHighlight(result: any): void {
        this.jackpotTriggered = false;   // 新的中奖序列可以重新触发 JACKPOT
        const cells: boolean[] = [];
        for (let i = 0; i < 9; i++) cells.push(false);
        const lineIdx: number[] = (result && result.winningLines) || [];
        const lineCells: number[][] = [];
        let any = false;
        for (let i = 0; i < lineIdx.length; i++) {
            const line = SLOT_LINES[lineIdx[i] - 1];
            const arr: number[] = [];
            if (line) {
                for (let k = 0; k < line.length; k++) {
                    const ci = line[k][0] * 3 + line[k][1];
                    cells[ci] = true;
                    arr.push(ci);
                    any = true;
                }
            }
            lineCells.push(arr);
        }
        this.winCells = cells;
        this.winLines = lineIdx.slice();
        this.winLineCells = lineCells;
        this.winRevealT = 0;
        this.winRevealed = 0;
        if (any) {
            this.winTimer = WIN_SEQ_DUR;
            // 逐线揭示节奏：在 win 时长内把 N 条线陆续点亮（留尾给脉冲回弹）
            const n = Math.max(1, this.winLines.length);
            this.winRevealStep = Math.min(0.12, (WIN_SEQ_DUR * 0.7) / n);
        }
    }

    /** 第 k 条揭示线触发一次挤压/抖动/微震，按揭示序 k 取 ampByLine 倍率（config lineHitSquash / screenShake） */
    private triggerLineSquash(k: number): void {
        const kk = Math.max(1, Math.min(5, k));
        const lm = WIN_LHSQUASH_BYLINE[kk] || 1.0;
        const sm = WIN_SCREEN_BYLINE[kk] || 1.0;
        this.winFXT = WIN_SQUASH_DUR;
        this.winFXAmp = WIN_SQUASH_AMP * lm;
        this.winFXJit = WIN_LHSQUASH_SHAKE_AMP * lm;
        this.winScreenT = WIN_SCREEN_DUR;
        this.winScreenAmp = WIN_SCREEN_AMP * sm;
    }

    /** 每帧：中奖符号 12% 缩放脉冲 + 2px 品阶描边（render.lua 3209-3217，四角切 1px，颜色随 winGrade） */
    private updateWinHighlight(dt: number): void {
        if (this.winTimer > 0) this.winTimer -= dt;
        const active = this.winTimer > 0;
        const elapsed = WIN_SEQ_DUR - Math.max(0, this.winTimer);
        const phase = Math.min(1, elapsed / WIN_SEQ_DUR);            // 脉冲铺满整段 win（多线揭示期间保持亮）
        const env = active ? Math.sin(phase * Math.PI) : 0;
        const pulse = env * WIN_PULSE_AMP;

        // 逐线揭示：按揭示时钟递增已揭示线数；新揭示线触发一次挤压（按揭示序 k 取 ampByLine）
        let revealed = 0;
        if (active && this.winLineCells.length > 0) {
            this.winRevealT += dt;
            const N = this.winLineCells.length;
            revealed = Math.min(N, Math.floor(this.winRevealT / this.winRevealStep) + 1);
            if (revealed > this.winRevealed) {
                for (let k = this.winRevealed + 1; k <= revealed; k++) this.triggerLineSquash(k);
                this.winRevealed = revealed;
            }
        } else {
            this.winRevealed = 0;
        }
        // 当前已揭示格集合（仅这些格参与脉冲 / wobble / 描边）
        const cellActive: boolean[] = [];
        for (let i = 0; i < 9; i++) cellActive.push(false);
        for (let k = 0; k < revealed; k++) {
            const arr = this.winLineCells[k];
            for (let j = 0; j < arr.length; j++) cellActive[arr[j]] = true;
        }

        // JACKPOT：1-5 号基准线（3 行 + 2 对角）全部揭示的那一刻弹出横幅
        // （原版 main.lua 15786-15817：baseIdxs 满 5 条且本步是最后一条基准线）
        if (active && !this.jackpotTriggered) {
            let base = 0;
            for (let k = 0; k < revealed; k++) {
                const li = this.winLines[k];
                if (li >= 1 && li <= 5) base++;
            }
            if (base >= 5) {
                this.jackpotTriggered = true;
                this.triggerJackpot();
            }
        }

        // 中奖符号垂直 wobble（render.lua winSymbolWobble：ampPx=3, freq=5Hz, 整像素量化, env 衰减）
        const wobEnv = active ? Math.max(0, 1 - Math.min(1, elapsed / WIN_SEQ_DUR)) : 0;
        const wob = Math.round(WIN_WOBBLE_AMP * wobEnv * Math.sin(2 * Math.PI * WIN_WOBBLE_HZ * elapsed));

        for (let i = 0; i < this.cellIcons.length; i++) {
            const sp = this.cellIcons[i];
            if (!sp) continue;
            const s = (active && cellActive[i]) ? 1 + pulse : 1;
            // 叠加本列停稳回弹的挤压（原版同一帧既画输赢脉冲又画 hit squash）
            const hc = i % 3;
            sp.node.setScale(s * (this.colHitSx[hc] || 1), s * (this.colHitSy[hc] || 1), 1);
            // wobble 仅作用于中奖符号，叠加在 updateReels 已设的 cellBaseY 之上（updateReels 先跑）
            if (active && cellActive[i]) {
                sp.node.setPosition(sp.node.getPosition().x,
                    this.cellBaseY[i] + wob - this.jackpotShakeY, 0);
            }
        }

        // 中奖逐线挤压 + 抖动 + 整屏微震（config lineHitSquash / screenShake）
        // 整机（slotbackground）挤压回弹 + xy 抖动；整屏微震经 Content 通道叠加（不覆盖 fxSystem / spinImpact）
        let sq = 0, jx = 0, jy = 0;
        if (this.winFXT > 0) {
            this.winFXT -= dt;
            if (this.winFXT < 0) this.winFXT = 0;
            const e = this.winFXT / WIN_SQUASH_DUR;                       // 1 → 0
            sq = this.winFXAmp * Math.sin(Math.PI * (1 - e));             // 0 → amp → 0（挤压回弹）
            const jo = Math.sin(2 * Math.PI * WIN_LHSQUASH_SHAKE_FREQ * (WIN_SQUASH_DUR - this.winFXT));
            jx = this.winFXJit * e * jo;
            jy = this.winFXJit * e * jo;
        }
        const sb = this.layerMap['slotbackground'];
        if (sb) {
            // 缩放每帧都设（静止=1）；位置统一在 applyJackpotShake 里落位（含 win 抖动 + JACKPOT 抖动）
            sb.node.setScale(1 - sq, 1 - sq, 1);
            this.winJitX = (this.winFXT > 0) ? jx : 0;
            this.winJitY = (this.winFXT > 0) ? jy : 0;
        }
        if (this.winScreenT > 0) {
            this.winScreenT -= dt;
            if (this.winScreenT < 0) this.winScreenT = 0;
            const e = this.winScreenT / WIN_SCREEN_DUR;                   // 1 → 0
            const osc = Math.sin(2 * Math.PI * WIN_SCREEN_FREQ * (WIN_SCREEN_DUR - this.winScreenT));
            this.winScreenX = this.winScreenAmp * e * osc;
            this.winScreenY = this.winScreenAmp * e * osc;
        } else {
            this.winScreenX = 0;
            this.winScreenY = 0;
        }

        const g = this.winGfx;
        if (!g) return;
        g.clear();
        if (!active) return;
        // 描边颜色随本胜局最高品阶（battleManager.lastWinGrade，对应原版 winGrade）
        const grgb = WIN_GRADE_RGB[battleManager.lastWinGrade] || WIN_OUTLINE_RGB;
        this.winColor.r = grgb.r;
        this.winColor.g = grgb.g;
        this.winColor.b = grgb.b;
        this.winColor.a = Math.round(255 * Math.min(1, env * 1.6));
        g.fillColor = this.winColor;
        const half = (SYMBOL_DRAW + 4) / 2;   // padSprite=2 → 36x36 外框
        const px = WIN_OUTLINE_PX;
        const w = half * 2;
        for (let r = 0; r < 3; r++) {
            for (let c = 0; c < 3; c++) {
                if (!this.winCells[r * 3 + c]) continue;
                const p = this.ptPos(GRID_X + (c + 0.5) * CELL, GRID_Y + (r + 0.5) * CELL);
                const x = p.x - half, y = p.y - half - this.jackpotShakeY;
                // Cocos y 向上，顶边在 y + w - px
                g.fillRect(x + px, y + w - px, w - 2 * px, px);
                g.fillRect(x + px, y, w - 2 * px, px);
                g.fillRect(x, y + px, px, w - 2 * px);
                g.fillRect(x + w - px, y + px, px, w - 2 * px);
            }
        }
    }

    private refreshGrid(): void {
        const grid = gameManager.slot.grid;
        if (!grid) return;
        for (let r = 0; r < 3; r++) {
            for (let c = 0; c < 3; c++) {
                const sp = this.cellIcons[r * 3 + c];
                if (!sp) continue;
                const sym = grid[r][c];
                sp.spriteFrame = sym ? (this.frames[sym] || null) : null;
            }
        }
    }

    /** 当前难度的最后一波（原版 config.lua waveCounter.difficultyMaxWaves：10 / 20 / 30）；无尽模式无上限 */
    private maxWaveForDifficulty(): number {
        if (gameManager.mode === 'endless') return Infinity;
        const vw: any = GAME_CONFIG.economy.victoryWaves;
        const d = Math.max(1, Math.min(3, Math.floor(gameManager.difficulty) || 1));
        const w = Number(vw[d]);
        return w > 0 ? w : 10;
    }

    private refreshEconomy(): void {
        // 金币数字交给 FxSystem 做缓动跳动（原版 goldDisplay 的 bump），变化量生成 +N 飘字
        const d = fxSystem.setCoins(gameManager.coins);
        this.coinsLabel.string = fxSystem.coinText();
        if (d !== 0) {
            fxSystem.float((d > 0 ? '+' : '') + d,
                this.coinAnchor.x - 46, this.coinAnchor.y - 14,
                d > 0 ? FX_COLORS.coin : FX_COLORS.damage, 1.1);
        }
        this.spinsLabel.string = gameManager.freeSpinsLeft > 0 ? `${gameManager.freeSpinsLeft}` : '-';
        const w = gameManager.wave;
        // 原版 render.lua 9968-9970：只显示 1..difficultyMaxWaves 的数字，超出范围留空。
        // 否则打到最后一波（10）时右侧会显示 11/12，让人误以为关卡还在往后推进。
        const maxWave = this.maxWaveForDifficulty();
        for (let i = 0; i < 5; i++) {
            const v = w + i - 2;
            this.waveLabels[i].string = (v >= 1 && v <= maxWave) ? `${v}` : '';
        }
        this.refreshHudExtras();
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
        this.showArmy((p.army as any[]) || []);
    }

    /** armyChanged 回调：结算冻结期只暂存，避免把结算画面立刻清空 */
    private onArmyChanged(army: any): void {
        const list: any[] = Array.isArray(army) ? army : [];
        if (this.armyFreeze > 0) {
            this.pendingArmy = list.slice();
            return;
        }
        this.showArmy(list);
    }

    /** 准备阶段隐藏所有敌军槽位（原版敌人在开战才生成） */
    private hideEnemyPreview(): void {
        this.shownEnemies = 0;
        for (let i = 0; i < this.enemySlots.length; i++) {
            this.enemySlots[i].node.active = false;
        }
    }

    // ================= 动态单位槽位 / 敌人按 kind 帧 =================
    // 原版 rosterUnits 没有硬性上限（bf:spawn L5148-5286 不查 ui.maxUnit），战场预览
    // 会把每个 roster 单位都渲染出来（battlefield.lua 9501-9669）。场景里 ally0..9 /
    // enemy0..9 只有 10 个槽位，roster 超过 10 时按 ally0 的结构动态补建（64x64 CUSTOM）。

    private ensureAllySlots(count: number): void {
        const bf = this.battlefieldNode;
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
        const bf = this.battlefieldNode;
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
                e.idle[k2] = this.cleanFrame(f);
            });
        }
        for (let k2 = 0; k2 < 6; k2++) {
            resources.load(`textures/enemy/${key}_walk_${k2}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f || !e) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                e.walk[k2] = this.cleanFrame(f);
            });
        }
        resources.load(`textures/enemy/${key}_atk/spriteFrame`, SpriteFrame, (err, f) => {
            if (err || !f || !e) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            e.atk = this.cleanFrame(f);
        });
    }

    /** kind 是否 boss（UnitData ENEMY_UNITS isBoss；boss 血条用） */
    private isBossKind(kind: string): boolean {
        const k = String(kind || '');
        return k === 'Grimwolf Orc' || k === 'Howl Orc' || k === 'Orc Arch Shaman' || k === 'Beholder';
    }

    // ================= 晋升阶帧（原版 class select 后切 subclass 立绘） =================
    // 原版 battlefield 渲染优先 assets.units[ref.subclassKey]（MiniSwordMan02/03 等）。
    // 本项目把 rank2/rank3 的各职业变体表裁成 {sym}{tier} 帧组：rank2 → W2/A3…，rank1 → 基础帧。

    /** 单位的帧键：rank>=3 → {sym}3，rank==2 → {sym}2，rank1 → {sym} */
    private tierFrameKeyOf(rank: any, sym: string): string {
        const r = Math.max(1, Math.floor(Number(rank) || 1));
        if (r >= 3) return sym + '3';
        if (r === 2) return sym + '2';
        return String(sym);
    }

    /** 异步加载晋升阶帧组（idle 4 帧 + walk 6 帧 + attack 1 帧），完成后刷新可见槽位 */
    private ensureTierFrames(key: string): void {
        if (this.tierFramesRequested[key]) return;
        this.tierFramesRequested[key] = true;
        loadUnitAlphaBits(key);   // 晋升阶帧的像素 alpha 位图（拖拽/tooltip 命中用）
        const idle: SpriteFrame[] = [];
        this.unitTierFrames[key] = idle;
        for (let k = 0; k < 4; k++) {
            resources.load(`textures/units/${key}_${k}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                idle[k] = this.cleanFrame(f);
                this.refreshUnitFrames();
                // 转职面板开着时帧才到达：重刷让立绘立即补上（异步竞态兜底）
                if (this.activePanel === 'IntermissionPanel') this.refreshIntermission();
            });
        }
        const walk: SpriteFrame[] = [];
        this.unitTierWalkFrames[key] = walk;
        for (let k = 0; k < 6; k++) {
            resources.load(`textures/units/${key}_walk_${k}/spriteFrame`, SpriteFrame, (err, f) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                walk[k] = this.cleanFrame(f);
            });
        }
        resources.load(`textures/units/${key}_atk/spriteFrame`, SpriteFrame, (err, f) => {
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.unitTierAtkFrames[key] = this.cleanFrame(f);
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

    // ================= 战备倒计时（main.lua waveTimer 17360-17411 + render.lua readyIcon） =================

    /** 战备阶段条件：无模态面板 / 非战斗回放 / 非结局面板（对应原版 modalActive 与 phase==='prep'） */
    private prepTimerCanRun(): boolean {
        return !this.simActive && this.battleIntroTimer <= 0 && this.armyFreeze <= 0
            && !this.activePanel && this.panelMode === 'none'
            && !(this.absorbConfirmRoot && this.absorbConfirmRoot.active)
            && !gameManager.gameOver && !gameManager.gameClear;
    }

    private resetPrepTimer(): void {
        this.prepTimerT = 0;
        this.prepTimerDur = 60;
        this.prepTimerState = 'countdown';
        this.prepTimerFadeT = 0;
        this.prepTimerAppearT = 0;
        this.prepTimerManual = false;
    }

    /** 每帧推进战备状态。【用户需求改版】移除 60s 倒计时自动开战：
     *  不再自动开战，必须玩家点击就绪图标（fading 0.6s 后开战）。 */
    private updatePrepTimer(dt: number): void {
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
                    this.onStartBattle();
                }
            }
        }
    }

    /** 就绪图标点击（原版 19292-19306）：进入 fading，0.6s 后开战；fading 中/冷却中忽略 */
    private requestManualBattleStart(): void {
        if (this.simActive || this.battleIntroTimer > 0) return;
        if (this.prepTimerState === 'fading' || this.prepReadyCd > 0) return;
        if (battleManager.currentArmy.length <= 0) {
            this.toast('NO ARMY - SPIN FIRST', new Color(235, 180, 110, 255));
            return;
        }
        this.prepTimerState = 'fading';
        this.prepTimerFadeT = 0;
        this.prepTimerManual = true;
        this.prepReadyCd = 0.6;
    }

    /** sim 坐标（战场 380x260、左上原点 y 向下）→ Battlefield 局部坐标（中心原点 y 向上）。
     *  预览摆位与逐帧回放必须共用同一映射，否则开局会看到单位从预览位滑到战斗位。 */
    private simToView(x: number, y: number): { cx: number; cy: number } {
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
    private canPrepDrag(): boolean {
        return !this.simActive && this.battleIntroTimer <= 0 && this.armyFreeze <= 0
            && !this.activePanel && this.panelMode === 'none'
            && !(this.absorbConfirmRoot && this.absorbConfirmRoot.active);
    }

    private touchToBattlefield(e: any): Vec3 | null {
        if (!this.battlefieldNode) return null;
        if (!e || typeof e.getUILocation !== 'function') return null;
        const ui = e.getUILocation();
        if (!ui) return null;
        const ut = this.battlefieldNode.getComponent(UITransform);
        if (!ut) return null;
        return ut.convertToNodeSpaceAR(new Vec3(ui.x, ui.y, 0));
    }

    /**
     * 统一交互对象挑选（拖拽 / tooltip 共用）：鼠标下有多个重叠单位时，
     * 按「单位脚底到触点距离」选最近者（原版 pickCandidate 语义：半径内 + 像素 alpha 命中）。
     * 之前的实现按槽位顺序取第一个命中，重叠时上排单位常被下排单位（绘制层级更高）
     * 拦截触摸/提示，表现为「上方的角色无法拖动 / 提示对象不符」。
     */
    private pickAllyAt(p: Vec3, radius: number): number {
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
    private dragAllyToContent(cx: number, cy: number): void {
        const i = this.dragIndex;
        const s = this.allySlots[i];
        if (!s) return;
        if (!this.canPrepDrag()) return;
        const ox = this.bfOrigin ? this.bfOrigin.x : 0;
        const oy = this.bfOrigin ? this.bfOrigin.y : 0;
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
            this.unitPosCache[String(u.id ?? (String(u.symbol) + '#' + i))] = { x: sim.x, y: sim.y };
        }
    }

    private onAllyDragCancel(_i: number): void {
        if (this.dragIndex < 0) return;
        const s = this.allySlots[this.dragIndex];
        this.dragIndex = -1;
        this.dragMoved = false;
        if (s) s.node.setPosition(s.baseX, s.baseY, 0);
    }

    /** 松手：按「两个单位脚底」距离判定目标（不再用中心点 60px 的大范围） */
    private onAllyDragEnd(_i: number, e: any): void {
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
            if (!this.absorbMode) {
                this.placeAllyAt(i, p);
                if (best >= 0) {
                    this.toast(t('ui_absorb_need_mode'), new Color(200, 170, 240, 255));
                }
                return;
            }
            if (best >= 0) {
                // 落到目标脚底附近：先弹吸收确认界面，由玩家决定（不直接吞掉单位）
                this.placeAllyAt(i, p);
                this.askAbsorb(best, i);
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
                this.toast(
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

    /** 按 y 排绘制层级：y 大（靠上/远）先画、索引小；y 小（靠下/近）后画、索引大 → 下方单位盖住上方 */
    private sortUnitLayers(): void {
        const bf = this.battlefieldNode;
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

    /** 左上角 ESC 文本按钮：代替键盘 Esc（原版是 PC 游戏） */
    private buildEscButton(): void {
        const root = this.content;
        const bg = this.makeUISprite(root, 'escButtonBg', 40, 16, -298, 164);
        if (this.whiteFrame) bg.spriteFrame = this.whiteFrame;
        bg.color = new Color(18, 16, 24, 190);
        const lb = this.makeMenuLabel(root, 'escButtonLabel', 'ESC', -298, 164, 10);
        lb.color = new Color(238, 232, 220, 255);
        bg.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.onEscPressed();
        });
        this.escButtonNode = bg.node;
    }

    /** Esc 面板：继续 / 重开本局 / 退出到主菜单（原版 pauseOverlay 的最小可用复刻） */
    private buildPauseOverlay(): void {
        const root = this.makeUINode(this.content, 'pauseRoot', LUA_W, LUA_H, 0, 0);
        root.active = false;
        const dim = this.makeUISprite(root, 'pauseDim', LUA_W, LUA_H, 0, 0);
        if (this.whiteFrame) dim.spriteFrame = this.whiteFrame;
        dim.color = new Color(8, 6, 12, 165);
        dim.node.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });

        const plate = this.makeUISprite(root, 'pausePlate', 200, 150, 0, 0);
        if (this.whiteFrame) plate.spriteFrame = this.whiteFrame;
        plate.color = new Color(38, 30, 44, 245);

        const title = this.makeMenuLabel(root, 'pauseTitle', t('ui_menu_pause'), 0, 52, 16);
        title.color = new Color(255, 232, 160, 255);

        const mk = (key: string, label: string, y: number, fn: () => void) => {
            const btn = this.makeUISprite(root, 'pause_' + key, 168, 24, 0, y);
            this.loadOrigFrame(btn, 'textures/orig/background/button/cancelbutton');
            const lb = this.makeMenuLabel(root, 'pause_' + key + '_lb', label, 0, y, 10);
            lb.color = new Color(240, 236, 226, 255);
            btn.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                fn();
            });
            return btn;
        };
        mk('resume', t('ui_pause_resume'), 16, () => this.closePauseOverlay());
        mk('restart', t('ui_pause_restart'), -16, () => {
            this.closePauseOverlay();
            this.unitPosCache = {};
            menuSystem.startRun();
            this.applyTestGold();
        });
        mk('quit', t('ui_pause_quit'), -48, () => {
            this.closePauseOverlay();
            this.showScreen(null);
            menuSystem.back();
        });
        this.pauseRoot = root;
    }

    // ================= JACKPOT 横幅 / 怪物眼睛闪光 =================

    /** 构建逐字 "JACKPOT" 标签 + 怪物眼睛闪光层（原版 main.lua 9480-9665 / 8810-8881） */
    private buildJackpotFx(root: Node): void {
        const n = this.makeUINode(root, 'jackpotBanner', 160, JACKPOT_FONT + 4, JACKPOT_X, JACKPOT_Y);
        this.jackpotNode = n;
        this.jackpotOpacity = n.addComponent(UIOpacity);
        this.jackpotOpacity.opacity = 0;
        for (let i = 0; i < JACKPOT_TEXT.length; i++) {
            const lb = this.makeMenuLabel(n, 'jackpotLetter' + i, JACKPOT_TEXT.charAt(i), 0, 0, JACKPOT_FONT);
            lb.color = new Color(255, 255, 255, 255);
            lb.overflow = Label.Overflow.NONE;
            lb.enableOutline = true;
            lb.outlineColor = JACKPOT_OUTLINE_COLOR;
            lb.outlineWidth = JACKPOT_OUTLINE_W;
            lb.enableShadow = true;
            lb.shadowColor = JACKPOT_SHADOW_COLOR;
            lb.shadowOffset = new Vec2(JACKPOT_SHADOW_DX, -JACKPOT_SHADOW_DY);
            this.jackpotLetters.push(lb);
            this.jackpotLetterX.push(0);
        }
        n.active = false;
        // 原版 JACKPOT 画在槽位/摇杆之上、功能面板之下：排到 winHighlight 与 spinstick 之后
        const hl = root.getChildByName('winHighlight');
        const stick = root.getChildByName('spinstick');
        const anchorIdx = Math.max(hl ? hl.getSiblingIndex() : 0, stick ? stick.getSiblingIndex() : 0);
        n.setSiblingIndex(Math.min(root.children.length - 1, anchorIdx + 1));

        // 眼睛闪光：作为 monsterhead 子节点（原版 offset 相对 monsterhead.png 左上角）
        const head = this.layerMap['monsterhead'] ? this.layerMap['monsterhead'].node : null;
        if (head) {
            const er = this.makeUINode(head, 'eyeshineRoot', 1, 1, 0, 0);
            er.active = false;
            this.eyeRoot = er;
            this.eyeOpacity = er.addComponent(UIOpacity);
            this.eyeOpacity.opacity = 0;
            const mk = (name: string, lx: number, ly: number) => {
                // monsterhead 节点 640x360、anchor 0.5 → 左上原点 (0,0) 即局部 (-320,180)
                const sp = this.makeUISprite(er, name, 11, 11, lx - LUA_W / 2, LUA_H / 2 - ly);
                this.loadOrigFrame(sp, 'textures/orig/background/mainbackground/monstereyeshine');
                this.eyeSprites.push(sp);
            };
            mk('eyeshine_l', EYE_L_X, EYE_L_Y);
            mk('eyeshine_r', EYE_R_X, EYE_R_Y);
        }
    }

    /** 触发 JACKPOT：1-5 号基准线（3 行 + 2 对角）全部中奖时弹出，持续 4.7s */
    private triggerJackpot(): void {
        if (this.jackpotActive) return;
        this.jackpotActive = true;
        this.jackpotT = 0;
        this.jackpotShakeY = 0;
        if (this.jackpotNode) this.jackpotNode.active = true;
        this.layoutJackpotLetters();
        // 眼睛闪光：scale-in 后常驻到横幅结束（原版 eyesShineFX.sustainUntilBannerEnd）
        this.eyeActive = true;
        this.eyeT = 0;
        this.eyePulseT = 0;
        this.eyeSeenBanner = false;
        this.eyeSustain = true;
        if (this.eyeRoot) this.eyeRoot.active = true;
    }

    /** 新一旋开始立即收起横幅（原版 main.lua 2481-2485） */
    private hideJackpotBanner(): void {
        this.jackpotActive = false;
        this.jackpotT = 0;
        this.jackpotShakeY = 0;
        if (this.jackpotNode && this.jackpotNode.active) this.jackpotNode.active = false;
    }

    /** 逐字量宽并居中排布（原版按字形宽度累加后整体居中） */
    private layoutJackpotLetters(): void {
        const ws: number[] = [];
        let total = 0;
        for (let i = 0; i < this.jackpotLetters.length; i++) {
            const lb = this.jackpotLetters[i];
            if (this.pixelFont) {
                lb.useSystemFont = false;
                lb.font = this.pixelFont;
            }
            lb.updateRenderData(true);
            const ut = lb.node.getComponent(UITransform);
            const w = ut ? ut.contentSize.width : JACKPOT_FONT;
            ws.push(w);
            total += w;
        }
        let x = -total / 2;
        for (let i = 0; i < this.jackpotLetters.length; i++) {
            this.jackpotLetterX[i] = x + ws[i] / 2;
            this.jackpotLetters[i].node.setPosition(this.jackpotLetterX[i], 0, 0);
            x += ws[i];
        }
    }

    /** 每帧：横幅 alpha 包络 / 缩放脉冲 / 逐字跳动 / 整机抖动，以及眼睛闪光 */
    private updateJackpot(dt: number): void {
        if (this.jackpotActive) {
            this.jackpotT += dt;
            const tt0 = this.jackpotT;
            const total = JACKPOT_FADE_IN + JACKPOT_HOLD + JACKPOT_FADE_OUT;
            if (tt0 >= total) {
                this.hideJackpotBanner();
            } else {
                let a = 1;
                if (tt0 < JACKPOT_FADE_IN) {
                    a = tt0 / JACKPOT_FADE_IN;
                } else if (tt0 >= JACKPOT_FADE_IN + JACKPOT_HOLD) {
                    a = 1 - (tt0 - JACKPOT_FADE_IN - JACKPOT_HOLD) / JACKPOT_FADE_OUT;
                }
                a = Math.max(0, Math.min(1, a));
                if (this.jackpotOpacity) this.jackpotOpacity.opacity = Math.round(255 * a);
                // 缩放脉冲：mul = max(minMul, 1 + amp*sin(2πft))
                const mul = Math.max(JACKPOT_PULSE_MIN,
                    1 + JACKPOT_PULSE_AMP * Math.sin(2 * Math.PI * JACKPOT_PULSE_HZ * tt0));
                if (this.jackpotNode) this.jackpotNode.setScale(mul, mul, 1);
                // 逐字钢琴跳动（J→A→C…）：sin(π*u)*amp 上弹后落回
                const n = this.jackpotLetters.length;
                const cycle = n * JACKPOT_WAVE_DELAY + JACKPOT_WAVE_BOUNCE;
                const tt = cycle > 0 ? (tt0 % cycle) : tt0;
                for (let i = 0; i < n; i++) {
                    const li = tt - i * JACKPOT_WAVE_DELAY;
                    let dy = 0;
                    if (li >= 0 && li < JACKPOT_WAVE_BOUNCE) {
                        dy = Math.round(Math.sin(Math.PI * li / JACKPOT_WAVE_BOUNCE) * JACKPOT_WAVE_AMP);
                    }
                    this.jackpotLetters[i].node.setPosition(this.jackpotLetterX[i], dy, 0);
                }
                // 整机垂直抖动：sin*amp*alpha，量化到整像素
                const sdy = Math.sin(2 * Math.PI * JACKPOT_SHAKE_HZ * tt0) * JACKPOT_SHAKE_AMP * a;
                this.jackpotShakeY = Math.floor(sdy + 0.5);
            }
        } else {
            this.jackpotShakeY = 0;
        }
        this.updateEyeshine(dt);
    }

    /** 眼睛闪光：0.45s 缓出放大 0.10→1.60，0.25s 淡入；之后 1.10..1.60 脉冲直到横幅结束 */
    private updateEyeshine(dt: number): void {
        if (!this.eyeRoot || this.eyeSprites.length === 0) return;
        const bannerOn = this.jackpotActive;
        if (this.eyeActive) this.eyeT += dt;
        const doneScale = this.eyeT >= EYE_SCALE_SEC;
        if (bannerOn) this.eyeSeenBanner = true;
        if (bannerOn || this.eyeActive) this.eyePulseT += dt;
        if (!bannerOn) {
            if (this.eyeSeenBanner && this.eyeSustain) {
                this.eyeActive = false;
                this.eyeT = 0;
                this.eyePulseT = 0;
                this.eyeSustain = false;
                this.eyeSeenBanner = false;
            } else if (doneScale && !this.eyeSustain) {
                this.eyeActive = false;
                this.eyeT = 0;
                this.eyePulseT = 0;
            }
        }
        const show = this.eyeActive || bannerOn;
        if (this.eyeRoot.active !== show) this.eyeRoot.active = show;
        if (!show) return;
        const t = Math.max(0, Math.min(this.eyeT / EYE_SCALE_SEC, 1));
        const e = 1 - (1 - t) * (1 - t) * (1 - t);      // ease-out cubic
        let scale = EYE_SCALE_FROM + (EYE_SCALE_TO - EYE_SCALE_FROM) * e;
        if (t >= 1) {
            const u = 0.5 * (Math.sin(this.eyePulseT * 2 * Math.PI * EYE_PULSE_HZ) + 1);
            scale = EYE_PULSE_MIN + (EYE_PULSE_MAX - EYE_PULSE_MIN) * u;
        }
        const alpha = Math.max(0, Math.min(this.eyeT / EYE_FADE_SEC, 1));
        if (this.eyeOpacity) this.eyeOpacity.opacity = Math.round(255 * alpha);
        for (let i = 0; i < this.eyeSprites.length; i++) {
            this.eyeSprites[i].node.setScale(scale, scale, 1);
        }
    }

    /** 金币不足拒绝反馈（main.lua 15574-15589：dur 0.34s、amp 3px、19Hz、(1-u)² 包络；
     *  11686-11701：价格数字酒红脉冲 p = 0.45+0.55|sin(t·16π)|） */
    private updateGoldDeny(dt: number): void {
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

    /**
     * 把 JACKPOT 抖动叠加到整机各层（原版 getJackpotShakeY 参与 slotbackground / slotrope /
     * monster / nudge / spinstick 的绘制坐标）。Lua 正=向下 → Cocos 取负。
     * 同时统一落位环境微动画（呼吸 / 摆绳）与中奖挤压偏移，避免多处 setPosition 互相覆盖。
     */
    private applyJackpotShake(): void {
        if (!this.content) return;
        const sh = this.jackpotShakeY;
        for (const nm in this.jackpotBasePos) {
            const node = this.content.getChildByName(nm);
            if (!node) continue;
            const b = this.jackpotBasePos[nm];
            let ox = 0, oy = 0;
            if (nm === 'slotbackground') {
                ox = this.winJitX + this.goldDenyDX;
                oy = this.winJitY;
            } else if (nm === 'monsterhead') {
                oy = this.headBreathY;
            } else if (nm === 'slotrope') {
                oy = this.ropeSwayY;
            }
            node.setPosition(b.x + ox, b.y + oy - sh, 0);
        }
    }

    private openPauseOverlay(): void {
        if (!this.pauseRoot) return;
        this.pauseOpen = true;
        this.pauseRoot.active = true;
        this.pauseRoot.setSiblingIndex(this.content.children.length - 1);
    }

    private closePauseOverlay(): void {
        this.pauseOpen = false;
        if (this.pauseRoot) this.pauseRoot.active = false;
    }

    /** Esc 行为（键盘与左上角按钮共用）：按层级逐级返回 */
    private onEscPressed(): void {
        if (this.pauseOpen) { this.closePauseOverlay(); return; }
        if (this.settingsOpen) { this.closeSettings(); return; }
        if (this.absorbConfirmRoot && this.absorbConfirmRoot.active) {
            this.resolveAbsorbConfirm(false);
            return;
        }
        if (this.activePanel) { this.showScreen(null); return; }
        if (this.panelMode !== 'none') { this.togglePanel(this.panelMode); return; }
        // 局内无其它浮层 → 打开「退出本局 / 重开本局」面板
        this.openPauseOverlay();
    }

    /** 单位脚下阴影层：和角色同一个父节点（Battlefield），插在 ally0 之前 → 角色之下 */
    private buildUnitShadowLayer(root: Node): void {
        const bf = this.battlefieldNode;
        if (!bf) return;
        const n = this.makeUINode(bf, 'unitShadowGfx', 1, 1, 0, 0);
        this.unitShadowGfx = n.addComponent(Graphics);
        const a0 = bf.getChildByName('ally0');
        if (a0) n.setSiblingIndex(a0.getSiblingIndex());
    }

    /** 火焰人按钮（原版 main.lua 19207 fireman）：点击切换吸收模式 */
    private buildFiremanButton(): void {
        const bf = this.battlefieldNode;
        if (!bf) return;
        const n = this.makeUINode(bf, 'fireman', 40, 40, FIREMAN_X, FIREMAN_Y);
        const sp = n.addComponent(Sprite);
        sp.type = Sprite.Type.SIMPLE;
        sp.sizeMode = Sprite.SizeMode.CUSTOM;
        this.firemanSprite = sp;
        n.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.toggleAbsorbMode();
        });
        resources.load('textures/orig/background/mainbackground/fireman/spriteFrame',
            SpriteFrame, (err, f) => {
                if (err || !f || !f.texture) return;
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.firemanFrames = [];
                const rows = Math.max(1, Math.floor(f.texture.height / 20));
                const cols = Math.max(1, Math.floor(f.texture.width / 20));
                for (let r = 0; r < rows; r++) {
                    const row: SpriteFrame[] = [];
                    for (let c = 0; c < cols; c++) {
                        const sf = new SpriteFrame();
                        sf.texture = f.texture;
                        sf.rect = new Rect(c * 20, r * 20, 20, 20);
                        row.push(sf);
                    }
                    this.firemanFrames.push(row);
                }
                this.setFiremanAnim('offidle');
            });
        // 吸收模式边框（紫色呼吸描边，原版 config.lua ui.battle.absorb）
        const gn = this.makeUINode(this.content, 'absorbBorder', 1, 1, 0, 0);
        this.absorbBorderGfx = gn.addComponent(Graphics);
        gn.setSiblingIndex(bf.getSiblingIndex());
    }

    private setFiremanAnim(name: string): void {
        this.firemanAnim.name = name;
        this.firemanAnim.t = 0;
        this.firemanAnim.frame = 0;
        this.applyFiremanFrame();
    }

    /** 每个动作的真实帧数（sheet 一行 5 格，但 offidle 只有 1 帧有效，其余格子是透明的） */
    private firemanFrameCount(name: string): number {
        if (name === 'offidle') return 1;
        const rowIdx = name === 'on' ? 1 : name === 'onidle' ? 2 : name === 'off' ? 3 : 0;
        return Math.max(1, Math.min(5, (this.firemanFrames[rowIdx] || []).length || 1));
    }

    private applyFiremanFrame(): void {
        if (!this.firemanSprite) return;
        // 行：1=offidle 2=on 3=onidle 4=off（1-based 原版定义 → 数组 0-based）
        const rowIdx = this.firemanAnim.name === 'on' ? 1
            : this.firemanAnim.name === 'onidle' ? 2
                : this.firemanAnim.name === 'off' ? 3 : 0;
        const row = this.firemanFrames[rowIdx];
        if (!row || row.length === 0) return;
        const count = this.firemanFrameCount(this.firemanAnim.name);
        const f = row[Math.min(this.firemanAnim.frame, count - 1)];
        if (f) this.firemanSprite.spriteFrame = f;
    }

    private toggleAbsorbMode(): void {
        if (!this.canPrepDrag() || this.absorbToggleCd > 0) return;
        this.absorbMode = !this.absorbMode;
        this.absorbToggleCd = 0.5;
        this.setFiremanAnim(this.absorbMode ? 'on' : 'off');
        this.playClip('absorb');
        this.toast(this.absorbMode ? t('ui_absorb_mode_on') : t('ui_absorb_mode_off'),
            new Color(200, 170, 240, 255));
        if (!this.absorbMode && this.dragIndex >= 0) this.onAllyDragCancel(this.dragIndex);
    }

    // ================= 超员反馈（main.lua 15098-15128 slotOverBlink） =================
    // 原版没有硬性上限：超过 5+升级加成 → 顶栏数字变红 + slotbackground 红色闪烁
    // （2.2Hz，alpha 0.20~0.65）+ 首次超员自动开启吸收模式。不阻止开战。

    private overCapBlinkT = 0;
    private overCapActive = false;

    private updateOverCap(dt: number): void {
        const maxv = Math.max(1, gameManager.maxUnits);
        const count = rosterSystem.units.length;
        const over = count > maxv;
        const slotBg = this.layerMap['slotbackground'];
        if (over) {
            this.overCapBlinkT += dt;
            if (!this.overCapActive) {
                this.overCapActive = true;
                // 首次过载自动开启吸收模式（原版 15123-15127）
                if (!this.absorbMode && this.prepTimerCanRun()) {
                    this.absorbMode = true;
                    this.setFiremanAnim('on');
                    this.toast(t('ui_absorb_mode_on'), new Color(200, 170, 240, 255));
                }
            }
            const k = 0.20 + (0.65 - 0.20) * (0.5 + 0.5 * Math.sin(2 * Math.PI * 2.2 * this.overCapBlinkT));
            if (slotBg) slotBg.color = new Color(255, Math.round(255 * (1 - k)), Math.round(255 * (1 - k)), 255);
        } else if (this.overCapActive) {
            this.overCapActive = false;
            this.overCapBlinkT = 0;
            if (slotBg) slotBg.color = new Color(255, 255, 255, 255);
        }
    }

    // ================= 角色 hover 属性面板（tooltip.lua 729-832 / 2135-2228） =================
    // 鼠标移入友军单位本体 24px（HOVER_RADIUS）内显示：名称(职业)/HP/ATK/ASPD/DIST/
    // 吸收LV/品阶/战力。样式对齐原版 tooltip：黑底 0.95 + 白字，跟随鼠标。

    private buildUnitTooltip(): void {
        const root = this.makeUINode(this.content, 'unitTip', 200, 140, 0, 0);
        root.active = false;
        this.unitTipRoot = root;
        this.unitTipOpacity = root.addComponent(UIOpacity);
        this.unitTipOpacity.opacity = 255;
        const g = root.addComponent(Graphics);
        this.unitTipGfx = g;
        // 标题行：单位小图标（iconsSmall = <sym>_tooltip.png 10x10）+ 职业名（tooltip.lua 1151-1166）
        const tIcon = this.makeUISprite(root, 'unitTipTitleIcon', 10, 10, 0, 0);
        tIcon.node.active = false;
        this.unitTipTitleIcon = tIcon;
        this.unitTipTitle = this.makeLabelBox(root, 'unitTipTitle', 0, 0, 160, 11, 10);
        // 属性行 ×4：图标（icons/tooltip/hp|atk|aspd|dist.png 10x10）+ 数值（tooltip.lua 1699-1729）
        const iconKeys = ['hp', 'atk', 'aspd', 'dist'];
        for (let i = 0; i < 4; i++) {
            const icon = this.makeUISprite(root, 'unitTipIcon' + i, 10, 10, 0, 0);
            icon.node.active = false;
            this.unitTipStatIcons.push(icon);
            this.unitTipStatVals.push(this.makeLabelBox(root, 'unitTipVal' + i, 0, 0, 150, 11, 10));
        }
    }

    /** 品阶标题色（tooltip.lua 1144-1150）：advanced 绿 / rare 蓝 / legendary 金 */
    private static UNIT_TIP_TITLE_COLOR: Record<string, Color> = {
        advanced: new Color(153, 255, 153, 255),
        rare: new Color(153, 191, 255, 255),
        legendary: new Color(252, 204, 56, 255),
    };
    /** 基线品阶乘区（tooltip.lua GRADE_MULT 384-390，绿色高亮对比用） */
    private static UNIT_TIP_GRADE_MULT: Record<string, { hp: number; atk: number; aspd: number }> = {
        normal: { hp: 1.0, atk: 1.0, aspd: 1.0 },
        advanced: { hp: 1.5, atk: 1.5, aspd: 1.08 },
        rare: { hp: 2.0, atk: 2.0, aspd: 1.15 },
        legendary: { hp: 3.0, atk: 3.0, aspd: 1.30 },
        prism: { hp: 4.0, atk: 4.0, aspd: 1.30 },
    };

    /** tooltip 图标帧（带缓存 + 加载中去重；悬停期间每帧重建，不能直接走异步 loadOrigFrame） */
    private tipIconPending: Record<string, boolean> = {};
    private tipIconFrame(path: string): SpriteFrame | null {
        const key = 'tip:' + path;
        const cached = this.origFrameCache[key];
        if (cached) return cached;
        if (this.tipIconPending[key]) return null;
        this.tipIconPending[key] = true;
        resources.load(path + '/spriteFrame', SpriteFrame, (err: any, f: any) => {
            this.tipIconPending[key] = false;
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.origFrameCache[key] = this.cleanFrame(f);
        });
        return null;
    }

    /** 属性行数据（tooltip.lua 1669-1734 默认体）：value + 是否高于同品阶基线（绿色） */
    private unitTipRows(ru: any): { val: string; up: boolean }[] {
        const base = getAllyPreset(String(ru.symbol));
        const m = Main.UNIT_TIP_GRADE_MULT[String(ru.grade || 'normal')] || Main.UNIT_TIP_GRADE_MULT.normal;
        const baseHP = base ? Math.floor((base.HP * m.hp) + 0.5) : 0;
        const baseATK = base ? Math.floor((base.DMG * m.atk) + 0.5) : 0;
        const baseAspd = base ? Math.floor(((1 / base.atkPeriod) * m.aspd * GAME_CONFIG.ui.aspd.displayScale) + 0.5) : 0;
        const baseDist = base ? Math.floor(base.distance) : 0;
        const dispScale = GAME_CONFIG.ui.aspd.displayScale || 10;
        const aspdNow = Math.floor((ru.aspd || 0) * dispScale + 0.5);
        return [
            { val: String(Math.floor((ru.hp || 0) + 0.5)), up: Math.floor((ru.hp || 0) + 0.5) > baseHP },
            { val: String(Math.floor((ru.atk || 0) + 0.5)), up: Math.floor((ru.atk || 0) + 0.5) > baseATK },
            { val: String(aspdNow), up: aspdNow > baseAspd },
            { val: String(Math.floor(ru.distance || 0)), up: Math.floor(ru.distance || 0) > baseDist },
        ];
    }

    /** 7x7 像素五角星位图（tooltip.lua 4573-4581） */
    private static TIP_STAR: number[][] = [        [0, 0, 0, 1, 0, 0, 0],
        [0, 0, 1, 1, 1, 0, 0],
        [1, 1, 1, 1, 1, 1, 1],
        [0, 1, 1, 1, 1, 1, 0],
        [0, 0, 1, 1, 1, 0, 0],
        [0, 1, 1, 0, 1, 1, 0],
        [0, 1, 0, 0, 0, 1, 0],
    ];

    private updateUnitTooltip(dt: number): void {
        if (!this.unitTipRoot || !this.unitTipTitle || !this.unitTipTitleIcon
            || !this.unitTipGfx || this.unitTipStatVals.length < 4) return;
        let ru: any = null;
        if (this.prepTimerCanRun() && this.shopMouse.x > -9000 && this.battlefieldNode) {
            const ox = this.bfOrigin.x, oy = this.bfOrigin.y;
            const p = new Vec3(this.shopMouse.x - ox, this.shopMouse.y - oy, 0);
            // 多单位重叠时按「脚底离鼠标最近」挑选提示对象（与拖拽同一套挑选逻辑）
            const pick = this.pickAllyAt(p, 30);
            if (pick >= 0) ru = rosterSystem.units[pick];
        }
        if (!ru) {
            if (this.unitTipRoot.active) this.unitTipRoot.active = false;
            this.unitTipT = 0;
            this.unitTipKey = '';
            return;
        }
        const key = String(ru.id ?? (String(ru.symbol) + '#' + String(ru.rank)));
        if (!this.unitTipRoot.active || this.unitTipKey !== key) {
            this.unitTipKey = key;
            this.unitTipRoot.active = true;
            this.unitTipT = 0;
        }
        this.unitTipT += dt;

        // ---- 内容（悬停期间每帧重建：吸收 / 晋升 / 转职后立即显示最新属性） ----
        const titleIconSym: Record<string, string> = {
            W: 'warrior', A: 'archer', S: 'spear', M: 'mage', H: 'horse', D: 'duelist',
        };
        const cls = classDisplayName(String(ru.subclassName || ru.subclass || ''),
            ru.subclassKey ? String(ru.subclassKey) : undefined);
        this.unitTipTitle.string = cls;
        this.unitTipTitle.color = (Main.UNIT_TIP_TITLE_COLOR[String(ru.grade || 'normal')]
            || new Color(255, 255, 255, 255)).clone();
        const iconFile = titleIconSym[String(ru.symbol)] || 'warrior';
        this.unitTipTitleIcon.node.active = true;
        this.unitTipTitleIcon.spriteFrame = this.tipIconFrame('textures/orig/icons/' + iconFile + '_tooltip');
        const rows = this.unitTipRows(ru);
        const statIconKeys = ['hp', 'atk', 'aspd', 'dist'];
        for (let i = 0; i < 4; i++) {
            const lb = this.unitTipStatVals[i];
            lb.string = rows[i].val;
            lb.color = rows[i].up ? new Color(153, 255, 153, 255) : new Color(255, 255, 255, 255);
            const icon = this.unitTipStatIcons[i];
            icon.node.active = true;
            icon.spriteFrame = this.tipIconFrame('textures/orig/icons/tooltip/' + statIconKeys[i]);
        }

        // ---- 尺寸（tooltip.lua 1749-1819）：按实测行宽取 max，min 内容宽 40 ----
        const forceMeasure = (lb: Label): number => {
            lb.updateRenderData(true);
            return lb.node.getComponent(UITransform)!.width;
        };
        const PAD = 6;                  // scaledPad = floor(8*0.75+0.5)-1
        const LH = 11;                  // 行高（fontSize 10 + 1）
        const TITLE_ADV = 12;           // 图标 10 + gap 2（iconAdvance）
        const STAT_ADV = 14;            // 图标 10 + gap 4（statLabelAdvanceForLine）
        const titleW = forceMeasure(this.unitTipTitle) + TITLE_ADV;
        let contentW = 40;              // minW
        for (let i = 0; i < 4; i++) {
            const w = STAT_ADV + forceMeasure(this.unitTipStatVals[i]);
            if (w > contentW) contentW = w;
        }
        if (titleW > contentW) contentW = titleW;
        const BW = Math.ceil(contentW) + PAD * 2;
        // 高度：pad + 标题行(11+4) + 分隔线(1+1+2+1) + 4×(11+5) + 星星(3+7) + pad + 1
        const STAR_PX = 7, STAR_GAP_Y = 3, STAR_GAP = 2;
        const BH = PAD + (LH + 4) + 5 + 4 * (LH + 5) + (STAR_GAP_Y + STAR_PX) + PAD + 1;
        const halfW = BW / 2, halfH = BH / 2;

        // ---- 面板跟随鼠标、固定在鼠标右下方，出屏时收进屏幕内 ----
        const MARGIN = 10;
        let nx = this.shopMouse.x + MARGIN + halfW;
        let ny = this.shopMouse.y - MARGIN - halfH;
        nx = Math.max(-LUA_W / 2 + halfW, Math.min(LUA_W / 2 - halfW, nx));
        ny = Math.max(-LUA_H / 2 + halfH, Math.min(LUA_H / 2 - halfH, ny));
        this.unitTipRoot.setPosition(nx, ny, 0);
        if (this.unitTipOpacity) {
            this.unitTipOpacity.opacity = Math.round(255 * Math.min(1, this.unitTipT / 0.14));
        }

        // ---- 绘制：3px 像素圆角黑盒 0.80（drawPixelRoundedBox）+ 标题/行/分隔线/星星 ----
        const g = this.unitTipGfx;
        g.clear();
        const fill = new Color(0, 0, 0, 204);        // boxFill alpha 0.80
        g.fillColor = fill;
        g.rect(-halfW + 2, -halfH, BW - 4, BH);      // 圆角半径 3 的阶梯近似
        g.rect(-halfW, -halfH + 2, BW, BH - 4);
        g.rect(-halfW + 1, -halfH + 1, BW - 2, BH - 2);
        g.fill();

        const left = -halfW + PAD;
        let top = halfH - PAD;                        // y 向下累加（cocos 内用 y 减）
        // 标题行
        const titleCy = top - LH / 2;
        this.unitTipTitleIcon.node.setPosition(left + 5, titleCy, 0);
        const tl = this.unitTipTitle;
        tl.node.setPosition(left + TITLE_ADV + tl.node.getComponent(UITransform)!.width / 2, titleCy, 0);
        top -= LH + 4;                                // titleSpacing
        // 分隔线（thinSep：padBefore 1 + 1px + padAfter 2 + tail 1）
        const sepY = top - 1;
        g.strokeColor = new Color(51, 51, 51, 255);   // boxBorder #333333
        g.lineWidth = 1;
        g.moveTo(-halfW + PAD, sepY);
        g.lineTo(halfW - PAD, sepY);
        g.stroke();
        top -= 5;
        // 属性行
        for (let i = 0; i < 4; i++) {
            const rowCy = top - LH / 2;
            this.unitTipStatIcons[i].node.setPosition(left + 5, rowCy, 0);
            const vl = this.unitTipStatVals[i];
            vl.node.setPosition(left + STAT_ADV + vl.node.getComponent(UITransform)!.width / 2, rowCy, 0);
            top -= LH + 5;                            // lineSpacing
        }
        // 星星：3 槽、填充数 = rank（tooltip.lua 4555-4610），居中
        const maxStars = 3;
        const rNow = Math.max(1, Math.min(maxStars, Math.floor(Number(ru.rank) || 1)));
        const totalStarsW = maxStars * STAR_PX + (maxStars - 1) * STAR_GAP;
        const sx0 = -totalStarsW / 2;
        const sy0 = top - STAR_GAP_Y - STAR_PX;
        for (let s = 0; s < maxStars; s++) {
            const filled = s < rNow;
            g.fillColor = new Color(255, 255, 255, filled ? 255 : Math.round(255 * 0.22));
            const bx = sx0 + s * (STAR_PX + STAR_GAP);
            for (let yy = 0; yy < 7; yy++) {
                for (let xx = 0; xx < 7; xx++) {
                    if (Main.TIP_STAR[yy][xx] === 1) {
                        g.rect(bx + xx - halfW, sy0 + (6 - yy) - halfH, 1, 1);
                    }
                }
            }
        }
        g.fill();
    }

    /** 吸收确认界面：messagewindow + 是/否（运行时浮层，与火焰人按钮同一套运行时 UI） */
    private buildAbsorbConfirm(): void {
        const root = this.makeUINode(this.content, 'absorbConfirm', LUA_W, LUA_H, 0, 0);
        root.active = false;
        this.absorbConfirmRoot = root;
        this.absorbPanelOpacity = root.addComponent(UIOpacity);
        this.absorbPanelOpacity.opacity = 255;
        // 全屏拦截层（挡住底下的拖拽 / 点击）
        const dim = this.makeUISprite(root, 'absorbDim', LUA_W, LUA_H, 0, 0);
        dim.spriteFrame = this.whiteFrame;
        dim.color = new Color(0, 0, 0, 150);
        dim.node.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });
        // 原版吸收/印记面板底图（Imprintbackground 640x360），不是自绘色块
        const bg = this.makeUISprite(root, 'absorbBg', LUA_W, LUA_H, 0, 0);
        this.loadOrigFrame(bg, 'textures/orig/background/mainbackground/Imprintbackground');

        // 原版面板没有居中标题：顶部留给战场侧「获得印记」预览卡
        // 左上角：吸收者头像（1.5x）+ 名称 + 吸收 LV（原版 name(24,26) / absorbLv(26,65)）
        const headIcon = this.makeUISprite(root, 'absorbHeadIcon', 48, 48, -277, 135);
        headIcon.spriteFrame = null;
        this.absorbHeadIcon = headIcon;
        this.absorbHeadName = this.makeLabelBox(root, 'absorbHeadName', -251, 147, 150, 16, 12);
        this.absorbHeadLv = this.makeLabelBox(root, 'absorbHeadLv', -299, 120, 210, 14, 11);

        // 5 行印记槽（原版 imprint.lua 3341-4054）：每行「图标 + 名称·罗马等级 + 简述 + 行内动作按钮」
        // 槽底/图标/文字放进行容器（悬停 1.15 缩放、弹入 impact、浮动 float 整体做变换）；
        // 行内动作按钮留在容器外（原版按钮独立缩放，只跟随 floatY 平移）。
        for (let i = 0; i < 5; i++) {
            const y = ABSORB_ROW_TOP - i * ABSORB_ROW_PITCH;
            const rowRoot = this.makeUINode(root, 'absorbRow' + i, 152, 46, ABSORB_ROW_X, y);
            const row = this.makeUISprite(rowRoot, 'absorbSlot' + i, 152, 46, 0, 0);
            this.loadOrigFrame(row, 'textures/orig/background/mainbackground/Imprintslot');
            row.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                if (!this.absorbPreviewInfo || !this.absorbPreviewInfo.needsChoice) return;
                this.absorbChoiceSlot = i + 1;
                this.absorbChoiceConvert = false;
                this.refreshAbsorbPanel();
            });
            // 图标 32x32（原版 icons/imprinticons 原生尺寸，图标宽决定文字起始 X）
            const icon = this.makeUISprite(rowRoot, 'absorbSlotIcon' + i, ABSORB_ICON_SIZE, ABSORB_ICON_SIZE,
                ABSORB_ICON_X - ABSORB_ROW_X, 0);
            icon.node.active = false;
            // 名称（黄色）与简述（灰）都在图标右侧，左对齐
            const name = this.makeLabelBox(rowRoot, 'absorbSlotLabel' + i,
                ABSORB_TEXT_X - ABSORB_ROW_X, 7, ABSORB_TEXT_W, 11, 11);
            const desc = this.makeLabelBox(rowRoot, 'absorbSlotDesc' + i,
                ABSORB_DESC_X - ABSORB_ROW_X, -8, ABSORB_DESC_W, 16, 8);
            desc.enableWrapText = true;
            // 行内动作按钮（imprintupgrade / imprintconfirm / imprintchange，40x46）
            const btn = this.makeUISprite(root, 'absorbAction' + i, 40, 46, ABSORB_BTN_X, y);
            btn.node.active = false;
            btn.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                this.absorbChoiceSlot = i + 1;
                this.absorbChoiceConvert = false;
                this.resolveAbsorbConfirm(true);
            });
            this.absorbRowRoots.push(rowRoot);
            this.absorbRowBaseY.push(y);
            this.absorbSlotNodes.push(row.node);
            this.absorbSlotLabels.push(name);
            this.absorbSlotDescs.push(desc);
            this.absorbSlotIcons.push(icon);
            this.absorbActionBtns.push(btn);
        }

        // 战场上方「获得印记」预览卡：Imprintgainbackground(170x80) 作底 + Imprintslot(152x46)
        const inBg = this.makeUISprite(root, 'absorbIncomingBg', 170, 80, 88, 127);
        this.loadOrigFrame(inBg, 'textures/orig/background/mainbackground/Imprintgainbackground');
        const inSlot = this.makeUISprite(root, 'absorbIncoming', 152, 46, 88, 117);
        this.loadOrigFrame(inSlot, 'textures/orig/background/mainbackground/Imprintslot');
        const inIcon = this.makeUISprite(root, 'absorbIncomingIcon', 32, 32, 33, 117);
        inIcon.node.active = false;
        const inName = this.makeLabelBox(root, 'absorbIncomingName', 50, 125, 103, 11, 11);
        const inDesc = this.makeLabelBox(root, 'absorbIncomingDesc', 50, 110, 103, 16, 8);
        inDesc.enableWrapText = true;
        this.absorbIncomingSlot = inSlot.node;
        this.absorbIncomingIcon = inIcon;
        this.absorbIncomingName = inName;
        this.absorbIncomingDesc = inDesc;

        // 说明文案（面板底部中央，不遮挡预览卡与按钮）
        const info = this.makeMenuLabel(root, 'absorbInfo', '', 88, -150, 9);
        info.node.getComponent(UITransform)!.setContentSize(300, 30);
        info.lineHeight = 11;
        info.color = new Color(240, 234, 214, 255);
        this.absorbConfirmPrompt = info;

        // 按钮（原版 drawBattlefieldPreview：预览卡下方竖排、与卡同宽 168x24）
        // 确认（插入/升级/保留当前槽）——之前缺这个按钮，普通吸收根本没法完成
        const yes = this.makeUISprite(root, 'absorbYes', 168, 24, 88, 82);
        this.loadOrigFrame(yes, 'textures/orig/background/button/cancelbutton');
        yes.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.resolveAbsorbConfirm(true);
        });
        this.absorbYesLabel = this.makeMenuLabel(root, 'absorbYesLabel', '', 88, 82, 9);

        const chg = this.makeUISprite(root, 'absorbConvert', 168, 24, 88, 54);
        this.loadOrigFrame(chg, 'textures/orig/background/button/cancelbutton');
        chg.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            // 原版「转换」是即时动作：把印记转换成吸收等级（不留二次确认，否则点了像没反应）
            this.absorbChoiceConvert = true;
            this.absorbChoiceSlot = 0;
            this.resolveAbsorbConfirm(true);
        });
        this.absorbConvertNode = chg.node;
        const chgLb = this.makeMenuLabel(root, 'absorbConvertLabel', '', 88, 54, 9);
        chgLb.color = new Color(210, 235, 210, 255);
        this.absorbConvertLabel = chgLb;

        const no = this.makeUISprite(root, 'absorbNo', 168, 24, 88, 26);
        this.loadOrigFrame(no, 'textures/orig/background/button/cancelbutton');
        no.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.resolveAbsorbConfirm(false);
        });

        // 悬停 tooltip（原版 tooltip.lua 4707-5333：悬停印记槽时在槽下方弹出完整描述）
        const tip = this.makeUINode(root, 'absorbTooltip', 172, 40, 0, 0);
        tip.active = false;
        this.absorbTipRoot = tip;
        this.absorbTipOpacity = tip.addComponent(UIOpacity);
        this.absorbTipGfx = this.makeUINode(tip, 'absorbTooltipBox', LUA_W, LUA_H, 0, 0).addComponent(Graphics);
        const tipTextN = this.makeUINode(tip, 'absorbTooltipText', 162, 10, 0, 0);
        tipTextN.getComponent(UITransform)!.setAnchorPoint(0, 1);
        const tipLb = tipTextN.addComponent(Label);
        tipLb.string = '';
        tipLb.fontSize = 9;
        tipLb.lineHeight = 14;                 // 原版 fh(≈9) + lineSpacing 5
        tipLb.color = new Color(230, 230, 230, 255);
        tipLb.horizontalAlign = Label.HorizontalAlign.LEFT;
        tipLb.verticalAlign = Label.VerticalAlign.TOP;
        tipLb.overflow = Label.Overflow.NONE;  // 按内容自动撑高，box 高度据此计算
        tipLb.enableWrapText = true;
        if (this.pixelFont) this.setUiFontLb(tipLb);
        this.absorbTipText = tipLb;

        root.setSiblingIndex(this.content.children.length - 1);
    }

    /** 左对齐文本盒（Label 默认居中锚点，用「左缘 + 宽度/2」定位即可左对齐） */
    private makeLabelBox(parent: Node, name: string, leftX: number, y: number,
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

    /** id → 印记图标（原版 icons/imprinticons/0X<EnglishName>.png） */
    private imprintIconFrame(id: string): SpriteFrame | null {
        const file = IMPRINT_ICON_FILE[id];
        return file ? this.origFrameCache['icon:' + file] || null : null;
    }

    private ensureImprintIcon(id: string): void {
        const file = IMPRINT_ICON_FILE[id];
        if (!file) return;
        const key = 'icon:' + file;
        if (this.origFrameCache[key]) return;
        resources.load('textures/orig/icons/imprinticons/' + file + '/spriteFrame', SpriteFrame,
            (err: any, f: any) => {
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.origFrameCache[key] = this.cleanFrame(f);
                if (this.absorbConfirmRoot && this.absorbConfirmRoot.active) this.refreshAbsorbPanel();
            });
    }

    /** 印记槽底图（Imprintslot / 按稀有度换色版本），按文件名缓存，缺帧时返回 null 保持原贴图 */
    private slotBgFrame(file: string): SpriteFrame | null {
        const key = 'slotbg:' + file;
        const cached = this.origFrameCache[key];
        if (cached) return cached;
        if (this.slotBgPending[key]) return null;
        this.slotBgPending[key] = true;
        resources.load('textures/orig/background/mainbackground/' + file + '/spriteFrame', SpriteFrame,
            (err: any, f: any) => {
                this.slotBgPending[key] = false;
                if (err || !f) return;
                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.origFrameCache[key] = this.cleanFrame(f);
                if (this.absorbConfirmRoot && this.absorbConfirmRoot.active) this.refreshAbsorbPanel();
            });
        return null;
    }

    /**
     * 印记槽动效（原版 imprint.lua 2174-2183 / 3361-3369）：
     *   悬停 → 1.15 缩放（每帧 lerp dt*12）；impact 弹入每帧 -dt*3，最终 scale += impact*0.1；
     *   floatOffsets 以 exp(-dt*10) 回零（新印记落位时从 -8 上浮）。
     * 行内动作按钮不跟缩放（原版按钮独立变换），只跟随 floatY。
     */
    private updateAbsorbRows(dt: number): void {
        const pv: any = this.absorbPreviewInfo;
        if (!pv) return;
        const pending = this.absorbPending;
        const mine: any[] = (pending && pending.absorber && Array.isArray(pending.absorber.imprints))
            ? pending.absorber.imprints : [];
        const maxSlots = Math.max(1, Math.min(5, Number(pv.maxSlots) || 1));
        const mx = this.shopMouse.x, my = this.shopMouse.y;
        let hover = -1;
        for (let i = 0; i < 5; i++) {
            const rowY = this.absorbRowBaseY[i];
            if (rowY === undefined) continue;
            const locked = i >= maxSlots;
            // 原版只对「未锁定且非空」的槽做悬停判定
            const hv = !locked && !!mine[i]
                && mx >= ABSORB_ROW_X - 76 && mx <= ABSORB_ROW_X + 76
                && my >= rowY - 23 && my <= rowY + 23;
            if (hv) hover = i;
            const target = hv ? 1.15 : 1.0;
            this.absorbRowScale[i] += (target - this.absorbRowScale[i]) * Math.min(1, dt * 12);
            if (this.absorbRowImpact[i] > 0) {
                this.absorbRowImpact[i] = Math.max(0, this.absorbRowImpact[i] - dt * 3);
            }
            if (this.absorbRowFloat[i] !== 0) {
                this.absorbRowFloat[i] *= Math.exp(-dt * 10);
                if (Math.abs(this.absorbRowFloat[i]) < 0.1) this.absorbRowFloat[i] = 0;
            }
            const sc = this.absorbRowScale[i] + this.absorbRowImpact[i] * 0.1;
            const fy = this.absorbRowFloat[i];      // Lua 系：负值 = 上浮
            const rowRoot = this.absorbRowRoots[i];
            if (rowRoot) {
                rowRoot.setScale(sc, sc, 1);
                rowRoot.setPosition(ABSORB_ROW_X, rowY - fy, 0);
            }
            const btn = this.absorbActionBtns[i];
            if (btn) btn.node.setPosition(ABSORB_BTN_X, rowY - fy, 0);
        }
        this.updateAbsorbTooltip(dt, hover);
    }

    /**
     * 悬停 tooltip（原版 tooltip.lua drawImprintSlotTooltip 4707-5333）：
     * 宽度 = 槽宽*1.15-2，位置在放大的槽下方（x+2 / y+高+4-8），0.14s easeOutCubic 淡入 + 6px 上浮，
     * 文字为印记当前等级的完整描述。
     */
    private updateAbsorbTooltip(dt: number, hover: number): void {
        const root = this.absorbTipRoot;
        const lb = this.absorbTipText;
        const gfx = this.absorbTipGfx;
        if (!root || !lb || !gfx) return;
        const pv: any = this.absorbPreviewInfo;
        const mine: any[] = (this.absorbPending && this.absorbPending.absorber
            && Array.isArray(this.absorbPending.absorber.imprints)) ? this.absorbPending.absorber.imprints : [];
        const imp = (hover >= 0 && pv) ? mine[hover] : null;
        if (!imp) {
            if (root.active) root.active = false;
            this.absorbTipKey = '';
            this.absorbTipT = 0;
            return;
        }
        const id = String(imp.id || '');
        const lv = Math.max(1, Number(imp.level) || 1);
        const key = hover + '|' + id + '|' + lv;
        if (this.absorbTipKey !== key) {
            this.absorbTipKey = key;
            this.absorbTipT = 0;
            const def = getMark(id);
            lb.string = imprintDesc(id, lv, def ? def.desc : '');
        }
        root.active = true;
        this.absorbTipT += dt;
        const p = Math.min(1, this.absorbTipT / 0.14);
        const aIn = 1 - Math.pow(1 - p, 3);
        const drift = Math.round(6 * (1 - aIn));     // 原版 appearDriftY
        if (this.absorbTipOpacity) this.absorbTipOpacity.opacity = Math.round(255 * aIn);

        // 槽放大后的包围盒（tooltipScale 恒为 1.15，原版 3372-3386）
        const rowY = this.absorbRowBaseY[hover] || 0;
        const fy = this.absorbRowFloat[hover];
        const w = Math.floor(152 * 1.15) - 2;        // 172
        let left = ABSORB_ROW_X - 76 * 1.15 + 2;
        let top = rowY - 22.45 - fy + drift;         // 槽底下方（Cocos y 向上）
        const boxH = Math.max(20, Math.ceil(lb.node.getComponent(UITransform)!.height) + 13);
        if (top - boxH < -LUA_H / 2) {
            top = rowY + 26.45 - fy + boxH + 12 + drift;   // 下方放不下 → 翻到槽上方
        }
        left = Math.max(-LUA_W / 2, Math.min(left, LUA_W / 2 - w));
        top = Math.max(-LUA_H / 2 + boxH, Math.min(top, LUA_H / 2));

        // 原版 drawPixelRoundedBox：填充 #000 0.95，6px 圆角用 2px 阶梯近似
        gfx.clear();
        gfx.fillColor = new Color(0, 0, 0, 242);
        const bottom = top - boxH;
        gfx.rect(left + 2, top - 2, w - 4, 2);
        gfx.rect(left + 1, top - 4, w - 2, 2);
        gfx.rect(left, bottom + 4, w, boxH - 8);
        gfx.rect(left + 1, bottom + 2, w - 2, 2);
        gfx.rect(left + 2, bottom, w - 4, 2);
        gfx.fill();

        lb.node.getComponent(UITransform)!.setContentSize(w - 10, lb.node.getComponent(UITransform)!.height);
        lb.node.setPosition(left + 5, top - 5, 0);
    }

    /** 拖到目标身上后先弹「吸收预览」界面：显示 LV 增量、印记处理方式，印记槽满时选槽/转换 */
    private askAbsorb(absorberIdx: number, victimIdx: number): void {
        const absorber = rosterSystem.units[absorberIdx];
        const victim = rosterSystem.units[victimIdx];
        if (!absorber || !victim || absorberIdx === victimIdx) return;
        this.absorbPending = { absorber, victim, absorberIdx, victimIdx };
        const pv = rosterSystem.previewAbsorb(absorber, victim);
        this.absorbPreviewInfo = pv;
        this.absorbChoiceSlot = pv.needsChoice ? (Number(pv.slot) || 1) : pv.slot;
        this.absorbChoiceConvert = false;
        if (this.absorbConfirmRoot) this.absorbConfirmRoot.active = true;
        if (this.absorbPanelOpacity) this.absorbPanelOpacity.opacity = 0;
        // 面板重开：清掉上一轮的悬停/浮动状态；新印记落位槽做一次弹入
        // （原版 notifyAbsorb → impactScales=1.0 + floatOffsets=-8，blink 1.0s）
        for (let i = 0; i < 5; i++) {
            this.absorbRowScale[i] = 1;
            this.absorbRowImpact[i] = 0;
            this.absorbRowFloat[i] = 0;
        }
        this.absorbTipKey = '';
        this.absorbTipT = 0;
        if (this.absorbTipRoot) this.absorbTipRoot.active = false;
        const landed = (pv.action === 'insert' || pv.action === 'upgrade') ? (Number(pv.slot) || 0) : 0;
        if (landed >= 1 && landed <= 5) {
            this.absorbRowImpact[landed - 1] = 1.0;
            this.absorbRowFloat[landed - 1] = -8;
        }
        this.refreshAbsorbPanel();
    }

    /** 刷新吸收预览面板：每行图标/名称·等级/简述/行内动作按钮 + 右上「获得印记」预览卡 */
    private refreshAbsorbPanel(): void {
        const pv: any = this.absorbPreviewInfo;
        if (!pv) return;
        const pending = this.absorbPending;
        const mine: any[] = (pending && pending.absorber && Array.isArray(pending.absorber.imprints))
            ? pending.absorber.imprints : [];
        const inc = pv.incoming;
        const incId = inc ? String(inc.id || '') : '';
        const incName = inc ? imprintDisplayName(incId, String(inc.name || incId)) : '';
        const incLv = inc ? (Number(inc.level) || 1) : 1;
        const incMax = inc ? (Number(inc.maxLevel) || 5) : 5;
        if (incId) this.ensureImprintIcon(incId);
        // 动作种类（与原版 imprint.lua 3411-3427 一致）
        const actKind = pv.needsChoice ? 'replace'
            : (pv.action === 'upgrade' ? 'upgrade' : (pv.action === 'insert' ? 'insert' : pv.action));

        const maxSlots = Math.max(1, Math.min(5, Number(pv.maxSlots) || 1));

        // 左上角吸收者信息（头像 / 名称 / 吸收 LV + 本次增量）
        const absorber: any = pending ? pending.absorber : null;
        if (this.absorbHeadIcon) {
            const sym = absorber ? String(absorber.symbol || '') : '';
            this.absorbHeadIcon.spriteFrame = sym ? (this.frames[sym] || null) : null;
            this.absorbHeadIcon.node.active = !!sym;
        }
        if (this.absorbHeadName) {
            const role = absorber ? String(absorber.role || absorber.classKey || '') : '';
            const rk = absorber ? Math.max(1, Math.floor(Number(absorber.rank) || 1)) : 1;
            this.absorbHeadName.string = role
                ? classDisplayName(role) + ' ' + (ROMAN_LEVEL[rk] || String(rk)) : '';
            this.absorbHeadName.color = new Color(255, 232, 150, 255);
        }
        if (this.absorbHeadLv) {
            const lv = absorber ? Math.max(1, Math.floor(Number(absorber.absorbLv) || 1)) : 1;
            const gain = Math.max(0, Math.floor(Number(pv.lvGain) || 0));
            this.absorbHeadLv.string = 'LV. ' + lv + (gain > 0 ? '   +' + gain : '');
            this.absorbHeadLv.color = new Color(226, 226, 226, 255);
        }

        for (let i = 0; i < this.absorbSlotNodes.length; i++) {
            const locked = i >= maxSlots;
            const imp = mine[i];
            const impId = imp ? String(imp.id || '') : '';
            if (impId) this.ensureImprintIcon(impId);
            const sel = !this.absorbChoiceConvert && pv.needsChoice && this.absorbChoiceSlot === i + 1;

            // 槽位底图：锁定行压暗（原版 0.5 灰）；未锁定按印记稀有度换色
            // （原版 3544-3591：advanced/rare/legendary 各一套调色板重映射），选中行金黄
            const rowSp = this.absorbSlotNodes[i].getComponent(Sprite);
            if (rowSp) {
                const rarity = (!locked && imp) ? String(imp.rarity || '').toLowerCase() : '';
                const fr = this.slotBgFrame(locked ? 'Imprintslot' : (IMPRINT_SLOT_TINT[rarity] || 'Imprintslot'));
                if (fr) rowSp.spriteFrame = fr;
                rowSp.color = locked ? new Color(128, 128, 128, 255)
                    : (sel ? new Color(255, 236, 176, 255) : new Color(255, 255, 255, 255));
            }

            // 图标：锁定行用 00locked（压灰），否则印记图标
            const icon = this.absorbSlotIcons[i];
            if (icon) {
                let frame: SpriteFrame | null = null;
                if (locked) {
                    if (!this.origFrameCache['icon:00locked']) {
                        resources.load('textures/orig/icons/imprinticons/00locked/spriteFrame', SpriteFrame,
                            (err: any, f: any) => {
                                if (err || !f) return;
                                if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                                this.origFrameCache['icon:00locked'] = this.cleanFrame(f);
                                if (this.absorbConfirmRoot && this.absorbConfirmRoot.active) this.refreshAbsorbPanel();
                            });
                    } else {
                        frame = this.origFrameCache['icon:00locked'];
                    }
                } else if (impId) {
                    frame = this.imprintIconFrame(impId);
                }
                icon.spriteFrame = frame;
                icon.node.active = !!frame;
                icon.color = locked ? new Color(128, 128, 128, 255) : new Color(255, 255, 255, 255);
            }

            // 名称：锁定 / 空槽 / 名称 + 罗马等级
            const lb = this.absorbSlotLabels[i];
            const desc = this.absorbSlotDescs[i];
            if (locked) {
                lb.string = t('ui_imprint_locked');
                lb.color = new Color(178, 178, 178, 255);
                if (desc) desc.string = '';
            } else if (imp) {
                const lv = Math.max(1, Number(imp.level) || 1);
                lb.string = imprintDisplayName(impId, String(imp.name || impId)) + ' ' + (ROMAN_LEVEL[lv] || String(lv));
                lb.color = sel ? new Color(255, 226, 130, 255) : new Color(255, 230, 128, 255);
                if (desc) {
                    // 槽内只放简述（原版 4011 imprintShortDesc），完整逐级描述在悬停 tooltip 里
                    const def = getMark(impId);
                    desc.string = imprintShortDesc(impId, def ? def.desc : '');
                    desc.color = new Color(224, 224, 224, 255);
                }
            } else {
                lb.string = t('ui_imprint_empty');
                lb.color = new Color(226, 226, 226, 255);
                if (desc) desc.string = '';
            }

            // 行内动作按钮
            const btn = this.absorbActionBtns[i];
            if (btn) {
                let file = '';
                if (!locked) {
                    if (actKind === 'upgrade' && pv.slot === i + 1) file = 'imprintupgrade';
                    else if (actKind === 'insert' && !imp) file = 'imprintconfirm';
                    else if (actKind === 'replace' && imp) file = 'imprintchange';
                }
                btn.node.active = !!file;
                if (file) this.loadOrigFrame(btn, 'textures/orig/background/button/' + file);
            }
        }

        // 右上「获得印记」预览卡
        const hasInc = !!incId;
        if (this.absorbIncomingSlot) {
            this.absorbIncomingSlot.active = hasInc;
            const sp = this.absorbIncomingSlot.getComponent(Sprite);
            if (sp) {
                const rarity = hasInc ? String((inc && inc.rarity) || '').toLowerCase() : '';
                const fr = this.slotBgFrame(IMPRINT_SLOT_TINT[rarity] || 'Imprintslot');
                if (fr) sp.spriteFrame = fr;
            }
        }
        if (this.absorbIncomingIcon) {
            this.absorbIncomingIcon.node.active = hasInc;
            if (hasInc) this.absorbIncomingIcon.spriteFrame = this.imprintIconFrame(incId);
        }
        if (this.absorbIncomingName) {
            this.absorbIncomingName.node.active = hasInc;
            this.absorbIncomingName.string = hasInc
                ? incName + ' ' + (ROMAN_LEVEL[incLv] || String(incLv)) : '';
            this.absorbIncomingName.color = new Color(150, 255, 150, 255);
        }
        if (this.absorbIncomingDesc) {
            this.absorbIncomingDesc.node.active = hasInc;
            const def = hasInc ? getMark(incId) : null;
            this.absorbIncomingDesc.string = hasInc
                ? imprintDesc(incId, incLv, def ? def.desc : '') : '';
            this.absorbIncomingDesc.color = new Color(230, 230, 230, 255);
        }

        // 说明文案：吸收 LV 增量 + 印记处理方式（原版 3041-3063）
        let act = '';
        if (pv.action === 'insert') act = tf('ui_absorb_act_insert', pv.slot);
        else if (pv.action === 'upgrade') act = t('ui_absorb_act_upgrade');
        else if (pv.action === 'max') act = t('ui_absorb_act_max');
        else if (pv.action === 'replace') act = t('ui_absorb_act_replace');
        const impLine = hasInc
            ? tf('ui_absorb_imprint_line', incName + ' ' + act)
            : t('ui_absorb_no_imprint');
        let text = tf('ui_absorb_lv_line', pv.lvGain) + '\n' + impLine;
        if (this.absorbChoiceConvert && pv.convertBonus > 0) {
            text += '\n' + tf('ui_absorb_convert_on', pv.convertBonus);
        }
        if (this.absorbConfirmPrompt) this.absorbConfirmPrompt.string = text;

        // 转换按钮：印记存在且（槽位满 or 同印记已满级）时可用
        const canConvert = hasInc && (pv.needsChoice || pv.action === 'max');
        if (this.absorbConvertNode) this.absorbConvertNode.active = canConvert;
        if (this.absorbConvertLabel) {
            this.absorbConvertLabel.node.active = canConvert;
            if (canConvert) {
                this.absorbConvertLabel.string = tf('ui_absorb_convert_btn', pv.convertBonus);
                this.absorbConvertLabel.color = this.absorbChoiceConvert
                    ? new Color(255, 220, 120, 255) : new Color(200, 190, 235, 255);
            }
        }
        // 确认按钮文案随动作变化（插入 / 升级 / 替换当前槽）
        if (this.absorbYesLabel) {
            const act = String(pv.action || 'none');
            this.absorbYesLabel.string = act === 'replace'
                ? t('ui_absorb_act_replace') : t('ui_absorb_confirm');
            this.absorbYesLabel.color = new Color(255, 235, 160, 255);
        }
    }

    private resolveAbsorbConfirm(yes: boolean): void {
        const pending = this.absorbPending;
        const pv: any = this.absorbPreviewInfo;
        // 需要选槽替换时，未选槽也没转成转换奖励 → 不关闭面板，等玩家点某一行的替换按钮
        if (yes && pv && pv.needsChoice && !this.absorbChoiceConvert && !(this.absorbChoiceSlot >= 1)) return;
        this.absorbPending = null;
        this.absorbPreviewInfo = null;
        if (this.absorbConfirmRoot) this.absorbConfirmRoot.active = false;
        if (!yes || !pending) return;
        const plan: { replaceSlot?: number; convert?: boolean; convertBonus?: number } = {};
        if (pv) {
            if (this.absorbChoiceConvert) {
                plan.convert = true;
                plan.convertBonus = pv.convertBonus;
            } else if (pv.needsChoice && this.absorbChoiceSlot >= 1) {
                plan.replaceSlot = this.absorbChoiceSlot;
            }
        }
        this.performAbsorb(pending.absorberIdx, pending.victimIdx, plan);
    }

    /** 执行吸收：飘字 + 音效 + 轻震；达到阈值弹职业选择 */
    private performAbsorb(absorberIdx: number, victimIdx: number,
        plan?: { replaceSlot?: number; convert?: boolean; convertBonus?: number }): void {
        const absorber = rosterSystem.units[absorberIdx];
        const victim = rosterSystem.units[victimIdx];
        if (!absorber || !victim || absorberIdx === victimIdx) return;
        const r = rosterSystem.absorb(absorber, victim, plan);
        if (!r.ok) return;
        this.toast(tf('ui_absorb_lv', r.lvGain || 1), new Color(255, 220, 120, 255));
        const tgt = this.allySlots[absorberIdx];
        if (tgt) {
            const tp = tgt.node.getPosition();
            fxSystem.float(tf('ui_absorb_lv', r.lvGain || 1),
                (this.bfOrigin ? this.bfOrigin.x : 0) + tp.x,
                (this.bfOrigin ? this.bfOrigin.y : 0) + tp.y + 26,
                FX_COLORS.gold, 1.1);
        }
        this.playClip('absorb');
        fxSystem.shake(2, 0.12);
        this.refreshHudExtras();
        if (rosterSystem.hasPendingClassSelect()) {
            intermissionSystem.openClassSelect(() => gameManager.rng.next());
        }
    }

    private updateAbsorbMode(dt: number): void {
        if (this.absorbToggleCd > 0) this.absorbToggleCd = Math.max(0, this.absorbToggleCd - dt);
        // 吸收面板淡入（原版从左侧滑入；这里用 0.18s 淡入近似，避免「突然切页」的临时感）
        if (this.absorbConfirmRoot && this.absorbConfirmRoot.active && this.absorbPanelOpacity) {
            const op = this.absorbPanelOpacity;
            if (op.opacity < 255) op.opacity = Math.min(255, Math.round(op.opacity + dt * (255 / 0.18)));
        }
        // 印记槽动效：悬停缩放 / 弹入 / 浮动 / tooltip
        if (this.absorbConfirmRoot && this.absorbConfirmRoot.active) this.updateAbsorbRows(dt);
        // 教程要求「拖到目标身上吸收」：这两个步骤自动打开吸收模式，否则玩家的拖拽只会移动站位
        if (tutorialSystem.isRunning()) {
            const st = tutorialSystem.getStep();
            if ((st === TUTORIAL_STEP.ABSORB_DRAG || st === TUTORIAL_STEP.FREE_ABSORB) && !this.absorbMode) {
                this.absorbMode = true;
                this.setFiremanAnim('onidle');
            }
        }
        // 火焰人只在准备阶段可见（战斗中/面板打开时隐藏）
        if (this.firemanSprite) {
            const show = this.canPrepDrag();
            if (this.firemanSprite.node.active !== show) this.firemanSprite.node.active = show;
            if (show && this.firemanFrames.length > 0) {
                // 原版动画速度：on/off 0.10s（一次性），onidle 0.12s 循环，offidle 单帧
                const a = this.firemanAnim;
                const spd = a.name === 'onidle' ? 0.12 : 0.10;
                a.t += dt;
                if (a.t >= spd) {
                    a.t = 0;
                    const loop = a.name === 'onidle';
                    a.frame++;
                    // 关键：offidle 只有 1 帧（sheet 同排其余格子是透明的），
                    // 若按整排 5 格循环会「亮一下灭一下」→ 只按真实帧数推进。
                    const count = this.firemanFrameCount(a.name);
                    if (a.frame >= count) {
                        if (loop) a.frame = 0;
                        else if (a.name === 'on') { this.setFiremanAnim('onidle'); return; }
                        else if (a.name === 'off') { this.setFiremanAnim('offidle'); return; }
                        else a.frame = 0;
                    }
                    this.applyFiremanFrame();
                }
            }
        }
        // 吸收模式：战场紫色呼吸描边
        const g = this.absorbBorderGfx;
        if (!g) return;
        const on = this.absorbMode && this.canPrepDrag();
        if (!on) {
            g.clear();
            this.absorbGlowT = 0;
            return;
        }
        this.absorbGlowT += dt;
        const pulse = 0.55 + 0.35 * Math.sin(2 * Math.PI * 0.6 * this.absorbGlowT);
        const ox = this.bfOrigin ? this.bfOrigin.x : 0;
        const oy = this.bfOrigin ? this.bfOrigin.y : 0;
        const w = 380, h = 260;
        g.clear();
        g.lineWidth = 2;
        g.strokeColor = new Color(134, 75, 193, Math.round(255 * pulse));
        g.rect(ox - w / 2, oy - h / 2, w, h);
        g.stroke();
        g.lineWidth = 1;
        g.strokeColor = new Color(134, 75, 193, Math.round(120 * pulse));
        g.rect(ox - w / 2 - 3, oy - h / 2 - 3, w + 6, h + 6);
        g.stroke();
    }


    /** 把部队映射到友军槽位；帧资源异步加载完时由 refreshUnitFrames 补齐贴图。
     *  摆位用 WaveFactory.spawnPosition（与 sim 出生阵型同一函数）：准备阶段的显示位
     *  就是开战后的战斗位，消除「开局我方角色位移」。army.length 可能 > 槽位数，
     *  total 必须传真实长度，否则 x 分布与 sim 错位。 */
    private showArmy(army: any[]): void {
        this.ensureAllySlots(army.length);
        this.armyCount = Math.min(army.length, UNIT_SLOTS);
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
            s.sp.spriteFrame = (arr && arr[this.unitFrameIdx % 4]) || this.frames[sym] || null;
            // 站位稳定：已有 formationX 或本局已分配过位置的单位绝不重排，
            // 新单位占用第一个空闲默认格（原版获得新角色不会挤动老角色）。
            const uid = String(u.id ?? u.uid ?? (sym + '#' + i));
            let pos: { x: number; y: number } | null = null;
            if (typeof u.formationX === 'number' && isFinite(u.formationX)) {
                pos = { x: u.formationX, y: Number(u.formationY) || 0 };
            } else if (this.unitPosCache[uid]) {
                pos = this.unitPosCache[uid];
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
            this.unitPosCache[uid] = pos;
            const v = this.simToView(pos.x, pos.y);
            s.baseX = v.cx;
            s.baseY = v.cy;
            s.node.setPosition(v.cx, v.cy, 0);
        }
        if (this.armyLabel) this.armyLabel.string = tf('ui_army', this.armyCount, UNIT_SLOTS);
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

    /** ui/render.lua 16889-16920：血量≤30% 常显；否则仅在受击窗口（hpBarUntil）内显示 */
    private collectHpBar(u: any, px: number, py: number): void {
        const maxHp = Number(u.maxHp) || 0;
        if (maxHp <= 0) return;
        const hp = Math.max(0, Number(u.hp) || 0);
        const frac = Math.max(0, Math.min(1, hp / maxHp));
        const until = this.hpBarUntil[String(u.id)] || 0;
        if (frac > 0.3 && this.simTime >= until) return;
        this.hpBars.push({
            x: this.bfOrigin.x + px - HPBAR_W / 2,
            y: this.bfOrigin.y + py + HPBAR_HEAD_OFF,
            frac: frac,
        });
    }

    /** 死亡淡出：原版死亡播 death 动画后才消失；无 death 帧 → 在阵亡位置原位淡出。
     *  淡出完成后必须置 -1 哨兵保持隐藏：后续模拟帧该单位仍以 !alive 进入本函数，
     *  若清掉记录会重新从头淡出（α 回 255、active=true）→ 死单位「诈尸」反复闪现，
     *  且贴图停留在死前的攻击帧上，表现为「死亡后仍然会攻击」。 */
    private applyDeathFade(s: { node: Node; sp: Sprite; baseX: number; baseY: number },
        u: any, cx: number, cy: number, lerpK: number): void {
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
        if (!frames || frames.length === 0) { this.simActive = false; return; }
        const targetT = this.simTime * this.simSpeed;
        while (this.simFrameIdx < frames.length - 1 && frames[this.simFrameIdx + 1].t <= targetT) {
            this.simFrameIdx++;
        }
        const f = frames[this.simFrameIdx];
        if (!f) { this.simActive = false; return; }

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
        this.bossBarHp = 0;
        this.bossBarMax = 0;
        this.bossBarKind = '';
        for (let i = 0; i < units.length; i++) {
            const u = units[i];
            if (u.side !== 'enemy' || !u.alive || !this.isBossKind(String(u.kind || ''))) continue;
            this.bossBarHp += Number(u.hp) || 0;
            this.bossBarMax += Number(u.maxHp) || 0;
            if (!this.bossBarKind) this.bossBarKind = String(u.kind || '');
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
                    const idleF = idle[idleIdx] || this.frames[s.sym] || null;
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
                    const gobIdleF = eIdleArr[gobIdleIdx] || this.frames['_goblin'] || null;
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
        this.battleLabel.string = '';

        // 关键事件飘字（限流，避免每帧刷屏）
        if (this.simEventCooldown > 0) this.simEventCooldown -= dt;
        if (this.simEventCooldown <= 0) {
            const evs: any[] = f.events || [];
            for (let k = 0; k < evs.length; k++) {
                const e = evs[k];
                if (e.type === 'baseHit') {
                    this.toast('BASE HIT!', new Color(235, 110, 110, 255));
                    this.simEventCooldown = 0.6;
                    break;
                }
                if (e.type === 'hit' && e.text === 'CRIT') {
                    this.toast(tf('ui_critical', Math.round(e.value || 0)), new Color(255, 220, 120, 255));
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
                    x: this.bfOrigin.x + v.cx,
                    y: this.bfOrigin.y + v.cy + 22,
                };
            }
            let hits = 0;
            for (let k = 0; k < evs.length; k++) {
                const e = evs[k];
                const p = pos[String(e.targetId)];
                if (e.type === 'hit') {
                    const crit = e.text === 'CRIT';
                    if (this.hitSoundCd <= 0) {
                        this.playClip('hit');
                        this.hitSoundCd = 0.12;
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
                    fxSystem.float(t('ui_base_hit'), this.bfOrigin.x, this.bfOrigin.y - 78,
                        FX_COLORS.danger, 1.2);
                    fxSystem.shake(4, 0.25);
                }
            }
        }

        // 最后一帧多停留 DEATH_FADE_SEC：终结算击的死亡淡出也要播完
        //（原版死亡是 death 动画 + 0.10s grace 后才 alive=false）
        if (this.simFrameIdx >= frames.length - 1 && targetT >= (f.t || 0) + DEATH_FADE_SEC) {
            this.simActive = false;
        }
    }

    private refreshProgression(): void {
        const GRADE_KEY: Record<string, string> = {
            normal: 'ui_common', advanced: 'ui_uncommon', rare: 'ui_rare',
            legendary: 'ui_legendary', prism: 'ui_prism',
        };
        for (let i = 0; i < SYMBOLS.length; i++) {
            const s = SYMBOLS[i];
            const u = progressionManager.getUnit(s);
            const st = progressionManager.statsOf(s);
            const grade = u ? t(GRADE_KEY[u.grade] || '') || (GRADE_NAMES[u.grade] || u.grade) : '?';
            const rank = u ? u.rank : 1;
            this.unitRows[i].string = tf('ui_units_grade_rank', s, grade, rank,
                Math.round(st ? st.power : 0));
        }
    }

    private refreshProgressionIcons(): void {
        for (let i = 0; i < SYMBOLS.length; i++) {
            const f = this.frames[SYMBOLS[i]];
            if (f && this.unitRowIcons[i]) this.unitRowIcons[i].spriteFrame = f;
        }
    }

    /** 教程提示条：运行中且没有模态面板时显示；文本变化才赋值 */
    private refreshTutorialOverlay(): void {
        if (!this.tutorialPanel) return;
        const show = tutorialSystem.isRunning() && !this.activePanel && this.panelMode === 'none';
        if (this.tutorialPanel.active !== show) this.tutorialPanel.active = show;
        if (!show) return;
        const text = t(tutorialSystem.getText());
        if (text !== this.lastTutorialText) {
            this.lastTutorialText = text;
            this.tutorialText.string = text;
        }
        const hint = t(tutorialSystem.canContinueFromWin() ? 'ui_tap_continue_only' : 'ui_tap_skip');
        if (this.tutorialHint && this.tutorialHint.string !== hint) this.tutorialHint.string = hint;
    }

    private refreshQuests(): void {        // 供 appearanceCondition 评估：波次 / 精气 / 道具使用
        questManager.setState({
            wave: gameManager.wave,
            essence: gameManager.jungsu,
            itemsUsed: shopSystem.inventory.length > 0,
            nudgeEnabled: true,
        });
        const done = questManager.listCompleted().length;
        const avail = questManager.getAvailable().slice(0, 4);
        const lines: string[] = [tf('ui_quotes_done', done), t('ui_active')];
        for (const q of avail) lines.push(`#${q.number} ${t(q.name)}`);
        this.questLabel.string = lines.join('\n');
    }

    private refreshMarks(): void {
        const all = getAllMarks();
        this.marksLabel.string = tf('ui_marks_unlocked', markManager.count(), all.length) +
            '\n' + t('ui_press_unlock_random');
    }

    private toast(msg: string, color: Color): void {
        // 静态英文提示自动按当前语言翻译；已是本地化文本时 t() 原样返回
        this.toastLabel.string = t(msg);
        this.toastLabel.color = color;
    }

    private playClip(key: string): void {
        const clip = this.clips[key];
        if (clip && this.audio) this.audio.playOneShot(clip, 0.9);
    }
}
