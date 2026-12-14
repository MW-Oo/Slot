/**
 * 游戏总管理器（Manager 层）。
 * 持有老虎机实例、随机种子、金币 / 波次等全局状态；统一注册并分发。
 * 逻辑核心（SlotMachine）与视图（SlotView）解耦，视图只订阅 eventBus。
 */

import { RNG } from '../Utils/RNG';
import { SlotMachine, SpinOptions, SpinResult } from '../Game/Slot/SlotMachine';
import { GAME_CONFIG } from '../Model/Config/GameConfig';
import { computeWaveReward, grantTacticalInterest as calcTacticalInterest, WaveReward } from '../Game/Progression/Economy';
import { eventBus } from './EventBus';
import { effectSystem } from '../Game/Systems/EffectSystem';
import { stoneSystem } from '../Game/Systems/StoneSystem';

export class GameManager {
    rng: RNG = new RNG();
    slot: SlotMachine = new SlotMachine(this.rng);
    coins: number = GAME_CONFIG.economy.startGold;
    wave: number = 1;
    /** 本波剩余旋转配额（原版 spinsLeft，main.lua L1396/3437/4828）：每次 spin 递减，nextWave 重置 */
    freeSpinsLeft: number = GAME_CONFIG.economy.spins.spinsPerWave;
    paidSpinsThisWave: number = 0;

    /** 下一次 spin 的价格（每次付费 spin 后按 paidCostStep 递增） */
    spinCost: number = GAME_CONFIG.economy.spins.paidStartCost;
    jungsu: number = GAME_CONFIG.economy.startJungsu;
    baseHP: number = GAME_CONFIG.economy.baseHP;
    stage: number = 1;
    difficulty: number = 1;
    /** 开局模式：campaign = 战役（到目标波次通关）；endless = 无尽（波次无限，基地被破才结束） */
    mode: 'campaign' | 'endless' = 'campaign';
    gameOver: boolean = false;
    gameClear: boolean = false;
    /** 本局游玩时长（原版 ui.sessionPlayTimeSec，结算画面 Play Time 用）：结算后冻结 */
    runTimeSec: number = 0;
    /** 本局累计获得的精气（原版 battlefield.originiteEarnedThisRun，结算奖励数字用） */
    jungsuEarnedThisRun: number = 0;
    spinsInWave: number = 0;
    waveWon: boolean = false;
    waveHadSpin: boolean = false;
    maxUnits: number = GAME_CONFIG.economy.maxUnits;
    /** 战术利息上限：由局外升级 / 道具经 EffectSystem 聚合，开局时刷新 */
    maxInterestBonus: number = 0;
    /** nudge 未中 → 下一旋 -50（原版 nudgeSpinDiscountPending，main.lua L3199-3203 置位 / L2178 消费 / L2286 清零；需局外升级 slotnudge） */
    nudgeSpinDiscountPending: boolean = false;
    /** 下一旋免费（EntropySpoonFreeSpin 核心 id 64：本波首次召唤后触发，消费一次） */
    nextSpinFree: boolean = false;
    /** index 64 每波只触发一次的守卫 */
    nextSpinFreeUsedThisWave: boolean = false;
    /** 当前这次 spin 是否为石头 spin（spinEnd 时消耗石头） */
    private stoneSpinThisSpin: boolean = false;
    /** comebackspin：破防后待触发的保底旋（每局一次） */
    private comebackPending: boolean = false;
    private comebackUsed: boolean = false;
    /** noviceshield：wave1-4 首次破防免伤是否已用 */
    private earlyBaseShieldUsed: boolean = false;
    /** 新手前 3 旋保底（main.lua L1703/L2304/L4434/L4516）：仅第 3 旋若仍未赢过才强制；整局跨波生效 */
    first3Guarantee = { active: true, spins: 0, won: false };

