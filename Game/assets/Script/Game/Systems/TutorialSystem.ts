/**
 * 新手教程状态机（纯逻辑，不引 cc）—— 移植自 src/ui/tutorial.lua。
 *
 * 原版教程是 47 步的线性引导（step 1..47），每一步绑定一个动作：
 *   spin / 中奖召唤 / 悬停查看 / 拖动 / 开战 / 波次奖励 / nudge / 吸收 / 印记 /
 *   核心三选一 / class 晋升 / 商店购买 / 波次说明。
 * 本文件把「状态推进 + 引导 spin 结果」完整移植；原版依赖的 UI 细节
 * （悬停 tooltip、印记弹窗、拖拽手型）在本工程用等价的计时 / 事件推进，
 * 不阻塞正常玩法：教程只做提示，玩家随时可以自己操作。
 *
 * 引导 spin：tutorial.lua L2407-2463 给每个引导步骤一套固定 3x3 布局，
 * 保证教程演示的出线符号稳定；getGuidedSpinKind / tutorialForceCells 一并移植。
 */

import { eventBus } from '../../Manager/EventBus';
import { rosterSystem } from '../Battle/RosterSystem';

export const STEP = {
    SLOT: 1,
    GOLD: 2,
    ARCHER_WIN: 3,
    SECOND_SPIN: 4,
    SECOND_SPINNING: 5,
    WARRIOR_WIN: 6,
    UNIT_HOVER: 7,
    POSITION: 8,
    BATTLE_READY: 9,
    BATTLE_FREE: 10,
    WAVE_REWARD: 11,
    REWARD_SPIN: 12,
    REWARD_SPINNING: 13,
    MORE_SPIN: 14,
    MORE_SPINNING: 15,
    NUDGE_MISS: 16,
    NUDGE_ACTION: 17,
    NUDGE_WIN: 18,
    ABSORB_BUTTON: 19,
    ABSORB_DRAG: 20,
    ABSORB_MODAL: 21,
    IMPRINT_INSPECT: 22,
    FINAL_READY: 23,
    CORE_COUNTER: 24,
    CORE_SPIN: 25,
    CORE_SPINNING: 26,
    CORE_SELECT: 27,
    POST_CORE_SLOT: 28,
    POST_CORE_SPINNING: 29,
    POST_CORE_ARCHER_WIN: 30,
    POST_CORE_SECOND_SPIN: 31,
    POST_CORE_SECOND_SPINNING: 32,
    SLOT_BROKEN: 33,
    MAX_UNIT_NOTICE: 34,
    FREE_ABSORB_BUTTON: 35,
    FREE_ABSORB: 36,
    CLASS_PROMOTION: 37,
    CLASS_SKILL_HOVER: 38,
    CLASS_CHOOSE: 39,
    PROMOTED_ARCHER: 40,
    SHOP_INTRO: 41,
    SHOP_CURRENCY: 42,
    SHOP_BUY: 43,
    SHOP_ITEM_BOUGHT: 44,
    SHOP_RETURN: 45,
    WAVE_TYPES: 46,
    TUTORIAL_COMPLETE: 47,
} as const;

const CONTINUE_DELAY = 1.2;
const CONTINUE_EXTRA = 0.35;

