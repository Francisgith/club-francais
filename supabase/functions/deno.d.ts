// Déclarations de types ambiantes pour l'environnement Deno dans les Edge Functions Supabase.
// Permet d'éviter les lignes rouges dans les éditeurs n'ayant pas activé l'extension Deno.

declare namespace Deno {
  export interface Env {
    get(key: string): string | undefined;
    set(key: string, value: string): void;
    delete(key: string): void;
    has(key: string): boolean;
    toObject(): Record<string, string>;
  }

  export const env: Env;

  export interface ServeOptions {
    port?: number;
    hostname?: string;
    signal?: AbortSignal;
    onError?: (error: unknown) => Response | Promise<Response>;
    onListen?: (params: { hostname: string; port: number }) => void;
  }

  export type ServeHandler = (
    request: Request,
    info?: { remoteAddr?: { transport: 'tcp' | 'udp'; hostname: string; port: number } }
  ) => Response | Promise<Response>;

  export function serve(handler: ServeHandler): void;
  export function serve(options: ServeOptions, handler: ServeHandler): void;
}

declare const crypto: {
  subtle: { digest(algorithm: string, data: ArrayBuffer | ArrayBufferView): Promise<ArrayBuffer> };
  randomUUID(): string;
};

interface AbortSignal {
  timeout(ms: number): AbortSignal;
}


