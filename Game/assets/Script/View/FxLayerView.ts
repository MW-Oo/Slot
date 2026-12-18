/**
 * 表现层 FX 层（复刻原版 love.draw 的表现层合成：战斗飘字 / 中奖彩带 / 单位阴影 /
 * 血条 / 投射物 / 暗角 / 长按说明）。
 * 纯数据状态机在 Game/Systems/FxSystem.ts，本类只做「状态 → FxLayer 场景节点」的单向映射；
 * 渲染载体（节点树 / 尺寸 / 颜色）全部由宿主 Main 的 bindFxUI() 从 main.scene 绑定，
 * 绝不 new Node / addComponent 拼 UI。
 */
import { Color, Graphics, Label, Node, Sprite } from 'cc';
import type { Main } from '../Main';
import { LUA_W, LUA_H } from './Layout';
import { fxSystem, FX_FLOAT_SLOTS } from '../Game/Systems/FxSystem';
import type { FxShadow } from '../Game/Systems/FxSystem';
import { HPBAR_W, HPBAR_H, HPBAR_INSET } from './BattlefieldView';
import { BATTLE_W } from '../Game/Battle/WaveFactory';
import { gameManager } from '../Manager/GameManager';
import { enemyDisplayName, t } from '../Model/Language';

/** _colorForFrac：>60% 绿 / >30% 黄 / 其余红（render.lua 8086-8094 的 0~255 换算） */
function hpBarColor(frac: number): Color {
    if (frac > 0.6) return new Color(106, 210, 138, 255);
    if (frac > 0.3) return new Color(227, 198, 90, 255);
    return new Color(215, 107, 123, 255);
}

export class FxLayerView {
    // ---- 表现层（第 7 轮）：全部载体来自 main.scene 的 FxLayer，代码只改属性 ----
    fxGfx: Graphics | null = null;
    fxFlashSprite: Sprite | null = null;
    fxFloatNodes: Node[] = [];
    fxFloatLabels: Label[] = [];
    fxTooltipNode: Node | null = null;
    fxTooltipTitle: Label | null = null;
    fxTooltipBody: Label | null = null;
    /** boss 血条名称（render.lua 9550-9568：条上方白字 + gap 10；条身由 renderFxGraphics 画） */
    bossBarLabel: Label | null = null;
    /** 上次写过的 tooltip key：避免每帧重写 Label.string 触发重排 */
    lastTooltipKey = '';

    constructor(private readonly main: Main) {}

    /**
     * 表现层每帧：推进纯逻辑状态 → 单向映射到 FxLayer 场景节点。
     * 不 new Node / addComponent；Graphics 每帧 clear() 后重画阴影、彩带与暗角。
     */
    update(dt: number): void {
        const main = this.main;
        fxSystem.update(dt);

        // 1) 屏幕震动：只平移 Content（FxLayer 是其子节点，会一起抖），静止时归零
        //    spinImpact（旋转启动整屏冲击）+ winScreen（中奖整屏微震）叠加在 fxSystem 战斗震动之上，三者共存不互相覆盖
        if (main.content) main.content.setPosition(
            fxSystem.shakeX + main.reel.impactX + main.reel.screenX,
            fxSystem.shakeY + main.reel.impactY + main.reel.screenY, 0);

        // 2) 金币数字跳动 + 缩放脉冲
        main.hud.coinsLabel.string = fxSystem.coinText();
        const cp = 1 + fxSystem.coinPop * 0.28;
        main.hud.coinsLabel.node.setScale(cp, cp, 1);

        // 3) 全屏闪光
        if (this.fxFlashSprite) {
            const a = Math.round(255 * fxSystem.flashA);
            const on = a > 0;
            this.fxFlashSprite.node.active = on;
            if (on) {
                this.fxFlashSprite.color = new Color(
                    fxSystem.flashR, fxSystem.flashG, fxSystem.flashB, a);
            }
        }

        // 4) 飘字：12 个固定 Label 槽位
        for (let i = 0; i < FX_FLOAT_SLOTS; i++) {
            const f = fxSystem.floats[i];
            const n = this.fxFloatNodes[i];
            const lb = this.fxFloatLabels[i];
            if (!n || !lb) continue;
            if (!f || !f.active) { if (n.active) n.active = false; continue; }
            if (!n.active) n.active = true;
            n.setPosition(f.x, f.y, 0);
            const s = f.scale;
            n.setScale(s, s, 1);
            lb.string = f.text;
            const alpha = Math.round(255 * fxSystem.floatAlpha(f));
            lb.color = new Color(f.r, f.g, f.b, alpha);
        }

        // 5) 单位阴影：从当前可见槽位采集，Battlefield 局部坐标 → Content 坐标
        this.collectShadows();
        this.renderFxGraphics();

        // 6) 长按 tooltip
        this.renderFxTooltip();
    }