    constructor() {
        this.slot.onWin = (r: SpinResult) => this.handleWin(r);
        this.slot.onSpinEnd = (r: SpinResult) => {
            this.afterSpinForGuarantee(r);
            this.awardJackpotEssence(r);
            // 石头 spin 结束：消耗石头（原版 stone 在 spin 结束后移除）
            if (this.stoneSpinThisSpin) {
                this.stoneSpinThisSpin = false;
                stoneSystem.consumePending();
            }
            eventBus.emit('spinEnd', r);
            this.maybeEntropyReroll(r);
        };
        this.slot.onNudgeComplete = (r: SpinResult, hasNewWin: boolean) => {
            eventBus.emit('nudge', { result: r, hasNewWin });
            // 注意：nudge 中奖的召唤只走一条路 —— SlotMachine.nudgeColumn 内部
            // 在 hasNewWin 时已经触发 this.onWin（→ handleWin）。原版 main.lua
            // 只在 slot 的 win 回调里做 spawn（L15820 起），这里不能再 handleWin，
            // 否则单线中奖会重复召唤 2 个单位（用户反馈「1 组皇冠给 2 皇子」的根因）。
            if (!hasNewWin && effectSystem.compute().nudgeSpinDiscount > 0) {
                // nudge 未中且已购 slotnudge → 下一旋减价（原版 main.lua L3199-3203）
                this.nudgeSpinDiscountPending = true;
            }
        };
    }

    /**
     * 旋转：每次都付费（main.lua L2250-2259），前 3 旋且本波未赢过则透传 forceWinOnce 保底。
     * forceFree：内部免费重转（EntropySpoon），不扣费但仍消耗本波配额。
     */
    spin(opts: SpinOptions = {}, forceFree: boolean = false): boolean {
        // 石头 spin：不消耗本波配额、免费、强制至少中奖（原版 main.lua L2237-2291）
        const stoneSpin = stoneSystem.hasPending();
        if (this.slot.spin.active || this.gameOver) return false;
        if (!stoneSpin && this.freeSpinsLeft <= 0) return false;
        const cost = this.spinCost;
        const mods = effectSystem.compute();
        // 原版 spinsInWave 在 spin 结束才 +1（main.lua L4505），
        // 所以「本波第一次 spin」必须在开始时先记录，否则 VIP 折扣永远不生效。
        const isFirstSpin = this.spinsInWave === 0;
        // 一次性免费标记先取出（nextSpinFree 为真必然免费，取出后立即消费防止残留）
        const nextSpinFreeUsed = this.nextSpinFree;
        this.nextSpinFree = false;
        // 免费旋转：石头 / EntropySpoon / 内部重转 / 词条·核心的概率免费旋。
        // 概率判定只在 chance>0 时消耗 rng，保证无该词条时随机流与原实现逐位一致
        const freeSpin = forceFree || nextSpinFreeUsed || stoneSpin
            || (mods.freeSpinChance > 0 && this.rng.next() < mods.freeSpinChance);
        this.stoneSpinThisSpin = stoneSpin;

        if (!freeSpin) {
            // 词条15 VIP Pass：每波首旋费用折扣（原版 getSpinPrice L2127-2150）
            let pay = cost;
            if (isFirstSpin && mods.firstSpinDiscount > 0) {
                pay = Math.floor(cost * (1 - mods.firstSpinDiscount));
                eventBus.emit('spinDiscount' as any, { wave: this.wave, full: cost, paid: pay });
            }
            // nudge 未中折扣（原版 main.lua L2178 置位方在 L3199-3203 / L2286 用后清零）：
            // 只要 pending 就直减固定值，与原版 getSpinPrice 一致（不复查升级开关）
            if (this.nudgeSpinDiscountPending) {
                pay = Math.max(0, pay - GAME_CONFIG.economy.spins.nudgeMissDiscount);
                this.nudgeSpinDiscountPending = false;
                eventBus.emit('spinDiscount' as any, { wave: this.wave, full: cost, paid: pay, reason: 'nudge' });
            }
            // 金币校验用折扣后的实付价（原版 tryStartSpin L2252-2257）
            if (this.coins < pay) {
                // 原版 L2253-2257：金币不足拒绝 spin，置 spinGoldDenyFX（机身拒绝性横抖 + 价格数字酒红脉冲）
                this.spinDeniedForCoins = true;
                return false;
            }
            this.coins -= pay;
            eventBus.emit('coinsChanged', this.coins);
            // 付费 spin 才推进价格；免费/重转不涨价（原版 L2480+）
            this.spinCost += GAME_CONFIG.economy.spins.paidCostStep;
        }
        if (!freeSpin) this.paidSpinsThisWave++;
        this.spinsInWave++;
        this.waveHadSpin = true;
        // 石头 spin 不消耗本波配额（原版 L2290-2291）
        if (!stoneSpin) this.freeSpinsLeft--;

        // 石头 spin 强制至少中奖（原版点击石头时 slot.forceWinOnce = true）
        if (stoneSpin) opts = { ...opts, forceWinOnce: true };

        // 新手前 3 旋保底：只在第 3 旋仍未赢过时强制（main.lua L2304）
        const g = this.first3Guarantee;
        const guaranteeSpins = GAME_CONFIG.economy.first3GuaranteeSpins;
        if (g.active && g.spins + 1 === guaranteeSpins && !g.won) {
            opts = { ...opts, forceWinOnce: true };
        }
        // comebackspin 升级：破防后下一旋强制中奖（原版 _comebackGuaranteedSpinPending，仅一次）
        if (this.comebackPending) {
            this.comebackPending = false;
            opts = { ...opts, forceWinOnce: true };
            eventBus.emit('comebackUsed' as any, this.wave);
        }
        // Joker 出现率加成透传给 SlotCore.buildResultGrid
        if (mods.jokerChance > 0) opts = { ...opts, jokerChance: mods.jokerChance };
        this.slot.startSpin(opts);
        eventBus.emit('spinStart');
        return true;
    }

