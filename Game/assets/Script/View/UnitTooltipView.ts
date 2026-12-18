/**
 * 角色 hover 属性面板（复刻原版 tooltip.lua infoFromRoster 729-832 / buildLayout 1111-1820 /
 * pickCandidate 2135-2228）：黑底 0.80 圆角像素盒 + 标题行 + 4 属性行 + 分隔线 + 品阶星星，
 * 跟随鼠标固定在右下方，出屏时收进屏幕内。节点构建 / 字体 / 场景节点等公共服务由宿主 Main 提供。
 */
import {
    Color, Graphics, Label, Node, Sprite, SpriteFrame, Texture2D, UITransform, UIOpacity, Vec3, resources,
} from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { rosterSystem } from '../Game/Battle/RosterSystem';
import { GAME_CONFIG } from '../Model/Config/GameConfig';
import { getAllyPreset } from '../Model/Config/UnitData';
import { classDisplayName } from '../Model/Language';

export class UnitTooltipView {
    private tipRoot: Node | null = null;
    private tipOpacity: UIOpacity | null = null;
    private tipGfx: Graphics | null = null;
    /** tooltip 结构化行（tooltip.lua buildLayout 1111-1820）：标题图标/标题/4 属性行 */
    private tipTitleIcon: Sprite | null = null;
    private tipTitle: Label | null = null;
    private tipStatIcons: Sprite[] = [];
    private tipStatVals: Label[] = [];
    private tipT = 0;
    private tipKey = '';
    /** tooltip 图标帧缓存（带缓存 + 加载中去重；悬停期间每帧重建，不能直接走异步 loadOrigFrame） */
    private iconFrames: Record<string, SpriteFrame> = {};
    private iconPending: Record<string, boolean> = {};

    /** 品阶标题色（tooltip.lua 1144-1150）：advanced 绿 / rare 蓝 / legendary 金 */
    private static TITLE_COLOR: Record<string, Color> = {
        advanced: new Color(153, 255, 153, 255),
        rare: new Color(153, 191, 255, 255),
        legendary: new Color(252, 204, 56, 255),
    };
    /** 基线品阶乘区（tooltip.lua GRADE_MULT 384-390，绿色高亮对比用） */
    private static GRADE_MULT: Record<string, { hp: number; atk: number; aspd: number }> = {
        normal: { hp: 1.0, atk: 1.0, aspd: 1.0 },
        advanced: { hp: 1.5, atk: 1.5, aspd: 1.08 },
        rare: { hp: 2.0, atk: 2.0, aspd: 1.15 },
        legendary: { hp: 3.0, atk: 3.0, aspd: 1.30 },
        prism: { hp: 4.0, atk: 4.0, aspd: 1.30 },
    };
    /** 7x7 像素五角星位图（tooltip.lua 4573-4581） */
    private static TIP_STAR: number[][] = [        [0, 0, 0, 1, 0, 0, 0],
        [0, 0, 1, 1, 1, 0, 0],
        [1, 1, 1, 1, 1, 1, 1],
        [0, 1, 1, 1, 1, 1, 0],
        [0, 0, 1, 1, 1, 0, 0],
        [0, 1, 1, 0, 1, 1, 0],
        [0, 1, 0, 0, 0, 1, 0],
    ];

    constructor(private readonly main: Main) {}

    // ================= 角色 hover 属性面板（tooltip.lua 729-832 / 2135-2228） =================
    // 鼠标移入友军单位本体 24px（HOVER_RADIUS）内显示：名称(职业)/HP/ATK/ASPD/DIST/
    // 吸收LV/品阶/战力。样式对齐原版 tooltip：黑底 0.95 + 白字，跟随鼠标。
    build(): void {
        const root = this.main.makeUINode(this.main.content as Node, 'unitTip', 200, 140, 0, 0);
        root.active = false;
        this.tipRoot = root;
        this.tipOpacity = root.addComponent(UIOpacity);
        this.tipOpacity.opacity = 255;
        const g = root.addComponent(Graphics);
        this.tipGfx = g;
        // 标题行：单位小图标（iconsSmall = <sym>_tooltip.png 10x10）+ 职业名（tooltip.lua 1151-1166）
        const tIcon = this.main.makeUISprite(root, 'unitTipTitleIcon', 10, 10, 0, 0);
        tIcon.node.active = false;
        this.tipTitleIcon = tIcon;
        this.tipTitle = this.main.makeLabelBox(root, 'unitTipTitle', 0, 0, 160, 11, 10);
        // 属性行 ×4：图标（icons/tooltip/hp|atk|aspd|dist.png 10x10）+ 数值（tooltip.lua 1699-1729）
        for (let i = 0; i < 4; i++) {
            const icon = this.main.makeUISprite(root, 'unitTipIcon' + i, 10, 10, 0, 0);
            icon.node.active = false;
            this.tipStatIcons.push(icon);
            this.tipStatVals.push(this.main.makeLabelBox(root, 'unitTipVal' + i, 0, 0, 150, 11, 10));
        }
    }

