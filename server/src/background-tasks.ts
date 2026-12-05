/**
 * Tracks detached periodic work (world events, invasions, persistence, ...) so shutdown can
 * stop scheduling new runs and wait for in-flight runs before the database pool is closed.
 * Clearing an interval does not cancel an async callback that is already running (#211).
 */
export class BackgroundTaskTracker {
  private readonly tasks = new Set<Promise<void>>();
  private closed = false;

  constructor(private readonly onError: (event: string, error: unknown) => void) {}

  get size(): number {
    return this.tasks.size;
  }

  get isClosed(): boolean {
    return this.closed;
  }

  /** Starts `task` unless shutdown has begun. Errors are reported under `event`, never thrown. */
  run(event: string, task: () => Promise<unknown>): boolean {
    if (this.closed) return false;
    let pending: Promise<unknown>;
    try {
      pending = task();
    } catch (error) {
      this.onError(event, error);
      return true;
    }
    const tracked: Promise<void> = Promise.resolve(pending)
      .then(
        () => undefined,
        (error: unknown) => {
          this.onError(event, error);
        },
      )
      .finally(() => {
        this.tasks.delete(tracked);
      });
    this.tasks.add(tracked);
    return true;
  }

  /**
   * Refuses new work and waits for in-flight work. Resolves `true` when everything settled,
   * `false` if `timeoutMs` elapsed first (the caller must then not tear down shared resources).
   */
  async close(timeoutMs: number): Promise<boolean> {
    this.closed = true;
    if (this.tasks.size === 0) return true;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const timedOut = new Promise<false>((resolve) => {
      timer = setTimeout(() => resolve(false), timeoutMs);
      timer.unref();
    });
    const settled = Promise.allSettled([...this.tasks]).then(() => true as const);
    try {
      return await Promise.race([settled, timedOut]);
    } finally {
      if (timer) clearTimeout(timer);
    }
  }
}
