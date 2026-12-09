import numpy as np


def encode_vector(v: np.ndarray) -> bytes:
    """float32 little-endian (4 × factors bytes)."""
    return np.asarray(v, dtype="<f4").tobytes()


def decode_vector(raw: bytes) -> np.ndarray:
    return np.frombuffer(raw, dtype="<f4").astype(np.float32)


def versions_to_delete(existing: set[int], new: int, previous: int | None) -> set[int]:
    """새 버전과 직전 current 를 제외한 나머지."""
    keep = {new} | ({previous} if previous is not None else set())
    return set(existing) - keep
