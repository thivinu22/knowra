# Knowra

A multi-tenant AI knowledge-assistant SaaS. Organisations upload their documents and get a chat assistant that answers questions with citations, with each organisation's data isolated by Postgres Row-Level Security.

> Status: Week 1, project skeleton.

## Architecture

```
Browser ──▶ Next.js (web) ──▶ Spring Boot API (api) ──▶ PostgreSQL + pgvector (RLS)
                                   │        │
                                   │        └──▶ Redis (rate limits, cache)
                                   ▼
                               RabbitMQ ──▶ Python AI service (ai-service) ──▶ MinIO (files), LLM API
```

- **api/**: Java 21, Spring Boot. Auth, tenants, documents, billing. The only service the browser talks to.
- **ai-service/**: Python 3.12, FastAPI. Parsing, chunking, embeddings, RAG answers. Internal only.
- **web/**: Next.js + TypeScript frontend.
- **infra/**: local infrastructure config.
- **docs/decisions.md**: architecture decision records.

## Local development

Prerequisites: Docker, Java 21, Maven, [uv](https://docs.astral.sh/uv/), Node.js LTS.

```bash
cp .env.example .env
docker compose up -d                 # Postgres, Redis, RabbitMQ, MinIO

cd api && mvn spring-boot:run        # API on :8080 (runs Flyway migrations on start)
cd ai-service && uv sync && uv run uvicorn app.main:app --reload --port 8000
```

Health checks: <http://localhost:8080/actuator/health> · <http://localhost:8000/health>
