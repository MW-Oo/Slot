/**
 * 老虎机视图组件（原生 UI，Cocos 编辑器搭建场景后绑定）。
 * 遵循开发规范：按节点 name 运行时查找绑定；缺节点 / 缺资源立即抛错（fail-fast）。
 *
 * 场景需准备的节点（在 Cocos 编辑器中可视化制作）：
 *   - 一个容器节点 `Grid`，其下有 9 个子节点，命名 Cell_0_0 .. Cell_2_2，每个挂 Sprite
 *   - `SpinButton` 节点（挂 Button 组件）
 *   - `WinLabel` 节点（挂 Label）
 *   - `CoinsLabel` 节点（挂 Label）
 * 在属性面板把 6 张职业小图按顺序（W,A,S,M,H,D）拖入 symbolFrames。
 */

import { _decorator, Component, Node, Sprite, Label, SpriteFrame, Color } from 'cc';
import { gameManager } from '../Manager/GameManager';
import { eventBus } from '../Manager/EventBus';
import { SLOT_LINES } from '../Game/Slot/SlotCore';
import { GAME_CONFIG } from '../Model/Config/GameConfig';
import { SpinResult } from '../Game/Slot/SlotMachine';

const { ccclass, property } = _decorator;

const HIGHLIGHT_COLOR = new Color(255, 216, 80, 255);
const BASE_COLOR = new Color(255, 255, 255, 255);

@ccclass('SlotView')
export class SlotView extends Component {
    @property({ type: [SpriteFrame], tooltip: '按 W,A,S,M,H,D 顺序' })
    symbolFrames: SpriteFrame[] = [];

    @property(Node)
    gridNode: Node = null as unknown as Node;

    @property(Node)
    spinButton: Node = null as unknown as Node;

    @property(Label)
    winLabel: Label = null as unknown as Label;

    @property(Label)
    coinsLabel: Label = null as unknown as Label;

    private cells: Sprite[][] = []; // [row][col]
    private shuffledAcc = 0;

    onLoad(): void {
        // ---- fail-fast：缺失即报错，便于立即定位 ----
        if (!this.gridNode) throw new Error('[SlotView] gridNode 未绑定');
        if (!this.spinButton) throw new Error('[SlotView] spinButton 未绑定');
        if (!this.winLabel) throw new Error('[SlotView] winLabel 未绑定');
        if (!this.coinsLabel) throw new Error('[SlotView] coinsLabel 未绑定');
        if (!this.symbolFrames || this.symbolFrames.length < 6) {
            throw new Error('[SlotView] symbolFrames 需要 6 张（W,A,S,M,H,D）');
        }

        // 按 name 绑定 3x3 单元格
        this.cells = [[], [], []];
        for (let r = 0; r < 3; r++) {
            for (let c = 0; c < 3; c++) {
                const node = this.gridNode.getChildByName(`Cell_${r}_${c}`);
                if (!node) throw new Error(`[SlotView] 缺少单元格节点 Cell_${r}_${c}`);
                const sp = node.getComponent(Sprite);
                if (!sp) throw new Error(`[SlotView] Cell_${r}_${c} 缺少 Sprite 组件`);
                this.cells[r][c] = sp;
            }
        }

        this.spinButton.on('click', this.onSpinClicked, this);
        eventBus.on('spinEnd', this.onSpinEnd);
        eventBus.on('coinsChanged', this.onCoinsChanged);

        this.refreshCoins();
        this.renderGrid();
    }

    private symbolToFrame(sym: string | null): SpriteFrame {
        if (!sym) return this.symbolFrames[0];
        const idx = (GAME_CONFIG.slot.symbols as string[]).indexOf(sym);
        return idx >= 0 ? this.symbolFrames[idx] : this.symbolFrames[0];
    }

    private onSpinClicked(): void {
        const ok = gameManager.spin();
        if (!ok) {
            this.winLabel.string = '金币不足 / 旋转中';
        }
    }

    private onCoinsChanged(): void {
        this.refreshCoins();
    }

    private refreshCoins(): void {
        this.coinsLabel.string = `金币 ${gameManager.coins}`;
    }

    private renderGrid(): void {
        const g = gameManager.slot.grid;
        for (let r = 0; r < 3; r++) {
            for (let c = 0; c < 3; c++) {
                this.cells[r][c].spriteFrame = this.symbolToFrame(g[r][c]);
                this.cells[r][c].color = BASE_COLOR.clone();
            }
        }
    }

    private onSpinEnd = (result: SpinResult): void => {
        // 显示最终结果
        const g = gameManager.slot.grid;
        for (let r = 0; r < 3; r++) {
            for (let c = 0; c < 3; c++) {
                this.cells[r][c].spriteFrame = this.symbolToFrame(g[r][c]);
                this.cells[r][c].color = BASE_COLOR.clone();
            }
        }
        // 高亮胜利线
        if (result.won) {
            for (const lineIdx of result.winningLines) {
                const L = SLOT_LINES[lineIdx - 1];
                if (!L) continue;
                for (const [r, c] of L) this.cells[r][c].color = HIGHLIGHT_COLOR.clone();
            }
            this.winLabel.string = `胜利！连线 ${result.winningLines.length} 线`;
        } else {
            this.winLabel.string = '未中奖';
        }
    };

    update(dt: number): void {
        const slot = gameManager.slot;
        if (!slot.spin.active) return;
        // 旋转中：未停的列快速闪烁随机符号，已停的列显示最终结果
        this.shuffledAcc += dt;
        const tick = this.shuffledAcc >= 0.05;
        if (tick) this.shuffledAcc = 0;
        for (let c = 0; c < 3; c++) {
            const reel = slot.reels[c];
            const stopped = reel && reel.stopped;
            for (let r = 0; r < 3; r++) {
                if (stopped) {
                    this.cells[r][c].spriteFrame = this.symbolToFrame(reel.finalSymbols[r]);
                } else if (tick) {
                    const rand = Math.floor(Math.random() * 6);
                    this.cells[r][c].spriteFrame = this.symbolFrames[rand];
                }
            }
        }
    }

    onDestroy(): void {
        eventBus.off('spinEnd', this.onSpinEnd);
        eventBus.off('coinsChanged', this.onCoinsChanged);
    }
}
