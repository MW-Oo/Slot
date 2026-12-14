/**
 * 印记界面视图（原生 Cocos UI，编辑器里搭建；本文件只按节点名绑定，绝不 new 组件）。
 *
 * ============ 编辑器节点层级（Cocos Creator 内手工制作）============
 * MarksRoot
 *  ├ PointsLabel            (Label，可用印记点)
 *  └ MarkList               (Layout / 空节点，列表容器)
 *      ├ MarkItem_0 ... MarkItem_N   (每个印记一项，数量 >= 印记总数)
 *      │   ├ Sprite_Icon   (Sprite，图标)
 *      │   ├ Label_Name    (Label，名称)
 *      │   ├ Label_Desc    (Label，描述)
 *      │   ├ Label_Status  (Label，锁定/已解锁状态)
 *      │   └ Button_Unlock (Button，解锁按钮)
 *      └ ... (其余 MarkItem 同理)
 * ================================================================
 *
 * 在 Cocos 中把本组件挂到 MarksRoot 上，运行期把 MarksRoot 作为 root 传入构造。
 * 本文件不 import 'cc'，节点统一以 any 处理，fail-fast：缺节点即 throw。
 */

import type { MarkDef } from './MarkRegistry';

export class MarkView {
    private root: any;
    private pointsLabel: any;
    private markList: any;
    private unlockCb: ((id: string) => void) | null = null;

    constructor(root: any) {
        if (!root || typeof root.getChildByName !== 'function') {
            throw new Error('[MarkView] root 节点无效（需为 cc.Node）');
        }
        this.root = root;
        this.pointsLabel = root.getChildByName('PointsLabel');
        if (!this.pointsLabel) throw new Error('[MarkView] 缺少 PointsLabel 节点');
        this.markList = root.getChildByName('MarkList');
        if (!this.markList) throw new Error('[MarkView] 缺少 MarkList 节点');
    }

    /** 绑定解锁按钮回调：点击 Button_Unlock 时回调对应印记 id */
    bindUnlockCallback(fn: (id: string) => void): void {
        if (typeof fn !== 'function') throw new Error('[MarkView] bindUnlockCallback 需要函数');
        this.unlockCb = fn;
    }

    /** 设置可用印记点（写在 PointsLabel） */
    setPoints(n: number): void {
        if (this.pointsLabel && 'string' in this.pointsLabel) {
            this.pointsLabel.string = `印记点: ${Math.max(0, Math.floor(Number(n) || 0))}`;
        }
    }

    /**
     * 刷新列表。
     * @param marks    要展示的印记（建议传 getAllMarks() 的完整列表）
     * @param unlocked 已解锁 id 集合
     */
    refresh(marks: MarkDef[], unlocked: Set<string>): void {
        if (!marks || !Array.isArray(marks)) throw new Error('[MarkView] marks 必须为数组');
        if (!unlocked || !(unlocked instanceof Set)) throw new Error('[MarkView] unlocked 必须为 Set<string>');

        let i = 0;
        // 遍历 MarkList 下所有 MarkItem_k；数量少于 marks 时只刷新存在的项
        while (true) {
            const item = this.markList.getChildByName(`MarkItem_${i}`);
            if (!item) break;

            const nameLbl = item.getChildByName('Label_Name');
            const descLbl = item.getChildByName('Label_Desc');
            const statusLbl = item.getChildByName('Label_Status');
            const btn = item.getChildByName('Button_Unlock');
            if (!nameLbl) throw new Error(`[MarkView] MarkItem_${i} 缺少 Label_Name`);
            if (!descLbl) throw new Error(`[MarkView] MarkItem_${i} 缺少 Label_Desc`);
            if (!statusLbl) throw new Error(`[MarkView] MarkItem_${i} 缺少 Label_Status`);
            if (!btn) throw new Error(`[MarkView] MarkItem_${i} 缺少 Button_Unlock`);

            const def = marks[i];
            if (def) {
                nameLbl.string = def.name;
                descLbl.string = def.desc;
                const isUn = unlocked.has(def.id);
                statusLbl.string = isUn ? '已解锁' : '未解锁';

                const id = def.id;
                // 重新绑定点击：先解绑再绑定，避免重复
                if (typeof btn.off === 'function') btn.off('click');
                if (typeof btn.on === 'function') {
                    btn.on('click', () => {
                        if (this.unlockCb) this.unlockCb(id);
                    });
                }
            } else {
                // 多余的项隐藏
                if (typeof item.setActive === 'function') item.setActive(false);
            }
            i++;
        }
    }
}
