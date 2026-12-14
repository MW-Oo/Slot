/**
 * 【职责】菜单 / 流程状态机（纯逻辑层）：维护当前屏幕、关卡、难度、教程开关，状态变更时广播事件。
 *          不 import 'cc'，可在纯 Node（CommonJS 产物）下直接 require 运行。
 * 【依赖数据表】Model/Config/GameConfig.ts 的 GAME_CONFIG.economy.victoryWaves（难度 → 通关波次）。
 * 【事件总线】Manager/EventBus.ts 的 eventBus（on 只有 2 个参数；emit 的类型是 GameEventType 联合，
 *            本模块新增的事件名均不在联合内，统一用 `as any` 规避）。
 * 【事件列表】
 *   - 'screenChanged'   open()/back() 切屏，payload = Screen 字符串
 *   - 'stageChanged'    selectStage()，payload = { stage, difficulty }
 *   - 'runStart'        startRun()，payload = { stage, difficulty, tutorialEnabled }
 *   - 'tutorialChanged' toggleTutorial()，payload = boolean
 * 【契约说明 / 与字面契约的差异】
 *   - startRun() 严格只发 'runStart' 并把 screen 置为 'spin'，不额外发 'screenChanged'；
 *     UI 层进入 spin 屏请监听 'runStart'（或自行调用 open('spin')）。open() 是唯一发 screenChanged 的入口。
 *   - back() 一律回到 'menu'（spin 屏也不例外）。
 *   - 所有数值入参都做 clamp：stage ∈ [1,2]，difficulty ∈ [1,3]。
 */

import { GAME_CONFIG } from '../../Model/Config/GameConfig';
import { eventBus } from '../../Manager/EventBus';

export type Screen =
    | 'menu'
    | 'stageSelect'
    | 'spin'
    | 'shop'
    | 'coreSelect'
    | 'result'
    | 'upgrade'
    | 'settings'
    | 'gameOver'
    | 'gameClear';

export class MenuSystem {
    /** 当前屏幕，初始 'menu' */
    screen: Screen = 'menu';
    /** 关卡，初始 1，范围 1..2 */
    stage: number = 1;
    /** 难度，初始 1，范围 1..3（1=Easy, 2=Normal, 3=Hard） */
    difficulty: number = 1;
    /** 教程开关，初始 true */
    tutorialEnabled: boolean = true;
    /** 显示模式（原版 ui.menuSettings.displayMode：windowed / borderless / fullscreen） */
    displayMode: 'windowed' | 'borderless' | 'fullscreen' = 'windowed';
    /** BGM 音量 0..1（原版 ui.menuSettings.bgmVolume） */
    bgmVolume: number = 1;
    /** 音效音量 0..1（原版 ui.menuSettings.sfxVolume） */
    sfxVolume: number = 1;
    /** 语言（原版 ui.menuSettings.language，仅存；本项目文案固定英文） */
    language: 'ko' | 'en' | 'ja' | 'zh' = 'en';
    /**
     * 已通关的「关卡:难度」列表（原版 stageSelect.clearedDifficulties）。
     * key = `${stage}:${difficulty}`，由 MetaProgress 持久化。
     */
    cleared: string[] = [];

    /** 是否已通关某关某难度 */
    isCleared(stage: number, difficulty: number): boolean {
        const key = clampInt(stage, 1, 3) + ':' + clampInt(difficulty, 1, 3);
        return this.cleared.indexOf(key) >= 0;
    }

    /** 记录通关（不落盘，由 MetaProgress.save 统一处理） */
    markCleared(stage: number, difficulty: number): void {
        const key = clampInt(stage, 1, 3) + ':' + clampInt(difficulty, 1, 3);
        if (this.cleared.indexOf(key) < 0) this.cleared.push(key);
    }

    /** 关卡解锁：1 永远解锁；2 需通关 stage1 difficulty2；3 原版始终锁定 */
    isStageUnlocked(stage: number): boolean {
        const s = clampInt(stage, 1, 3);
        if (s <= 1) return true;
        if (s === 2) return this.isCleared(1, 2);
        return false;
    }

    /** 难度解锁：1 永远；2 需本关难度1通关；3 需本关难度1+2 通关；stage2 只有难度1 */
    isDifficultyUnlocked(stage: number, difficulty: number): boolean {
        const s = clampInt(stage, 1, 3);
        const d = clampInt(difficulty, 1, 3);
        if (d <= 1) return true;
        if (s === 2) return false;
        if (d === 2) return this.isCleared(s, 1);
        return this.isCleared(s, 1) && this.isCleared(s, 2);
    }

    /** 切屏并广播 'screenChanged' */
    open(screen: Screen): void {
        this.screen = screen;
        eventBus.emit('screenChanged' as any, screen);
    }

    /** 回到 'menu'（所有屏幕一致，含 spin） */
    back(): void {
        this.open('menu');
    }

    /** 选择关卡与难度：被锁定的关卡 / 难度会被忽略（保持当前选择） */
    selectStage(stage: number, difficulty: number): void {
        const s = clampInt(stage, 1, 2);
        const d = clampInt(difficulty, 1, 3);
        if (!this.isStageUnlocked(s)) return;
        if (!this.isDifficultyUnlocked(s, d)) return;
        this.stage = s;
        this.difficulty = d;
        eventBus.emit('stageChanged' as any, { stage: this.stage, difficulty: this.difficulty });
    }

    /** 开局模式：campaign = 战役（打到目标波次通关）；endless = 无尽（波次无限，基地被破才结束） */
    mode: 'campaign' | 'endless' = 'campaign';
    /** 开局：置 screen='spin'，广播 'runStart'（不额外发 screenChanged，见文件头说明） */
    startRun(mode: 'campaign' | 'endless' = 'campaign'): void {
        this.mode = mode === 'endless' ? 'endless' : 'campaign';
        this.screen = 'spin';
        eventBus.emit('runStart' as any, {
            stage: this.stage,
            difficulty: this.difficulty,
            mode: this.mode,
            tutorialEnabled: this.tutorialEnabled,
        });
    }

    /** 翻转教程开关并广播 'tutorialChanged' */
    toggleTutorial(): void {
        this.tutorialEnabled = !this.tutorialEnabled;
        eventBus.emit('tutorialChanged' as any, this.tutorialEnabled);
    }

    /** 通关波次：GAME_CONFIG.economy.victoryWaves[difficulty] */
    getVictoryWave(): number {
        const vw: any = GAME_CONFIG.economy.victoryWaves;
        const d = clampInt(this.difficulty, 1, 3);
        const w = Number(vw[d]);
        if (w > 0) return w;
        return Number(vw[3]) || 30;
    }
}

/** 整数 clamp（ES2015 安全写法，不用 ?. / ?? / includes） */
function clampInt(v: number, lo: number, hi: number): number {
    const n = Math.floor(Number(v) || 0);
    if (n < lo) return lo;
    if (n > hi) return hi;
    return n;
}

/** 全局单例（构造函数内无任何可能抛错的 IO） */
export const menuSystem = new MenuSystem();
