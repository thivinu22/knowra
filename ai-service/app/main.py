from fastapi import FastAPI

app = FastAPI(title="Knowra AI Service", version="0.1.0")


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok", "service": "knowra-ai"}
