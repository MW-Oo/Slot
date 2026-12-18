/**
 * 全局后期（src/game/postprocess_v4.lua）：主相机渲染到 RenderTexture，
 * 再由 PostCamera 把 RT 作为全屏 quad 走一遍 v4 shader（整屏暖色 + 中心提亮暗角 + 动态颗粒）。
 */
import {
    Camera, Color, EffectAsset, Material, Node, RenderTexture, Sprite, SpriteFrame, UITransform,
    resources, view,
} from 'cc';
import type { Main } from '../Main';

// 后期专用层：主相机（DEFAULT|UI_2D|IGNORE_RAYCAST）不含这一位，看不到全屏 quad，避免自采样。
const POST_LAYER = 1 << 19;

export class PostProcessView {
    private postRT: RenderTexture | null = null;
    private postMainCam: Camera | null = null;
    private postCamera: Camera | null = null;
    private postQuad: Node | null = null;
    private postFrame: SpriteFrame | null = null;
    postQuadW = 0;
    postQuadH = 0;

    constructor(private readonly main: Main) {}

    /**
     * 原版每帧把 masterCanvas（窗口物理尺寸）整屏过一次 v4 shader：极轻暖色 tint、
     * 中心 ~0.995 / 四角 0.85 的软暗角、动态颗粒（±0.01）。
     * 这里用 RenderTexture 复刻：主相机渲染到 RT，PostCamera（priority 更高）把 RT 当成全屏
     * quad，用 effects/postprocess-v4.effect 采样后输出到屏幕。
     */
    setup(): void {
        const camNode = this.main.node.getChildByName('Camera');
        const mainCam = camNode ? camNode.getComponent(Camera) : null;
        if (!mainCam) return;
        this.postMainCam = mainCam;

        const frame = new SpriteFrame();
        frame.packable = false;      // RT 不能被动态合图收走
        this.postFrame = frame;

        // 全屏 quad：挂在 Canvas 下居中，尺寸 = visibleRect（layout 里同步）
        const quad = new Node('PostQuad');
        quad.layer = POST_LAYER;
        this.main.node.addChild(quad);
        quad.setPosition(0, 0, 0);
        quad.addComponent(UITransform).setAnchorPoint(0.5, 0.5);
        const sp = quad.addComponent(Sprite);
        sp.sizeMode = Sprite.SizeMode.CUSTOM;
        this.postQuad = quad;

        // 后期相机：与主相机同位（Canvas 中心 z=1000），铺满屏幕。
        // 注意 visibility 必须带上主相机的层：主相机渲染到 RT 后 window 没有 swapchain，
        // 引擎 UITransform.hitTest 会跳过它（ui-transform.ts 里 `camera.window && !swapchain` 分支），
        // 只认这个带 swapchain 的相机，否则全屏 UI 点击/拖拽全部失效。
        // 多出来的重复绘制被最后绘制的全屏 quad 完全盖住（quad 是 Canvas 的最后一个子节点）。
        const postNode = new Node('PostCamera');
        postNode.layer = POST_LAYER;
        this.main.node.addChild(postNode);
        postNode.setPosition(0, 0, 1000);
        const pc = postNode.addComponent(Camera);
        pc.projection = Camera.ProjectionType.ORTHO;
        pc.priority = mainCam.priority + 1;
        pc.visibility = mainCam.visibility | POST_LAYER;
        pc.near = 0;
        pc.far = 2000;
        pc.clearFlags = Camera.ClearFlag.SOLID_COLOR;
        pc.clearColor = new Color(20, 15, 22, 255);   // 与主相机清屏色一致
        this.postCamera = pc;

        this.layout();   // 建 RT 并挂到主相机 / spriteFrame
        sp.spriteFrame = frame;

        resources.load('effects/postprocess-v4', EffectAsset, (err, eff) => {
            if (err || !eff || !this.postQuad || !this.postQuad.isValid) return;
            const mat = new Material();
            mat.initialize({ effectAsset: eff });
            const spr = this.postQuad.getComponent(Sprite);
            if (spr) spr.customMaterial = mat;
        });
    }

    /** RT（屏幕像素）/ 全屏 quad（visibleRect）/ 后期相机 orthoHeight 同步；尺寸没变直接返回 */
    layout(): void {
        const vs = view.getVisibleSize();
        const w = Math.max(1, vs.width);
        const h = Math.max(1, vs.height);
        const px = view.getVisibleSizeInPixel();
        const rw = Math.max(1, Math.round(px.width));
        const rh = Math.max(1, Math.round(px.height));
        if (this.postRT && this.postRT.width === rw && this.postRT.height === rh
            && w === this.postQuadW && h === this.postQuadH) return;

        this.postQuadW = w;
        this.postQuadH = h;
        if (this.postQuad) {
            const ut = this.postQuad.getComponent(UITransform);
            if (ut) ut.setContentSize(w, h);
        }
        if (this.postCamera) this.postCamera.orthoHeight = h / 2;

        // 原版 masterCanvas = 窗口物理尺寸：RT 直接取屏幕像素，清晰度与原版一致
        if (!this.postRT || this.postRT.width !== rw || this.postRT.height !== rh) {
            const rt = new RenderTexture();
            rt.reset({ width: rw, height: rh });
            this.postRT = rt;
            if (this.postMainCam) this.postMainCam.targetTexture = rt;
            // 换贴图对象才会触发 SpriteFrame 重算 rect / uv（同一对象 reset 不会刷新）
            if (this.postFrame) this.postFrame.texture = rt;
        }
    }
}
