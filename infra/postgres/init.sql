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
