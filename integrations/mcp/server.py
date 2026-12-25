"""Deep Work's MCP server: JSON-RPC lines on stdin and stdout, one request to the app's control channel per tool call.

It holds no state and stays alive only while its client does. It speaks the current protocol revision (2026-07-28: no handshake, the version travels in every
request) and the ones with `initialize` before it, because clients still open with either.
"""
import json
import os
from pathlib import Path
import re
import sys

HERE = Path(os.path.realpath(__file__)).parent
sys.path[:0] = [str(HERE), str(HERE.parent / "t3")]

from dwt3 import control  # noqa: E402  (the channel's one client)
from tools import BY_NAME, INSTRUCTIONS, TOOLS  # noqa: E402

MODERN = ["2026-07-28"]
LEGACY = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
INFO = {"name": "deep-work", "title": "Deep Work", "version": "1.0.0"}
META = "io.modelcontextprotocol/"
# Only for rehearsals and tests: the installed app always uses the default folder.
DIRECTORY = Path(os.environ.get("DEEP_WORK_CONTROL") or control.DEFAULT_DIRECTORY)
# The app answers a write after Google or Todoist do. It usually gives up before this; when it does not, UNKNOWN says it.
READ_TIMEOUT, WRITE_TIMEOUT = 15.0, 60.0

CLOSED = "Deep Work no está abierto en el Mac, así que no se puede ver ni cambiar nada. Dile a Ángel que lo abra y vuelve a intentarlo; no lo abras tú."
# An idea is not lost because the app is closed: it goes where it went before, and Deep Work reads it from there.
UNNOTED = ("NO está apuntado: Deep Work no está abierto en el Mac. Dilo así. Si tienes a mano el Todoist o el Notion de Ángel, apúntalo allí (Deep Work lo leerá al abrirse) y di "
           "dónde ha quedado; si no, pídele que abra Deep Work y repite. No lo abras tú. "
           "Si ya lo pediste antes y dijo «guardado en el Mac» o no contestó, no lo lleves a ningún sitio: saldría dos veces.")
SILENT = "Deep Work está abierto pero no responde y no se ha cambiado nada. Espera unos segundos y repite; si sigue igual, díselo a Ángel."
UNKNOWN = ("Deep Work no ha contestado a tiempo y el cambio puede haberse hecho. No lo repitas: llama a ver_dia y mira cómo ha quedado.")
OLD = "La versión instalada de Deep Work es anterior a estas herramientas. Dile a Ángel que instale la nueva."
ERRORS = {"invalid_fields": OLD, "unknown_operation": OLD, "no_organizer": "Deep Work está abierto sin su organizador. Dile a Ángel que lo reinicie.",
          "unauthorized": "Deep Work se acaba de reiniciar. Vuelve a intentarlo.",
          "failed": "Deep Work ha tenido un error. Llama a ver_dia para ver cómo está el día antes de repetir nada."}


class RPCError(Exception):
    def __init__(self, code, message, data=None):
        super().__init__(message)
        self.code, self.message, self.data = code, message, data


def problem(schema, value, path=""):
    """What does not fit the tool's own schema, in words that say how to fix it; None when it fits."""
    kinds = {"object": dict, "array": list, "string": str, "integer": int, "boolean": bool}
    kind = schema.get("type")
    if kind and (not isinstance(value, kinds[kind]) or (kind == "integer" and isinstance(value, bool))):
        names = {"object": "un objeto", "array": "una lista", "string": "un texto", "integer": "un número entero", "boolean": "true o false"}
        return "«%s» tiene que ser %s." % (path or "arguments", names[kind])
    if "enum" in schema and value not in schema["enum"]:
        return "«%s» tiene que ser uno de: %s." % (path, ", ".join(schema["enum"]))
    if kind == "integer" and not schema.get("minimum", value) <= value <= schema.get("maximum", value):
        return "«%s» va de %d a %d." % (path, schema["minimum"], schema["maximum"])
    if kind == "string" and len(value) > schema.get("maxLength", len(value)):
        return "«%s» no puede pasar de %d caracteres." % (path, schema["maxLength"])
    if kind == "string" and not re.search(schema.get("pattern", ""), value):
        return "«%s» no tiene la forma que pide: %s" % (path, schema.get("description", schema["pattern"]))
    if kind == "array":
        if not schema.get("minItems", 0) <= len(value) <= schema.get("maxItems", len(value)):
            return "«%s» lleva de %d a %d elementos." % (path, schema.get("minItems", 0), schema["maxItems"])
        for index, item in enumerate(value):
            found = problem(schema.get("items", {}), item, "%s[%d]" % (path, index))
            if found:
                return found
    if kind == "object" and "properties" in schema:
        for key in schema.get("required", []):
            if key not in value:
                return "Falta «%s»." % (path + "." + key if path else key)
        for key, item in value.items():
            name = path + "." + key if path else key
            if key not in schema["properties"]:
                return "«%s» no existe. Los campos son: %s." % (name, ", ".join(schema["properties"]) or "ninguno")
            found = problem(schema["properties"][key], item, name)
            if found:
                return found
    return None


