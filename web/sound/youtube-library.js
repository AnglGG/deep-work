import { addYouTubeSources } from './youtube-list.js';
import { AudioActions } from '../shared/protocol.js';

export function createYouTubeLibrary({ state, persist, requestAudio, offerUndo, refresh }) {
  function write(items) { state.settings.youtubeLibrary = items; persist(); refresh(); }
  return {
    add(text) {
      const result = addYouTubeSources(state.settings.youtubeLibrary, text);
      write(result.items);
      return [result.added && `${result.added} añadida${result.added === 1 ? '' : 's'}`, result.duplicates && `${result.duplicates} ya guardada${result.duplicates === 1 ? '' : 's'}`,
        result.invalid && `${result.invalid} no reconocida${result.invalid === 1 ? '' : 's'}`].filter(Boolean).join(' · ') || 'Pega un enlace de YouTube.';
    },
    select(id) {
      const item = state.settings.youtubeLibrary.find(item => item.id === id);
      if (item) requestAudio(AudioActions.changePlaylist, { playlistURL: item.url });
    },
    rename(id, title) {
      title = title.trim().slice(0, 500);
      if (!title) return false;
      write(state.settings.youtubeLibrary.map(item => item.id === id ? { ...item, title, renamed: true } : item));
      return true;
    },
    remove(id) {
      const items = state.settings.youtubeLibrary, index = items.findIndex(item => item.id === id);
      if (index < 0) return;
      const item = { ...items[index] };
      write(items.filter(item => item.id !== id));
      offerUndo('Elemento eliminado.', () => {
        const current = [...state.settings.youtubeLibrary];
        if (!current.some(saved => saved.id === id)) current.splice(Math.min(index, current.length), 0, item);
        write(current);
      });
    },
    metadata(info) {
      if (info.engine !== 'youtube' || !info.connected || info.playlistLoading) return;
      const item = state.settings.youtubeLibrary.find(item => item.url === info.playlistURL);
      const title = item?.type === 'video' ? info.trackName : info.playlistTitle;
      if (item && !item.renamed && title && item.title !== title)
        write(state.settings.youtubeLibrary.map(saved => saved.id === item.id ? { ...saved, title: title.slice(0, 500) } : saved));
    }
  };
}
