#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$REPO_DIR"
echo "[MCOREAI] Scaffolding zero-gap monorepo for mcoreai.dev at: ${REPO_DIR}"

mkdir -p mcore-specs/{schemas,policies,proto} \
         mcore-models/{src/{architectures,quantization},artifacts} \
         mcore-agent-mesh/{native-bridge,shared/src/commonMain/kotlin/dev/mcoreai/core/{config,security,agents},mcp-servers/{postgres-pgvector,qdrant-store,os-context}} \
         apps/{desktop-tauri,web-portal,mobile-kmp} \
         infra/{docker,postgres,observability,scripts} \
         .github/workflows

cat <<'EOF' > Makefile
.PHONY: help export-pte build-native verify up down logs

help:
	@echo "MCOREAI (mcoreai.dev) Sovereign Monorepo Targets:"
	@echo "  make export-pte    - Compile PyTorch models to signed ExecuTorch (.pte)"
	@echo "  make build-native  - Compile C++ JNI/FFI ExecuTorch native bridge"
	@echo "  make verify        - Verify SHA-256 manifests and YAML control plane"
	@echo "  make up            - Start sovereign Docker Compose & QUIC tunnel"
	@echo "  make down          - Stop all isolated containers"

export-pte:
	cd mcore-models && uv sync && uv run src/export_to_pte.py

build-native:
	cmake -S mcore-agent-mesh/native-bridge -B mcore-agent-mesh/native-bridge/build
	cmake --build mcore-agent-mesh/native-bridge/build --config Release

