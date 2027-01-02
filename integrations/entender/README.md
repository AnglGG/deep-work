# Entender lo que dice

Ángel dice una frase («me voy el 7 a Bilbao a una cena y no sé cómo ir ni dónde me quedo») y cada cosa va a su sitio: el plan, encima de su día; la cena, a su hora; las dudas, dentro del plan.

- **`entender.py`**, en el servidor: una dirección con clave que recibe el texto, el día y los nombres de los planes que hay, y devuelve piezas en JSON. Lee Claude y, si falla, Codex; ninguno tiene herramientas. No guarda ni registra lo que lee.
- **`encender.py`**: lo pone, y `--quitar` lo quita. Abre a internet `/entender`, porque el iPhone pregunta con datos y el Mac puede estar dormido.
- Las apps guardan la frase **antes** de preguntar. Sin respuesta, se queda como se dijo; «Deshacer» también la deja así.
- Lo que se lee va a Anthropic (o a OpenAI, si lee Codex), como en cualquier conversación.
- Como mucho 400 al día y 4.000 letras cada vez. Las reglas de qué se pregunta y qué se acepta: `CaptureSense` en `native-swift/Capture/Domain`.

Necesita que Claude o Codex tengan la sesión iniciada en el servidor. Pruebas: `python3 integrations/entender/tests/test_entender.py`.
