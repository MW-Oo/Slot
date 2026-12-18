/**
 * 局内进度类 HUD：单位阶级行 / 任务栏 / 印记栏 / 新手教程提示条
 * （原版 render.lua drawGoldDisplay 同屏的 UNITS·QUESTS·MARKS 区 + TutorialPanel）。
 * 节点引用由宿主 Main 绑定；只负责自身文字刷新。
 */
import { Label, Node, Sprite } from 'cc';
import type { Main } from '../Main';
import type { SymbolKey } from '../Model/Config/GameConfig';
import { t, tf } from '../Model/Language';
import { gameManager } from '../Manager/GameManager';
import { progressionManager } from '../Game/Progression/ProgressionManager';
import { questManager } from '../Game/Quest/QuestManager';
import { markManager } from '../Game/Marks/MarkManager';
import { getAllMarks } from '../Game/Marks/MarkRegistry';
import { shopSystem } from '../Game/Systems/ShopSystem';
import { tutorialSystem } from '../Game/Systems/TutorialSystem';

const SYMBOLS: SymbolKey[] = ['W', 'A', 'S', 'M', 'H', 'D'];
const GRADE_NAMES: Record<string, string> = {
    normal: 'NORMAL', advanced: 'ADVANCED', rare: 'RARE', legendary: 'LEGEND', prism: 'PRISM',
};

export class ProgressionHudView {
    // ---- 功能面板行（bindUI / bindSystemUI 绑定） ----
    unitRows: Label[] = [];
    unitRowIcons: Sprite[] = [];
    questLabel!: Label;
    marksLabel!: Label;

    // ---- 新手教程（TutorialSystem 逻辑状态机 + 底部提示条） ----
    tutorialPanel: Node | null = null;
    tutorialText!: Label;
    tutorialHint!: Label;
    lastTutorialText = '';

    constructor(private readonly main: Main) {}

    refreshProgression(): void {
        const GRADE_KEY: Record<string, string> = {
            normal: 'ui_common', advanced: 'ui_uncommon', rare: 'ui_rare',
            legendary: 'ui_legendary', prism: 'ui_prism',
        };
        for (let i = 0; i < SYMBOLS.length; i++) {
            const s = SYMBOLS[i];
            const u = progressionManager.getUnit(s);
            const st = progressionManager.statsOf(s);
            const grade = u ? t(GRADE_KEY[u.grade] || '') || (GRADE_NAMES[u.grade] || u.grade) : '?';
            const rank = u ? u.rank : 1;
            this.unitRows[i].string = tf('ui_units_grade_rank', s, grade, rank,
                Math.round(st ? st.power : 0));
        }
    }

    refreshProgressionIcons(): void {
        for (let i = 0; i < SYMBOLS.length; i++) {
            const f = this.main.frames[SYMBOLS[i]];
            if (f && this.unitRowIcons[i]) this.unitRowIcons[i].spriteFrame = f;
        }
    }

    /** 教程提示条：运行中且没有模态面板时显示；文本变化才赋值 */
    refreshTutorialOverlay(): void {
        if (!this.tutorialPanel) return;
        const show = tutorialSystem.isRunning() && !this.main.activePanel && this.main.panelMode === 'none';
        if (this.tutorialPanel.active !== show) this.tutorialPanel.active = show;
        if (!show) return;
        const text = t(tutorialSystem.getText());
        if (text !== this.lastTutorialText) {
            this.lastTutorialText = text;
            this.tutorialText.string = text;
        }
        const hint = t(tutorialSystem.canContinueFromWin() ? 'ui_tap_continue_only' : 'ui_tap_skip');
        if (this.tutorialHint && this.tutorialHint.string !== hint) this.tutorialHint.string = hint;
    }

    refreshQuests(): void {        // 供 appearanceCondition 评估：波次 / 精气 / 道具使用
        questManager.setState({
            wave: gameManager.wave,
            essence: gameManager.jungsu,
            itemsUsed: shopSystem.inventory.length > 0,
            nudgeEnabled: true,
        });
        const done = questManager.listCompleted().length;
        const avail = questManager.getAvailable().slice(0, 4);
        const lines: string[] = [tf('ui_quotes_done', done), t('ui_active')];
        for (const q of avail) lines.push(`#${q.number} ${t(q.name)}`);
        this.questLabel.string = lines.join('\n');
    }

    refreshMarks(): void {
        const all = getAllMarks();
        this.marksLabel.string = tf('ui_marks_unlocked', markManager.count(), all.length) +
            '\n' + t('ui_press_unlock_random');
    }
}