def text(value, failed=False):
    body = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    return {"content": [{"type": "text", "text": body}], "isError": failed}


def call(name, arguments):
    entry = BY_NAME.get(name)
    if entry is None:
        raise RPCError(-32602, "Herramienta desconocida: %s" % name)
    # A null is a field left out.
    arguments = {key: value for key, value in (arguments or {}).items() if value is not None} if isinstance(arguments, (dict, type(None))) else arguments
    if isinstance(arguments, dict) and isinstance(arguments.get("cambios"), list):
        arguments["cambios"] = [{k: v for k, v in item.items() if v is not None} if isinstance(item, dict) else item for item in arguments["cambios"]]
    found = problem(entry["definition"]["inputSchema"], arguments)
    if found:
        return text(found + " No se ha cambiado nada: corrígelo y repite.", failed=True)
    reads = entry["definition"]["annotations"]["readOnlyHint"]
    try:
        answer = control.request({"operation": entry["operation"], "assistant": arguments}, DIRECTORY, READ_TIMEOUT if reads else WRITE_TIMEOUT)
    except control.ControlTimeout:
        return text(SILENT if reads else UNKNOWN, failed=True)
    except control.ControlError as error:
        return text({"Deep Work no está abierto": UNNOTED if name == "apuntar" else CLOSED, "Deep Work no responde": SILENT}.get(str(error), str(error)), failed=True)
    except (OSError, ValueError) as error:
        return text("No se ha podido hablar con Deep Work (%s). Llama a ver_dia antes de repetir nada." % type(error).__name__, failed=True)
    if answer.get("ok"):
        return text(answer.get("assistant"))
    code = answer.get("error", "failed")
    return text(answer.get("assistant") or ERRORS.get(code, ERRORS["failed"]), failed=True)


def handle(method, params):
    """The result of one request. `params._meta` with a version is the current protocol; without it, a client that opened with `initialize`."""
    meta = params.get("_meta") if isinstance(params.get("_meta"), dict) else {}
    version = meta.get(META + "protocolVersion")
    modern = version is not None or method == "server/discover"
    if method == "initialize":
        asked = params.get("protocolVersion")
        return {"protocolVersion": asked if asked in LEGACY else LEGACY[0], "capabilities": {"tools": {}}, "serverInfo": INFO, "instructions": INSTRUCTIONS}
    if modern:
        if not isinstance(version, str) or not isinstance(meta.get(META + "clientCapabilities"), dict):
            raise RPCError(-32602, "Faltan en _meta la versión del protocolo o las capacidades del cliente")
        if version not in MODERN:
            raise RPCError(-32022, "Unsupported protocol version", {"supported": MODERN, "requested": version})
    cache = {"ttlMs": 3600000, "cacheScope": "public"}
    if method == "server/discover":
        result = dict(cache, supportedVersions=MODERN, capabilities={"tools": {}}, instructions=INSTRUCTIONS)
    elif method == "tools/list":
        result = dict(cache if modern else {}, tools=[entry["definition"] for entry in TOOLS])
    elif method == "tools/call":
        result = call(params.get("name"), params.get("arguments"))
    elif method == "ping" and not modern:
        result = {}
    else:
        raise RPCError(-32601, "Método desconocido: %s" % method)
    if modern:
        result = dict(result, resultType="complete", _meta={META + "serverInfo": INFO})
    return result


def respond(line):
    """The answer to one line, or None for a notification."""
    try:
        message = json.loads(line)
    except ValueError:
        return {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "JSON no válido"}}
    if not isinstance(message, dict) or not isinstance(message.get("method"), str):
        identity = message.get("id") if isinstance(message, dict) else None
        return {"jsonrpc": "2.0", "id": identity, "error": {"code": -32600, "message": "Petición no válida"}}
    if "id" not in message:
        return None
    try:
        params = message.get("params") or {}
        if not isinstance(params, dict):
            raise RPCError(-32602, "params tiene que ser un objeto")
        return {"jsonrpc": "2.0", "id": message["id"], "result": handle(message["method"], params)}
    except RPCError as error:
        body = {"code": error.code, "message": error.message}
        if error.data is not None:
            body["data"] = error.data
        return {"jsonrpc": "2.0", "id": message["id"], "error": body}
    except Exception as error:  # the server outlives one bad call; details go to stderr, never to the client
        print("deep-work-mcp: %s" % type(error).__name__, file=sys.stderr)
        return {"jsonrpc": "2.0", "id": message["id"], "error": {"code": -32603, "message": "Error interno"}}


def main():
    source, output = sys.stdin.buffer, sys.stdout.buffer
    for line in iter(source.readline, b""):
        if not line.strip():
            continue
        answer = respond(line)
        if answer is None:
            continue
        try:
            # ASCII on the wire: some clients also split lines at U+2028, which a title may carry.
            output.write(json.dumps(answer, separators=(",", ":")).encode() + b"\n")
            output.flush()
        except BrokenPipeError:
            os._exit(0)


if __name__ == "__main__":
    main()
