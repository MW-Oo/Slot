/**
 * 火焰人按钮（复刻原版 main.lua 19207 fireman 按钮）：点击切换吸收模式。
 * 序列帧 sheet 20x20/格，行 1=offidle 2=on 3=onidle 4=off；节点构建 / 场景节点等公共服务由宿主 Main 提供。
 */
import { Graphics, Node, Rect, Sprite, SpriteFrame, Texture2D, resources } from 'cc';
import type { Main } from '../Main';

// 火焰人（吸收模式按钮）在 Battlefield 局部坐标的位置：原版 ui.fireman
// anchor=battlefield-bottom-left / offsetX=16 / offsetY=-200，20x20 帧 ×2 = 40x40。
const FIREMAN_X = -154, FIREMAN_Y = 90;

export class FiremanButton {
    sprite: Sprite | null = null;
    frames: SpriteFrame[][] = [];            // [row][frame]，1-based 行：1=offidle 2=on 3=onidle 4=off
    anim = { name: 'offidle', t: 0, frame: 0 };

    constructor(private readonly main: Main) {}

    /** 火焰人按钮（原版 main.lua 19207 fireman）：点击切换吸收模式 */
    build(): void {
        const bf = this.main.battlefieldNode;
        if (!bf) return;
        const n = this.main.makeUINode(bf, 'fireman', 40, 40, FIREMAN_X, FIREMAN_Y);
        const sp = n.addComponent(Sprite);
        sp.type = Sprite.Type.SIMPLE;
        sp.sizeMode = Sprite.SizeMode.CUSTOM;
        this.sprite = sp;
        n.on(Node.EventType.TOUCH_END, (e: any) => {
            if (e) e.propagationStopped = true;
            this.main.absorb.toggleMode();
        });
        resources.load('textures/orig/background/mainbackground/fireman/spriteFrame',
            SpriteFrame, (err, f) => {
                if (err || !f || !f.texture) return;
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                this.frames = [];
                const rows = Math.max(1, Math.floor(f.texture.height / 20));
                const cols = Math.max(1, Math.floor(f.texture.width / 20));
                for (let r = 0; r < rows; r++) {
                    const row: SpriteFrame[] = [];
                    for (let c = 0; c < cols; c++) {
                        const sf = new SpriteFrame();
                        sf.texture = f.texture;
                        sf.rect = new Rect(c * 20, r * 20, 20, 20);
                        row.push(sf);
                    }
                    this.frames.push(row);
                }
                this.setAnim('offidle');
            });
        // 吸收模式边框（紫色呼吸描边，原版 config.lua ui.battle.absorb）
        const gn = this.main.makeUINode(this.main.content as Node, 'absorbBorder', 1, 1, 0, 0);
        this.main.absorb.borderGfx = gn.addComponent(Graphics);
        gn.setSiblingIndex(bf.getSiblingIndex());
    }

    setAnim(name: string): void {
        this.anim.name = name;
        this.anim.t = 0;
        this.anim.frame = 0;
        this.applyFrame();
    }

    /** 每帧推进序列帧：on/off 0.10s（一次性），onidle 0.12s 循环，offidle 单帧 */
    tick(dt: number): void {
        if (this.frames.length === 0) return;
        const a = this.anim;
        const spd = a.name === 'onidle' ? 0.12 : 0.10;
        a.t += dt;
        if (a.t < spd) return;
        a.t = 0;
        const loop = a.name === 'onidle';
        a.frame++;
        // 关键：offidle 只有 1 帧（sheet 同排其余格子是透明的），
        // 若按整排 5 格循环会「亮一下灭一下」→ 只按真实帧数推进。
        const count = this.frameCount(a.name);
        if (a.frame >= count) {
            if (loop) a.frame = 0;
            else if (a.name === 'on') { this.setAnim('onidle'); return; }
            else if (a.name === 'off') { this.setAnim('offidle'); return; }
            else a.frame = 0;
        }
        this.applyFrame();
    }

    /** 每个动作的真实帧数（sheet 一行 5 格，但 offidle 只有 1 帧有效，其余格子是透明的） */
    private frameCount(name: string): number {
        if (name === 'offidle') return 1;
        const rowIdx = name === 'on' ? 1 : name === 'onidle' ? 2 : name === 'off' ? 3 : 0;
        return Math.max(1, Math.min(5, (this.frames[rowIdx] || []).length || 1));
    }

    applyFrame(): void {
        if (!this.sprite) return;
        // 行：1=offidle 2=on 3=onidle 4=off（1-based 原版定义 → 数组 0-based）
        const rowIdx = this.anim.name === 'on' ? 1
            : this.anim.name === 'onidle' ? 2
                : this.anim.name === 'off' ? 3 : 0;
        const row = this.frames[rowIdx];
        if (!row || row.length === 0) return;
        const count = this.frameCount(this.anim.name);
        const f = row[Math.min(this.anim.frame, count - 1)];
        if (f) this.sprite.spriteFrame = f;
    }
}