/** 引导 spin 的固定布局（tutorial.lua L2407-2463，逐格一致） */
export function tutorialForceCells(kind: string | null): { row: number; col: number; symbol: string }[] | null {
    switch (kind) {
        case 'mage_spear':
            return [
                { row: 1, col: 1, symbol: 'S' }, { row: 1, col: 2, symbol: 'W' }, { row: 1, col: 3, symbol: 'A' },
                { row: 2, col: 1, symbol: 'M' }, { row: 2, col: 2, symbol: 'S' }, { row: 2, col: 3, symbol: 'W' },
                { row: 3, col: 1, symbol: 'A' }, { row: 3, col: 2, symbol: 'M' }, { row: 3, col: 3, symbol: 'S' },
            ];
        case 'nudge_setup':
            return [
                { row: 1, col: 1, symbol: 'S' }, { row: 1, col: 2, symbol: 'W' }, { row: 1, col: 3, symbol: 'A' },
                { row: 2, col: 1, symbol: 'W' }, { row: 2, col: 2, symbol: 'A' }, { row: 2, col: 3, symbol: 'W' },
                { row: 3, col: 1, symbol: 'S' }, { row: 3, col: 2, symbol: 'M' }, { row: 3, col: 3, symbol: 'M' },
            ];
        case 'core_no_win':
            return [
                { row: 1, col: 1, symbol: 'W' }, { row: 1, col: 2, symbol: 'S' }, { row: 1, col: 3, symbol: 'A' },
                { row: 2, col: 1, symbol: 'S' }, { row: 2, col: 2, symbol: 'A' }, { row: 2, col: 3, symbol: 'W' },
                { row: 3, col: 1, symbol: 'W' }, { row: 3, col: 2, symbol: 'M' }, { row: 3, col: 3, symbol: 'S' },
            ];
        case 'post_core_archer':
            return [
                { row: 1, col: 1, symbol: 'W' }, { row: 1, col: 2, symbol: 'S' }, { row: 1, col: 3, symbol: 'W' },
                { row: 2, col: 1, symbol: 'A' }, { row: 2, col: 2, symbol: 'A' }, { row: 2, col: 3, symbol: 'A' },
                { row: 3, col: 1, symbol: 'S' }, { row: 3, col: 2, symbol: 'W' }, { row: 3, col: 3, symbol: 'S' },
            ];
        case 'post_core_spears':
            return [
                { row: 1, col: 1, symbol: 'S' }, { row: 1, col: 2, symbol: 'A' }, { row: 1, col: 3, symbol: 'S' },
                { row: 2, col: 1, symbol: 'S' }, { row: 2, col: 2, symbol: 'W' }, { row: 2, col: 3, symbol: 'S' },
                { row: 3, col: 1, symbol: 'S' }, { row: 3, col: 2, symbol: 'A' }, { row: 3, col: 3, symbol: 'S' },
            ];
        case 'warrior':
            return [
                { row: 1, col: 1, symbol: 'A' }, { row: 1, col: 2, symbol: 'W' }, { row: 1, col: 3, symbol: 'S' },
                { row: 2, col: 1, symbol: 'S' }, { row: 2, col: 2, symbol: 'W' }, { row: 2, col: 3, symbol: 'A' },
                { row: 3, col: 1, symbol: 'A' }, { row: 3, col: 2, symbol: 'W' }, { row: 3, col: 3, symbol: 'S' },
            ];
        case 'archer':
        default:
            if (!kind) return null;
            return [
                { row: 1, col: 1, symbol: 'W' }, { row: 1, col: 2, symbol: 'S' }, { row: 1, col: 3, symbol: 'W' },
                { row: 2, col: 1, symbol: 'A' }, { row: 2, col: 2, symbol: 'A' }, { row: 2, col: 3, symbol: 'A' },
                { row: 3, col: 1, symbol: 'S' }, { row: 3, col: 2, symbol: 'W' }, { row: 3, col: 3, symbol: 'S' },
            ];
    }
}

class TutorialSystem {
    running = false;
    pending = false;
    step: number = 0;
    private stepElapsed = 0;
    private spinStarted = false;

    private archerIndex = -1;
    private warriorIndex = -1;
    private spearIndex = -1;
    private postCoreArcherIndex = -1;
    private postCoreSpearCount = 0;
    private nudgePressed = false;

    constructor() {
        eventBus.on('unitsSpawned' as any, (p: any) => this.onUnitsSpawned(p));
        eventBus.on('spinEnd' as any, (r: any) => this.onSpinEnd(r));
        eventBus.on('battleEnd' as any, (p: any) => this.onBattleEnd(p));
        eventBus.on('coreOpened' as any, () => {
            if (this.running && this.step === STEP.CORE_SPINNING) this.goto(STEP.CORE_SELECT);
        });
        eventBus.on('coreSelected' as any, () => {
            if (this.running && this.step === STEP.CORE_SELECT) this.goto(STEP.POST_CORE_SLOT);
        });
        eventBus.on('nudge' as any, () => this.onNudgePressed());
        eventBus.on('absorbCompleted' as any, () => this.onAbsorbCompleted());
        eventBus.on('classSelected' as any, () => {
            if (!this.running) return;
            if (this.step === STEP.CLASS_CHOOSE) this.goto(STEP.PROMOTED_ARCHER);
            else if (this.step === STEP.FREE_ABSORB || this.step === STEP.CLASS_PROMOTION) {
                this.goto(STEP.PROMOTED_ARCHER);
            }
        });
        eventBus.on('shopOpened' as any, () => {
            if (this.running && this.step === STEP.SHOP_INTRO) this.goto(STEP.SHOP_CURRENCY);
        });
        eventBus.on('itemPurchased' as any, () => {
            if (this.running && this.step === STEP.SHOP_BUY) this.goto(STEP.SHOP_ITEM_BOUGHT);
        });
        eventBus.on('shopClosed' as any, () => {
            if (this.running && this.step === STEP.SHOP_RETURN) this.goto(STEP.WAVE_TYPES);
        });
        eventBus.on('gameOver' as any, () => this.stop());
        eventBus.on('gameClear' as any, () => this.stop());
    }