    /** 单位脚下椭圆阴影（原版 render.lua 的 unit shadow，用 Graphics.ellipse 近似） */
    collectShadows(): void {
        const main = this.main;
        // FxLayer 是 Content 的最后一个子节点，渲染在所有模态面板之上；
        // 面板（结算/波间/商店等）打开时若继续画阴影，暗色椭圆会叠在面板上
        //（用户报告「战斗结束后影子的显示在界面上方」）→ 打开面板期间停画。
        if (main.activePanel) {
            fxSystem.setShadows([]);
            if (main.battlefield.unitShadowGfx) main.battlefield.unitShadowGfx.clear();
            return;
        }
        const out: FxShadow[] = [];
        for (let i = 0; i < main.battlefield.allySlots.length; i++) {
            const s = main.battlefield.allySlots[i];
            if (!s.node.active) continue;
            if (s.sp && s.sp.color.a < 200) continue;   // 死亡淡出中不再投影
            const p = s.node.getPosition();
            out.push({
                x: main.bfOrigin.x + p.x,
                y: main.bfOrigin.y + p.y - 27,
                rx: 20, ry: 6, alpha: 0.85,
            });
        }
        for (let i = 0; i < main.battlefield.enemySlots.length; i++) {
            const s = main.battlefield.enemySlots[i];
            if (!s.node.active) continue;
            if (s.sp && s.sp.color.a < 200) continue;   // 战死淡出中的敌人不留影子
            const p = s.node.getPosition();
            out.push({
                x: main.bfOrigin.x + p.x,
                y: main.bfOrigin.y + p.y - 27,
                rx: 18, ry: 5.5, alpha: 0.8,
            });
        }
        fxSystem.setShadows(out);
        // 影子画在同父节点（Battlefield）的独立图层，坐标转成战场局部：保证在角色之下
        const sg = main.battlefield.unitShadowGfx;
        if (sg) {
            sg.clear();
            const ox = main.bfOrigin ? main.bfOrigin.x : 0;
            const oy = main.bfOrigin ? main.bfOrigin.y : 0;
            for (let i = 0; i < out.length; i++) {
                const s = out[i];
                sg.fillColor = new Color(12, 8, 18, Math.round(95 * s.alpha));
                sg.ellipse(s.x - ox, s.y - oy, s.rx, s.ry);
                sg.fill();
            }
        }
    }

