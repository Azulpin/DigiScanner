import json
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
        }

    return dict(sorted(catalogo.items()))


def main() -> None:
    print("Descargando catálogo de Digimon TCG...")
    cartas_raw = descargar_cartas()
    catalogo = construir_catalogo(cartas_raw)

    if not catalogo:
        muestra = cartas_raw[0] if cartas_raw else "lista vacía"
        print(f"ERROR: 0 cartas procesadas. Muestra recibida: {muestra}")
        sys.exit(1)

    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    with OUTPUT_PATH.open("w", encoding="utf-8") as f:
        json.dump(catalogo, f, ensure_ascii=False, separators=(",", ":"))

    print(f"OK: {len(catalogo)} cartas guardadas en {OUTPUT_PATH}")


if __name__ == "__main__":
    main()