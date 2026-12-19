"""Servidor de licenças de mentira, só para os testes de bin/publish-license.sh.

Escuta em 127.0.0.1 numa porta livre (escrita em --porta-em) e responde conforme
o caminho pedido, imitando o contrato do envio real: o modo "ok" devolve o
SHA-256 do arquivo de fato recebido; os outros modos são os defeitos que o
script precisa recusar. Grava em --registro o que recebeu (campos e cabeçalho),
para o teste conferir o que foi enviado. Sem rede externa, sem segredo.
"""
import argparse
import hashlib
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer


def partes(corpo: bytes, tipo: str):
    """Quebra um multipart/form-data em {nome: bytes}."""
    limite = tipo.split("boundary=")[1].strip().strip('"').encode()
    campos = {}
    for parte in corpo.split(b"--" + limite):
        if b"\r\n\r\n" not in parte:
            continue
        cab, _, dados = parte.partition(b"\r\n\r\n")
        if dados.endswith(b"\r\n"):
            dados = dados[:-2]
        for linha in cab.split(b"\r\n"):
            if linha.lower().startswith(b"content-disposition"):
                for item in linha.split(b";"):
                    item = item.strip()
                    if item.startswith(b'name="'):
                        campos[item[6:-1].decode()] = dados
    return campos


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        tam = int(self.headers.get("Content-Length", "0"))
        corpo = self.rfile.read(tam)
        campos = partes(corpo, self.headers.get("Content-Type", ""))
        arquivo = campos.get("file", b"")
        registro = {
            "caminho": self.path,
            "authorization": self.headers.get("Authorization", ""),
            "product_slug": campos.get("product_slug", b"").decode(),
            "version": campos.get("version", b"").decode(),
            "changelog_url": campos.get("changelog_url", b"").decode(),
            "sha256": hashlib.sha256(arquivo).hexdigest(),
        }
        with open(self.server.registro, "a") as f:
            f.write(json.dumps(registro) + "\n")

        modo = self.path.strip("/")
        if modo == "ok":
            self.responde(200, {"release": {"checksum": registro["sha256"]}})
        elif modo == "sem-resumo":
            self.responde(200, {"release": {}})
        elif modo == "resumo-errado":
            self.responde(200, {"release": {"checksum": "0" * 64}})
        elif modo == "recusa":
            self.responde(422, {"code": "slug_mismatch", "message": "pasta raiz diferente do produto"})
        else:
            self.responde(500, {"code": "erro", "message": "falha interna"})

    def responde(self, status, objeto):
        dados = json.dumps(objeto).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(dados)))
        self.end_headers()
        self.wfile.write(dados)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--registro", required=True)
    ap.add_argument("--porta-em", required=True)
    a = ap.parse_args()
    srv = HTTPServer(("127.0.0.1", 0), Handler)
    srv.registro = a.registro
    with open(a.porta_em, "w") as f:
        f.write(str(srv.server_address[1]))
    sys.stdout.flush()
    srv.serve_forever()


if __name__ == "__main__":
    main()
