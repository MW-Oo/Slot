/**
 * QuestView —— 任务界面视图绑定（编辑器搭建 UI，代码只按节点名绑定，FAIL FAST）。
 *
 * 原生 Cocos UI：UI 在编辑器搭建，本文件绝不 new 任何组件拼 UI，只按节点名查找并绑定。
 * 任何必需节点缺失 -> 立即 throw（FAIL FAST），便于在编辑器中第一时间发现搭建错误。
 *
 * ⚠ 本重制版为保持模块「零 Cocos 依赖、可 Node 直接跑测试」，不 import 'cc'，
 *    统一用 `any` 表示节点/组件。在真实 Cocos 工程中可改为：
 *      import { _decorator, Component, Node, Label, Button } from 'cc';
 *      @ccclass('QuestView') class QuestView extends Component { ... }
 *    并将构造期绑定改为 onLoad 内 this.node 查找即可，节点名与层级保持不变。
 *
 * ---- 编辑器节点层级（必须按此名称搭建） ----
 * QuestRoot
 *  ├ ReputationLabel            (Label，显示声望 / 点数)
 *  └ QuestList                  (Layout / ScrollView 容器，纵向排列任务项)
 *      ├ QuestItem_0 … QuestItem_N   (每个任务项，命名前缀 "QuestItem_" + 序号)
 *      │   ├ Label_Number     (Label，任务编号)
 *      │   ├ Label_Name       (Label，任务名)
 *      │   ├ Label_Desc       (Label，任务描述)
 *      │   ├ Label_Reward     (Label，奖励文本)
 *      │   └ Button_Claim     (Button，领取按钮)
 */

import { QuestDef } from './QuestData';

type NodeLike = any;
type ClaimHandler = (questNumber: number) => void;

export class QuestView {
    private root: NodeLike;
    private reputationLabel!: NodeLike;
    private questList!: NodeLike;
    private claimCallback: ClaimHandler | null = null;

    constructor(root: NodeLike) {
        if (!root) throw new Error('[QuestView] root node is required');
        this.root = root;

        this.reputationLabel = root.getChildByName('ReputationLabel');
        if (!this.reputationLabel) throw new Error('[QuestView] missing node: ReputationLabel');

        this.questList = root.getChildByName('QuestList');
        if (!this.questList) throw new Error('[QuestView] missing node: QuestList');
    }

    /** 注册领取按钮回调（点击某个任务的 Button_Claim 时调用） */
    bindClaimCallback(fn: ClaimHandler): void {
        this.claimCallback = fn;
    }

    /** 设置声望 / 点数显示 */
    setReputation(value: number): void {
        if (this.reputationLabel && this.reputationLabel.string !== undefined) {
            this.reputationLabel.string = String(value);
        }
    }

    /**
     * 用任务列表刷新视图。completed 为已完成（目标达成）的任务号集合。
     * 任务项数量以 quests 为准；缺对应 QuestItem 或子节点即 throw。
     */
    refresh(quests: QuestDef[], completed: Set<number>): void {
        if (!this.questList) throw new Error('[QuestView] QuestList is not bound');
        const items: NodeLike[] = this.questList.children || [];

        quests.forEach((q, i) => {
            const item = items[i];
            if (!item) throw new Error(`[QuestView] missing QuestItem at index ${i} (need QuestItem_${i})`);

            const lblNum = item.getChildByName('Label_Number');
            const lblName = item.getChildByName('Label_Name');
            const lblDesc = item.getChildByName('Label_Desc');
            const lblReward = item.getChildByName('Label_Reward');
            const btn = item.getChildByName('Button_Claim');

            if (!lblNum || !lblName || !lblDesc || !lblReward || !btn) {
                throw new Error(`[QuestView] missing child node(s) under QuestItem_${i}`);
            }

            if (lblNum.string !== undefined) lblNum.string = String(q.number);
            if (lblName.string !== undefined) lblName.string = q.name;
            if (lblDesc.string !== undefined) lblDesc.string = q.desc;
            if (lblReward.string !== undefined) lblReward.string = this.rewardText(q);

            // 完成态禁用领取按钮
            if (btn.interactable !== undefined) btn.interactable = !completed.has(q.number);

            // 绑定点击事件（每次 refresh 重新绑定，覆盖旧回调）
            if (typeof btn.on === 'function') {
                const num = q.number;
                btn.on('click', () => {
                    if (this.claimCallback) this.claimCallback(num);
                });
            }
        });
    }

    private rewardText(q: QuestDef): string {
        const r = q.reward;
        const parts: string[] = [`coins:${r.coins}`];
        if (r.spins) parts.push(`spins:${r.spins}`);
        if (r.markId) parts.push(`mark:${r.markId}`);
        if (r.stoneKey) parts.push(`stone:${r.stoneKey}`);
        return parts.join(' ');
    }
}
