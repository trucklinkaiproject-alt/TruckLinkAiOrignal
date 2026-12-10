/**
 * Shared Firestore listeners, designed to spend as few billed reads as possible.
 *
 * Firestore bills every document again each time a live listener is (re)started,
 * so restarting them on every page change was using up the free daily limit.
 *
 * - All pages share one listener per collection.
 * - It stays on for a while after the last page leaves, so moving between pages
 *   costs nothing extra.
 * - If the browser tab stays hidden for a long time, listeners pause (an
 *   unattended tab would otherwise be billed for every driver GPS update) and
 *   restart when the tab is visible again.
 * - Signing out, or switching account, stops everything and clears cached data.
 */

// Reloading everything costs far more reads than a few minutes of live updates.
export const IDLE_STOP_MS = 10 * 60_000;
export const HIDDEN_PAUSE_MS = 30 * 60_000;

type Stop = () => void;

interface ManagedListener {
  stop: () => void;
  resume: () => void;
}

const managed = new Set<ManagedListener>();
const resetHandlers = new Set<() => void>();
let paused = false;

/**
 * @param start opens the listener(s) and returns a function that closes them.
 *              Call `onDead` from error handlers: Firestore never revives a
 *              listener after an error, so the next page reopens it.
 */
export const createSharedListener = (start: (onDead: () => void) => Stop) => {
  let users = 0;
  let stopFn: Stop | null = null;
  let idleTimer: ReturnType<typeof setTimeout> | null = null;

  const clearIdle = () => {
    if (idleTimer !== null) clearTimeout(idleTimer);
    idleTimer = null;
  };

  const stop = () => {
    clearIdle();
    const fn = stopFn;
    stopFn = null;
    fn?.();
  };

  const run = () => {
    if (stopFn || paused) return;
    let dead = false;
    const close = start(() => {
      dead = true;
      stopFn = null;
    });
    if (!dead) stopFn = close;
  };

  managed.add({
    stop,
    resume: () => {
      if (users > 0) run();
    },
  });

  /** Use the listener; call the returned function when the page no longer needs it. */
  return (): Stop => {
    users += 1;
    clearIdle();
    run();
    let released = false;
    return () => {
      if (released) return;
      released = true;
      users -= 1;
      if (users === 0 && stopFn) {
        clearIdle();
        idleTimer = setTimeout(stop, IDLE_STOP_MS);
      }
    };
  };
};

/** Register a cache to be emptied when the signed-in admin changes. */
export const onListenersReset = (fn: () => void) => {
  resetHandlers.add(fn);
};

export const resetSharedListeners = () => {
  managed.forEach((l) => l.stop());
  resetHandlers.forEach((fn) => fn());
};

if (typeof document !== 'undefined') {
  let hiddenTimer: ReturnType<typeof setTimeout> | null = null;
  document.addEventListener('visibilitychange', () => {
    if (hiddenTimer !== null) clearTimeout(hiddenTimer);
    hiddenTimer = null;
    if (document.visibilityState === 'hidden') {
      hiddenTimer = setTimeout(() => {
        paused = true;
        managed.forEach((l) => l.stop());
      }, HIDDEN_PAUSE_MS);
    } else if (paused) {
      paused = false;
      managed.forEach((l) => l.resume());
    }
  });
}
