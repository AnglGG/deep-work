export function createNativeBridge(host) {
  let lastStatus = '';
  const has = (channel) => Boolean(host.webkit?.messageHandlers?.[channel]);
  function post(channel, message) {
    host.webkit.messageHandlers[channel].postMessage(message);
  }
  function status(value) {
    const serialized = JSON.stringify(value);
    if (has('store') && serialized !== lastStatus) {
      post('status', value);
      lastStatus = serialized;
    }
  }
  return { has, post, status };
}