    /** tooltip 图标帧（带缓存 + 加载中去重；悬停期间每帧重建，不能直接走异步 loadOrigFrame） */
    private iconFrame(path: string): SpriteFrame | null {
        const key = 'tip:' + path;
        const cached = this.iconFrames[key];
        if (cached) return cached;
        if (this.iconPending[key]) return null;
        this.iconPending[key] = true;
        resources.load(path + '/spriteFrame', SpriteFrame, (err: any, f: any) => {
            this.iconPending[key] = false;
            if (err || !f) return;
            if (f.texture) f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
            this.iconFrames[key] = this.main.cleanFrame(f);
        });
        return null;
    }

    /** 属性行数据（tooltip.lua 1669-1734 默认体）：value + 是否高于同品阶基线（绿色） */
    private rows(ru: any): { val: string; up: boolean }[] {
        const base = getAllyPreset(String(ru.symbol));
        const m = UnitTooltipView.GRADE_MULT[String(ru.grade || 'normal')] || UnitTooltipView.GRADE_MULT.normal;
        const baseHP = base ? Math.floor((base.HP * m.hp) + 0.5) : 0;
        const baseATK = base ? Math.floor((base.DMG * m.atk) + 0.5) : 0;
        const baseAspd = base ? Math.floor(((1 / base.atkPeriod) * m.aspd * GAME_CONFIG.ui.aspd.displayScale) + 0.5) : 0;
        const baseDist = base ? Math.floor(base.distance) : 0;
        const dispScale = GAME_CONFIG.ui.aspd.displayScale || 10;
        const aspdNow = Math.floor((ru.aspd || 0) * dispScale + 0.5);
        return [
            { val: String(Math.floor((ru.hp || 0) + 0.5)), up: Math.floor((ru.hp || 0) + 0.5) > baseHP },
            { val: String(Math.floor((ru.atk || 0) + 0.5)), up: Math.floor((ru.atk || 0) + 0.5) > baseATK },
            { val: String(aspdNow), up: aspdNow > baseAspd },
            { val: String(Math.floor(ru.distance || 0)), up: Math.floor(ru.distance || 0) > baseDist },
        ];
    }

