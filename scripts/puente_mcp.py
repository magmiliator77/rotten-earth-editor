#!/usr/bin/env python3
"""Puente MCP (stdio) para el editor de niveles de Rotten Earth.

Traduce herramientas MCP a la API local del editor (JSON por lineas sobre TCP
en 127.0.0.1). Las herramientas NO estan escritas aqui: se generan a partir de
`describir_capacidades`, el mismo registro que usa el panel del editor. Un
comando nuevo en Godot aparece solo en la IA.

Solo usa la biblioteca estandar de Python.

Uso como servidor MCP (lo lanza el cliente, p. ej. Claude Code o Codex):
    python scripts/puente_mcp.py

Uso directo, para probar o desde scripts:
    python scripts/puente_mcp.py --llamar estado
    python scripts/puente_mcp.py --llamar crear_csg "{\"forma\": \"caja\"}"

Opciones:
    --modo auto|editor|headless   a que servidor conectar (auto: editor si responde)
    --conexion DIR                carpeta con conexion_*.json (por defecto la
                                  user:// del proyecto, deducida de project.godot)
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import re
import socket
import sys
from pathlib import Path

RAIZ_REPO = Path(__file__).resolve().parents[1]
PROYECTO = RAIZ_REPO
VERSION_PUENTE = "0.1.0"
TIEMPO_ESPERA = 180.0


# --- localizar el servidor --------------------------------------------------

def carpeta_conexion(explicita: str | None) -> Path:
    if explicita:
        return Path(explicita)
    if os.environ.get("EDITOR_NIVEL_CONEXION"):
        return Path(os.environ["EDITOR_NIVEL_CONEXION"])
    nombre = "Godot Project"
    texto = (PROYECTO / "project.godot").read_text(encoding="utf-8", errors="replace")
    m = re.search(r'^config/name="([^"]*)"', texto, re.M)
    if m:
        nombre = m.group(1)
    base = Path(os.environ.get("APPDATA", Path.home() / ".local/share"))
    return base / "Godot" / "app_userdata" / nombre / "editor_nivel"


def leer_conexion(carpeta: Path, modo: str) -> dict | None:
    ruta = carpeta / f"conexion_{modo}.json"
    try:
        return json.loads(ruta.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


class Cliente:
    def __init__(self, carpeta: Path, modo: str):
        self.carpeta = carpeta
        self.modo = modo
        self._siguiente_id = 1

    def _candidatos(self) -> list[dict]:
        modos = ["editor", "headless"] if self.modo == "auto" else [self.modo]
        lista = []
        for m in modos:
            c = leer_conexion(self.carpeta, m)
            if c:
                lista.append(c)
        return lista

    def llamar(self, comando: str, args: dict | None = None) -> dict:
        errores = []
        for con in self._candidatos():
            try:
                return self._enviar(con, comando, args or {})
            except OSError as e:
                errores.append(f"{con.get('modo')}:{con.get('puerto')} -> {e}")
        detalle = "; ".join(errores) if errores else f"no hay conexion_*.json en {self.carpeta}"
        return {
            "ok": False,
            "comando": comando,
            "errores": [{
                "codigo": "sin_conexion",
                "mensaje": "No hay editor de niveles escuchando. Abre Godot con el plugin 'Editor nivel' activo, "
                           "o lanza el modo sin interfaz (ver docs/diseno/editor_nivel/README.md). " + detalle,
            }],
        }

    def _enviar(self, con: dict, comando: str, args: dict) -> dict:
        pid = self._siguiente_id
        self._siguiente_id += 1
        mensaje = {"token": con["token"], "id": pid, "comando": comando, "args": args}
        with socket.create_connection(("127.0.0.1", int(con["puerto"])), timeout=5) as s:
            s.settimeout(TIEMPO_ESPERA)
            s.sendall((json.dumps(mensaje, ensure_ascii=False) + "\n").encode("utf-8"))
            datos = b""
            while not datos.endswith(b"\n"):
                trozo = s.recv(65536)
                if not trozo:
                    break
                datos += trozo
        if not datos:
            raise OSError("el servidor cerro la conexion sin responder")
        r = json.loads(datos.decode("utf-8"))
        r["_servidor"] = con.get("modo")
        return r


# --- MCP ---------------------------------------------------------------------

HERRAMIENTA_EJECUTAR = {
    "name": "ejecutar",
    "description": "Ejecuta cualquier comando del editor de niveles por nombre (util si la lista de herramientas "
                   "no esta al dia). Usa describir_capacidades para ver comandos y argumentos.",
    "inputSchema": {
        "type": "object",
        "properties": {"comando": {"type": "string"}, "args": {"type": "object"}},
        "required": ["comando"],
    },
}

HERRAMIENTA_CONEXION = {
    "name": "conexion_estado",
    "description": "Diagnostico del puente: donde busca el editor y a que servidor (editor o sin interfaz) conecta.",
    "inputSchema": {"type": "object", "properties": {}},
}


def herramientas(cliente: Cliente) -> list[dict]:
    lista = [HERRAMIENTA_EJECUTAR, HERRAMIENTA_CONEXION]
    r = cliente.llamar("describir_capacidades")
    if not r.get("ok"):
        return lista
    for c in r["resultado"]["comandos"]:
        desc = c["descripcion"]
        if c.get("escribe"):
            desc += " [Modifica la escena; se puede deshacer.]"
        if not c.get("disponible", True):
            desc += f" [No disponible en este entorno: falta {', '.join(c.get('falta', []))}.]"
        lista.append({"name": c["nombre"], "description": desc, "inputSchema": c["esquema"]})
    return lista


def contenido(r: dict) -> list[dict]:
    partes = [{"type": "text", "text": json.dumps(r, ensure_ascii=False, indent=1)}]
    # Las capturas se devuelven tambien como imagen, para que la IA la vea.
    if r.get("ok") and r.get("comando") == "captura":
        ruta = r.get("resultado", {}).get("ruta")
        try:
            datos = Path(ruta).read_bytes()
            partes.append({"type": "image", "data": base64.b64encode(datos).decode("ascii"), "mimeType": "image/png"})
        except (OSError, TypeError):
            pass
    return partes


def atender(cliente: Cliente, peticion: dict) -> dict | None:
    metodo = peticion.get("method")
    pid = peticion.get("id")
    params = peticion.get("params") or {}
    if pid is None:
        return None  # notificacion (p. ej. notifications/initialized)
    if metodo == "initialize":
        resultado = {
            "protocolVersion": params.get("protocolVersion", "2025-06-18"),
            "capabilities": {"tools": {"listChanged": False}},
            "serverInfo": {"name": "editor-nivel", "version": VERSION_PUENTE},
            "instructions": "Editor de niveles de Rotten Earth. Empieza con describir_capacidades y estado. "
                            "Referencia nodos por su id estable. Agrupa cambios relacionados en 'lote' para que "
                            "sean una sola accion de deshacer.",
        }
    elif metodo == "ping":
        resultado = {}
    elif metodo == "tools/list":
        resultado = {"tools": herramientas(cliente)}
    elif metodo == "tools/call":
        nombre = params.get("name", "")
        args = params.get("arguments") or {}
        if nombre == "conexion_estado":
            r = {
                "ok": True,
                "carpeta": str(cliente.carpeta),
                "modo": cliente.modo,
                "conexiones": {m: leer_conexion(cliente.carpeta, m) and {k: v for k, v in leer_conexion(cliente.carpeta, m).items() if k != "token"}
                               for m in ("editor", "headless")},
            }
            r["prueba"] = cliente.llamar("estado")
        elif nombre == "ejecutar":
            r = cliente.llamar(str(args.get("comando", "")), args.get("args") or {})
        else:
            r = cliente.llamar(nombre, args)
        resultado = {"content": contenido(r), "isError": not r.get("ok", False)}
    else:
        return {"jsonrpc": "2.0", "id": pid, "error": {"code": -32601, "message": f"Metodo no soportado: {metodo}"}}
    return {"jsonrpc": "2.0", "id": pid, "result": resultado}


def servir(cliente: Cliente) -> None:
    entrada = sys.stdin.buffer
    salida = sys.stdout.buffer
    for linea in entrada:
        linea = linea.strip()
        if not linea:
            continue
        try:
            peticion = json.loads(linea.decode("utf-8"))
        except ValueError:
            continue
        lote = peticion if isinstance(peticion, list) else [peticion]
        respuestas = []
        for p in lote:
            try:
                r = atender(cliente, p)
            except Exception as e:  # el puente no debe caerse por una peticion
                r = {"jsonrpc": "2.0", "id": p.get("id"), "error": {"code": -32603, "message": str(e)}}
            if r is not None:
                respuestas.append(r)
        for r in respuestas:
            salida.write((json.dumps(r, ensure_ascii=False) + "\n").encode("utf-8"))
        salida.flush()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--modo", default="auto", choices=["auto", "editor", "headless"])
    ap.add_argument("--conexion")
    ap.add_argument("--llamar", nargs="+", metavar=("COMANDO", "ARGS_JSON"))
    a = ap.parse_args()
    cliente = Cliente(carpeta_conexion(a.conexion), a.modo)
    if a.llamar:
        args = json.loads(a.llamar[1]) if len(a.llamar) > 1 else {}
        r = cliente.llamar(a.llamar[0], args)
        sys.stdout.reconfigure(encoding="utf-8")
        print(json.dumps(r, ensure_ascii=False, indent=1))
        return 0 if r.get("ok") else 1
    servir(cliente)
    return 0


if __name__ == "__main__":
    sys.exit(main())
