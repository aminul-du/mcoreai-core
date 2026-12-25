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
