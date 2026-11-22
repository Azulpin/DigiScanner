import json
import re
import sys
import urllib.request
from pathlib import Path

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

# Reglas oficiales (0 = Prohibida, 1 = Limitada a 1).
# Añade o actualiza aquí los códigos según la banlist vigente.
BANLIST: dict[str, int] = {
    "BT5-109": 0,  # Mega Digimon Fusion! (Prohibida)
    "EX5-065": 0,  # Sayo & Koh (ejemplo, ajusta según banlist actual)
    "BT1-090": 1,  # Gravity Crush
    "BT2-047": 1,  # Argomon
    "BT3-054": 1,  # Blinding Ray
    "BT3-103": 1,  # Hidden Potential Discovered!
    "BT6-100": 1,  # Reinforcing Memory Boost!
    "BT7-038": 1,  # JetSilphymon
    "BT7-064": 1,  # DoruGreymon
    "BT7-072": 1,  # Eyesmon
    "BT7-107": 1,  # Calling From the Darkness
    "EX1-068": 1,  # Ice Wall!
    "EX2-039": 1,  # Impmon
    "P-008": 1,    # WereGarurumon
    "P-029": 1,    # Agunimon
    "ST2-13": 1,   # Hammer Spark
}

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