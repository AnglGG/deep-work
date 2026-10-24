// One persisted snapshot, explicit capabilities per owner; UI only receives read models.
export function createStateAccess(state) {
  const cache = new WeakMap();
  function readonly(value) {
    if (!value || typeof value !== 'object') return value;
    if (!cache.has(value)) cache.set(value, new Proxy(value, {
      get: (target, key) => readonly(Reflect.get(target, key)),
      set() { throw new TypeError('Read models cannot modify application state'); },
      deleteProperty() { throw new TypeError('Read models cannot delete application state'); },
      defineProperty() { throw new TypeError('Read models cannot redefine application state'); }
    }));
    return cache.get(value);
  }
  function settings(read, write = read) {
    const result = {};
    for (const key of read) Object.defineProperty(result, key, {
      enumerable: true,
      get: () => readonly(state.settings[key]),
      set: value => {
        if (!write.includes(key)) throw new TypeError('Setting is owned by another feature: ' + key);
        state.settings[key] = value;
      }
    });
    return Object.freeze(result);
  }
  function port(preferences, fields = [], readFields = []) {
    const result = { settings: preferences };
    for (const key of fields) Object.defineProperty(result, key, {
      enumerable: true, get: () => state[key], set: value => { state[key] = value; }
    });
    for (const key of readFields) Object.defineProperty(result, key, {
      enumerable: true, get: () => readonly(state[key])
    });
    return Object.freeze(result);
  }
  return {
    view: readonly(state),
    session: port(settings(['minutes', 'mode', 'kind', 'pauseSound', 'calendarEnabled', 'calendarID'], ['minutes', 'mode', 'kind']),
      ['active', 'sessions', 'calendarDeletions']),
    progress: port(settings(['dailyGoalMin', 'objectivePeriod']), ['sessions', 'calendarDeletions'], ['active']),
    sound: port(settings(['sound', 'trackID', 'volume', 'pauseSound', 'youtubeURL',
      'youtubeLibrary', 'youtubeShuffleEnabled', 'youtubeIndex', 'youtubeTime', 'youtubeShuffle']), [], ['active']),
    calendar: port(settings(['calendarEnabled', 'calendarID', 'calendarVisibleIDs', 'calendarOverrides', 'calendarPlans'])),
    appearance: port(settings(['appearance']))
  };
}