    /** 是否应该在本局开启教程（原版：stage 1 / difficulty 1 / 设置开启） */
    beginForRun(stage: number, difficulty: number, enabled: boolean): boolean {
        if (!enabled || Math.floor(stage) !== 1 || Math.floor(difficulty) !== 1) {
            this.stop();
            return false;
        }
        this.stop();
        this.pending = true;
        return true;
    }

    activatePending(): boolean {
        if (!this.pending) return false;
        this.pending = false;
        this.running = true;
        this.step = STEP.SLOT;
        this.stepElapsed = 0;
        this.spinStarted = false;
        this.archerIndex = -1;
        this.warriorIndex = -1;
        this.spearIndex = -1;
        this.postCoreArcherIndex = -1;
        this.postCoreSpearCount = 0;
        this.nudgePressed = false;
        return true;
    }

    stop(): void {
        this.running = false;
        this.pending = false;
        this.step = 0;
        this.stepElapsed = 0;
        this.spinStarted = false;
    }

    getStep(): number {
        return this.step;
    }

    isRunning(): boolean {
        return this.running;
    }

    isActive(): boolean {
        return this.running || this.pending;
    }

    /** 当前步骤允许按 spin（仅用于引导结果，不阻塞玩家操作） */
    canSpin(): boolean {
        return this.running && !this.spinStarted
            && (this.step === STEP.SLOT || this.step === STEP.SECOND_SPIN
                || this.step === STEP.REWARD_SPIN || this.step === STEP.MORE_SPIN
                || this.step === STEP.CORE_SPIN || this.step === STEP.POST_CORE_SLOT
                || this.step === STEP.POST_CORE_SECOND_SPIN);
    }

    getGuidedSpinKind(): string | null {
        if (!this.running) return null;
        switch (this.step) {
            case STEP.SLOT: return 'archer';
            case STEP.SECOND_SPIN: return 'warrior';
            case STEP.REWARD_SPIN: return 'mage_spear';
            case STEP.MORE_SPIN: return 'nudge_setup';
            case STEP.CORE_SPIN: return 'core_no_win';
            case STEP.POST_CORE_SLOT: return 'post_core_archer';
            case STEP.POST_CORE_SECOND_SPIN: return 'post_core_spears';
            default: return null;
        }
    }

    onSpinStarted(): void {
        if (!this.canSpin()) return;
        this.spinStarted = true;
        const s = this.step;
        if (s === STEP.SECOND_SPIN) this.goto(STEP.SECOND_SPINNING);
        else if (s === STEP.REWARD_SPIN) this.goto(STEP.REWARD_SPINNING);
        else if (s === STEP.MORE_SPIN) this.goto(STEP.MORE_SPINNING);
        else if (s === STEP.CORE_SPIN) this.goto(STEP.CORE_SPINNING);
        else if (s === STEP.POST_CORE_SLOT) this.goto(STEP.POST_CORE_SPINNING);
        else if (s === STEP.POST_CORE_SECOND_SPIN) this.goto(STEP.POST_CORE_SECOND_SPINNING);
        else this.goto(STEP.GOLD);
    }

    /** 按「本波开始战斗」推进（BATTLE_READY / FINAL_READY → 战斗自由步） */
    onBattleStarted(): void {
        if (!this.running) return;
        if (this.step === STEP.BATTLE_READY || this.step === STEP.FINAL_READY) {
            this.goto(STEP.BATTLE_FREE);
        }
    }