    private renderFxGraphics(): void {
        const main = this.main;
        const g = this.fxGfx;
        if (!g) return;
        g.clear();


        // a2) 战斗单位血条（ui/render.lua _drawBar：20x4、前景内缩 1px、三档色、背景 α0.6）
        const bars = main.battlefield.hpBars;
        for (let i = 0; i < bars.length; i++) {
            const b = bars[i];
            g.fillColor = new Color(34, 34, 34, 153);
            g.rect(b.x, b.y, HPBAR_W, HPBAR_H);
            g.fill();
            const fw = Math.max(0, Math.round(HPBAR_W * b.frac));
            if (fw > HPBAR_INSET * 2) {
                g.fillColor = hpBarColor(b.frac);
                g.rect(b.x + HPBAR_INSET, b.y + HPBAR_INSET,
                    fw - HPBAR_INSET * 2, HPBAR_H - HPBAR_INSET * 2);
                g.fill();
            }
        }

        // a3) 空中投射物：远程箭矢（沿飞行方向的短线） / Boss 弹道（更粗更亮）。
        // 高度基准与单位一致（原版投射物按单位中心 (x,y) 绘制，不加额外的抬高偏移）。
        const prs = main.battlefield.simProjectiles;
        for (let i = 0; i < prs.length; i++) {
            const pr = prs[i];
            const v = main.battlefield.simToView(pr.x, pr.y);
            const px = main.bfOrigin.x + v.cx;
            const py = main.bfOrigin.y + v.cy;
            if (pr.kind === 1) {
                g.fillColor = new Color(255, 180, 90, 255);
                g.circle(px, py, 3.5);
                g.fill();
                continue;
            }
            // 方向：用上一帧的投射物位置（sim 坐标）反推，缺少历史时按水平向右处理
            const prev = main.battlefield.projTrail[String(pr.id)];
            let dx = 1, dy = 0;
            if (prev) {
                const pv = main.battlefield.simToView(prev.x, prev.y);
                let ex = v.cx - pv.cx;
                let ey = v.cy - pv.cy;
                const len = Math.sqrt(ex * ex + ey * ey);
                if (len > 0.01) { dx = ex / len; dy = ey / len; }
            }
            // 对齐原版 stinger_needle / HumanArrow 渲染（render.lua 8693-8719）：
            // 杆线沿飞行方向、深绿箭头三角在飞行前端，尾部留白杆。
            const L = 11;
            const tipX = px + dx * L * 0.55, tipY = py + dy * L * 0.55;
            const tailX = px - dx * L * 0.45, tailY = py - dy * L * 0.45;
            const nx = -dy, ny = dx;
            g.fillColor = new Color(56, 107, 41, 255);      // (0.22,0.42,0.16) 箭头
            g.moveTo(tipX, tipY);
            g.lineTo(tailX + nx * 1.6, tailY + ny * 1.6);
            g.lineTo(tailX - nx * 1.6, tailY - ny * 1.6);
            g.close();
            g.fill();
            g.lineWidth = 1;
            g.strokeColor = new Color(219, 224, 211, 255);  // (0.86,0.88,0.83) 白杆
            g.moveTo(tailX, tailY);
            g.lineTo(tipX - dx * 2, tipY - dy * 2);
            g.stroke();
        }

        // 投射物历史位置（下一帧算飞行方向用）；不在本帧列表里的直接清掉
        const seen: Record<string, boolean> = {};
        for (let i = 0; i < prs.length; i++) {
            const pr = prs[i];
            const k = String(pr.id);
            seen[k] = true;
            main.battlefield.projTrail[k] = { x: pr.x, y: pr.y };
        }
        for (const k in main.battlefield.projTrail) {
            if (!seen[k]) delete main.battlefield.projTrail[k];
        }

        // a4) boss 血条（render.lua _drawBattlefieldBossHpOverlay 9494-9573）：
        // 【用户需求改版】boss 波开战立即显示（去掉 waveLabel 5s 延迟），位置下移避免顶到战场边。
        // 长条 228x8 居中于战场上部，底 (26,26,26,0.70) / 红填充 / 名称在条上方 gap 10。
        {
            const showBoss = main.simActive && (gameManager.wave % 10) === 0 && main.bossBarMax > 0;
            if (this.bossBarLabel) this.bossBarLabel.node.active = showBoss;
            if (showBoss) {
                const W = Math.max(60, Math.floor(BATTLE_W * 0.60 + 0.5));   // area.w*0.60 = 228
                const H = 8;
                const cx = main.bfOrigin.x;
                const cy = main.bfOrigin.y + 95;    // 原版按 area 顶部下 10px；用户反馈过高，下移到 35px
                const frac = Math.max(0, Math.min(1, main.bossBarHp / main.bossBarMax));
                g.fillColor = new Color(26, 26, 26, 178);
                g.rect(cx - W / 2, cy - H / 2, W, H);
                g.fill();
                const fw = Math.max(0, Math.floor(W * frac + 0.5));
                if (fw > 2) {
                    g.fillColor = new Color(255, 0, 0, 255);
                    g.rect(cx - W / 2 + 1, cy - H / 2 + 1, fw - 2, H - 2);
                    g.fill();
                }
                this.bossBarLabel.node.setPosition(cx, cy + H / 2 + 12, 0);
                this.bossBarLabel.string = enemyDisplayName(main.bossBarKind);
            }
        }

        // a5) 【用户需求改版】战备倒计时红环已随倒计时一并移除（不再自动开战）。

        // b) 中奖彩带：翻滚用小矩形的长宽变化近似（Graphics.fillRect 不带旋转）
        const ps = fxSystem.particles;
        for (let i = 0; i < ps.length; i++) {
            const p = ps[i];
            if (!p.active) continue;
            const a = fxSystem.particleAlpha(p);
            const sz = fxSystem.particleSize(p);
            g.fillColor = new Color(p.r, p.g, p.b, Math.round(255 * a));
            g.fillRect(p.x - sz.w / 2, p.y - sz.h / 2, sz.w, sz.h);
        }

        // c0) 常驻微暗角（postprocess_v4 VIGNETTE_INTENSITY=0.15，全屏常驻，平滑径向渐变）
        //     原版对整屏做后处理：边框最暗（≈15%），向中心平滑升至 ≈1%。与受击红闪独立叠加。
        {
            const halfW = LUA_W / 2, halfH = LUA_H / 2;
            const maxInset = Math.min(halfW, halfH);
            const step = 3;
            const ringsD = Math.floor(maxInset / step);
            const baseA = 38;   // 0.15 * 255
            for (let k = 0; k < ringsD; k++) {
                const inset = k * step;
                const t = step;
                const x = -halfW + inset;
                const y = -halfH + inset;
                const w = LUA_W - 2 * inset;
                const h = LUA_H - 2 * inset;
                if (w <= 2 * t || h <= 2 * t) continue;
                // vig = sqrt(15 * sx*(1-sx)*sy*(1-sy))，取环形上最暗代表点（边中点 / 角）使角更暗
                const syE = halfH > 0 ? inset / halfH : 1;
                const vigEdge = Math.sqrt(Math.max(0, 15 * 0.25 * syE * (1 - syE)));
                const sxC = LUA_W > 0 ? inset / LUA_W : 1;
                const syC = halfH > 0 ? inset / halfH : 1;
                const vigCorner = Math.sqrt(Math.max(0, 15 * sxC * (1 - sxC) * syC * (1 - syC)));
                const vig = Math.min(vigEdge, vigCorner);
                const a = Math.round(baseA * (1 - vig));
                if (a <= 0) continue;
                g.fillColor = new Color(8, 6, 12, a);
                g.fillRect(x, y, w, t);                     // 上边框
                g.fillRect(x, y + h - t, w, t);             // 下边框
                g.fillRect(x, y + t, t, h - 2 * t);         // 左边框（中段，避开角落）
                g.fillRect(x + w - t, y + t, t, h - 2 * t); // 右边框（中段，避开角落）
            }
        }

        // c) 受击暗角：平滑径向渐变（多层矩形环无重叠平铺，近似后处理 v4 的 vignette）
        //    原版 6 圈硬边（t=8）可见带状分层；改为细环（step=2）+ 幂次衰减消除硬边。
        const v = fxSystem.vignette;
        if (v > 0) {
            const halfW = LUA_W / 2, halfH = LUA_H / 2;
            const maxInset = 60;        // 暗角向内厚度（与原 6×8=48 接近）
            const step = 2;             // 每环 2px，足够平滑
            const rings = Math.floor(maxInset / step);
            for (let k = 0; k < rings; k++) {
                const inset = k * step;
                const t = step;
                const x = -halfW + inset;
                const y = -halfH + inset;
                const w = LUA_W - 2 * inset;
                const h = LUA_H - 2 * inset;
                // 归一化距离：inset=0 在边缘（最暗），inset=maxInset 在中心（透明）
                const dn = inset / maxInset;
                const fall = (1 - dn) * (1 - dn);   // 平滑幂次衰减
                const a = Math.round(48 * v * fall);
                if (a <= 0) continue;
                g.fillColor = new Color(120, 20, 26, a);
                g.fillRect(x, y, w, t);                     // 上边框
                g.fillRect(x, y + h - t, w, t);             // 下边框
                g.fillRect(x, y + t, t, h - 2 * t);         // 左边框（中段，避开角落）
                g.fillRect(x + w - t, y + t, t, h - 2 * t); // 右边框（中段，避开角落）
            }
        }
    }

    private renderFxTooltip(): void {
        if (!this.fxTooltipNode || !this.fxTooltipTitle || !this.fxTooltipBody) return;
        const key = fxSystem.tooltipKey;
        const info = fxSystem.tooltip();
        const on = !!info;
        if (this.fxTooltipNode.active !== on) this.fxTooltipNode.active = on;
        if (!on) { this.lastTooltipKey = ''; return; }
        // 避免每帧重写 Label.string 触发重排
        if (this.lastTooltipKey !== key) {
            this.lastTooltipKey = key;
            this.fxTooltipTitle.string = t(info!.title);
            this.fxTooltipBody.string = t(info!.body);
        }
        // 卡片跟随长按节点，并夹在 640x360 内容区内
        const w = 216, h = 64;
        let x = fxSystem.tooltipX;
        let y = fxSystem.tooltipY + 44;
        x = Math.max(-LUA_W / 2 + w / 2 + 4, Math.min(LUA_W / 2 - w / 2 - 4, x));
        y = Math.max(-LUA_H / 2 + h / 2 + 4, Math.min(LUA_H / 2 - h / 2 - 4, y));
        this.fxTooltipNode.setPosition(x, y, 0);
    }
}
