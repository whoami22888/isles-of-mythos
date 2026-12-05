import { describe, expect, it } from "vitest";
import { BackgroundTaskTracker } from "./background-tasks.js";

function deferred(): { promise: Promise<void>; resolve: () => void; reject: (error: Error) => void } {
  let resolve!: () => void;
  let reject!: (error: Error) => void;
  const promise = new Promise<void>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

describe("BackgroundTaskTracker (#211 shutdown barrier)", () => {
  it("close() waits for an in-flight task before resolving", async () => {
    const errors: string[] = [];
    const tracker = new BackgroundTaskTracker((event) => errors.push(event));
    const gate = deferred();
    let finished = false;
    tracker.run("tick_failed", async () => {
      await gate.promise;
      finished = true;
    });
    let closed = false;
    const closing = tracker.close(5_000).then((ok) => {
      closed = true;
      return ok;
    });
    await new Promise((resolve) => setTimeout(resolve, 20));
    expect(closed).toBe(false);
    gate.resolve();
    await expect(closing).resolves.toBe(true);
    expect(finished).toBe(true);
    expect(tracker.size).toBe(0);
    expect(errors).toEqual([]);
  });

  it("reports task errors under their event and still settles close()", async () => {
    const errors: Array<[string, string]> = [];
    const tracker = new BackgroundTaskTracker((event, error) =>
      errors.push([event, error instanceof Error ? error.message : String(error)]),
    );
    const gate = deferred();
    tracker.run("world_event_tick_failed", () => gate.promise);
    tracker.run("sync_throw", () => {
      throw new Error("boom");
    });
    gate.reject(new Error("db down"));
    await expect(tracker.close(5_000)).resolves.toBe(true);
    expect(errors).toEqual([
      ["sync_throw", "boom"],
      ["world_event_tick_failed", "db down"],
    ]);
  });

  it("refuses new work once closing and is idempotent", async () => {
    const tracker = new BackgroundTaskTracker(() => undefined);
    await expect(tracker.close(10)).resolves.toBe(true);
    let ran = false;
    expect(
      tracker.run("late", () => {
        ran = true;
        return Promise.resolve();
      }),
    ).toBe(false);
    expect(ran).toBe(false);
    await expect(tracker.close(10)).resolves.toBe(true);
  });

  it("returns false instead of hanging when a task outlives the timeout", async () => {
    const tracker = new BackgroundTaskTracker(() => undefined);
    const gate = deferred();
    tracker.run("stuck", () => gate.promise);
    const started = Date.now();
    await expect(tracker.close(50)).resolves.toBe(false);
    expect(Date.now() - started).toBeLessThan(2_000);
    gate.resolve();
  });
});
