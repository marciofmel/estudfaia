# ConcursosAI — Guia rápido da pasta

Plataforma SaaS de estudos para concursos públicos (FastAPI + React + SQLite + Evolution API).

## Estrutura

```
backend/
  src/
    main.py            # app FastAPI (API + serve o frontend buildado)
    db.py              # banco SQLite (cria e popula na primeira execução)
    seed_data.py       # 48 questões reais + concursos + editais
    ia_engine.py       # motor de IA local (edital, cronograma, SM-2, desempenho)
    security.py        # JWT + PBKDF2
    routes/            # auth, questoes, simulados, cronograma, revisao,
                       # editais, ia, perfil, whatsapp, admin, billing, tenant
  requirements.txt            # tudo (desenvolvimento)
  requirements-render.txt     # mínimo para produção
  concursos.db                # banco já populado (pode apagar: é recriado)
  .env                        # configuração local

frontend/
  src/pages/       # Dashboard, Questões, Simulados, Cronograma, Revisão,
                   # Descobrir, Perfil, Login
  src/lib/api.ts   # cliente HTTP
  dist/            # build pronto (é o que o backend serve)
  package.json

crawler/           # monitores/scrapers de editais
docker/            # apoio ao Docker
docker-compose.yml # Evolution API (WhatsApp) na porta 8081 + Postgres 5434
```

## Como rodar localmente

1. Backend (porta 8000):
```
cd backend/src
python -m uvicorn main:app --host 0.0.0.0 --port 8000
```
2. Abra http://localhost:8000 — o app entra sozinho na conta demo.

Login demo: `demo@concursosai.com.br` / `demo1234`

3. (Opcional) Frontend em modo dev, porta 5173:
```
cd frontend
npm install
npm run dev
```

## WhatsApp (Evolution API)

```
docker compose up -d          # sobe concursos-evolution (8081) + Postgres (5434)
```
Aguarde ~30s, abra `/perfil` e clique em "Conectar WhatsApp".
Escaneie o QR em até ~40s. Se a instância cair: `docker restart concursos-evolution`.

Configuração em `backend/.env`:
```
EVOLUTION_API_URL=http://localhost:8081
EVOLUTION_API_KEY=concursos123
EVOLUTION_INSTANCE=concursos
```

## Produção

- App: https://concursosai.onrender.com
- Build: `pip install -r backend/requirements-render.txt`
- Start: `cd backend/src && uvicorn main:app --host 0.0.0.0 --port $PORT`
- Variáveis: `CORS_ORIGIN=*`, `SECRET_KEY=<aleatória>`, `DB_PATH=<caminho do .db>`,
  `EVOLUTION_API_URL`, `EVOLUTION_API_KEY`, `EVOLUTION_INSTANCE`
- No Render o disco é efêmero: o SQLite é recriado/populado a cada deploy.

## Observações

- `backend/.env` contém chaves locais — não publique este arquivo.
- O banco `backend/concursos.db` já vem com 48 questões, concursos e editais.
- Datas de prova estão em 2027 (o sistema considera o ano corrente).
