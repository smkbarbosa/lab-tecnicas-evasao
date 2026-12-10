#!/usr/bin/env python3
"""Servidor HTTP demonstrativo do netkit-firewall-lab.

Conteudo estritamente sintético: nenhum dado real, institucional ou pessoal.
Escutando em 0.0.0.0:8080 dentro da máquina alvo (Netkit-JH).
"""

import sys
from datetime import datetime, timezone

HOST = "0.0.0.0"
PORT = 8080

BODY = (
    "netkit-firewall-lab\n"
    "conteudo-sintetico-de-exemplo\n"
    "nenhum-dado-real-ou-institucional\n"
)


def handle(conn):
    try:
        conn.recv(4096)
        now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        payload = BODY.encode("ascii")
        response = (
            "HTTP/1.1 200 OK\r\n"
            "Content-Type: text/plain; charset=ascii\r\n"
            "Server: netkit-firewall-lab/1.0\r\n"
            f"Date: {now}\r\n"
            f"Content-Length: {len(payload)}\r\n"
            "Connection: close\r\n"
            "\r\n"
        ).encode("ascii") + payload
        conn.sendall(response)
    except Exception as exc:  # pragma: no cover - diagnóstico no log da VM
        print(f"handle error: {exc}", file=sys.stderr)
    finally:
        conn.close()


def main():
    import socket

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as srv:
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind((HOST, PORT))
        srv.listen(16)
        print(f"http-server listening on {HOST}:{PORT}", flush=True)
        while True:
            conn, _addr = srv.accept()
            handle(conn)


if __name__ == "__main__":
    main()
