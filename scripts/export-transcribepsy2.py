# /// script
# requires-python = "==3.12.*"
# dependencies = [
#     "coremltools==9.0",
#     "numpy==2.2.6",
#     "protobuf==7.37.0",
#     "PyYAML==6.0.3",
#     "torch==2.15.0",
# ]
# ///
"""Build the local TranscribePsy2 graphs from a pinned, verified NeMo archive.

Only the build machine needs Python. The app supplies log-mel features and
executes two fixed encoder sizes and two single-step token graphs. The exported
weights and graphs are verified again against the checked-in manifest.
"""

import argparse
import hashlib
import json
import math
from pathlib import Path
import subprocess
import tarfile
import tempfile

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F
import yaml

SOURCES = {
    "TranscribePsy2-250M-EU-sub": (
        "TranscribePsy2-250M-EU-sub.nemo",
        "b27ac21d65ce2f95565aabff663353e4efbd51f0cf7d93b8dcd9289e5a382f54",
    ),
    "TranscribePsy2-0.6B": (
        "TranscribePsy2-0.6B.nemo",
        "d6cf872099bfaab732c62c071d8efcda275ce46819d5a8e9c6c5f5030491bccc",
    ),
}


def checkpoint(path, digest):
    with path.open("rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != digest:
            raise ValueError(f"Unexpected checkpoint digest: {path.name}")
    with tarfile.open(path, "r:") as t:
        cfg = yaml.safe_load(t.extractfile("./model_config.yaml"))
        sd = torch.load(
            t.extractfile("./model_weights.ckpt"), map_location="cpu", weights_only=True
        )
    # Use the original verbatim weights. S1-mini remains Zeg's opt-in cleanup.
    return cfg, {k: v for k, v in sd.items() if k.startswith(("encoder.", "decoder.", "joint."))}


def weights(source, prefix):
    return {k[len(prefix) :]: v for k, v in source.items() if k.startswith(prefix)}


def named(block, key):
    return block[key + ".weight"], block.get(key + ".bias")


class EncodeLayer(nn.Module):
    def __init__(self, layer, width, pos):
        super().__init__()
        self.width = width
        self.head = width // 8
        self.layer = layer
        # Each fixed window has its own index grid. Project the relative
        # position bank once, outside inference, for each attention layer.
        proj = layer["self_attn.linear_pos.weight"]
        self.positions = (proj.double() @ pos).float().reshape(1, 8, self.head, -1)
        # Fold batch normalization into the depthwise convolution.
        scale = layer["conv.batch_norm.weight"] * torch.rsqrt(
            layer["conv.batch_norm.running_var"] + 1e-5
        )
        self.depthwise = layer["conv.depthwise_conv.weight"] * scale[:, None, None]
        self.bias = (
            layer["conv.batch_norm.bias"]
            + (layer.get("conv.depthwise_conv.bias", 0) - layer["conv.batch_norm.running_mean"])
            * scale
        )

    def forward(self, x, valid, attn):
        n = x.shape[1]
        s = self.layer

        def norm(t, name):
            return F.layer_norm(t, (self.width,), *named(s, name))

        def ff(t, key):
            u = norm(t, "norm_" + key)
            v = F.silu(F.linear(u, *named(s, key + ".linear1")))
            return t + F.linear(v, *named(s, key + ".linear2")) * 0.5

        x = ff(x, "feed_forward1")
        t = norm(x, "norm_self_att")

        def heads(k):
            return F.linear(t, *named(s, "self_attn.linear_" + k)).reshape(1, n, 8, self.head)

        q = heads("q")
        k = heads("k").transpose(1, 2)
        v = heads("v").transpose(1, 2)
        content = (q + s["self_attn.pos_bias_u"]).transpose(1, 2) @ k.transpose(-2, -1)
        pos = (q + s["self_attn.pos_bias_v"]).transpose(1, 2) @ self.positions
        shifted = (
            F.pad(pos, (1, 0))
            .reshape(1, 8, 2 * n, n)[:, :, 1:, :]
            .reshape(1, 8, n, 2 * n - 1)[:, :, :, :n]
        )
        scores = (content + shifted) * (self.head**-0.5)
        probs = torch.softmax(torch.where(attn, scores, -10000.0), dim=-1)
        values = (torch.where(attn, probs, 0.0) @ v).transpose(1, 2).reshape(1, n, self.width)
        x = x + F.linear(values, *named(s, "self_attn.linear_out"))
        t = norm(x, "norm_conv").transpose(1, 2)
        a, b = F.conv1d(t, *named(s, "conv.pointwise_conv1")).chunk(2, dim=1)
        t = torch.where(valid, a * torch.sigmoid(b), 0.0)
        t = F.conv1d(t, self.depthwise, self.bias, padding=4, groups=self.width)
        x = x + F.conv1d(F.silu(t), *named(s, "conv.pointwise_conv2")).transpose(1, 2)
        return norm(ff(x, "feed_forward2"), "norm_out")


class Encoder(nn.Module):
    def __init__(self, cfg, sd, length):
        super().__init__()
        self.stem = weights(sd, "encoder.pre_encode.")
        self.n = (length + 7) // 8
        self.width = cfg["d_model"]
        self.xscale = math.sqrt(self.width) if cfg["xscaling"] else 1.0
        freq = np.exp(np.arange(0, self.width, 2) * (-math.log(10000.0) / self.width))
        angles = np.arange(self.n - 1, -self.n, -1)[:, None] * freq
        grid = np.stack([np.sin(angles), np.cos(angles)], axis=2).reshape(
            2 * self.n - 1, self.width
        )
        pos = torch.from_numpy(grid.T.copy())
        self.layers = nn.ModuleList(
            EncodeLayer(weights(sd, f"encoder.layers.{i}."), self.width, pos)
            for i in range(cfg["n_layers"])
        )

    def forward(self, mel, mel_length):
        x = mel.transpose(1, 2).unsqueeze(1)
        x = F.relu(F.conv2d(x, *named(self.stem, "conv.0"), stride=2, padding=1))
        for i in (2, 5):
            x = F.conv2d(x, *named(self.stem, f"conv.{i}"), stride=2, padding=1, groups=256)
            x = F.relu(F.conv2d(x, *named(self.stem, f"conv.{i + 1}")))
        x = (
            F.linear(x.transpose(1, 2).reshape(1, self.n, 4096), *named(self.stem, "out"))
            * self.xscale
        )
        count = torch.floor((mel_length.float() + 7.0) * 0.125).int()
        valid = (torch.arange(self.n, dtype=torch.int32) < count).reshape(1, 1, self.n)
        attn = (valid & valid.transpose(1, 2)).unsqueeze(1)
        for block in self.layers:
            x = block(x, valid, attn)
        # Keep one complete hidden vector together for direct joint inference.
        return x, count


class Decoder(nn.Module):
    def __init__(self, cfg, sd):
        super().__init__()
        pred = cfg["prednet"]
        self.embedding = sd["decoder.prediction.embed.weight"]
        self.projection = named(weights(sd, "joint."), "pred")
        self.recurrent = nn.LSTM(pred["pred_hidden"], pred["pred_hidden"], pred["pred_rnn_layers"])
        self.recurrent.load_state_dict(weights(sd, "decoder.prediction.dec_rnn.lstm."))

    def forward(self, targets, target_length, h, c):
        token = torch.where(target_length > 0, targets, 8202)
        x = F.embedding(token, self.embedding)
        y, (h, c) = self.recurrent(x, (h, c))
        return F.linear(y, *self.projection).transpose(1, 2), h, c


class Joint(nn.Module):
    def __init__(self, sd):
        super().__init__()
        self.sd = weights(sd, "joint.")

    def forward(self, encoder_step, decoder_step):
        en = F.linear(encoder_step.transpose(1, 2), *named(self.sd, "enc"))
        de = decoder_step.transpose(1, 2)
        out = F.linear(torch.relu(en + de), *named(self.sd, "joint_net.2")).unsqueeze(1)
        tokens = out[:, :, :, :8203]
        best = tokens.argmax(-1)
        confidence = tokens.softmax(-1).gather(-1, best.unsqueeze(-1)).squeeze(-1)
        duration = out[:, :, :, 8203:].argmax(-1)
        # Automatic recognition needs only the greedy decision. Expose the
        # existing FP16 scores so a script filter can rank them on demand.
        return best.int(), confidence, duration.int(), tokens


def convert(module, inputs, outputs, quantize):
    import coremltools as ct

    with torch.inference_mode():
        module.eval()
        args = tuple(t for _, t in inputs)
        traced = torch.jit.trace(module, args, check_trace=False)
        types = {torch.float32: np.float32, torch.int32: np.int32}
        ml = ct.convert(
            traced,
            convert_to="mlprogram",
            minimum_deployment_target=ct.target.macOS14,
            inputs=[
                ct.TensorType(name=key, shape=tuple(t.shape), dtype=types[t.dtype])
                for key, t in inputs
            ],
            outputs=[ct.TensorType(name=key, dtype=dt) for key, dt in outputs],
            compute_units=ct.ComputeUnit.CPU_ONLY,
            skip_model_load=True,
        )
        # Channel-wise signed weight quantization for the large encoder.
        # Preserve half precision for recurrent state and token decisions.
        if quantize:
            opt = ct.optimize.coreml
            config = opt.OptimizationConfig(
                global_config=opt.OpLinearQuantizerConfig(mode="linear_symmetric", dtype=np.int8)
            )
            ml = opt.linear_quantize_weights(ml, config=config)
        ml.user_defined_metadata.clear()
        return ml


def export(module, inputs, outputs, quantize, folder, compiler):
    ml = convert(module, inputs, outputs, quantize)
    with tempfile.TemporaryDirectory() as work:
        package = Path(work) / "model.mlpackage"
        ml.save(str(package))
        subprocess.run([compiler, package, folder], check=True)
    print("generated", folder, flush=True)


def share_weights(model, writer, offsets):
    """Deduplicate before compilation. Keep two macOS 14 ML Programs."""
    from coremltools.libmilstoragepython import _BlobStorageReader
    from coremltools.proto import MIL_pb2 as mil

    spec = model.get_spec()
    reader = _BlobStorageReader(str(Path(model.weights_dir) / "weight.bin"))
    formats = {
        mil.FLOAT16: (reader.read_fp16_data, writer.write_fp16_data),
        mil.INT8: (reader.read_int8_data, writer.write_int8_data),
    }
    block, = spec.mlProgram.functions["main"].block_specializations.values()
    for op in block.operations:
        for name in sorted(op.attributes):
            value = op.attributes[name]
            if not value.HasField("blobFileValue"):
                continue
            blob = value.blobFileValue
            if blob.fileName != "@model_path/weights/weight.bin":
                raise ValueError(f"Unexpected encoder weights: {blob.fileName}")
            dtype = value.type.tensorType.dataType
            read, write = formats[dtype]
            data = read(blob.offset)
            key = (dtype, hashlib.sha256(data).digest())
            if key not in offsets:
                offsets[key] = write(data)
            blob.offset = offsets[key]
    return spec


def export_encoders(cfg, sd, out, compiler):
    import coremltools as ct
    from coremltools.libmilstoragepython import _BlobStorageWriter

    with tempfile.TemporaryDirectory() as work:
        weights = Path(work) / "weights"
        weights.mkdir()
        writer = _BlobStorageWriter(str(weights / "weight.bin"))
        offsets = {}
        specs = {}
        # The full 15-second graph remains available for final recognition.
        # The 8-second preview has 32 spare frames for alignment and edge padding.
        for name, frames in [("Encoder", 1501), ("Preview", 832)]:
            model = convert(
                Encoder(cfg["encoder"], sd, frames),
                [
                    ("mel", torch.zeros(1, 128, frames)),
                    ("mel_length", torch.tensor([frames], dtype=torch.int32)),
                ],
                [("encoder", np.float32), ("encoder_length", np.int32)],
                True,
            )
            specs[name] = share_weights(model, writer, offsets)
            del model
        del writer
        for name, spec in specs.items():
            package = Path(work) / (name + ".mlpackage")
            ct.utils.save_spec(spec, str(package), weights_dir=str(weights))
            subprocess.run([compiler, package, out / (name + ".mlmodelc")], check=True)
        full = out / "Encoder.mlmodelc/weights/weight.bin"
        short = out / "Preview.mlmodelc/weights/weight.bin"
        with full.open("rb") as a, short.open("rb") as b:
            if hashlib.file_digest(a, "sha256").digest() != hashlib.file_digest(b, "sha256").digest():
                raise ValueError("Core ML did not preserve the shared encoder weights")
        short.unlink()
        short.hardlink_to(full)


def build(kind, root, out, compiler):
    name, digest = SOURCES[kind]
    cfg, sd = checkpoint(root / name, digest)
    width = cfg["encoder"]["d_model"]
    depth = cfg["decoder"]["prednet"]["pred_rnn_layers"]
    base = cfg["labels"]
    if len(base) != 8202 or base != cfg["joint"]["vocabulary"]:
        raise ValueError("Unexpected token vocabulary")
    out.mkdir(exist_ok=True, parents=True)
    (out / "vocabulary.json").write_text(
        json.dumps(
            {i: t.replace("▁", " ") for i, t in enumerate(base)}, ensure_ascii=False, indent=2
        )
        + "\n"
    )
    print("checkpoint", name, "width", width, "layers", depth, "tokens", len(base), flush=True)
    f32 = np.float32
    i32 = np.int32
    h = torch.zeros(depth, 1, 640)
    export(
        Decoder(cfg["decoder"], sd),
        [
            ("targets", torch.tensor([[8202]], dtype=torch.int32)),
            ("target_length", torch.tensor([1], dtype=torch.int32)),
            ("h_in", h),
            ("c_in", h.clone()),
        ],
        [("decoder", f32), ("h_out", f32), ("c_out", f32)],
        False,
        out / "Decoder.mlmodelc",
        compiler,
    )
    export(
        Joint(sd),
        [("encoder_step", torch.zeros(1, width, 1)), ("decoder_step", torch.zeros(1, 640, 1))],
        [
            ("token_id", i32),
            ("token_prob", f32),
            ("duration", i32),
            ("scores", np.float16),
        ],
        False,
        out / "JointDecisionv3.mlmodelc",
        compiler,
    )
    export_encoders(cfg, sd, out, compiler)


if __name__ == "__main__":
    a = argparse.ArgumentParser()
    a.add_argument("kind", choices=tuple(SOURCES))
    a.add_argument("root", type=Path)
    a.add_argument("out", type=Path)
    a.add_argument("compiler", type=Path)
    args = a.parse_args()
    torch.set_num_threads(2)
    torch.manual_seed(123)
    build(args.kind, args.root, args.out, args.compiler)
