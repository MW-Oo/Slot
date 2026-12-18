/**
 * 视图层公共布局常量（原版 layout.lua：虚拟屏 640x360）。
 * Content 节点按 640x360 设计，运行时整体等比放大居中。
 */
export const LUA_W = 640;
export const LUA_H = 360;

/** 原版坐标（左上原点，y 向下）→ Cocos 局部坐标（中心原点，y 向上） */
export function luaPos(lx: number, ly: number): { x: number; y: number } {
    return { x: lx - LUA_W / 2, y: LUA_H / 2 - ly };
}
