/**
 * 环境微动画（复刻原版 main.lua love.draw 云层滚动 + config.lua headIdle / ropeMotion）：
 * 战场云层 UV 窗口无缝平铺、怪物头 idle 呼吸、主绳 sway；只算偏移，落位统一交给 jackpot.applyShake。
 */
import { Rect, Sprite, SpriteFrame, Texture2D, resources } from 'cc';
import type { Main } from '../Main';

// 云层：原版 speedPx=4；纹理 380x130 左右半完全相同，190 宽窗口滑动即无缝平铺
const CLOUD_SPEED_PX = 4;
const CLOUD_W = 190, CLOUD_H = 130;

export class AmbientView {
    // 云层：单节点固定在战场框内，靠 SpriteFrame.rect 的 UV 窗口滚动（原版 setScissor 等价，不会溢出）
    private cloudSprite: Sprite | null = null;
    private cloudFrame: SpriteFrame | null = null;
    private cloudOffset = 0;

    // 环境微动画（原版 headIdle / ropeMotion）：按虚拟像素偏移，基准坐标见 jackpot.basePos
    ambientTime = 0;
    /** 环境微动画产生的 Y 偏移（呼吸 / 摆绳），由 jackpot.applyShake 统一落位 */
    headBreathY = 0;
    ropeSwayY = 0;

    private machineNodes: string[] = ['slotbackground', 'slotleftbackground', 'slotshadow'];
    private slotShakeBaseY: Record<string, number> = {};

    constructor(private readonly main: Main) {}

    /** 缓存整机节点基准 Y（旋转中垂直抖动用，spinImpact 不在这里，走 Content 通道） */
    build(): void {
        for (let i = 0; i < this.machineNodes.length; i++) {
            const nm = this.machineNodes[i];
            if (this.main.layerMap[nm]) this.slotShakeBaseY[nm] = this.main.layerMap[nm].node.getPosition().y;
        }
    }

    /** 绑定战场云层节点（单节点 UV 窗口滚动） */
    bindClouds(sp: Sprite): void {
        this.cloudSprite = sp;
    }

    /** 云层：1.png 左半 quad(0,0,190,130)，双份共用同一 SpriteFrame */
    loadAssets(): void {
        resources.load('textures/battlefield/bf1/spriteFrame', SpriteFrame, (err, f) => {
            if (!err && f && f.texture) {
                f.texture.setFilters(Texture2D.Filter.NEAREST, Texture2D.Filter.NEAREST);
                const cloudSf = new SpriteFrame();
                cloudSf.texture = f.texture;
                cloudSf.rect = new Rect(0, 0, CLOUD_W, CLOUD_H);
                this.cloudFrame = cloudSf;
                if (this.cloudSprite) this.cloudSprite.spriteFrame = cloudSf;
            }
        });
    }

    /** 每帧：云层滚动 + 怪物头 idle 呼吸 + 绳子 sway */
    update(dt: number): void {
        this.cloudOffset = (this.cloudOffset + dt * CLOUD_SPEED_PX) % CLOUD_W;
        if (this.cloudFrame) {
            this.cloudFrame.rect = new Rect(Math.floor(this.cloudOffset), 0, CLOUD_W, CLOUD_H);
        }

        // 环境微动画：怪物头 idle 呼吸 + 绳子 sway
        // 原版 config.lua headIdle = { ampPx=1, freq=0.5 }；ropeMotion = { amplitudePx=2, periodSec=4, phaseStep=0.8 }
        // 主绳 index=0 → phase=basePhase(0.0)。偏移按虚拟像素整量化，与 1.5x 缩放下的像素感一致。
        this.ambientTime += dt;
        {
            const headAmp = 1, headFreq = 0.5;
            const ropeAmp = 2, ropePeriod = 4.0, ropePhase = 0.0;
            // 只算偏移，落位统一交给 jackpot.applyShake（JACKPOT 抖动也在这里叠加）
            this.headBreathY = Math.round(headAmp * Math.sin(2 * Math.PI * headFreq * this.ambientTime));
            this.ropeSwayY = Math.round(ropeAmp * Math.sin((2 * Math.PI / ropePeriod) * this.ambientTime + ropePhase));
        }
    }
}
