export function hm(milliseconds) {
  const minutes = Math.floor(milliseconds / 60000);
  return minutes >= 60
    ? `${Math.floor(minutes / 60)} h${minutes % 60 ? ' ' + String(minutes % 60).padStart(2, '0') : ''}`
    : `${minutes} min`;
}

export function recordFormat(milliseconds) {
  return milliseconds < 1000 ? 'menos de 1 s' : milliseconds < 60000
    ? `${Math.max(0, Math.round(milliseconds / 1000))} s`
    : hm(milliseconds);
}

export function stopwatchText(milliseconds) {
  const seconds = Math.max(0, Math.floor(milliseconds / 1000));
  const tail = `${String(Math.floor(seconds / 60) % 60).padStart(2, '0')}:${String(seconds % 60).padStart(2, '0')}`;
  return seconds >= 3600 ? `${Math.floor(seconds / 3600)}:${tail}`
    : `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
}

export function clockText(milliseconds) {
  const seconds = Math.max(0, Math.ceil(milliseconds / 1000));
  return `${String(Math.floor(seconds / 60)).padStart(2, '0')}:${String(seconds % 60).padStart(2, '0')}`;
}
