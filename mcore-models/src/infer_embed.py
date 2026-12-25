import sys
import hashlib
import torch
from pathlib import Path
from executorch.runtime import Runtime

def text_to_tokens(text: str, seq_len: int = 64, vocab_size: int = 32000) -> torch.Tensor:
    digest = hashlib.sha256(text.encode("utf-8")).digest()
    ids = [(digest[i % len(digest)] * 128 + i) % vocab_size for i in range(seq_len)]
    return torch.tensor([ids], dtype=torch.long)

def main() -> None:
    text = " ".join(sys.argv[1:]) if len(sys.argv) > 1 else "mcoreai sovereign edge"
    pte_path = Path(__file__).resolve().parent.parent / "artifacts" / "mcoreai_embed_xnnpack.pte"

    runtime = Runtime.get()
    program = runtime.load_program(str(pte_path))
    method = program.load_method("forward")
    outputs = method.execute([text_to_tokens(text)])
    vec = outputs[0].squeeze(0).tolist()
    print("[" + ",".join(f"{v:.6f}" for v in vec) + "]")

if __name__ == "__main__":
    main()
