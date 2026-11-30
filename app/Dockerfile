# ==========================================================================
# Dockerfile do QuickPizza (build em 3 etapas, "multi-stage")
#
# Este arquivo é o Dockerfile original do projeto grafana/quickpizza. Foi
# mantido porque já faz exatamente o que o trabalho pede (construir a imagem
# da aplicação) e é um ótimo exemplo de boas práticas. Só foram acrescentados
# comentários em português; nenhuma instrução foi alterada.
#
# Ideia do multi-stage: as etapas 1 e 2 têm as ferramentas pesadas (npm, Go)
# só para COMPILAR. A etapa 3 (a imagem final) copia apenas o programa pronto.
# Resultado: imagem pequena e com superfície de ataque mínima.
#
# Limites de recursos (1 CPU e 2 GB) NÃO ficam aqui: são aplicados na execução,
# pelo docker-compose.yml (deploy.resources.limits).
# ==========================================================================

# --------------------------------------------------------------------------
# ETAPA 1 - fe-builder: compila o FRONTEND (interface web em SvelteKit)
# --------------------------------------------------------------------------
# node:26-alpine
# Image generated on 2026-11-05
# (a imagem é fixada pelo hash sha256 para o build ser sempre reproduzível)
FROM node:26-alpine@sha256:8996bb5821d62a8fd9bb27c1cb07462f3fdce6e47d640c6a881ead0b064ce216 AS fe-builder

WORKDIR /app/pkg/web
COPY pkg/web ./

# Define public endpoints. If empty (default), the frontend will use the hostname used to load the page.
ARG PUBLIC_BACKEND_ENDPOINT=""
ENV PUBLIC_BACKEND_ENDPOINT=${PUBLIC_BACKEND_ENDPOINT}
ARG PUBLIC_BACKEND_WS_ENDPOINT=""
ENV PUBLIC_BACKEND_WS_ENDPOINT=${PUBLIC_BACKEND_WS_ENDPOINT}

# Instala as dependências e gera os arquivos estáticos da interface
RUN npm install && \
    npm run build

# --------------------------------------------------------------------------
# ETAPA 2 - builder: compila o BACKEND em Go, já embutindo o frontend
# --------------------------------------------------------------------------
# golang:1.27-alpine
# Image generated on 2026-11-05
FROM golang:1.27-alpine@sha256:fa3d596898d9f126af7c01d14ee7597bab3f39cccf392ef36b69fe77cd681f18 AS builder

WORKDIR /app
COPY . ./
# Traz da etapa 1 o frontend já compilado
COPY --from=fe-builder /app/pkg/web/build /app/pkg/web/build
# Disable CGO in order to build a completely static binary, allowing us to use the binary in a container
# with uses a different distribution of libc.
# (resultado: um único executável /bin/quickpizza, sem depender de bibliotecas do sistema)
RUN CGO_ENABLED=0 go build -o /bin/quickpizza ./cmd

# --------------------------------------------------------------------------
# ETAPA 3 - imagem FINAL: só o executável, numa imagem "distroless"
# (sem shell, sem gerenciador de pacotes: menor e mais segura)
# --------------------------------------------------------------------------
# gcr.io/distroless/static-debian13
FROM gcr.io/distroless/static-debian13@sha256:448810357cc8e67b7208988abdba0f5ec3d3aebee0a5b13eb624979792cffc0f

COPY --from=builder /bin/quickpizza /bin
# 3333 = HTTP (site, /healthz e /metrics); 3334 e 3335 = gRPC
EXPOSE 3333 3334 3335
ENTRYPOINT [ "/bin/quickpizza" ]