    update(dt: number): void {
        if (!this.tipRoot || !this.tipTitle || !this.tipTitleIcon
            || !this.tipGfx || this.tipStatVals.length < 4) return;
        let ru: any = null;
        if (this.main.battlefield.prepTimerCanRun() && this.main.shop.mouseX > -9000 && this.main.battlefieldNode) {
            const ox = this.main.bfOrigin.x, oy = this.main.bfOrigin.y;
            const p = new Vec3(this.main.shop.mouseX - ox, this.main.shop.mouseY - oy, 0);
            // 多单位重叠时按「脚底离鼠标最近」挑选提示对象（与拖拽同一套挑选逻辑）
            const pick = this.main.battlefield.pickAllyAt(p, 30);
            if (pick >= 0) ru = rosterSystem.units[pick];
        }
        if (!ru) {
            if (this.tipRoot.active) this.tipRoot.active = false;
            this.tipT = 0;
            this.tipKey = '';
            return;
        }
        const key = String(ru.id ?? (String(ru.symbol) + '#' + String(ru.rank)));
        if (!this.tipRoot.active || this.tipKey !== key) {
            this.tipKey = key;
            this.tipRoot.active = true;
            this.tipT = 0;
        }
        this.tipT += dt;

        // ---- 内容（悬停期间每帧重建：吸收 / 晋升 / 转职后立即显示最新属性） ----
        const titleIconSym: Record<string, string> = {
            W: 'warrior', A: 'archer', S: 'spear', M: 'mage', H: 'horse', D: 'duelist',
        };
        const cls = classDisplayName(String(ru.subclassName || ru.subclass || ''),
            ru.subclassKey ? String(ru.subclassKey) : undefined);
        this.tipTitle.string = cls;
        this.tipTitle.color = (UnitTooltipView.TITLE_COLOR[String(ru.grade || 'normal')]
            || new Color(255, 255, 255, 255)).clone();
        const iconFile = titleIconSym[String(ru.symbol)] || 'warrior';
        this.tipTitleIcon.node.active = true;
        this.tipTitleIcon.spriteFrame = this.iconFrame('textures/orig/icons/' + iconFile + '_tooltip');
        const rows = this.rows(ru);
        const statIconKeys = ['hp', 'atk', 'aspd', 'dist'];
        for (let i = 0; i < 4; i++) {
            const lb = this.tipStatVals[i];
            lb.string = rows[i].val;
            lb.color = rows[i].up ? new Color(153, 255, 153, 255) : new Color(255, 255, 255, 255);
            const icon = this.tipStatIcons[i];
            icon.node.active = true;
            icon.spriteFrame = this.iconFrame('textures/orig/icons/tooltip/' + statIconKeys[i]);
        }

        // ---- 尺寸（tooltip.lua 1749-1819）：按实测行宽取 max，min 内容宽 40 ----
        const forceMeasure = (lb: Label): number => {
            lb.updateRenderData(true);
            return lb.node.getComponent(UITransform)!.width;
        };
        const PAD = 6;                  // scaledPad = floor(8*0.75+0.5)-1
        const LH = 11;                  // 行高（fontSize 10 + 1）
        const TITLE_ADV = 12;           // 图标 10 + gap 2（iconAdvance）
        const STAT_ADV = 14;            // 图标 10 + gap 4（statLabelAdvanceForLine）
        const titleW = forceMeasure(this.tipTitle) + TITLE_ADV;
        let contentW = 40;              // minW
        for (let i = 0; i < 4; i++) {
            const w = STAT_ADV + forceMeasure(this.tipStatVals[i]);
            if (w > contentW) contentW = w;
        }
        if (titleW > contentW) contentW = titleW;
        const BW = Math.ceil(contentW) + PAD * 2;
        // 高度：pad + 标题行(11+4) + 分隔线(1+1+2+1) + 4×(11+5) + 星星(3+7) + pad + 1
        const STAR_PX = 7, STAR_GAP_Y = 3, STAR_GAP = 2;
        const BH = PAD + (LH + 4) + 5 + 4 * (LH + 5) + (STAR_GAP_Y + STAR_PX) + PAD + 1;
        const halfW = BW / 2, halfH = BH / 2;

        // ---- 面板跟随鼠标、固定在鼠标右下方，出屏时收进屏幕内 ----
        const MARGIN = 10;
        let nx = this.main.shop.mouseX + MARGIN + halfW;
        let ny = this.main.shop.mouseY - MARGIN - halfH;
        nx = Math.max(-LUA_W / 2 + halfW, Math.min(LUA_W / 2 - halfW, nx));
        ny = Math.max(-LUA_H / 2 + halfH, Math.min(LUA_H / 2 - halfH, ny));
        this.tipRoot.setPosition(nx, ny, 0);
        if (this.tipOpacity) {
            this.tipOpacity.opacity = Math.round(255 * Math.min(1, this.tipT / 0.14));
        }

        // ---- 绘制：3px 像素圆角黑盒 0.80（drawPixelRoundedBox）+ 标题/行/分隔线/星星 ----
        const g = this.tipGfx;
        g.clear();
        const fill = new Color(0, 0, 0, 204);        // boxFill alpha 0.80
        g.fillColor = fill;
        g.rect(-halfW + 2, -halfH, BW - 4, BH);      // 圆角半径 3 的阶梯近似
        g.rect(-halfW, -halfH + 2, BW, BH - 4);
        g.rect(-halfW + 1, -halfH + 1, BW - 2, BH - 2);
        g.fill();

        const left = -halfW + PAD;
        let top = halfH - PAD;                        // y 向下累加（cocos 内用 y 减）
        // 标题行
        const titleCy = top - LH / 2;
        this.tipTitleIcon.node.setPosition(left + 5, titleCy, 0);
        const tl = this.tipTitle;
        tl.node.setPosition(left + TITLE_ADV + tl.node.getComponent(UITransform)!.width / 2, titleCy, 0);
        top -= LH + 4;                                // titleSpacing
        // 分隔线（thinSep：padBefore 1 + 1px + padAfter 2 + tail 1）
        const sepY = top - 1;
        g.strokeColor = new Color(51, 51, 51, 255);   // boxBorder #333333
        g.lineWidth = 1;
        g.moveTo(-halfW + PAD, sepY);
        g.lineTo(halfW - PAD, sepY);
        g.stroke();
        top -= 5;
        // 属性行
        for (let i = 0; i < 4; i++) {
            const rowCy = top - LH / 2;
            this.tipStatIcons[i].node.setPosition(left + 5, rowCy, 0);
            const vl = this.tipStatVals[i];
            vl.node.setPosition(left + STAT_ADV + vl.node.getComponent(UITransform)!.width / 2, rowCy, 0);
            top -= LH + 5;                            // lineSpacing
        }
        // 星星：3 槽、填充数 = rank（tooltip.lua 4555-4610），居中
        const maxStars = 3;
        const rNow = Math.max(1, Math.min(maxStars, Math.floor(Number(ru.rank) || 1)));
        const totalStarsW = maxStars * STAR_PX + (maxStars - 1) * STAR_GAP;
        const sx0 = -totalStarsW / 2;
        const sy0 = top - STAR_GAP_Y - STAR_PX;
        for (let s = 0; s < maxStars; s++) {
            const filled = s < rNow;
            g.fillColor = new Color(255, 255, 255, filled ? 255 : Math.round(255 * 0.22));
            const bx = sx0 + s * (STAR_PX + STAR_GAP);
            for (let yy = 0; yy < 7; yy++) {
                for (let xx = 0; xx < 7; xx++) {
                    if (UnitTooltipView.TIP_STAR[yy][xx] === 1) {
                        g.rect(bx + xx - halfW, sy0 + (6 - yy) - halfH, 1, 1);
                    }
                }
            }
        }
        g.fill();
    }
}
