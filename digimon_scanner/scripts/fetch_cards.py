import html as html_lib
import json
import re
import sys
import urllib.request
from pathlib import Path

API_URL = "https://digimoncard.io/api-public/search.php?series=Digimon%20Card%20Game"
URL_BANLIST_OFICIAL = "https://world.digimoncard.com/rule/restriction_card/"
OUTPUT_PATH = Path(__file__).resolve().parent.parent / "assets" / "cards.json"

MAPA_RAREZA = {
    "Common": "C",
    "Uncommon": "U",
    "Rare": "R",
    "Super Rare": "SR",
    "Secret Rare": "SEC",
    "Promo": "P",
}

REGEX_CODIGO_CARTA = re.compile(
    r"\b(?:(?:BT|EX|RB)\d{1,2}-\d{3}|ST\d{1,2}-\d{2}|(?:P|LM)-\d{3})\b"
)
REGEX_BLOQUE_H5 = re.compile(
    r'<h5[^>]*class="[^"]*minTit[^"]*"[^>]*>(.*?)</h5>',
    re.IGNORECASE | re.DOTALL,
    )
REGEX_COPIAS_EXTRA = re.compile(r"up to (\d+) copies", re.IGNORECASE)

REGEX_NOTICE_FRAME = re.compile(
    r'<div[^>]*class="[^"]*noticeFrame[^"]*"[^>]*>.*?</div>\s*</div>\s*</div>',
    re.IGNORECASE | re.DOTALL,
    )


def _limpiar_texto_html(fragmento: str) -> str:
    sin_tags = re.sub(r"<[^>]+>", " ", fragmento)
    unescaped = html_lib.unescape(sin_tags)
    # Normaliza apóstrofes curvos a rectos y colapsa espacios
    normalizado = unescaped.replace("’", "'").replace("‘", "'")
    return re.sub(r"\s+", " ", normalizado).strip()


def obtener_restricciones_oficiales() -> tuple[dict[str, int], list[list[str]], list[dict[str, list[str]]]]:
    """
    Devuelve:
      - limites: {codigo: 0 o 1}
      - parejas_prohibidas: [[cod1, cod2], ...]
      - grupos_eleccion: [{"titulo": ..., "codigos": [...]}, ...]
    """
    limites: dict[str, int] = {}
    parejas_prohibidas: list[list[str]] = []
    grupos_eleccion: list[dict[str, list[str]]] = []

    try:
        req = urllib.request.Request(
            URL_BANLIST_OFICIAL,
            headers={"User-Agent": "Mozilla/5.0"},
        )
        with urllib.request.urlopen(req, timeout=15) as resp:
            raw_html = resp.read().decode("utf-8", errors="ignore")

        idx_vigente = raw_html.find("List of Currently Affected Cards")
        seccion_html = raw_html[idx_vigente:] if idx_vigente != -1 else raw_html

        matches = list(REGEX_BLOQUE_H5.finditer(seccion_html))
        for i, match in enumerate(matches):
            titulo_limpio = _limpiar_texto_html(match.group(1))
            titulo_lower = titulo_limpio.lower()

            inicio_cuerpo = match.end()
            fin_cuerpo = (
                matches[i + 1].start() if i + 1 < len(matches) else len(seccion_html)
            )
            cuerpo_html = seccion_html[inicio_cuerpo:fin_cuerpo]
            codigos_cuerpo = list(dict.fromkeys(REGEX_CODIGO_CARTA.findall(cuerpo_html)))

            cuerpo_sin_frames = REGEX_NOTICE_FRAME.sub(" ", cuerpo_html)
            codigos_cuerpo = list(
                dict.fromkeys(REGEX_CODIGO_CARTA.findall(cuerpo_sin_frames))
            )

            if "banned cards" in titulo_lower and "can't be included" in titulo_lower:
                for codigo in codigos_cuerpo:
                    limites[codigo] = 0
            elif "restricted cards (1)" in titulo_lower or (
                    "restricted cards" in titulo_lower and "only include one copy" in titulo_lower
            ):
                for codigo in codigos_cuerpo:
                    limites[codigo] = 1
            elif "banned pair" in titulo_lower:
                if len(codigos_cuerpo) >= 2:
                    parejas_prohibidas.append(codigos_cuerpo)
            elif "choice restriction" in titulo_lower or "component card" in titulo_lower:
                if codigos_cuerpo:
                    grupos_eleccion.append({
                        "titulo": titulo_limpio,
                        "codigos": codigos_cuerpo,
                    })
            else:
                # Si una carta aparece en una sección que levanta restricciones o cambia reglas,
                # revisamos si es un levantamiento explícito
                if "lifted" in titulo_lower:
                    for codigo in codigos_cuerpo:
                        limites.pop(codigo, None)

        print(
            f"Restricciones oficiales cargadas: {len(limites)} cartas con límite "
            f"({sum(1 for v in limites.values() if v == 0)} ban, "
            f"{sum(1 for v in limites.values() if v == 1)} lim 1), "
            f"{len(parejas_prohibidas)} parejas prohibidas, "
            f"{len(grupos_eleccion)} grupos de elección."
        )
    except Exception as e:
        print(f"Aviso: no se pudo descargar la banlist oficial ({e}).")

    return limites, parejas_prohibidas, grupos_eleccion


BANLIST, PAREJAS_PROHIBIDAS, GRUPOS_ELECCION = obtener_restricciones_oficiales()


def calcular_max_copias(codigo: str, carta: dict) -> int:
    if codigo in BANLIST:
        return BANLIST[codigo]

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


def construir_catalogo(cartas_raw: list[dict]) -> dict:
    cartas_dict: dict[str, dict] = {}

    for carta in cartas_raw:
        codigo = (carta.get("id") or carta.get("cardnumber") or "").strip().upper()
        if not codigo or codigo in cartas_dict:
            continue

        rareza_raw = (carta.get("rarity") or carta.get("cardrarity") or "").strip()
        imagen = (
                carta.get("image_url")
                or f"https://images.digimoncard.io/images/cards/{codigo}.jpg"
        ).strip()

        cartas_dict[codigo] = {
            "nombre": (carta.get("name") or "").strip(),
            "rareza": MAPA_RAREZA.get(rareza_raw, rareza_raw),
            "tipo": (carta.get("type") or "").strip(),
            "imagen": imagen,
            "max_copias": calcular_max_copias(codigo, carta),
        }

    return {
        "cartas": dict(sorted(cartas_dict.items())),
        "parejas_prohibidas": PAREJAS_PROHIBIDAS,
        "grupos_eleccion": GRUPOS_ELECCION,
    }


def main() -> None:
    print("Descargando catálogo de Digimon TCG...")
    cartas_raw = descargar_cartas()
    payload = construir_catalogo(cartas_raw)
    cartas = payload["cartas"]

    if not cartas:
        sys.exit(1)

    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    with OUTPUT_PATH.open("w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))

    especiales = sum(1 for c in cartas.values() if c["max_copias"] != 4)
    print(f"OK: {len(cartas)} cartas guardadas ({especiales} con límite especial).")


if __name__ == "__main__":
    main()