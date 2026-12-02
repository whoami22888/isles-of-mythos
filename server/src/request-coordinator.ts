export interface RequestReplayCache<T> {
  lookup(userId: string, requestId: string, fingerprint: string):
    | { kind: "miss" }
    | { kind: "hit"; response: T }
    | { kind: "conflict" };
  remember(userId: string, requestId: string, fingerprint: string, response: T): void;
}

export type RequestDuplicateOutcome = "REPLAYED" | "CONFLICT" | "COALESCED";

export async function runReplayableRequest<T>(
  replay: RequestReplayCache<T>,
  pending: Map<string, Promise<T>>,
  userId: string,
  requestId: string,
  fingerprint: string,
  operation: () => Promise<T> | T,
  conflict: T,
  onDuplicate?: (outcome: RequestDuplicateOutcome) => void,
  /** Return false for transient responses (e.g. a lock-collision rejection) that must not be replayed. */
  shouldRemember: (response: T) => boolean = () => true,
): Promise<T> {
  const notifyDuplicate = (outcome: RequestDuplicateOutcome): void => {
    try {
      onDuplicate?.(outcome);
    } catch {
      // Diagnostics must not change replay, conflict, or coalescing semantics.
    }
  };
  const replayResult = replay.lookup(userId, requestId, fingerprint);
  if (replayResult.kind === "hit") {
    notifyDuplicate("REPLAYED");
    return replayResult.response;
  }
  if (replayResult.kind === "conflict") {
    notifyDuplicate("CONFLICT");
    return conflict;
  }

  const key = userId + ":" + requestId;
  const existing = pending.get(key);
  if (existing) {
    notifyDuplicate("COALESCED");
    return existing;
  }

  const task = Promise.resolve().then(operation).then((response) => {
    if (shouldRemember(response)) replay.remember(userId, requestId, fingerprint, response);
    return response;
  });
  pending.set(key, task);
  try {
    return await task;
  } finally {
    if (pending.get(key) === task) pending.delete(key);
  }
}
