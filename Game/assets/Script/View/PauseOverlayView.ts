/**
 * Esc 浮层（原版 pauseOverlay 的最小可用复刻）：左上角 ESC 文本按钮 + 暂停面板
 * （继续 / 重开本局 / 退出主菜单）。按键的分级返回判断留在这里，节点构建等公共服务由宿主 Main 提供。
 */
import { Color, Node } from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { menuSystem } from '../Game/Systems/MenuSystem';
import { t } from '../Model/Language';

export class PauseOverlayView {
    /** 左上角 ESC 文本按钮（代替键盘 Esc） */
    escButtonNode: Node | null = null;
    /** Esc 面板（继续 / 重开本局 / 退出主菜单） */
    pauseRoot: Node | null = null;
    pauseOpen = false;

    constructor(private readonly main: Main) {}

    /** 左上角 ESC 文本按钮：代替键盘 Esc（原版是 PC 游戏） */
    buildEsc(): void {
        const root = this.main.content;
        const bg = this.main.makeUISprite(root, 'escButtonBg', 40, 16, -298, 164);
        if (this.main.whiteFrame) bg.spriteFrame = this.main.whiteFrame;
        bg.color = new Color(18, 16, 24, 190);
        const lb = this.main.makeMenuLabel(root, 'escButtonLabel', 'ESC', -298, 164, 10);
        lb.color = new Color(238, 232, 220, 255);
        bg.node.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.onEsc();
        });
        this.escButtonNode = bg.node;
    }

    /** Esc 面板：继续 / 重开本局 / 退出到主菜单（原版 pauseOverlay 的最小可用复刻） */
    buildPause(): void {
        const root = this.main.makeUINode(this.main.content, 'pauseRoot', LUA_W, LUA_H, 0, 0);
        root.active = false;
        const dim = this.main.makeUISprite(root, 'pauseDim', LUA_W, LUA_H, 0, 0);
        if (this.main.whiteFrame) dim.spriteFrame = this.main.whiteFrame;
        dim.color = new Color(8, 6, 12, 165);
        dim.node.on(Node.EventType.TOUCH_END, (e: any) => { if (e) e.propagationStopped = true; });

        const plate = this.main.makeUISprite(root, 'pausePlate', 200, 150, 0, 0);
        if (this.main.whiteFrame) plate.spriteFrame = this.main.whiteFrame;
        plate.color = new Color(38, 30, 44, 245);

        const title = this.main.makeMenuLabel(root, 'pauseTitle', t('ui_menu_pause'), 0, 52, 16);
        title.color = new Color(255, 232, 160, 255);

        const mk = (key: string, label: string, y: number, fn: () => void) => {
            const btn = this.main.makeUISprite(root, 'pause_' + key, 168, 24, 0, y);
            this.main.loadOrigFrame(btn, 'textures/orig/background/button/cancelbutton');
            const lb = this.main.makeMenuLabel(root, 'pause_' + key + '_lb', label, 0, y, 10);
            lb.color = new Color(240, 236, 226, 255);
            btn.node.on(Node.EventType.TOUCH_END, (e: any) => {
                if (e) e.propagationStopped = true;
                fn();
            });
            return btn;
        };
        mk('resume', t('ui_pause_resume'), 16, () => this.close());
        mk('restart', t('ui_pause_restart'), -16, () => {
            this.close();
            this.main.unitPosCache = {};
            menuSystem.startRun();
            this.main.menu.applyTestGold();
        });
        mk('quit', t('ui_pause_quit'), -48, () => {
            this.close();
            this.main.showScreen(null);
            menuSystem.back();
        });
        this.pauseRoot = root;
    }

    open(): void {
        if (!this.pauseRoot) return;
        this.pauseOpen = true;
        this.pauseRoot.active = true;
        this.pauseRoot.setSiblingIndex(this.main.content.children.length - 1);
    }

    close(): void {
        this.pauseOpen = false;
        if (this.pauseRoot) this.pauseRoot.active = false;
    }

    /** Esc 行为（键盘与左上角按钮共用）：按层级逐级返回 */
    onEsc(): void {
        if (this.pauseOpen) { this.close(); return; }
        if (this.main.settings.isOpen) { this.main.settings.close(); return; }
        if (this.main.absorb.confirmRoot && this.main.absorb.confirmRoot.active) {
            this.main.absorb.cancel();
            return;
        }
        if (this.main.activePanel) { this.main.showScreen(null); return; }
        if (this.main.panelMode !== 'none') { this.main.togglePanel(this.main.panelMode); return; }
        // 局内无其它浮层 → 打开「退出本局 / 重开本局」面板
        this.open();
    }
}
