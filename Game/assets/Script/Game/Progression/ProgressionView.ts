/**
 * 晋升/经济视图（节点名绑定，FAIL FAST）。
 * 原生 Cocos UI：UI 在编辑器搭建，本文件只按节点名查找并绑定，绝不在代码里 new 组件拼 UI。
 * 缺节点 / 缺组件即 throw（FAIL FAST），便于在编辑器内第一时间暴露搭建错误。
 *
 * 节点层级（编辑器必须按此命名搭建）：
 * ProgRoot
 *  ├ UnitInspector
 *  │   ├ Sprite_Unit
 *  │   ├ Label_Grade、Label_Rank、Label_HP、Label_ATK、Label_ASPD、Label_Power
 *  │   ├ Button_Promote、Button_Evolve
 *  └ WaveInfo
 *      ├ Label_Wave、Label_Coins、Label_FreeSpins
 *
 * 注：为保持模块可在 Node 下纯编译/单测，此处不 import 'cc'，节点树以 any 接收，
 *     运行时由 Cocos 注入真实 Node/Component（getChildByName / getComponent / on 均存在）。
 */

import { UnitState, computeStats } from './Promotion';
import { GradeKey } from '../../Model/Config/GameConfig';

const GRADE_LABELS: Record<GradeKey, string> = {
    normal: 'N',
    advanced: 'A',
    rare: 'R',
    legendary: 'L',
    prism: 'P',
};

export class ProgressionView {
    private root: any = null;
    private nodes: Record<string, any> = {};
    private promoteCb: (() => void) | null = null;
    private evolveCb: (() => void) | null = null;

    /** 绑定根节点并校验所有必需节点 / 组件存在（缺失即 throw） */
    bind(root: any): void {
        if (!root) throw new Error('[ProgressionView] root is null');
        this.root = root;

        const required = [
            'UnitInspector', 'Sprite_Unit',
            'Label_Grade', 'Label_Rank', 'Label_HP', 'Label_ATK', 'Label_ASPD', 'Label_Power',
            'Button_Promote', 'Button_Evolve',
            'WaveInfo',
            'Label_Wave', 'Label_Coins', 'Label_FreeSpins',
        ];
        for (const name of required) {
            const node = typeof root.getChildByName === 'function' ? root.getChildByName(name) : null;
            if (!node) throw new Error(`[ProgressionView] missing node: ${name}`);
            this.nodes[name] = node;
        }

        // 按钮必须带 Button 组件
        this.requireComponent('Button_Promote', 'Button');
        this.requireComponent('Button_Evolve', 'Button');

        // 标签必须带 Label 组件
        for (const name of ['Label_Grade', 'Label_Rank', 'Label_HP', 'Label_ATK', 'Label_ASPD', 'Label_Power', 'Label_Wave', 'Label_Coins', 'Label_FreeSpins']) {
            this.requireComponent(name, 'Label');
        }

        // 若回调已先设置，则在此绑定
        this.wireButton('Button_Promote', this.promoteCb);
        this.wireButton('Button_Evolve', this.evolveCb);
    }

    private requireComponent(name: string, comp: string): void {
        const node = this.nodes[name];
        const c = typeof node.getComponent === 'function' ? node.getComponent(comp) : null;
        if (!c) throw new Error(`[ProgressionView] node ${name} missing ${comp} component`);
    }

    private wireButton(name: string, cb: (() => void) | null): void {
        if (!cb) return;
        const node = this.nodes[name];
        if (typeof node.on === 'function') node.on('click', cb);
    }

    bindPromoteCallback(fn: () => void): void {
        this.promoteCb = fn;
        if (this.nodes['Button_Promote']) this.wireButton('Button_Promote', fn);
    }

    bindEvolveCallback(fn: () => void): void {
        this.evolveCb = fn;
        if (this.nodes['Button_Evolve']) this.wireButton('Button_Evolve', fn);
    }

    /** 展示单位面板（品阶/星/属性/战力） */
    showUnit(u: UnitState): void {
        const s = computeStats(u);
        this.setLabel('Label_Grade', GRADE_LABELS[u.grade] ?? String(u.grade));
        this.setLabel('Label_Rank', `★${u.rank}`);
        this.setLabel('Label_HP', `${Math.round(s.hp)}`);
        this.setLabel('Label_ATK', `${Math.round(s.atk)}`);
        this.setLabel('Label_ASPD', `${s.aspd.toFixed(2)}`);
        this.setLabel('Label_Power', `${Math.round(s.power)}`);
    }

    /** 刷新波次信息（波数 / 金币 / 免费旋转） */
    refreshWaveInfo(coins: number, wave: number, freeSpins: number): void {
        this.setLabel('Label_Wave', `W${wave}`);
        this.setLabel('Label_Coins', `${coins}`);
        this.setLabel('Label_FreeSpins', `${freeSpins}`);
    }

    private setLabel(name: string, text: string): void {
        const node = this.nodes[name];
        if (!node) throw new Error(`[ProgressionView] label node missing: ${name}`);
        const label = typeof node.getComponent === 'function' ? node.getComponent('Label') : null;
        if (!label) throw new Error(`[ProgressionView] node ${name} missing Label component`);
        label.string = text;
    }
}
