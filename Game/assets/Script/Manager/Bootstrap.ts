/**
 * 全局协调层（Manager 层）。
 * 职责：把四个玩法子模块（Battle / Marks / Quest / Progression）接入
 * GameManager + EventBus，做跨模块编排。
 *
 * 设计原则（遵循开发规范）：
 *   - 不修改任何子模块文件；仅「订阅事件总线」串联。
 *   - 各子模块在模块加载时自行订阅（win / spinStart / battleEnd 等），
 *     这里通过副作用 import 保证它们被加载并注册监听。
 *   - 本文件纯逻辑、引擎无关（不引用 cc），可在 Node 下加载验证。
 *
 * 跨模块事件流：
 *   spin → 'win'(GameManager + BattleManager + MarkManager)
 *        → BattleManager 累积部队(currentArmy) + 'armyChanged'
 *   START BATTLE → battleManager.startBattle() → 'battleEnd'
 *        → 本协调层：波次经济落账(coins) + nextWave() 推进波次
 */

// 副作用加载：确保各单例在模块加载时完成事件订阅
import '../Game/Battle/BattleManager';
import '../Game/Quest/QuestManager';
import '../Game/Marks/MarkManager';

import { eventBus } from './EventBus';
import { gameManager } from './GameManager';
import { progressionManager } from '../Game/Progression/ProgressionManager';
import { effectSystem } from '../Game/Systems/EffectSystem';
import { metaProgress } from '../Game/Systems/MetaProgress';
import { upgradeSystem } from '../Game/Systems/UpgradeSystem';
import { shopSystem } from '../Game/Systems/ShopSystem';
import { coreSystem } from '../Game/Systems/CoreSystem';
import { questManager } from '../Game/Quest/QuestManager';
import { stoneSystem } from '../Game/Systems/StoneSystem';
import { intermissionSystem } from '../Game/Systems/IntermissionSystem';
import { conditionSystem } from '../Game/Systems/ConditionSystem';
import { absorbSystem } from '../Game/Systems/AbsorbSystem';
import { rosterSystem } from '../Game/Battle/RosterSystem';
import { menuSystem } from '../Game/Systems/MenuSystem';
import { GAME_CONFIG } from '../Model/Config/GameConfig';

let wired = false;

/** 在场景 start 时调用一次，注册跨模块事件编排。可重入（只注册一次）。 */
export function bootstrap(): void {
    if (wired) return;
    wired = true;

    // 元进度：开局读档 → 灌进升级/核心/设置单例 → 再同步进效果聚合器
    metaProgress.load();
    metaProgress.apply();
    const ownedU = upgradeSystem.ownedKeys || [];
    for (let i = 0; i < ownedU.length; i++) {
        if (effectSystem.upgrades.indexOf(ownedU[i]) < 0) effectSystem.addUpgrade(ownedU[i]);
    }
    const ownedC = coreSystem.owned || [];
    for (let i = 0; i < ownedC.length; i++) {
        if (effectSystem.cores.indexOf(ownedC[i]) < 0) effectSystem.addCore(ownedC[i]);
    }
    gameManager.refreshModifiers();

    // 「买了东西真的有效果」：把商店 / 核心 / 升级的选择同步进效果聚合器
    eventBus.on('itemPurchased' as any, (offer: any) => {
        if (!offer || !offer.id) return;
        // 原版道具可重复购买升级：等级 = 背包里同 id 的出现次数。
        // 注意 ShopSystem.select() 在 emit 之前已经 push 过一次，
        // 所以计数必须从 0 起算；从 1 起算会让「首次购买」直接变 Lv.2、加成翻倍。
        let lv = 0;
        const inv = shopSystem.inventory || [];
        for (let i = 0; i < inv.length; i++) if (inv[i] === offer.id) lv++;
        effectSystem.addItem(offer.id, Math.max(1, lv));
        gameManager.refreshModifiers();
    });
    eventBus.on('coreSelected' as any, (offer: any) => {
        if (offer && offer.id) {
            if (effectSystem.cores.indexOf(offer.id) < 0) effectSystem.addCore(offer.id);
            gameManager.refreshModifiers();
            metaProgress.harvest();
            metaProgress.save();
        }
    });
    eventBus.on('upgradePurchased' as any, (p: any) => {
        if (p && p.key) {
            if (effectSystem.upgrades.indexOf(p.key) < 0) effectSystem.addUpgrade(p.key);
            gameManager.refreshModifiers();
        }
        metaProgress.harvest();
        metaProgress.save();
    });
    eventBus.on('spinStart' as any, () => metaProgress.recordSpin());
    eventBus.on('win' as any, () => metaProgress.recordWin());

    eventBus.on('battleEnd' as any, (payload: any) => onBattleEnd(payload));

    // 词条13/18：被吸收时额外授予精气 / 金币（由 PromotionSystem.apply('absorb') 发出）
    eventBus.on('absorbCompleted' as any, (g: any) => {
        if (!g) return;
        if (g.jungsu > 0) {
            gameManager.jungsu += g.jungsu;
            eventBus.emit('jungsuChanged' as any, gameManager.jungsu);
        }
        if (g.coins > 0) {
            gameManager.coins += g.coins;
            eventBus.emit('coinsChanged', gameManager.coins);
        }
    });
}

