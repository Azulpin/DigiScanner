import re
from collections import Counter
import cv2
import numpy as np
import easyocr
from fastapi import FastAPI, File, HTTPException, UploadFile
from fastapi.responses import Response

app = FastAPI(title="Digimon TCG Deck Scanner API")
reader = easyocr.Reader(['en'], gpu=False)

# 1. Captura candidatos flexibles (tolerando errores típicos de OCR)
REGEX_CANDIDATO = re.compile(r'\b([A-Z0-9]{1,4})-([0-9OIl]{2,3})\b', re.IGNORECASE)

# 2. Valida estrictamente prefijos oficiales de Digimon TCG
#    BT/EX/ST/RB + 1-2 dígitos (ej: BT21-071, EX7-035, ST1-01, RB1-001)
#    o P / LM sin número antes del guion (ej: P-156, LM-027)
REGEX_VALIDO = re.compile(r'^(?:(?:BT|EX|ST|RB)\d{1,2}|P|LM)-\d{2,3}$')


def normalizar_y_validar(match: re.Match) -> str | None:
    izq = match.group(1).upper()
    der = (
        match.group(2)
        .upper()
        .replace('O', '0')
        .replace('I', '1')
        .replace('L', '1')
    )

    # Corrige confusiones comunes de OCR en el prefijo
    if izq.startswith('8T'):
        izq = 'BT' + izq[2:]
    elif izq.startswith('5T'):
        izq = 'ST' + izq[2:]

    # Corrige O/I/L en el número de expansión (ej: BT01 leído como BTO1)
    if len(izq) > 2 and izq[:2] in ('BT', 'EX', 'ST', 'RB'):
        izq = izq[:2] + izq[2:].replace('O', '0').replace('I', '1').replace('L', '1')

    codigo = f"{izq}-{der}"
    return codigo if REGEX_VALIDO.match(codigo) else None


def buscar_codigos(img: np.ndarray, dibujar: bool = False):
    img_out = img.copy() if dibujar else img
    resultados = reader.readtext(img, allowlist='ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-')

    codigos_encontrados = []
    for caja, texto, _ in resultados:
        match = REGEX_CANDIDATO.search(texto.strip())
        if not match:
            continue

        codigo = normalizar_y_validar(match)
        if not codigo:
            continue

        codigos_encontrados.append(codigo)

        if dibujar:
            x_min = int(min(p[0] for p in caja))
            y_min = int(min(p[1] for p in caja))
            x_max = int(max(p[0] for p in caja))
            y_max = int(max(p[1] for p in caja))
            cv2.rectangle(img_out, (x_min, y_min), (x_max, y_max), (0, 255, 0), 2)
            cv2.putText(
                img_out,
                codigo,
                (x_min, max(20, y_min - 8)),
                cv2.FONT_HERSHEY_SIMPLEX,
                0.6,
                (0, 255, 0),
                2,
            )

    return codigos_encontrados, img_out


def procesar_mazo(image_bytes: bytes, dibujar: bool = False):
    nparr = np.frombuffer(image_bytes, np.uint8)
    img = cv2.imdecode(nparr, cv2.IMREAD_COLOR)
    if img is None:
        raise HTTPException(status_code=400, detail="No se pudo decodificar la imagen.")

    codigos, img_final = buscar_codigos(img, dibujar=dibujar)

    if dibujar:
        _, img_encoded = cv2.imencode('.jpg', img_final)
        return img_encoded.tobytes()

    conteo = Counter(codigos)
    return {
        "total_cartas": len(codigos),
        "decklist": [{"codigo": k, "cantidad": v} for k, v in conteo.items()],
    }


@app.post("/upload-deck/")
async def upload_deck(file: UploadFile = File(...)):
    image_bytes = await file.read()
    return {"filename": file.filename, **procesar_mazo(image_bytes, dibujar=False)}


@app.post("/debug-vision/")
async def debug_vision(file: UploadFile = File(...)):
    image_bytes = await file.read()
    return Response(content=procesar_mazo(image_bytes, dibujar=True), media_type="image/jpeg")