    /** 点击遮罩：可继续的步骤立即继续，其余直接跳过后续提示 */
    tap(): void {
        if (!this.running) return;
        if (this.canContinueFromWin()) { this.continueFromWin(); return; }
        if (this.step === STEP.TUTORIAL_COMPLETE) { this.stop(); return; }
        // 文本类步骤点一下直接跳到下一步
        this.stepElapsed = CONTINUE_DELAY + CONTINUE_EXTRA;
        if (!this.continueFromWin()) this.stop();
    }

    update(dt: number): void {
        if (!this.running) return;
        this.stepElapsed += Math.max(0, dt || 0);

        switch (this.step) {
            case STEP.UNIT_HOVER:
                if (this.stepElapsed >= 6.0) this.goto(STEP.POSITION);
                break;
            case STEP.POSITION:
                if (this.stepElapsed >= 8.0) this.goto(STEP.BATTLE_READY);
                break;
            case STEP.ABSORB_BUTTON:
                if (this.stepElapsed >= 2.0) this.goto(STEP.ABSORB_DRAG);
                break;
            case STEP.IMPRINT_INSPECT:
                if (this.stepElapsed >= 2.0) this.goto(STEP.FINAL_READY);
                break;
            case STEP.FREE_ABSORB_BUTTON:
                if (this.stepElapsed >= 2.0) this.goto(STEP.FREE_ABSORB);
                break;
            case STEP.CLASS_PROMOTION:
                if (this.stepElapsed >= 2.0) this.goto(STEP.CLASS_CHOOSE);
                break;
            default:
                break;
        }

        if (this.canContinueFromWin()) this.continueFromWin();
    }

    // ---- 事件推进 ----

    private onUnitsSpawned(p: any): void {
        if (!this.running || !p) return;
        const spawned: any[] = Array.isArray(p.spawned) ? p.spawned : [];
        if (spawned.length === 0) return;
        const lastIndex = rosterSystem.units.length - 1;
        const symbol = String(p.symbol || '');

        if (this.step === STEP.GOLD || this.step === STEP.SLOT) {
            this.archerIndex = lastIndex;
            this.goto(STEP.ARCHER_WIN);
            return;
        }
        if (this.step === STEP.SECOND_SPINNING) {
            this.warriorIndex = lastIndex;
            this.goto(STEP.WARRIOR_WIN);
            return;
        }
        if (this.step === STEP.REWARD_SPINNING) {
            const i = this.findSpawnedIndex(spawned, 'S');
            if (i >= 0) this.spearIndex = i;
            this.goto(STEP.MORE_SPIN);
            return;
        }
        if (this.step === STEP.MORE_SPINNING) {
            // nudge_setup 是无中奖布局：若仍出线，按已中奖处理直接进入下一步
            this.goto(this.nudgePressed ? STEP.NUDGE_WIN : STEP.NUDGE_MISS);
            return;
        }
        if (this.step === STEP.POST_CORE_SPINNING) {
            this.postCoreArcherIndex = lastIndex;
            this.goto(STEP.POST_CORE_ARCHER_WIN);
            return;
        }
        if (this.step === STEP.POST_CORE_SECOND_SPINNING) {
            if (symbol === 'S' || this.findSpawnedIndex(spawned, 'S') >= 0) {
                this.postCoreSpearCount += 1;
            }
            if (this.postCoreSpearCount >= 2) this.goto(STEP.SLOT_BROKEN);
            return;
        }
    }

    private findSpawnedIndex(spawned: any[], symbol: string): number {
        for (let i = spawned.length - 1; i >= 0; i--) {
            if (spawned[i] && String(spawned[i].symbol) === symbol) {
                return rosterSystem.units.indexOf(spawned[i]);
            }
        }
        return -1;
    }

    private onSpinEnd(r: any): void {
        if (!this.running) return;
        const won = !!(r && r.won);
        if (this.step === STEP.MORE_SPINNING && !won && !this.nudgePressed) {
            this.goto(STEP.NUDGE_MISS);
        }
        // 引导 spin 若无中奖（例如 core_no_win），等待 coreOpened 事件推进
    }

