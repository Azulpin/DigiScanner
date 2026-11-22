import json
import re
import sys
import urllib.request
from pathlib import Path
import re

API_URL = "https://digimoncard.io/api-public/search.php?series=Digimon%20Card%20Game"
OUTPUT_PATH = Path(__file__).resolve().parent.parent / "assets" / "cards.json"

MAPA_RAREZA = {
    "Common": "C",
    "Uncommon": "U",
    "Rare": "R",
    "Super Rare": "SR",
    "Secret Rare": "SEC",
    "Promo": "P",
}



URL_BANLIST_OFICIAL = "https://world.digimoncard.com/rule/restriction_card/"
REGEX_CODIGO_CARTA = re.compile(
    r'\b(?:(?:BT|EX|RB)\d{1,2}-\d{3}|ST\d{1,2}-\d{2}|(?:P|LM)-\d{3})\b'
)

def obtener_banlist_oficial() -> dict[str, int]:
    banlist: dict[str, int] = {}
    try:
        req = urllib.request.Request(
            URL_BANLIST_OFICIAL,
            headers={"User-Agent": "Mozilla/5.0"},
        )
        with urllib.request.urlopen(req, timeout=15) as resp:
            html = resp.read().decode("utf-8", errors="ignore")

        partes = re.split(r'(?i)(Banned\s+Cards|Restricted\s+Cards)', html)

        limite_actual = None
        for parte in partes:
            texto_lower = parte.lower()
            if "banned" in texto_lower and len(parte) < 30:
                limite_actual = 0
                continue
            elif "restricted" in texto_lower and len(parte) < 30:
                limite_actual = 1
                continue

            if limite_actual is not None:
                for codigo in REGEX_CODIGO_CARTA.findall(parte):
                    if codigo not in banlist or limite_actual < banlist[codigo]:
                        banlist[codigo] = limite_actual

        print(f"Banlist oficial cargada: {len(banlist)} cartas "
              f"({sum(1 for v in banlist.values() if v == 0)} prohibidas, "
              f"{sum(1 for v in banlist.values() if v == 1)} limitadas a 1).")
    except Exception as e:
        print(f"Aviso: no se pudo descargar la banlist oficial ({e}).")

    return banlist

BANLIST = obtener_banlist_oficial()

REGEX_COPIAS_EXTRA = re.compile(r"up to (\d+) copies", re.IGNORECASE)


def calcular_max_copias(codigo: str, carta: dict) -> int:
    if codigo in BANLIST:
        return BANLIST[codigo]

    # Busca en todos los campos de texto de la carta (main_effect, rule, etc.)
    texto_completo = json.dumps(carta, ensure_ascii=False)
    match = REGEX_COPIAS_EXTRA.search(texto_completo)
    if match:
        return int(match.group(1))

    return 4


def descargar_cartas() -> list[dict]:
    req = urllib.request.Request(
        API_URL,
        headers={"User-Agent": "DigimonScannerPortfolio/1.0"},
    )
    with urllib.request.urlopen(req, timeout=30) as response:
        data = json.loads(response.read().decode("utf-8"))
        if not isinstance(data, list):
            raise ValueError(f"Respuesta inesperada de la API: {str(data)[:200]}")
        return data


def construir_catalogo(cartas_raw: list[dict]) -> dict[str, dict]:
    catalogo: dict[str, dict] = {}

    for carta in cartas_raw:
        codigo = (carta.get("id") or carta.get("cardnumber") or "").strip().upper()
        if not codigo or codigo in catalogo:
            continue

        rareza_raw = (carta.get("rarity") or carta.get("cardrarity") or "").strip()
        imagen = (
                carta.get("image_url")
                or f"https://images.digimoncard.io/images/cards/{codigo}.jpg"
        ).strip()

        catalogo[codigo] = {
            "nombre": (carta.get("name") or "").strip(),
            "rareza": MAPA_RAREZA.get(rareza_raw, rareza_raw),
            "tipo": (carta.get("type") or "").strip(),
            "imagen": imagen,
            "max_copias": calcular_max_copias(codigo, carta),
        }

    return dict(sorted(catalogo.items()))


def main() -> None:
    print("Descargando catálogo de Digimon TCG...")
    cartas_raw = descargar_cartas()
    catalogo = construir_catalogo(cartas_raw)

    if not catalogo:
        sys.exit(1)

    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    with OUTPUT_PATH.open("w", encoding="utf-8") as f:
        json.dump(catalogo, f, ensure_ascii=False, separators=(",", ":"))

    especiales = sum(1 for c in catalogo.values() if c["max_copias"] != 4)
    print(f"OK: {len(catalogo)} cartas guardadas ({especiales} con límite especial).")


if __name__ == "__main__":
    main()