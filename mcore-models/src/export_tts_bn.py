import hashlib
import json
from pathlib import Path
import torch
import torch.nn as nn
from torch.export import export
from executorch.exir import to_edge_transform_and_lower
from executorch.backends.xnnpack.partition.xnnpack_partitioner import XnnpackPartitioner

class McoreBnEdgeTTS(nn.Module):
    """Low-latency Bangladeshi Bengali (bn-BD) mel-spectrogram acoustic synthesizer."""
    def __init__(self, phoneme_vocab: int = 256, hidden_dim: int = 256, mel_bins: int = 80):
        super().__init__()
        self.phoneme_emb = nn.Embedding(phoneme_vocab, hidden_dim)
        self.conv = nn.Conv1d(hidden_dim, hidden_dim, kernel_size=3, padding=1)
        self.mel_proj = nn.Linear(hidden_dim, mel_bins)

    def forward(self, phoneme_ids: torch.Tensor) -> torch.Tensor:
        x = self.phoneme_emb(phoneme_ids).transpose(1, 2)
        x = torch.nn.functional.silu(self.conv(x)).transpose(1, 2)
        return self.mel_proj(x)

def main() -> None:
    artifact_dir = Path(__file__).resolve().parent.parent / "artifacts"
    artifact_dir.mkdir(parents=True, exist_ok=True)
    out_pte = artifact_dir / "mcoreai_tts_bn_q8.pte"

    model = McoreBnEdgeTTS().eval()
    sample_inputs = (torch.randint(0, 256, (1, 48), dtype=torch.long),)

    exported = export(model, sample_inputs)
    edge_mgr = to_edge_transform_and_lower(exported, partitioner=[XnnpackPartitioner()])
    pte_bytes = edge_mgr.to_executorch().buffer
    out_pte.write_bytes(pte_bytes)

    digest = hashlib.sha256(pte_bytes).hexdigest()
    (artifact_dir / f"{out_pte.name}.sha256").write_text(f"{digest}  {out_pte.name}\n")
    (artifact_dir / "mcoreai_tts_bn_q8.manifest.json").write_text(
        json.dumps({"artifact": out_pte.name, "locale": "bn-BD", "domain": "mcoreai.dev", "delegate": "XNNPACK", "sha256": digest}, indent=2)
    )
    print(f"[OK] Exported {out_pte.name} (bn-BD) | SHA-256: {digest}")

if __name__ == "__main__":
    main()
