/**
 * 种子化随机数发生器。
 * 语义对齐 LÖVE / Lua 的 math.random：
 *   next()          -> [0,1) 浮点
 *   int(n)          -> 整数 [1,n]
 *   range(a,b)      -> 整数 [a,b]
 * 默认用 mulberry32；传入相同 seed 可复现（用于测试 / 旧档回放）。
 */

export class RNG {
    private state: number;

    constructor(seed?: number) {
        // 0 也是合法 seed；未提供则取时间
        this.state = (seed === undefined ? (Date.now() >>> 0) : (seed >>> 0)) || 1;
    }

    /** [0,1) 浮点 */
    next(): number {
        let t = (this.state += 0x6d2b79f5);
        t = Math.imul(t ^ (t >>> 15), t | 1);
        t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    }

    /** 整数 [1,n] */
    int(n: number): number {
        return 1 + Math.floor(this.next() * n);
    }

    /** 整数 [a,b] */
    range(a: number, b: number): number {
        return a + Math.floor(this.next() * (b - a + 1));
    }

    /** 浮点 [a,b) */
    float(a: number, b: number): number {
        return a + this.next() * (b - a);
    }

    /** 按权重表抽取 key；weights: { key: number }，权重会自动归一化 */
    weightedPick(weights: Record<string, number>, order?: string[]): string {
        const keys = order ?? Object.keys(weights);
        const choices: { key: string; w: number }[] = [];
        let sum = 0;
        for (const k of keys) {
            const w = Number(weights[k]) || 0;
            if (w > 0) {
                choices.push({ key: k, w });
                sum += w;
            }
        }
        if (sum <= 1e-12 || choices.length === 0) {
            return keys[Math.floor(this.next() * keys.length)];
        }
        let r = this.next() * sum;
        for (const it of choices) {
            if (r < it.w) return it.key;
            r -= it.w;
        }
        return choices[choices.length - 1].key;
    }
}
