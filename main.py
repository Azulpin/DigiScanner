import re
import cv2
import numpy as np
import easyocr
from fastapi import FastAPI, File, UploadFile
from fastapi.responses import Response

app = FastAPI(title="Digimon TCG Deck Scanner API")
reader = easyocr.Reader(['en'], gpu=False)

REGEX_CODIGO = re.compile(r'\b(BT\d{1,2}|EX\d{1,2}|ST\d{1,2}|RB\d{1,2}|LM|P)[-\s]?(\d{2,3})\b', re.IGNORECASE)
RAREZAS_VALIDAS = {'C', 'U', 'R', 'SR', 'SEC', 'P'}

def limpiar_codigo(match):
    return f"{match.group(1).upper()}-{match.group(2)}"

def escanear_cartas(img, dibujar=False):
    # Trabajamos sobre una copia si vamos a dibujar para no ensuciar la original
    img_salida = img.copy() if dibujar else img
    resultados = reader.readtext(img)

    elementos = []
    for caja, texto, conf in resultados:
        x_min = int(min(p[0] for p in caja))
        x_max = int(max(p[0] for p in caja))
        y_min = int(min(p[1] for p in caja))
        y_max = int(max(p[1] for p in caja))
        elementos.append({
            "texto": texto.strip(),
            "conf": conf,
            "x_min": x_min, "x_max": x_max,
            "y_min": y_min, "y_max": y_max,
            "cx": (x_min + x_max) / 2,
            "cy": (y_min + y_max) / 2,
            "alto": y_max - y_min
        })

    cartas_encontradas = []

    for el in elementos:
        match = REGEX_CODIGO.search(el["texto"])
        if match:
            codigo = limpiar_codigo(match)
            alto_ref = max(el["alto"], 15)
            nombre = "Desconocido"
            mejor_dist_nombre = float('inf')
            rareza = "?"

            for otro in elementos:
                if otro == el:
                    continue

                # Buscar Nombre a la izquierda
                if (otro["x_max"] < el["x_min"] and
                        abs(otro["cy"] - el["cy"]) < alto_ref * 1.5 and
                        not otro["texto"].upper().startswith("LV")):
                    dist_x = el["x_min"] - otro["x_max"]
                    if dist_x < alto_ref * 15 and dist_x < mejor_dist_nombre:
                        mejor_dist_nombre = dist_x
                        nombre = otro["texto"]

                # Buscar Rareza justo debajo
                if (el["y_max"] - 5 <= otro["y_min"] <= el["y_max"] + alto_ref * 2 and
                        el["x_min"] - 20 <= otro["cx"] <= el["x_max"] + 20):
                    txt_limpio = otro["texto"].upper().replace("0", "O")
                    for r in RAREZAS_VALIDAS:
                        if r == txt_limpio or txt_limpio.startswith(r + " "):
                            rareza = r
                            break

            cartas_encontradas.append({
                "codigo": codigo,
                "nombre": nombre,
                "rareza": rareza
            })

            if dibujar:
                cv2.rectangle(img_salida, (el["x_min"], el["y_min"]), (el["x_max"], el["y_max"]), (0, 255, 0), 2)
                etiqueta = f"{codigo} | {nombre} [{rareza}]"
                cv2.putText(img_salida, etiqueta, (max(0, el["x_min"] - 150), max(20, el["y_min"] - 10)),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 0), 2)

    return cartas_encontradas, img_salida

def procesar_mazo_digimon(image_bytes, dibujar=False):
    nparr = np.frombuffer(image_bytes, np.uint8)
    img_original = cv2.imdecode(nparr, cv2.IMREAD_COLOR)

    # Orden de intentos: 0º -> 90º (horario) -> -90º (antihorario)
    rotaciones = [
        (0, None),
        (90, cv2.ROTATE_90_CLOCKWISE),
        (-90, cv2.ROTATE_90_COUNTERCLOCKWISE)
    ]

    cartas_encontradas = []
    img_final = img_original
    angulo_usado = 0

    for angulo, codigo_rot in rotaciones:
        img_actual = img_original if codigo_rot is None else cv2.rotate(img_original, codigo_rot)
        cartas, img_debug = escanear_cartas(img_actual, dibujar=dibujar)

        if cartas:
            cartas_encontradas = cartas
            img_final = img_debug
            angulo_usado = angulo
            break

    if dibujar:
        _, img_encoded = cv2.imencode('.jpg', img_final)
        return img_encoded.tobytes()

    decklist = {}
    for c in cartas_encontradas:
        cod = c["codigo"]
        if cod not in decklist:
            decklist[cod] = {
                "codigo": cod,
                "nombre": c["nombre"],
                "rareza": c["rareza"],
                "cantidad": 1
            }
        else:
            decklist[cod]["cantidad"] += 1
            if decklist[cod]["nombre"] == "Desconocido" and c["nombre"] != "Desconocido":
                decklist[cod]["nombre"] = c["nombre"]

    return {
        "angulo_detectado": angulo_usado,
        "total_cartas_detectadas": len(cartas_encontradas),
        "cartas_unicas": len(decklist),
        "decklist": list(decklist.values())
    }

@app.post("/upload-deck/")
async def upload_deck(file: UploadFile = File(...)):
    image_bytes = await file.read()
    resultado = procesar_mazo_digimon(image_bytes, dibujar=False)
    return {
        "filename": file.filename,
        **resultado
    }

@app.post("/debug-vision/")
async def debug_vision(file: UploadFile = File(...)):
    image_bytes = await file.read()
    img_bytes = procesar_mazo_digimon(image_bytes, dibujar=True)
    return Response(content=img_bytes, media_type="image/jpeg")