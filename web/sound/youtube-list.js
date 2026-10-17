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
