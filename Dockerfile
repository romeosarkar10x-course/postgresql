FROM node:24-alpine AS frontend
WORKDIR /ui
RUN npm install --global pnpm@12.21.0
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile
COPY tsconfig.json vite.config.mjs ./
COPY web web
RUN pnpm build

FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt \
    && useradd --create-home ledger \
    && install -d -o ledger -g ledger /var/lib/ledger
COPY server server
COPY tests tests
COPY content content
COPY db db
COPY --from=frontend /ui/dist dist
USER ledger
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 HOST=0.0.0.0 STATE_DIR=/var/lib/ledger
CMD ["python", "-m", "server.app"]
