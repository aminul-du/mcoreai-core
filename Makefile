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
	@(cd mcore-models/artifacts && sha256sum -c *.sha256)

up:
	docker compose -f infra/docker/docker-compose.yml up -d

down:
	docker compose -f infra/docker/docker-compose.yml down

logs:
	docker compose -f infra/docker/docker-compose.yml logs -f