    /**
     * 激活一块石头（原版点击 inventory 里的 stone_* 物品面板）：
     * 下一次 spin 免费、不消耗本波配额、强制至少中奖；spin 结束后石头消失。
     */
    useStone(): { ok: boolean; reason?: string; key?: string } {
        if (this.gameOver || this.gameClear) return { ok: false, reason: 'game_over' };
        if (this.slot.spin.active) return { ok: false, reason: 'spinning' };
        const r = stoneSystem.armNext();
        if (!r.ok) return { ok: false, reason: 'no_stone' };
        eventBus.emit('stoneArmed' as any, r.key);
        return { ok: true, key: r.key };
    }

    /** 整局累计 spin 次数（保底类升级的一次性判定用；原版 first3Guarantee 之外另有 run 级标记） */
    private runSpinCount = 0;

    /** spin 结束后的新手保底计数（main.lua L4433-4436、L4515-4521） */
    private afterSpinForGuarantee(r: SpinResult): void {
        this.runSpinCount++;
        const g = this.first3Guarantee;
        if (!g.active) return;
        if (r && r.won && g.spins < 3) g.won = true;
        g.spins++;
        if (g.spins >= 3 || g.won) g.active = false;
    }

    /** 5 线及以上 = 头奖，+2 정수（main.lua L4491-4502） */
    private awardJackpotEssence(r: SpinResult): void {
        if (!r || !r.won) return;
        // 原版 main.lua 15786-15817：JACKPOT = 5 条基准线（3 行 + 2 斜，lineId<=5）
        // 全部中奖时才发 2 정수；竖线（6-8）不计入。此前按「线数>=5」判定，
        // 「3 行 + 2 竖线」这类组合会误发 jackpot。
        const lines = r.winningLines || [];
        for (let id = 1; id <= 5; id++) {
            if (lines.indexOf(id) < 0) return;
        }
        this.jungsu += GAME_CONFIG.economy.jungsu.jackpotBonus;
        this.jungsuEarnedThisRun += GAME_CONFIG.economy.jungsu.jackpotBonus;
        eventBus.emit('jungsuChanged' as any, this.jungsu);
    }