    private onBattleEnd(p: any): void {
        if (!this.running) return;
        const victory = !!(p && p.result && p.result.win);
        if (this.step === STEP.BATTLE_FREE) {
            const wave = Number(p.wave) || 0;
            if (victory && wave === 1) this.goto(STEP.WAVE_REWARD);
            else if (wave >= 2) this.goto(STEP.CORE_COUNTER);
        }
    }

    private onNudgePressed(): void {
        if (!this.running) return;
        if (this.step !== STEP.NUDGE_ACTION) return;
        this.nudgePressed = true;
        this.goto(STEP.NUDGE_WIN);
    }

    /** 玩家点击/查看单位（对应原版 hover tooltip）→ 推进 UNIT_HOVER */
    onUnitInspected(): void {
        if (this.running && this.step === STEP.UNIT_HOVER) this.goto(STEP.POSITION);
    }

    /** 玩家在准备阶段拖动摆放单位 → 推进 POSITION */
    onUnitMoved(): void {
        if (this.running && this.step === STEP.POSITION) this.goto(STEP.BATTLE_READY);
    }

    private onAbsorbCompleted(): void {
        if (!this.running) return;
        if (this.step === STEP.ABSORB_DRAG || this.step === STEP.ABSORB_MODAL) {
            this.goto(STEP.IMPRINT_INSPECT);
        } else if (this.step === STEP.FREE_ABSORB) {
            // 能否进入 class 晋升由 absorb lv 决定；先提示，等 classSelected 再推进
            const archer = rosterSystem.units[this.archerIndex];
            if (archer && Number(archer.absorbLv) >= 5) this.goto(STEP.CLASS_PROMOTION);
        }
    }

    // ---- 步骤切换 / 文本 ----

    private goto(step: number): void {
        this.step = step;
        this.stepElapsed = 0;
        this.spinStarted = false;
    }

    canContinueFromWin(): boolean {
        if (!this.running) return false;
        const s = this.step;
        const winStep = s === STEP.ARCHER_WIN || s === STEP.WARRIOR_WIN
            || s === STEP.WAVE_REWARD || s === STEP.NUDGE_MISS || s === STEP.NUDGE_WIN
            || s === STEP.CORE_COUNTER || s === STEP.POST_CORE_ARCHER_WIN
            || s === STEP.SLOT_BROKEN || s === STEP.MAX_UNIT_NOTICE
            || s === STEP.CLASS_PROMOTION || s === STEP.PROMOTED_ARCHER
            || s === STEP.SHOP_CURRENCY || s === STEP.SHOP_ITEM_BOUGHT
            || s === STEP.WAVE_TYPES || s === STEP.TUTORIAL_COMPLETE;
        return winStep && this.stepElapsed >= CONTINUE_DELAY + CONTINUE_EXTRA;
    }

    continueFromWin(): boolean {
        if (!this.canContinueFromWin()) return false;
        switch (this.step) {
            case STEP.ARCHER_WIN: this.goto(STEP.SECOND_SPIN); break;
            case STEP.WARRIOR_WIN: this.goto(STEP.UNIT_HOVER); break;
            case STEP.WAVE_REWARD: this.goto(STEP.REWARD_SPIN); break;
            case STEP.NUDGE_MISS: this.goto(STEP.NUDGE_ACTION); break;
            case STEP.NUDGE_WIN: this.goto(STEP.ABSORB_BUTTON); break;
            case STEP.CORE_COUNTER: this.goto(STEP.CORE_SPIN); break;
            case STEP.POST_CORE_ARCHER_WIN: this.goto(STEP.POST_CORE_SECOND_SPIN); break;
            case STEP.SLOT_BROKEN: this.goto(STEP.MAX_UNIT_NOTICE); break;
            case STEP.MAX_UNIT_NOTICE: this.goto(STEP.FREE_ABSORB_BUTTON); break;
            case STEP.CLASS_PROMOTION: this.goto(STEP.CLASS_CHOOSE); break;
            case STEP.PROMOTED_ARCHER: this.goto(STEP.SHOP_INTRO); break;
            case STEP.SHOP_CURRENCY: this.goto(STEP.SHOP_BUY); break;
            case STEP.SHOP_ITEM_BOUGHT: this.goto(STEP.SHOP_RETURN); break;
            case STEP.WAVE_TYPES: this.goto(STEP.TUTORIAL_COMPLETE); break;
            case STEP.TUTORIAL_COMPLETE: this.stop(); return true;
            default: return false;
        }
        return true;
    }

