// Persisted IDs are stable; missing/unknown legacy values read as deep work.
export const workKinds = Object.freeze([
  Object.freeze({ id: 'deep', label: 'Profundo', color: '--work-deep' }),
  Object.freeze({ id: 'shallow', label: 'Superficial', color: '--work-shallow' })
]);
export const validKind = value => workKinds.some(kind => kind.id === value);
export const workKind = value => workKinds.find(kind => kind.id === value) || workKinds[0];
export const emptyKindAmounts = () => Object.fromEntries(workKinds.map(kind => [kind.id, 0]));
