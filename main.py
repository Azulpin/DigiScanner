import re
import cv2
import numpy as np
import easyocr
from fastapi import FastAPI, File, UploadFile
from fastapi.responses import Response

app = FastAPI(title="Digimon TCG Deck Scanner API")
reader = easyocr.Reader(['en'], gpu=False)

# Busca estrictamente el patrón X-X (ej: EX7-035, BT21-071, P-156)
# Incluye tolerancia básica a errores de OCR (8->B, 5->S, O->0, I/L->1)
REGEX_CODIGO = re.compile(r'\b([A-Z0-9]{1,4})-([0-9OIl]{2,3})\b', re.IGNORECASE)

def normalizar_codigo(match):
    izq = match.group(1).upper()
    der = match.group(2).upper().replace('O', '0').replace('I', '1').replace('L', '1')
    # Corrige confusiones comunes al principio del set
    if izq.startswith('8T'): izq = 'BT' + izq[2:]
    if izq.startswith('5T'): izq = 'ST' + izq[2:]
    return f"{izq}-{der}"

def buscar_codigos(img, dibujar=False):
    img_out = img.copy() if dibujar else img
    # Solo permitimos caracteres que pueden aparecer en un código
    resultados = reader.readtext(img, allowlist='ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-')

    codigos_encontrados = []
    for caja, texto, conf in resultados:
        match = REGEX_CODIGO.search(texto.strip())
        if match:
            codigo = normalizar_codigo(match)
            codigos_encontrados.append(codigo)

            if dibujar:
                x_min = int(min(p[0] for p in caja))
                y_min = int(min(p[1] for p in caja))
                x_max = int(max(p[0] for p in caja))
                y_max = int(max(p[1] for p in caja))
                cv2.rectangle(img_out, (x_min, y_min), (x_max, y_max), (0, 255, 0), 2)
                cv2.putText(img_out, codigo, (x_min, max(20, y_min - 8)),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 0), 2)

    return codigos_encontrados, img_out

def procesar_mazo(image_bytes, dibujar=False):
    nparr = np.frombuffer(image_bytes, np.uint8)
    img_original = cv2.imdecode(nparr, cv2.IMREAD_COLOR)

    rotaciones = [
        (0, None),
        (90, cv2.ROTATE_90_CLOCKWISE),
        (-90, cv2.ROTATE_90_COUNTERCLOCKWISE)
    ]

    codigos = []
    img_final = img_original
    angulo_usado = 0

    for angulo, rot in rotaciones:
        img_actual = img_original if rot is None else cv2.rotate(img_original, rot)
        encontrados, img_debug = buscar_codigos(img_actual, dibujar=dibujar)
        if encontrados:
            codigos = encontrados
            img_final = img_debug
            angulo_usado = angulo
            break

    if dibujar:
        _, img_encoded = cv2.imencode('.jpg', img_final)
        return img_encoded.tobytes()

    # Contar repeticiones
    conteo = {}
    for cod in codigos:
        conteo[cod] = conteo.get(cod, 0) + 1

    return {
        "angulo_detectado": angulo_usado,
        "total_cartas": len(codigos),
        "decklist": [{"codigo": k, "cantidad": v} for k, v in conteo.items()]
    }

@app.post("/upload-deck/")
async def upload_deck(file: UploadFile = File(...)):
    image_bytes = await file.read()
    return {"filename": file.filename, **procesar_mazo(image_bytes, dibujar=False)}

@app.post("/debug-vision/")
async def debug_vision(file: UploadFile = File(...)):
    image_bytes = await file.read()
    return Response(content=procesar_mazo(image_bytes, dibujar=True), media_type="image/jpeg")