/** 源石闸门奖励：wave%5==0 且胜利时按 stage/difficulty 倍率发放，首达额外同额（原版 L5927-5968）。 */
function awardOriginiteForGate(wave: number): void {
    if (wave <= 0 || wave % 5 !== 0) return;
    const stage = Math.max(1, Math.min(8, Math.floor(gameManager.stage) || 1));
    const difficulty = Math.max(1, Math.min(3, Math.floor(gameManager.difficulty) || 1));
    const eco = GAME_CONFIG.economy.originite;
    const gateIndex = Math.floor(wave / 5);
    const stageMul = eco.stageMultipliers[stage - 1] || 1;
    const diffMul = eco.difficultyMultipliers[difficulty - 1] || 1;
    const base = gateIndex * stageMul * diffMul;
    const firstReach = !metaProgress.isGateReached(stage, difficulty, gateIndex);
    if (firstReach) metaProgress.markGateReached(stage, difficulty, gateIndex);
    const total = base + (firstReach ? base : 0);
    if (total > 0) {
        upgradeSystem.grantStones(total);
        eventBus.emit('originiteChanged' as any, { amount: base, firstReach: firstReach ? base : 0, total: upgradeSystem.stones });
    }
}

/** 战斗结算事件的统一处理：波次落账改走 gameManager.settleWave（金币/정수/HP/胜负判定统一入口）。 */
function onBattleEnd(payload: any): void {
    if (!payload || !payload.result) return;
    const battle = payload.result as { win: boolean; allyDeaths?: number; deaths?: number };
    const wave = typeof payload.wave === 'number' ? payload.wave : gameManager.wave;
    const clearTime = typeof payload.clearTimeSec === 'number' ? payload.clearTimeSec : 12;
    const deaths = battle.allyDeaths ?? battle.deaths ?? 0;

    // 基地 HP 回写：突破扣血发生在 60Hz 模拟内，结果通过 payload.baseHp 带出
    if (typeof payload.baseHp === 'number') {
        gameManager.applyBattleDamage(payload.baseHp);
    }

    gameManager.settleWave(battle.win, clearTime, deaths, wave);

    // 【第 5 轮】结算期条件词条：
    //   19 피해 복구 —— 波次失败时恢复基地 HP；22 축적된 풍요 —— 精气 10+ 每波结算加金币
    if (!battle.win) {
        const recover = conditionSystem.waveLossRecovery();
        if (recover > 0) {
            gameManager.baseHP += recover;
            eventBus.emit('baseHPChanged' as any, gameManager.baseHP);
        }
    }
    const bonusGold = conditionSystem.waveEndGold(gameManager.jungsu);
    if (bonusGold > 0) gameManager.coins += bonusGold;

    if (battle.win) {
        // 源石闸门奖励（main.lua awardOriginiteForGate L5927-5968）：
        // 仅胜利且 wave%5==0 发放，公式 gateIndex * stageMul * difficultyMul，首达额外同额。
        awardOriginiteForGate(wave);

        // 【完整复刻第 4 轮】任务石：已完成任务解锁石头，石头覆写召唤品阶概率。
        // 这是 QuestData / StoneData 第一次真正影响主循环。
        stoneSystem.syncFromQuests(questManager.listCompleted());

        // 词条16 Regular Customer：波次胜利后，下一次商店 reroll 免费（被消费一次后清零）
        if (Number(effectSystem.options['rerollFree']) > 0) {
            shopSystem.freeRerollPending = true;
        }
    }

    // 波间三选一：优先处理「吸收导致 rank 提升」的 class select（胜/负都要处理，
    // 否则部队会卡在 needsClassSelect）；奇数波无待晋升时给随机词条。
    if (battle.win || rosterSystem.hasPendingClassSelect()) {
        // 用 wave 派生的独立 LCG，既不消耗 gameManager.rng 的主随机流，也可复现。
        let s = (Math.imul(wave, 2654435761) ^ 0x9e3779b9) >>> 0;
        const rng = (): number => {
            s = (Math.imul(s, 1664525) + 1013904223) >>> 0;
            return s / 4294967296;
        };
        intermissionSystem.open(wave, rng);
    }

    // 元进度落盘：最好波次 / 通关次数 / 升级与核心持有
    // 通关（打到该难度目标波次）才记录关卡难度通关，用于解锁 stage2 / 高难度
    if (gameManager.gameClear) {
        menuSystem.markCleared(gameManager.stage, gameManager.difficulty);
    }
    metaProgress.recordWave(wave, gameManager.gameClear);
    metaProgress.harvest();
    metaProgress.save();

    // 结算完成后推进下一波（waveChanged 由 nextWave 内部 emit）。
    // 守卫：仅当结算波次与当前波次一致、且未结束/未通关时推进，避免重复处理导致重复推进。
    if (wave === gameManager.wave && !gameManager.gameOver && !gameManager.gameClear) {
        gameManager.nextWave();
        // 核心 Triggerchest：每波结束额外给 1 次免费旋（不跨波叠加，main.lua L4295-4312）
        if (coreSystem.owned.indexOf('Triggerchest') >= 0) {
            gameManager.freeSpinsLeft += 1;
        }
    }
}

/**
 * 供测试 / 上层：同步驱动一次完整旋转并结算（推进老虎机状态机到静止）。
 * 注意：真实运行由 Main.update(dt) 每帧推进；此函数仅用于无头验证。
 */
export function runSpinSync(opts: any = {}): void {
    gameManager.slot.startSpin(opts);
    let guard = 0;
    while (gameManager.slot.spin.active && guard < 1000) {
        gameManager.slot.update(0.1);
        guard++;
    }
}