    /** 最近一次 spin 是否因金币不足被拒（原版 spinGoldDenyFX 触发条件，主视图层消费后自行清零） */
    spinDeniedForCoins: boolean = false;

    /** nudge 每波 1 次、每 spin 1 次；额外次数由核心返还（main.lua canUseNudgeNow L3154-3174） */
    private nudgeUsedWave: number = -1;
    private nudgeUsedSpin: number = -1;
    private nudgeBonusWave: number = -1;
    private nudgeBonusCount: number = 0;

    /** 核心返还一次 nudge（onNudgeComplete refundNudge） */
    grantNudgeBonus(): void {
        if (this.nudgeBonusWave !== this.wave) {
            this.nudgeBonusWave = this.wave;
            this.nudgeBonusCount = 0;
        }
        this.nudgeBonusCount++;
    }

    nudge(col: number): { ok: boolean; reason?: string } {
        if (this.spinsInWave < 1) return { ok: false, reason: 'need_spin' };
        const wave = this.wave;
        if (this.nudgeUsedWave === wave && this.nudgeUsedSpin === this.spinsInWave) {
            return { ok: false, reason: 'used_this_spin' };
        }
        const bonus = this.nudgeBonusWave === wave ? this.nudgeBonusCount : 0;
        if (this.nudgeUsedWave === wave && bonus <= 0) {
            return { ok: false, reason: 'used_this_wave' };
        }
        const r = this.slot.nudgeColumn(col);
        if (r.ok) {
            if (this.nudgeUsedWave !== wave) {
                this.nudgeUsedWave = wave;
                this.nudgeBonusCount = 0;
            } else {
                this.nudgeBonusCount = Math.max(0, bonus - 1);
            }
            this.nudgeUsedSpin = this.spinsInWave;
        }
        return r;
    }

    /**
     * EntropySpoon 核心（id 18）：spin 失败后按概率自动免费重转。
     * 对齐原版 main.lua L4530-4536：freeSpinCredits+1 且 spinsLeft+1 —— 即失败旋返还配额、
     * 重转消耗返还额（净效果：失败旋不退配额，但重转不额外扣配额也不扣费）。
     * 重转走 spin({}, true) 免费通道，会再发 spinStart 驱动视图重播。
     */
    private maybeEntropyReroll(r: SpinResult): void {
        if (!r || r.won) return;
        if (this.gameOver || this.gameClear) return;
        if (this.slot.spin.active) return;
        const chance = effectSystem.compute().entropyRerollChance;
        if (chance <= 0) return;
        if (this.rng.next() >= chance) return;
        this.freeSpinsLeft += 1;
        eventBus.emit('entropyReroll' as any, { wave: this.wave });
        this.spin({}, true);
    }

    update(dt: number): void {
        this.slot.update(dt);
        // 结算画面出现后冻结计时（原版 ui.sessionPlayTimeSec 只在局内累加）
        if (!this.gameOver && !this.gameClear) this.runTimeSec += dt;
    }

    /** win 只召唤单位（经事件总线），金币来自波次结算；jackpot 额外加 정수 */
    private handleWin(r: SpinResult): void {
        this.waveWon = true;
        eventBus.emit('win', { result: r });
        // EntropySpoonFreeSpin 核心（id 64）：本波首次召唤后，下一旋费用 0（每波一次）
        if (!this.nextSpinFreeUsedThisWave && effectSystem.compute().nextSpinFreeAfterSummon > 0) {
            this.nextSpinFree = true;
            this.nextSpinFreeUsedThisWave = true;
        }
    }

    /**
     * 刷新「局外成长」派生的字段。只改派生量，不动 coins/wave/baseHP，
     * 因此可以在 bootstrap 读档后安全调用而不影响局内初始状态。
     */
    refreshModifiers(): void {
        const mods = effectSystem.compute();
        this.maxUnits = GAME_CONFIG.economy.maxUnits + mods.maxUnit;
        this.maxInterestBonus = mods.maxInterest;
    }

