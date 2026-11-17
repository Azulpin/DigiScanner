import math
import cv2
import numpy as np
import easyocr
from fastapi import FastAPI, File, UploadFile
from fastapi.responses import Response

app = FastAPI(title="Comic/Manga OCR API")
reader = easyocr.Reader(['es', 'en'], gpu=False)

def calcular_propiedades(caja):
    p0, p1, p2, p3 = np.array(caja, dtype=np.float32)
    cx = np.mean([p[0] for p in caja])
    cy = np.mean([p[1] for p in caja])
    v1 = p1 - p0
    v2 = p2 - p1
    l1 = np.linalg.norm(v1)
    l2 = np.linalg.norm(v2)
    area = l1 * l2
    if l1 > l2:
        vx, vy = v1 / l1
    else:
        vx, vy = v2 / l2
    return cx, cy, vx, vy, area

def procesar_fase_1_4(image_bytes, dibujar=False):
    nparr = np.frombuffer(image_bytes, np.uint8)
    img = cv2.imdecode(nparr, cv2.IMREAD_COLOR)
    alto_orig, ancho_orig = img.shape[:2]

    # PRE-PROCESADO: Aplicar contraste extremo para forzar a la IA a leer títulos con fuentes difíciles
    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    clahe = cv2.createCLAHE(clipLimit=3.0, tileGridSize=(8,8))
    img_mejorada = clahe.apply(gray)
    img_mejorada = cv2.cvtColor(img_mejorada, cv2.COLOR_GRAY2BGR)

    textos_universales = []

    # Lectura en los 3 ángulos usando la imagen contrastada
    for caja, txt, conf in reader.readtext(img_mejorada):
        textos_universales.append((caja, txt, conf))

    img_ccw = cv2.rotate(img_mejorada, cv2.ROTATE_90_COUNTERCLOCKWISE)
    for caja, txt, conf in reader.readtext(img_ccw):
        caja_orig = [[ancho_orig - p[1], p[0]] for p in caja]
        textos_universales.append((caja_orig, txt, conf))

    img_cw = cv2.rotate(img_mejorada, cv2.ROTATE_90_CLOCKWISE)
    for caja, txt, conf in reader.readtext(img_cw):
        caja_orig = [[p[1], alto_orig - p[0]] for p in caja]
        textos_universales.append((caja_orig, txt, conf))

    # Limpieza de duplicados y cálculo geométrico
    textos_limpios = []
    for caja, txt, conf in textos_universales:
        if conf < 0.4 or len(txt) < 1: continue
        cx, cy, vx, vy, area = calcular_propiedades(caja)

        duplicado = False
        for t in textos_limpios:
            distancia = math.hypot(cx - t['cx'], cy - t['cy'])
            if distancia < 30:
                duplicado = True
                if area > t['area']:
                    t.update({'caja': caja, 'texto': txt, 'cx': cx, 'cy': cy, 'vx': vx, 'vy': vy, 'area': area})
                break
        if not duplicado:
            textos_limpios.append({
                'caja': caja, 'texto': txt, 'cx': cx, 'cy': cy, 'vx': vx, 'vy': vy, 'area': area
            })

    # Las ANCLAS son los textos más grandes (en tu foto, los números)
    textos_limpios.sort(key=lambda t: t['area'], reverse=True)

    libros = []
    for t in textos_limpios:
        asignado = False
        for libro in libros:
            dx = t['cx'] - libro['cx']
            dy = t['cy'] - libro['cy']
            dist_linea = abs(dx * libro['vy'] - dy * libro['vx'])

            # Tolerancia aumentada para atrapar títulos anchos
            if dist_linea < 75:
                libro['textos'].append(t)
                asignado = True
                break
        if not asignado:
            libros.append({
                'cx': t['cx'], 'cy': t['cy'], 'vx': t['vx'], 'vy': t['vy'], 'textos': [t]
            })

    libros_estructurados = []

    for libro in libros:
        # 1. Proyectar las palabras sobre la línea para saber su posición exacta (1D)
        for t in libro['textos']:
            t['pos_1d'] = (t['cx'] - libro['cx']) * libro['vx'] + (t['cy'] - libro['cy']) * libro['vy']

        # Orientar la línea de arriba a abajo de la pantalla obligatoriamente
        if libro['vy'] < 0:
            for t in libro['textos']: t['pos_1d'] *= -1

        libro['textos'].sort(key=lambda t: t['pos_1d'])
        textos_ordenados = libro['textos']
        if not textos_ordenados: continue

        # 2. Calcular los extremos superior e inferior
        pos_min = textos_ordenados[0]['pos_1d']
        pos_max = textos_ordenados[-1]['pos_1d']
        longitud_lomo = pos_max - pos_min if pos_max != pos_min else 1

        titulo_candidatos = []
        numero_candidatos = []
        editorial_candidatos = []

        # 3. TU LÓGICA DE CLASIFICACIÓN ESPACIAL
        for t in textos_ordenados:
            pos_relativa = (t['pos_1d'] - pos_min) / longitud_lomo

            if pos_relativa <= 0.35:     # Extremo superior (0% - 35%)
                titulo_candidatos.append(t)
            elif pos_relativa >= 0.70:   # Extremo inferior (70% - 100%)
                editorial_candidatos.append(t)
            else:                        # Centro (35% - 70%)
                numero_candidatos.append(t)

        # Elegir el texto más grande de cada extremo
        titulo = max(titulo_candidatos, key=lambda x: x['area'])['texto'] if titulo_candidatos else ""
        editorial = max(editorial_candidatos, key=lambda x: x['area'])['texto'] if editorial_candidatos else ""
        numero = " ".join([t['texto'] for t in numero_candidatos])

        libros_estructurados.append({
            "titulo": titulo,
            "numero_o_autor": numero,
            "editorial": editorial,
            "bruto_debug": " ".join([t['texto'] for t in textos_ordenados])
        })

        if dibujar:
            # Dibujar la línea base azul
            x1, y1 = int(libro['cx'] - libro['vx'] * 2000), int(libro['cy'] - libro['vy'] * 2000)
            x2, y2 = int(libro['cx'] + libro['vx'] * 2000), int(libro['cy'] + libro['vy'] * 2000)
            cv2.line(img, (x1, y1), (x2, y2), (255, 0, 0), 2)

            # Dibujar cajas verdes
            for t in libro['textos']:
                cv2.polylines(img, [np.int32(t['caja'])], True, (0, 255, 0), 2)

            # Escribir los metadatos estructurados en la imagen
            x_text, y_text = int(libro['cx'] - 40), int(libro['cy'])
            if titulo: cv2.putText(img, f"T: {titulo}", (x_text, y_text - 60), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 0, 255), 2)
            if numero: cv2.putText(img, f"N: {numero}", (x_text, y_text), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 255), 2)
            if editorial: cv2.putText(img, f"E: {editorial}", (x_text, y_text + 60), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 0), 2)

    if dibujar:
        _, img_encoded = cv2.imencode('.jpg', img)
        return img_encoded.tobytes()

    return libros_estructurados

@app.post("/upload-cover/")
async def upload_cover(file: UploadFile = File(...)):
    image_bytes = await file.read()
    datos = procesar_fase_1_4(image_bytes, dibujar=False)
    return {
        "filename": file.filename,
        "libros_detectados": len(datos),
        "catalogo": datos
    }

@app.post("/debug-vision/")
async def debug_vision(file: UploadFile = File(...)):
    image_bytes = await file.read()
    img_bytes = procesar_fase_1_4(image_bytes, dibujar=True)
    return Response(content=img_bytes, media_type="image/jpeg")