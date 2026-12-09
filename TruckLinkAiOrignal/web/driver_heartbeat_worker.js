/* global self, importScripts */
importScripts('./driver_heartbeat_core.js');

self.TruckLinkHeartbeatCore.addListener(function (msg) {
  self.postMessage(msg);
});

self.onmessage = function (event) {
  self.TruckLinkHeartbeatCore.handleMessage(event && event.data);
};
