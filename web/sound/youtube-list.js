export const DEFAULT_YOUTUBE_URL = 'https://www.youtube.com/playlist?list=PLvTv1sBOFIoBibm2iAEN9dAg8erjl6FHe';

// Canonical URLs deliberately discard video selection, tracking and timestamps.
export function parseYouTubeList(value) {
  try {
    const url = new URL(value.trim());
    if (url.protocol !== 'https:' || url.username || url.password || url.port ||
        !['youtube.com', 'www.youtube.com', 'm.youtube.com', 'youtu.be'].includes(url.hostname)) return null;
    const short = url.hostname === 'youtu.be';
    if (short ? !/^\/[A-Za-z0-9_-]+$/.test(url.pathname) : !['/playlist', '/watch'].includes(url.pathname)) return null;
    const ids = url.searchParams.getAll('list');
    if (ids.length !== 1 || !/^[A-Za-z0-9_-]{10,100}$/.test(ids[0])) return null;
    return `https://www.youtube.com/playlist?list=${ids[0]}`;
  } catch { return null; }
}

export function parseYouTubeSource(value) {
  try {
    const url = new URL(value.trim());
    if (url.hostname === 'music.youtube.com') url.hostname = 'www.youtube.com';
    const list = parseYouTubeList(url.href);
    if (list) return { id: 'list:' + new URL(list).searchParams.get('list'), type: 'list', url: list };
    if (url.protocol !== 'https:' || url.username || url.password || url.port || url.searchParams.has('list') ||
        !['youtube.com', 'www.youtube.com', 'm.youtube.com', 'youtu.be'].includes(url.hostname)) return null;
    const id = url.hostname === 'youtu.be' ? url.pathname.slice(1) :
      url.pathname === '/watch' && url.searchParams.getAll('v').length === 1 ? url.searchParams.get('v') :
      url.pathname.match(/^\/shorts\/([A-Za-z0-9_-]{11})$/)?.[1] || '';
    if (!/^[A-Za-z0-9_-]{11}$/.test(id)) return null;
    return { id: 'video:' + id, type: 'video', url: 'https://www.youtube.com/watch?v=' + id };
  } catch { return null; }
}

export function addYouTubeSources(existing, text, date = new Date().toISOString()) {
  const items = [...existing], seen = new Set(items.map(item => item.id));
  let added = 0, invalid = 0, duplicates = 0;
  for (const value of text.trim().split(/\s+/).filter(Boolean)) {
    const source = parseYouTubeSource(value);
    if (!source) { invalid++; continue; }
    if (seen.has(source.id)) { duplicates++; continue; }
    seen.add(source.id);
    items.push({ ...source, title: `${source.type === 'list' ? 'Lista' : 'Vídeo'} · ${source.id.split(':')[1]}`, date });
    added++;
  }
  return { items, added, invalid, duplicates };
}

export function restoreYouTubeLibrary(saved, legacyURL) {
  if (!Array.isArray(saved)) return addYouTubeSources([], legacyURL || '', '1970-01-01T00:00:00.000Z').items;
  const items = [];
  for (const item of saved) {
    const source = item && parseYouTubeSource(item.url);
    if (!source || items.some(saved => saved.id === source.id)) continue;
    items.push({ ...source, title: typeof item.title === 'string' && item.title.trim() ? item.title.trim().slice(0, 500) :
      `${source.type === 'list' ? 'Lista' : 'Vídeo'} · ${source.id.split(':')[1]}`,
    date: typeof item.date === 'string' && Number.isFinite(Date.parse(item.date)) ? item.date : '1970-01-01T00:00:00.000Z',
    renamed: item.renamed === true });
  }
  return items;
}
