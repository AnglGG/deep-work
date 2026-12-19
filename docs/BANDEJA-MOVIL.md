# Bandeja móvil: apuntar desde el iPhone

Decisión del 19/12/2026 (diseño B): Atajo del iPhone → iCloud Drive → Deep Work. Sin permisos nuevos y sin
duplicados.

## En el iPhone (una vez)

1. En Archivos, crea la carpeta **iCloud Drive › Deep Work › bandeja**.
2. En Atajos, crea el atajo «Apuntar a Deep Work» con tres acciones:
   - **Dictar texto** (o **Pedir entrada** de tipo texto).
   - **Guardar archivo**: guarda el texto en `Deep Work/bandeja`, desactiva «Preguntar dónde guardar» y
     nómbralo con la fecha actual (formato ISO, con segundos) para que no se repita.
3. Asígnalo al botón de acción o al doble toque atrás (Accesibilidad › Tocar › Toque posterior).

## Qué hace Deep Work en el Mac

- En cada refresco lee la carpeta fuera del hilo principal. Cada `.txt` usa su primera línea como título. Un
  `.json` también vale, con el esquema `deep-work.capture/1`:
  `{"schema": "deep-work.capture/1", "id": "<UUID>", "title": "…", "day": "AAAA-MM-DD"}`.
- Crea la tarea en el origen por defecto (Todoist o Notion) con el id de la captura como `operationID`. El id
  queda guardado en `organizer-state.json` y el archivo pasa a `bandeja/importadas/`, así que un reintento o
  una copia de iCloud nunca dan una tarea repetida.
- Rechaza los enlaces simbólicos, los archivos de más de 64 KB, los títulos vacíos o de más de 300 caracteres,
  los esquemas desconocidos y todo lo que pase de 50 archivos. Los deja en su sitio y los nombra en el
  detalle de sincronización, sin alertas.
- Sin origen conectado, las capturas esperan en la carpeta y el detalle dice cuántas quedan.

Carpeta en el Mac: `~/Library/Mobile Documents/com~apple~CloudDocs/Deep Work/bandeja`
(`OrganizerServices.inboxFolder`). Deep Work no la crea; si no existe, no hace nada.
