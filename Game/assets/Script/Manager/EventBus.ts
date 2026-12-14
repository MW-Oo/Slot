/**
 * 极简事件总线（Manager 层统一分发）。
 * 子模块直接订阅，不经主类转发（遵循开发规范）。
 */

export type GameEventType =
    | 'spinStart'
    | 'spinEnd'
    | 'win'
    | 'nudge'
    | 'coinsChanged'
    | 'waveChanged';

type Handler = (payload?: any) => void;

class EventBus {
    private map: Map<GameEventType, Set<Handler>> = new Map();

    on(type: GameEventType, fn: Handler): void {
        if (!this.map.has(type)) this.map.set(type, new Set());
        this.map.get(type)!.add(fn);
    }

    off(type: GameEventType, fn: Handler): void {
        this.map.get(type)?.delete(fn);
    }

    emit(type: GameEventType, payload?: any): void {
        this.map.get(type)?.forEach((fn) => fn(payload));
    }
}

export const eventBus = new EventBus();