    /** 战术利息：按当前持有金币结算利息入账 */
    grantTacticalInterest(maxBonus?: number): void {
        const cap = typeof maxBonus === 'number'
            ? maxBonus
            : Math.max(GAME_CONFIG.economy.tacticalInterest.maxBonusDefault, this.maxInterestBonus);
        const bonus = calcTacticalInterest(this.coins, cap);
        this.coins += bonus;
        eventBus.emit('coinsChanged', this.coins);
    }

    /**
     * 统一波次落账（供 Bootstrap 调用）。内部不推进波次，由上层决定何时 nextWave。
     * 胜利加金币 + 정수（Boss/审判波加成），失败扣基地 HP，并判定 gameOver / gameClear。
     */
    /**
     * 回写战斗中的基地扣血（敌人突破发生在模拟内，原版 baseHP 只由突破减少）。
     * 顺带处理 noviceshield 免伤与 comebackspin 标记。
     */
    applyBattleDamage(baseHpLeft: number): void {
        const before = this.baseHP;
        let after = Math.max(0, Math.floor(Number(baseHpLeft)));
        if (!isFinite(after)) after = before;
        const mods = effectSystem.compute();
        if (after < before && mods.earlyBaseShield > 0 && !this.earlyBaseShieldUsed
            && this.wave >= 1 && this.wave <= 4) {
            after = Math.min(before, after + 1);
            this.earlyBaseShieldUsed = true;
        }
        this.baseHP = after;
        if (after < before) {
            if (mods.guaranteedWinBonus > 0 && !this.comebackUsed) {
                this.comebackUsed = true;
                this.comebackPending = true;
                eventBus.emit('comebackArmed' as any, this.wave);
            }
            eventBus.emit('baseHPChanged' as any, this.baseHP);
        }
        if (this.baseHP <= 0) {
            this.baseHP = 0;
            this.gameOver = true;
            eventBus.emit('gameOver' as any);
        }
    }

    /** 정수 消费（核心三选一 reroll 等）；不足返回 false 且不扣 */
    spendJungsu(amount: number): boolean {
        const cost = Math.max(0, Math.floor(Number(amount) || 0));
        if (cost > 0 && this.jungsu < cost) return false;
        this.jungsu -= cost;
        eventBus.emit('jungsuChanged' as any, this.jungsu);
        return true;
    }

    settleWave(win: boolean, clearTimeSec: number, deaths: number = 0, waveHint?: number): WaveReward {
        const mods = effectSystem.compute();
        // 波次号兜底：结算与开战之间若发生推进，取两者较大值，避免「打赢最后一波却不通关」
        const settledWave = Math.max(
            Math.max(1, Math.floor(Number(this.wave) || 1)),
            Math.max(0, Math.floor(Number(waveHint) || 0)));
        // 难度归一化：0 / NaN / 越界一律按难度 1 处理，否则 vw[d] 取不到会让通关波数变成 30
        const diff = Math.max(1, Math.min(3, Math.floor(Number(this.difficulty) || 1)));
        this.difficulty = diff;
        // 战败且未 gameOver 时给救急金币（原版 getComebackGoldBonus，main.lua L4287-4292）
        const comebackBonus = (!win && !this.gameOver) ? mods.comebackGold : 0;
        const reward = computeWaveReward(settledWave, clearTimeSec, win, deaths, comebackBonus);
        this.coins += reward.total;
        eventBus.emit('coinsChanged', this.coins);

        // 정수：每个完成的波次都 +1，胜利时 Boss/审判波再叠额外奖励（main.lua L4250-4271）
        let gain = GAME_CONFIG.economy.jungsu.perWave;
        if (win) {
            if (this.wave % 10 === 0) gain += GAME_CONFIG.economy.jungsu.bossWaveBonus;
            else if (this.wave % 10 === 5) gain += GAME_CONFIG.economy.jungsu.judgementWaveBonus;
        }
        if (gain > 0) {
            this.jungsu += gain;
            this.jungsuEarnedThisRun += gain;
            eventBus.emit('jungsuChanged' as any, this.jungsu);
        }
        // 基地扣血已在 applyBattleDamage 中按模拟突破次数回写，这里不再重复扣 1
        if (this.baseHP <= 0 && !this.gameOver) {
            this.baseHP = 0;
            this.gameOver = true;
            eventBus.emit('gameOver' as any);
        }

        const vw: any = GAME_CONFIG.economy.victoryWaves;
        const target = Number(vw[diff]) > 0 ? Number(vw[diff]) : 10;
        if (this.mode !== 'endless' && win && settledWave >= target) {
            this.gameClear = true;
            eventBus.emit('gameClear' as any);
        }
        // 通关自检日志（debug 构建可见）：用于定位「打赢最后一波却不通关」
        console.log('[WAVE-SETTLE] wave=' + settledWave + ' diff=' + diff + ' target=' + target
            + ' win=' + win + ' clear=' + this.gameClear + ' over=' + this.gameOver);
        return reward;
    }

