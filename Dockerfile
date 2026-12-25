FROM node:24-alpine AS build
WORKDIR /app

RUN npm install --global pnpm@12.21.0
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile

COPY tsconfig*.json *.config.ts ./
COPY shared shared
COPY web web
COPY server/*.ts server/
COPY tests/*.ts tests/
COPY tests/fixtures tests/fixtures
COPY content content

# Make repository-only audit sources available during testing without shipping them.
RUN --mount=type=bind,source=audit,target=/app/audit \
    --mount=type=bind,source=fieldwork,target=/app/fieldwork \
    --mount=type=bind,source=lab-manager,target=/app/lab-manager \
    --mount=type=bind,source=compose.yaml,target=/app/compose.yaml \
    --mount=type=bind,source=README.md,target=/app/README.md \
    pnpm test && pnpm build

FROM node:24-alpine
WORKDIR /app

COPY --from=build /app/ ./
COPY db db

RUN mkdir -p /var/lib/ledger && chown node:node /var/lib/ledger
USER node

ENV HOST=0.0.0.0 STATE_DIR=/var/lib/ledger

HEALTHCHECK CMD node -e "fetch('http://127.0.0.1:8000/api/health').then(r=>process.exit(+!r.ok))"

CMD ["node", "server/app.ts"]