    /** 当前步骤提示文本（英文，逐条对应 language.lua 的 tutorial_* 文案语义） */
    getText(): string {
        switch (this.step) {
            case STEP.SLOT: return 'The slot machine costs gold to spin. Spin to summon your first unit.';
            case STEP.GOLD: return 'The slot machine costs gold to spin.';
            case STEP.ARCHER_WIN: return 'Great! An Archer has been summoned!';
            case STEP.SECOND_SPIN: return 'We still have gold. Spin again to summon a Warrior.';
            case STEP.SECOND_SPINNING: return 'Spinning...';
            case STEP.WARRIOR_WIN: return 'A Warrior has been summoned!';
            case STEP.UNIT_HOVER: return 'Tap a unit to view its stats.';
            case STEP.POSITION: return 'Units can be moved freely. Warrior in front, Archer in back.';
            case STEP.BATTLE_READY: return 'Start the battle when you are ready!';
            case STEP.WAVE_REWARD: return 'Victory earned you gold!';
            case STEP.REWARD_SPIN: return 'Use the reward to spin again.';
            case STEP.MORE_SPIN: return "Let's recruit more units. Spin one more time.";
            case STEP.MORE_SPINNING: return 'Spinning...';
            case STEP.NUDGE_MISS: return 'So close! Complete the line with a nudge.';
            case STEP.NUDGE_ACTION: return 'Press a nudge button to complete the line.';
            case STEP.NUDGE_WIN: return 'Line completed! Nudge can be used once per wave.';
            case STEP.ABSORB_BUTTON: return 'Units grow stronger through Absorb.';
            case STEP.ABSORB_DRAG: return 'Drag one unit onto another to absorb it.';
            case STEP.IMPRINT_INSPECT: return 'Tap the Archer to inspect its imprints.';
            case STEP.FINAL_READY: return 'Great. Start the battle when you are ready!';
            case STEP.CORE_COUNTER: return 'Only 1 spin remains until core selection. Let us spin.';
            case STEP.CORE_SPIN: return 'Spin to unlock core selection.';
            case STEP.CORE_SPINNING: return 'Spinning...';
            case STEP.CORE_SELECT: return 'Choose a core. Cores can alter the fate of the slot machine!';
            case STEP.POST_CORE_SLOT: return 'Spin to summon an Archer.';
            case STEP.POST_CORE_SPINNING: return 'Spinning...';
            case STEP.POST_CORE_ARCHER_WIN: return 'Nice! The Archer joined your army.';
            case STEP.POST_CORE_SECOND_SPIN: return 'Spin just one more time.';
            case STEP.POST_CORE_SECOND_SPINNING: return 'Spinning...';
            case STEP.SLOT_BROKEN: return 'Oh no, the slot machine broke!';
            case STEP.MAX_UNIT_NOTICE: return 'You exceeded the maximum unit capacity.';
            case STEP.FREE_ABSORB_BUTTON: return 'Freely use Absorb to raise a unit to level 5.';
            case STEP.FREE_ABSORB: return 'Drag units onto the Archer until its absorb level reaches 5.';
            case STEP.CLASS_PROMOTION: return 'Great! The Archer passed level 5, so it can now change class.';
            case STEP.CLASS_CHOOSE: return 'Now choose the class you prefer.';
            case STEP.PROMOTED_ARCHER: return 'Your Archer changed class!';
            case STEP.SHOP_INTRO: return 'Visit the shop to buy items.';
            case STEP.SHOP_CURRENCY: return 'Items cost gold. Let us buy one.';
            case STEP.SHOP_BUY: return 'Buy the Sturdy Fist.';
            case STEP.SHOP_ITEM_BOUGHT: return 'Item purchased!';
            case STEP.SHOP_RETURN: return 'Return to the battlefield.';
            case STEP.WAVE_TYPES: return 'Different waves have different rules. Good luck!';
            case STEP.TUTORIAL_COMPLETE: return 'Tutorial complete! Click to dismiss.';
            default: return '';
        }
    }
}

export const tutorialSystem = new TutorialSystem();
