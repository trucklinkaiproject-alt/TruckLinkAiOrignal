// Shared background heartbeat core imported by Dedicated Worker & SharedWorker.
// Keeps Driver presence fresh on Firestore via REST server-timestamp commits even
// when a Web browser throttles background Flutter/UI timers or pauses geolocation.
/* global self */
(function (root) {
  const MIN_COMMIT_GAP_MS = 8000;
  const DEFAULT_INTERVAL_MS = 10000;

  const state = {
    active: false,
    uid: '',
    brokerId: '',
    projectId: '',
    apiKey: '',
    idToken: '',
    refreshToken: '',
    intervalMs: DEFAULT_INTERVAL_MS,
    lastCommitAt: 0,
    tickCount: 0,
    inFlight: false,
    refreshPromise: null,
  };

  let timerId = null;
  const notifyListeners = new Set();

  function addListener(fn) {
    notifyListeners.add(fn);
  }

  function removeListener(fn) {
    notifyListeners.delete(fn);
  }

  function broadcast(msg) {
    for (const fn of notifyListeners) {
      try {
        fn(msg);
      } catch (_) {}
    }
  }

  async function refreshIdTokenIfPossible() {
    if (!state.refreshToken || !state.apiKey) {
      return false;
    }
    if (state.refreshPromise) {
      return state.refreshPromise;
    }

    state.refreshPromise = (async () => {
      try {
        const res = await fetch(
          `https://securetoken.googleapis.com/v1/token?key=${encodeURIComponent(state.apiKey)}`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body:
              'grant_type=refresh_token&refresh_token=' +
              encodeURIComponent(state.refreshToken),
          }
        );
        if (!res.ok) {
          return false;
        }
        const data = await res.json();
        if (data && data.id_token) {
          state.idToken = data.id_token;
          if (data.refresh_token) {
            state.refreshToken = data.refresh_token;
          }
          broadcast({
            type: 'tokenRefreshed',
            uid: state.uid,
            idToken: state.idToken,
            refreshToken: state.refreshToken,
          });
          return true;
        }
      } catch (_) {}
      return false;
    })();

    try {
      return await state.refreshPromise;
    } finally {
      state.refreshPromise = null;
    }
  }

  async function authedFetch(url, options, retryOn401 = true) {
    if (!state.idToken) {
      const refreshed = await refreshIdTokenIfPossible();
      if (!refreshed) return null;
    }

    const headers = Object.assign({}, (options && options.headers) || {}, {
      Authorization: `Bearer ${state.idToken}`,
    });
    const res = await fetch(url, Object.assign({}, options, { headers }));
    if (res.status === 401 && retryOn401) {
      const refreshed = await refreshIdTokenIfPossible();
      if (refreshed) {
        return authedFetch(url, options, false);
      }
    }
    return res;
  }

  function buildTimestampTransformWrite(docResourcePath) {
    return {
      currentDocument: { exists: true },
      transform: {
        document: docResourcePath,
        fieldTransforms: [
          { fieldPath: 'last_heartbeat', setToServerValue: 'REQUEST_TIME' },
          { fieldPath: 'last_seen', setToServerValue: 'REQUEST_TIME' },
          { fieldPath: 'updated_at', setToServerValue: 'REQUEST_TIME' },
        ],
      },
    };
  }

  async function checkRemoteDriverStillOnline() {
    if (!state.active || !state.uid || !state.projectId) return true;
    try {
      const url =
        `https://firestore.googleapis.com/v1/projects/${encodeURIComponent(state.projectId)}` +
        `/databases/(default)/documents/Driver/${encodeURIComponent(state.uid)}`;
      const res = await authedFetch(url, { method: 'GET' });
      if (!res) return true;
      if (res.status === 404) {
        return false;
      }
      if (!res.ok) return true;
      const doc = await res.json();
      const fields = (doc && doc.fields) || {};
      const manualOffline =
        fields.manual_offline && fields.manual_offline.booleanValue === true;
      const avail = String(
        (fields.availability_status && fields.availability_status.stringValue) || ''
      )
        .toLowerCase()
        .trim();
      const acctStatus = String(
        (fields.status && fields.status.stringValue) || ''
      )
        .toLowerCase()
        .trim();

      if (
        manualOffline ||
        avail === 'offline' ||
        acctStatus === 'blocked' ||
        acctStatus === 'suspended' ||
        acctStatus === 'deleted' ||
        acctStatus === 'inactive'
      ) {
        return false;
      }
    } catch (_) {}
    return true;
  }

  async function runHeartbeat(force) {
    if (!state.active || !state.uid || !state.projectId || state.inFlight) {
      return;
    }
    const now = Date.now();
    if (!force && now - state.lastCommitAt < MIN_COMMIT_GAP_MS) {
      return;
    }

    state.inFlight = true;
    try {
      state.tickCount += 1;
      broadcast({ type: 'tick', uid: state.uid, ts: now });

      // Periodically verify the Driver profile hasn't been turned offline elsewhere or blocked.
      if (state.tickCount % 3 === 0) {
        const stillOnline = await checkRemoteDriverStillOnline();
        if (!stillOnline) {
          const stoppedUid = state.uid;
          stop(stoppedUid);
          broadcast({ type: 'stoppedRemotely', uid: stoppedUid });
          return;
        }
      }

      const commitUrl =
        `https://firestore.googleapis.com/v1/projects/${encodeURIComponent(state.projectId)}` +
        `/databases/(default)/documents:commit`;
      const basePath = `projects/${state.projectId}/databases/(default)/documents`;
      const driverPath = `${basePath}/Driver/${state.uid}`;

      const driverRes = await authedFetch(commitUrl, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          writes: [buildTimestampTransformWrite(driverPath)],
        }),
      });

      if (driverRes && driverRes.ok) {
        state.lastCommitAt = Date.now();
      }

      if (state.brokerId) {
        const networkPath = `${basePath}/Broker/${state.brokerId}/DriverNetwork/${state.uid}`;
        await authedFetch(commitUrl, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            writes: [buildTimestampTransformWrite(networkPath)],
          }),
        }).catch(() => {});
      }
    } catch (_) {
    } finally {
      state.inFlight = false;
    }
  }

  function ensureTimer() {
    if (timerId !== null) return;
    const interval = Math.max(5000, Number(state.intervalMs) || DEFAULT_INTERVAL_MS);
    timerId = setInterval(() => {
      if (!state.active) {
        clearTimer();
        return;
      }
      runHeartbeat(false);
    }, interval);
  }

  function clearTimer() {
    if (timerId !== null) {
      clearInterval(timerId);
      timerId = null;
    }
  }

  function start(payload) {
    if (!payload || !payload.uid || !payload.projectId) return;
    state.active = true;
    state.uid = String(payload.uid).trim();
    state.brokerId = String(payload.brokerId || '').trim();
    state.projectId = String(payload.projectId).trim();
    if (payload.apiKey) state.apiKey = String(payload.apiKey).trim();
    if (payload.idToken) state.idToken = String(payload.idToken).trim();
    if (payload.refreshToken) state.refreshToken = String(payload.refreshToken).trim();
    if (payload.intervalMs) {
      state.intervalMs = Math.max(5000, Number(payload.intervalMs) || DEFAULT_INTERVAL_MS);
    }
    ensureTimer();
    runHeartbeat(true);
  }

  function updateTokens(payload) {
    if (!payload) return;
    if (payload.uid && state.uid && payload.uid !== state.uid) return;
    if (payload.idToken) state.idToken = String(payload.idToken).trim();
    if (payload.refreshToken) state.refreshToken = String(payload.refreshToken).trim();
    if (payload.brokerId !== undefined) {
      state.brokerId = String(payload.brokerId || '').trim();
    }
  }

  function stop(uid) {
    if (uid && state.uid && uid !== state.uid) return;
    state.active = false;
    state.uid = '';
    state.brokerId = '';
    state.idToken = '';
    state.refreshToken = '';
    state.lastCommitAt = 0;
    state.tickCount = 0;
    clearTimer();
  }

  function handleMessage(data) {
    if (!data || typeof data !== 'object') return;
    switch (data.type) {
      case 'start':
        start(data);
        break;
      case 'updateTokens':
        updateTokens(data);
        break;
      case 'beatNow':
        runHeartbeat(true);
        break;
      case 'relayTick':
        if (state.active) {
          ensureTimer();
          runHeartbeat(false);
        }
        break;
      case 'stop':
        stop(data.uid);
        break;
      default:
        break;
    }
  }

  root.TruckLinkHeartbeatCore = {
    addListener,
    removeListener,
    handleMessage,
    stop,
  };
})(self);
