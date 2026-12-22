export function spawn(path: string, args: string[], cwd: string, logPath: string): number;
export function callGoHello(libPath: string): string;
export function goServe(libPath: string, port: number): string;
export function axonHubStart(libPath: string, dataDir: string, port: number, importUrl: string): string;
