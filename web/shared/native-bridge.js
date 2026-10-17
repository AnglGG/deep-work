import { Channels, validHaptic } from './protocol.js';
export function createNativeBridge(host) {
  let lastStatus = '';
  const has = (channel) => Boolean(host.webkit?.messageHandlers?.[channel]);
  function post(channel, message) {
    host.webkit.messageHandlers[channel].postMessage(message);
  }
  function status(value) {
    const serialized = JSON.stringify(value);
    if (has(Channels.store) && serialized !== lastStatus) {
      post(Channels.status, value);
      lastStatus = serialized;
    }
  }
  function haptic(kind) {
    const message = { kind };
    if (validHaptic(message) && has(Channels.haptic)) post(Channels.haptic, message);
  }
  return { has, post, status, haptic };
}
