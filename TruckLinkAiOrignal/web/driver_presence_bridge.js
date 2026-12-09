// Browser bridge connecting DriverLocationService (Flutter Web) to Dedicated Worker,
// cross-tab SharedWorker, Web Locks API, and page visibility lifecycle hooks.
(function (window) {
  let dedicatedWorker = null;
  let sharedWorker = null;
  let sharedPort = null;
  let lockReleaseFn = null;
  let lockUid = null;
  let relayIntervalId = null;
  let activeUid = '';

  const eventCallbacks = new Set();

  function emitEvent(eventType, payload) {
    const json = JSON.stringify(
      Object.assign({ type: eventType }, payload || {})
    );
    for (const cb of eventCallbacks) {
      try {
        cb(json);
      } catch (_) {}
    }
  }

  function handleWorkerMessage(msg) {
    if (!msg || typeof msg !== 'object') return;
    if (msg.type === 'tick') {
      emitEvent('workerTick', { uid: msg.uid || '' });
    } else if (msg.type === 'stoppedRemotely') {
      stop(msg.uid || '');
      emitEvent('stoppedRemotely', { uid: msg.uid || '' });
    } else if (msg.type === 'tokenRefreshed') {
      syncWorkers({
        type: 'updateTokens',
        uid: msg.uid,
        idToken: msg.idToken,
        refreshToken: msg.refreshToken,
      });
    }
  }

  function ensureDedicatedWorker() {
    if (dedicatedWorker || typeof window.Worker !== 'function') {
      return dedicatedWorker;
    }
    try {
      dedicatedWorker = new window.Worker(
        new URL('driver_heartbeat_worker.js', window.document.baseURI).toString()
      );
      dedicatedWorker.onmessage = function (ev) {
        handleWorkerMessage(ev && ev.data);
      };
    } catch (_) {
      dedicatedWorker = null;
    }
    return dedicatedWorker;
  }

  function ensureSharedWorker() {
    if (sharedPort || typeof window.SharedWorker !== 'function') {
      return sharedPort;
    }
    try {
      sharedWorker = new window.SharedWorker(
        new URL('driver_heartbeat_shared_worker.js', window.document.baseURI).toString()
      );
      sharedPort = sharedWorker.port;
      sharedPort.onmessage = function (ev) {
        handleWorkerMessage(ev && ev.data);
      };
      sharedPort.start();
    } catch (_) {
      sharedWorker = null;
      sharedPort = null;
    }
    return sharedPort;
  }

  function syncWorkers(message) {
    try {
      if (dedicatedWorker) {
        dedicatedWorker.postMessage(message);
      }
    } catch (_) {}
    try {
      if (sharedPort) {
        sharedPort.postMessage(message);
      }
    } catch (_) {}
  }

  function acquireWebLock(uid) {
    if (
      !uid ||
      lockUid === uid ||
      !window.navigator ||
      !window.navigator.locks ||
      typeof window.navigator.locks.request !== 'function'
    ) {
      return;
    }
    releaseWebLock();
    lockUid = uid;
    try {
      window.navigator.locks
        .request('trucklink_driver_presence_' + uid, function () {
          return new Promise(function (resolve) {
            lockReleaseFn = resolve;
          });
        })
        .catch(function () {});
    } catch (_) {}
  }

  function releaseWebLock() {
    lockUid = null;
    if (typeof lockReleaseFn === 'function') {
      try {
        lockReleaseFn();
      } catch (_) {}
      lockReleaseFn = null;
    }
  }

  function start(configJson) {
    let config = null;
    try {
      config = typeof configJson === 'string' ? JSON.parse(configJson) : configJson;
    } catch (_) {
      return false;
    }
    if (!config || !config.uid || !config.projectId) {
      return false;
    }

    activeUid = String(config.uid).trim();
    ensureDedicatedWorker();
    ensureSharedWorker();
    acquireWebLock(activeUid);
    startRelay();

    syncWorkers({
      type: 'start',
      uid: activeUid,
      brokerId: config.brokerId || '',
      projectId: config.projectId,
      apiKey: config.apiKey || '',
      idToken: config.idToken || '',
      refreshToken: config.refreshToken || '',
      intervalMs: config.intervalMs || 10000,
    });
    return true;
  }

  function updateTokens(configJson) {
    let config = null;
    try {
      config = typeof configJson === 'string' ? JSON.parse(configJson) : configJson;
    } catch (_) {
      return;
    }
    if (!config || !activeUid) return;
    syncWorkers({
      type: 'updateTokens',
      uid: config.uid || activeUid,
      brokerId: config.brokerId,
      idToken: config.idToken || '',
      refreshToken: config.refreshToken || '',
    });
  }

  function beatNow() {
    if (!activeUid) return;
    syncWorkers({ type: 'beatNow', uid: activeUid });
  }

  function stop(uid) {
    const targetUid = String(uid || '').trim();
    if (targetUid && activeUid && targetUid !== activeUid) {
      return;
    }
    const stopUid = targetUid || activeUid;
    activeUid = '';
    syncWorkers({ type: 'stop', uid: stopUid });
    if (dedicatedWorker) {
      try {
        dedicatedWorker.terminate();
      } catch (_) {}
      dedicatedWorker = null;
    }
    releaseWebLock();
  }

  function startRelay() {
    if (relayIntervalId !== null) return;
    ensureSharedWorker();
    if (!sharedPort) return;

    relayIntervalId = window.setInterval(function () {
      if (document.visibilityState === 'visible' && sharedPort) {
        try {
          sharedPort.postMessage({ type: 'relayTick' });
        } catch (_) {}
      }
    }, 12000);
  }

  function isDocumentHidden() {
    return typeof document !== 'undefined' && document.visibilityState === 'hidden';
  }

  function registerEventCallback(cb) {
    if (typeof cb === 'function') {
      eventCallbacks.add(cb);
    }
  }

  if (typeof document !== 'undefined') {
    document.addEventListener('visibilitychange', function () {
      const hidden = isDocumentHidden();
      if (hidden && activeUid) {
        beatNow();
      }
      emitEvent(hidden ? 'hidden' : 'visible', { uid: activeUid });
    });
  }

  if (typeof window !== 'undefined') {
    window.addEventListener('focus', function () {
      emitEvent('visible', { uid: activeUid });
    });
    window.addEventListener('pageshow', function () {
      emitEvent('visible', { uid: activeUid });
    });
  }

  window.TruckLinkPresenceBridge = {
    start: start,
    updateTokens: updateTokens,
    beatNow: beatNow,
    stop: stop,
    startRelay: startRelay,
    isDocumentHidden: isDocumentHidden,
    registerEventCallback: registerEventCallback,
  };
})(window);