    /**
     * 从主菜单开新局：重置局内经济状态。
     * 只改标量字段、不重建 slot 实例，避免破坏已注册的 onWin/onSpinEnd/onNudgeComplete 引用。
     * 供 MenuSystem 的 runStart 事件驱动调用。
     */
    resetRun(stage: number = 1, difficulty: number = 1, mode: 'campaign' | 'endless' = 'campaign'): void {
        // 局外升级 / 道具 / 核心 / 印记的加成在此真正落地（此前数据表只被展示，没进玩法）
        const mods = effectSystem.compute();
        this.refreshModifiers();
        this.coins = GAME_CONFIG.economy.startGold + mods.startGold;
        this.wave = 1;
        this.freeSpinsLeft = GAME_CONFIG.economy.spins.spinsPerWave;
        this.paidSpinsThisWave = 0;
        this.spinCost = GAME_CONFIG.economy.spins.paidStartCost;
        this.jungsu = GAME_CONFIG.economy.startJungsu;
        // 主菜单调试开关（Main.ts 的 TEST 99999）：开局金币/精气固定 99999
        if ((globalThis as any).__slotTestGold) {
            this.coins = 99999;
            this.jungsu = 99999;
        }
        this.baseHP = GAME_CONFIG.economy.baseHP + mods.baseHP;
        this.stage = stage;
        this.difficulty = difficulty;
        this.mode = mode === 'endless' ? 'endless' : 'campaign';
        this.gameOver = false;
        this.gameClear = false;
        this.runTimeSec = 0;
        this.jungsuEarnedThisRun = 0;
        this.spinsInWave = 0;
        this.waveWon = false;
        this.waveHadSpin = false;
        this.nudgeSpinDiscountPending = false;
        this.nextSpinFree = false;
        this.nextSpinFreeUsedThisWave = false;
        this.first3Guarantee = { active: true, spins: 0, won: false };
        this.runSpinCount = 0;
        this.comebackPending = false;
        this.comebackUsed = false;
        this.earlyBaseShieldUsed = false;
        this.stoneSpinThisSpin = false;
        this.slot.spin.active = false;
        eventBus.emit('coinsChanged', this.coins);
        eventBus.emit('waveChanged', this.wave);
    }

    /** 波次结算后调用：重置旋转配额与付费序列（契约：不在此处落账） */
    nextWave(): void {
        this.wave++;
        this.freeSpinsLeft = GAME_CONFIG.economy.spins.spinsPerWave;
        this.paidSpinsThisWave = 0;
        this.spinsInWave = 0;
        this.spinCost = GAME_CONFIG.economy.spins.paidStartCost;
        this.waveWon = false;
        this.waveHadSpin = false;
        this.nudgeSpinDiscountPending = false;
        this.nextSpinFree = false;
        this.nextSpinFreeUsedThisWave = false;
        eventBus.emit('waveChanged', this.wave);
    }
}

/** 全局单例 */
export const gameManager = new GameManager();
