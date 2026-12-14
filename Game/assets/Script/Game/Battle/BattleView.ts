/**
 * BattleView —— 原生 Cocos UI 节点绑定视图（无代码创建组件）。
 *
 * 编辑器里【必须】搭建以下节点层级（本视图只用节点名取值，绝不 new Sprite/Label/Prefab）：
 *
 * BattleRoot
 *  ├ UnitsLayer                         （容器）
 *  │   ├ UnitNode_0                     （每个出战单位槽位，0..9）
 *  │   │   ├ Sprite_Icon                （单位图标）
 *  │   │   ├ Label_HP                   （血量文本）
 *  │   │   ├ Label_ATK                  （攻击文本）
 *  │   │   └ Label_Power                （战力文本）
 *  │   ├ UnitNode_1 ... UnitNode_9      （同构）
 *  ├ EnemyLayer                         （容器）
 *  │   ├ Label_EnemyPower               （敌方总战力）
 *  │   └ Label_EnemyCount               （敌方数量）
 *  ├ ResultLabel                        （战斗结果 Label）
 *  └ WaveLabel                          （当前波次 Label）
 *
 * 绑定方式：只通过节点名（getChildByName）取值；缺失必需节点直接 throw（FAIL FAST）。
 *
 * 为兼容验证编译环境（避免 import 'cc'），本类不直接依赖 Cocos 引擎，而是接收一个
 * 最小节点抽象 BattleUINode（Cocos 侧传入 cc.Node 即可，其自带 getChildByName；
 * 文本设置通过 setText 适配层完成）。无引擎环境下可用测试 mock 节点。所有逻辑与引擎解耦、
 * 可纯逻辑单测。
 */

import { UnitModel } from './UnitModel';
import { BattleResult } from './BattleSim';

/** 最小节点抽象：Cocos 的 cc.Node 天然满足（含 getChildByName）；文本设置由适配层处理。 */
export interface BattleUINode {
    name: string;
    getChildByName(name: string): BattleUINode | null;
    /** 可选：Cocos 侧应实现为 node.getComponent(Label).string = text */
    setText?(text: string): void;
    /** 兜底：可直接写入的文本属性 */
    text?: string;
}

export class BattleView {
    private root: BattleUINode;
    private unitsLayer!: BattleUINode;
    private enemyLayer!: BattleUINode;
    private resultLabel!: BattleUINode;
    private waveLabel!: BattleUINode;
    private unitNodes: BattleUINode[] = [];

    constructor(root: BattleUINode) {
        this.root = root;
        this.bind();
    }

    /** 必须节点缺失直接抛错（FAIL FAST）。 */
    private requireNode(parent: BattleUINode, name: string): BattleUINode {
        const n = parent.getChildByName(name);
        if (!n) throw new Error(`[BattleView] 缺少必需节点: ${parent.name} -> ${name}`);
        return n;
    }

    private bind(): void {
        this.unitsLayer = this.requireNode(this.root, 'UnitsLayer');
        this.enemyLayer = this.requireNode(this.root, 'EnemyLayer');
        this.resultLabel = this.requireNode(this.root, 'ResultLabel');
        this.waveLabel = this.requireNode(this.root, 'WaveLabel');
        this.unitNodes = [];
        for (let i = 0; i < 10; i++) {
            const u = this.unitsLayer.getChildByName(`UnitNode_${i}`);
            if (!u) break;
            this.unitNodes.push(u);
        }
    }

    private setText(node: BattleUINode, text: string): void {
        if (typeof node.setText === 'function') node.setText(text);
        else node.text = text;
    }

    /** 把 army 渲染到 UnitsLayer 的槽位上；多余槽位清空，不足则仅填充前 N 个。 */
    setArmy(units: UnitModel[]): void {
        for (let i = 0; i < this.unitNodes.length; i++) {
            const uNode = this.unitNodes[i];
            const u = units && units[i];
            if (!u) {
                this.setText(this.requireNode(uNode, 'Label_HP'), '');
                this.setText(this.requireNode(uNode, 'Label_ATK'), '');
                this.setText(this.requireNode(uNode, 'Label_Power'), '');
                continue;
            }
            this.setText(this.requireNode(uNode, 'Label_HP'), `HP ${Math.round(u.hp)}`);
            this.setText(this.requireNode(uNode, 'Label_ATK'), `ATK ${Math.round(u.atk)}`);
            this.setText(this.requireNode(uNode, 'Label_Power'), `PWR ${Math.round(u.power)}`);
        }
    }

    /** 展示战斗结果（同时刷新敌方信息）。 */
    showResult(result: BattleResult): void {
        this.setText(this.resultLabel, result.win ? 'VICTORY' : 'DEFEAT');
        this.setText(this.requireNode(this.enemyLayer, 'Label_EnemyPower'), `Enemy ${Math.round(result.enemyPower)}`);
        this.setText(this.requireNode(this.enemyLayer, 'Label_EnemyCount'), `x${result.casualties}`);
    }

    /** 刷新波次标签。 */
    refreshWave(wave: number): void {
        this.setText(this.waveLabel, `Wave ${wave}`);
    }
}
