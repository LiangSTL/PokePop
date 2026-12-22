import type { IncomingMessage, ServerResponse } from "node:http";
export type Store = Record<string, (...args: any[]) => Promise<any>>;
export function memoryStore(): Store;
export function postgresStore(pool: { query: (text: string, values?: unknown[]) => Promise<{ rows: any[] }> }): Store;
export function createRelay(options?: { store?: Store; base?: string; publicURL?: string; log?: (...a: unknown[]) => void }):
  ((req: IncomingMessage, res: ServerResponse, next?: () => void) => Promise<void>) & { close(): Promise<void> };
