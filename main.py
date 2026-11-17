from fastapi import FastAPI, File, UploadFile

app = FastAPI(title="Comic/Manga OCR API")

@app.get("/")
def read_root():
    return {"mensaje": "API funcionando correctamente"}

@app.post("/upload-cover/")
async def upload_cover(file: UploadFile = File(...)):
    # Fase 1.2: Por ahora solo recibimos el archivo y leemos su nombre/tamaño
    # En la Fase 1.3 aquí integraremos Tesseract para leer la imagen

    # Leemos los bytes de la imagen (lo que le pasaremos a Tesseract luego)
    image_bytes = await file.read()

    return {
        "filename": file.filename,
        "content_type": file.content_type,
        "size_bytes": len(image_bytes),
        "status": "Imagen recibida lista para OCR"
    }