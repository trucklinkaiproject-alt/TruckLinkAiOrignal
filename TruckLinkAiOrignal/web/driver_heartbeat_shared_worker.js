/* global self, importScripts */
importScripts('./driver_heartbeat_core.js');

self.onconnect = function (connectEvent) {
  const port = connectEvent.ports && connectEvent.ports[0];
  if (!port) return;

  const listener = function (msg) {
    try {
      port.postMessage(msg);
    } catch (_) {
      self.TruckLinkHeartbeatCore.removeListener(listener);
    }
  };

  self.TruckLinkHeartbeatCore.addListener(listener);

  port.onmessage = function (event) {
    self.TruckLinkHeartbeatCore.handleMessage(event && event.data);
  };

  port.onmessageerror = function () {
    self.TruckLinkHeartbeatCore.removeListener(listener);
  };

  port.start();
};