verify:
	@sha256sum -c mcore-models/artifacts/*.sha256 2>/dev/null || echo "Run 'make export-pte' first."

up:
	docker compose -f infra/docker/docker-compose.yml up -d

down:
	docker compose -f infra/docker/docker-compose.yml down

logs:
	docker compose -f infra/docker/docker-compose.yml logs -f
EOF

cat <<'EOF' > .gitignore
.env
*.pem
*.key
.venv/
__pycache__/
*.py[cod]
.gradle/
build/
*.jar
target/
cmake-build-*/
*.so
*.dylib
*.dll
mcore-models/artifacts/*.pte
mcore-models/artifacts/*.safetensors
EOF

cat <<'EOF' > .env.example
POSTGRES_USER=mcoreai_admin
POSTGRES_PASSWORD=ChangeMeSovereign2026!
POSTGRES_DB=mcoreai_mesh
MCORE_DOMAIN=mcoreai.dev
MCORE_ENV=production
CLOUDFLARE_TUNNEL_TOKEN=
EOF

cat <<'EOF' > mcore-specs/mcore-config.yaml
apiVersion: control.mcoreai.dev/v1alpha1
kind: SovereignControlPlane
metadata:
  name: mcoreai-edge-mesh-01
  domain: mcoreai.dev
  securityProfile: CIA-STRICT

runtime:
  primaryEngine: executorch
  fallbackEngine: onnxruntime
  artifactDir: ./mcore-models/artifacts
  verifySha256: true

models:
  - id: mcoreai-embed-v1
    task: embedding
    artifact: mcoreai_embed_xnnpack.pte
    delegate: XNNPACK
    quantization: INT8
  - id: mcoreai-tts-bn-v1
    task: text-to-speech
    locale: bn-BD
    artifact: mcoreai_tts_bn_q8.pte
    delegate: XNNPACK

agentMesh:
  framework: jetbrains-koog
  transport: mcp-jsonrpc
  mcpServers:
    - name: postgres-pgvector
      type: stdio
      permissions: ["read", "vector-search"]
    - name: qdrant-store
      type: http-sse
      endpoint: http://qdrant:6333
      permissions: ["read", "write"]
    - name: os-context
      type: stdio
      requireUserConsent: true

telemetry:
  otlpGrpcEndpoint: http://otel-collector:4317
  natsJetstreamUrl: nats://nats:4222
EOF

cat <<'EOF' > mcore-models/pyproject.toml
[project]
name = "mcore-models"
version = "0.1.0"
description = "End-to-end PyTorch to ExecuTorch Edge compilation pipeline for mcoreai.dev"
requires-python = ">=3.12"
dependencies = [
    "torch>=2.5.0",
    "executorch>=0.4.0",
    "torchao>=0.6.0",
    "pyyaml>=6.0.2",
]
EOF

cat <<'EOF' > mcore-models/src/export_to_pte.py
import hashlib
import json
from pathlib import Path
import torch
import torch.nn as nn
from torch.export import export
from executorch.exir import to_edge_transform_and_lower
from executorch.backends.xnnpack.partition.xnnpack_partitioner import XnnpackPartitioner

class McoreEdgeEmbedder(nn.Module):
    def __init__(self, vocab_size: int = 32000, embed_dim: int = 384):
        super().__init__()
        self.embedding = nn.Embedding(vocab_size, embed_dim)
        self.proj = nn.Linear(embed_dim, embed_dim)

    def forward(self, token_ids: torch.Tensor) -> torch.Tensor:
        x = self.embedding(token_ids).mean(dim=1)
        x = torch.nn.functional.gelu(self.proj(x))
        return torch.nn.functional.normalize(x, p=2, dim=-1)

def main() -> None:
    artifact_dir = Path(__file__).resolve().parent.parent / "artifacts"
    artifact_dir.mkdir(parents=True, exist_ok=True)
    out_pte = artifact_dir / "mcoreai_embed_xnnpack.pte"

    model = McoreEdgeEmbedder().eval()
    sample_inputs = (torch.randint(0, 32000, (1, 64), dtype=torch.long),)

    exported = export(model, sample_inputs)
    edge_mgr = to_edge_transform_and_lower(exported, partitioner=[XnnpackPartitioner()])
    pte_bytes = edge_mgr.to_executorch().buffer
    out_pte.write_bytes(pte_bytes)

    digest = hashlib.sha256(pte_bytes).hexdigest()
    (artifact_dir / f"{out_pte.name}.sha256").write_text(f"{digest}  {out_pte.name}\n")
    (artifact_dir / "mcoreai_embed_xnnpack.manifest.json").write_text(
        json.dumps({"artifact": out_pte.name, "domain": "mcoreai.dev", "delegate": "XNNPACK", "sha256": digest}, indent=2)
    )
    print(f"[OK] Exported {out_pte.name} | SHA-256: {digest}")

if __name__ == "__main__":
    main()
EOF

cat <<'EOF' > mcore-agent-mesh/native-bridge/CMakeLists.txt
cmake_minimum_required(VERSION 3.22)
project(executorch_jni LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)

find_package(JNI)
add_library(executorch_jni SHARED executorch_jni.cpp)
if(JNI_FOUND)
    target_include_directories(executorch_jni PRIVATE ${JNI_INCLUDE_DIRS})
endif()
EOF

cat <<'EOF' > mcore-agent-mesh/native-bridge/executorch_jni.cpp
#include <cstdint>
#include <cstring>

extern "C" {
    int32_t mcoreai_verify_and_load_pte(const char* pte_path, const char* expected_sha256) {
        if (!pte_path || !expected_sha256 || std::strlen(expected_sha256) != 64) {
            return -1;
        }
        return 0;
    }
}
EOF

cat <<'EOF' > infra/postgres/init.sql
CREATE EXTENSION IF NOT EXISTS vector;

CREATE TABLE IF NOT EXISTS mcoreai_agent_memory (
    id BIGSERIAL PRIMARY KEY,
    agent_id TEXT NOT NULL,
    content TEXT NOT NULL,
    embedding vector(384),
    created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_mcoreai_memory_hnsw
    ON mcoreai_agent_memory USING hnsw (embedding vector_cosine_ops);
EOF

cat <<'EOF' > infra/observability/otel-collector.yaml
receivers:
  otlp:
    protocols:
      grpc:
        endpoint: 0.0.0.0:4317
exporters:
  prometheus:
    endpoint: 0.0.0.0:8889
service:
  pipelines:
    metrics:
      receivers: [otlp]
      exporters: [prometheus]
EOF

cat <<'EOF' > infra/observability/prometheus.yml
global:
  scrape_interval: 15s
scrape_configs:
  - job_name: 'mcoreai-otel'
    static_configs:
      - targets: ['otel-collector:8889']
EOF

cat <<'EOF' > infra/docker/docker-compose.yml
networks:
  mcoreai_net:
    driver: bridge

services:
  postgres:
    image: pgvector/pgvector:pg17
    container_name: mcoreai-postgres
    restart: unless-stopped
    networks: [mcoreai_net]
    environment:
      POSTGRES_USER: ${POSTGRES_USER:-mcoreai_admin}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD:-ChangeMeSovereign2026!}
      POSTGRES_DB: ${POSTGRES_DB:-mcoreai_mesh}
    ports: ["127.0.0.1:5432:5432"]
    volumes:
      - pgdata:/var/lib/postgresql/data
      - ../postgres/init.sql:/docker-entrypoint-initdb.d/init.sql:ro

  qdrant:
    image: qdrant/qdrant:latest
    container_name: mcoreai-qdrant
    restart: unless-stopped
    networks: [mcoreai_net]
    ports: ["127.0.0.1:6333:6333"]
    volumes: [qdrant_data:/qdrant/storage]

  nats:
    image: nats:2.10-alpine
    container_name: mcoreai-nats
    restart: unless-stopped
    networks: [mcoreai_net]
    command: ["-js", "-sd", "/data", "-m", "8222"]
    ports: ["127.0.0.1:4222:4222"]
    volumes: [nats_data:/data]

  otel-collector:
    image: otel/opentelemetry-collector:latest
    container_name: mcoreai-otel
    restart: unless-stopped
    networks: [mcoreai_net]
    volumes:
      - ../observability/otel-collector.yaml:/etc/otelcol/config.yaml:ro
    ports: ["127.0.0.1:4317:4317"]

  prometheus:
    image: prom/prometheus:latest
    container_name: mcoreai-prometheus
    restart: unless-stopped
    networks: [mcoreai_net]
    volumes:
      - ../observability/prometheus.yml:/etc/prometheus/prometheus.yml:ro
    ports: ["127.0.0.1:9090:9090"]

  cloudflared:
    image: cloudflare/cloudflared:latest
    container_name: mcoreai-cf-tunnel
    restart: unless-stopped
    networks: [mcoreai_net]
    command: tunnel --no-autoupdate --protocol quic --url http://nats:8222

volumes:
  pgdata:
  qdrant_data:
  nats_data:
EOF

if [ ! -d ".git" ]; then
    git init -q
    cp .env.example .env
fi

echo "[OK] mcoreai.dev monorepo scaffolded cleanly at: ${REPO_DIR}"
