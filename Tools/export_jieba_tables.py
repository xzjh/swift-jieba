#!/usr/bin/env python3
from __future__ import annotations

from pathlib import Path
import sys

try:
    import jieba
except ImportError as exc:
    raise SystemExit("Install Python jieba first: python -m pip install jieba==0.42.1") from exc

REPO_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO_ROOT / "Tools"))

from pack_table import pack

OUTPUT_DIR = REPO_ROOT / "Sources" / "Jieba" / "Resources"

DICT_MAGIC = b"SJBD"
HMM_MAGIC = b"SJBH"
POS_TAG_MAGIC = b"SJBT"
POS_HMM_MAGIC = b"SJBP"


def state_id(state: object) -> str:
    boundary, flag = state
    return f"{boundary}:{flag}"


def export_dict() -> None:
    jieba.initialize()
    entries = [(word, str(freq)) for word, freq in jieba.dt.FREQ.items()]
    entries.append(("__TOTAL__", str(jieba.dt.total)))
    out = OUTPUT_DIR / "jieba_dict.bin"
    pack(entries, out, DICT_MAGIC)
    print(f"wrote {out.relative_to(REPO_ROOT)} ({len(entries):,} entries)")


def export_hmm() -> None:
    from jieba.finalseg import prob_emit, prob_start, prob_trans

    entries: list[tuple[str, str]] = []
    for state, value in prob_start.P.items():
        entries.append((f"__START_{state}__", repr(value)))
    for source, targets in prob_trans.P.items():
        for target, value in targets.items():
            entries.append((f"__TRANS_{source}{target}__", repr(value)))
    for state, emissions in prob_emit.P.items():
        for char, value in emissions.items():
            entries.append((f"{state}{char}", repr(value)))

    out = OUTPUT_DIR / "jieba_hmm.bin"
    pack(entries, out, HMM_MAGIC)
    print(f"wrote {out.relative_to(REPO_ROOT)} ({len(entries):,} entries)")


def export_pos_tags() -> None:
    import jieba.posseg as posseg

    posseg.dt.initialize()
    entries = list(posseg.dt.word_tag_tab.items())
    out = OUTPUT_DIR / "jieba_pos_tags.bin"
    pack(entries, out, POS_TAG_MAGIC)
    print(f"wrote {out.relative_to(REPO_ROOT)} ({len(entries):,} entries)")


def export_pos_hmm() -> None:
    from jieba.posseg import char_state_tab_P, emit_P, start_P, trans_P

    entries: list[tuple[str, str]] = []
    states = list(trans_P.keys())
    state_ids = [state_id(state) for state in states]
    entries.append(("__STATES__", "\t".join(state_ids)))

    for state, value in start_P.items():
        entries.append((f"__START__{state_id(state)}", repr(value)))

    for source, targets in trans_P.items():
        source_id = state_id(source)
        target_ids = [state_id(target) for target in targets.keys()]
        entries.append((f"__NEXT__{source_id}", "\t".join(target_ids)))
        for target, value in targets.items():
            entries.append((f"__TRANS__{source_id}=>{state_id(target)}", repr(value)))

    for state, emissions in emit_P.items():
        source_id = state_id(state)
        for char, value in emissions.items():
            entries.append((f"__EMIT__{source_id}=>{char}", repr(value)))

    for char, states_for_char in char_state_tab_P.items():
        entries.append((f"__CHAR__{char}", "\t".join(state_id(state) for state in states_for_char)))

    out = OUTPUT_DIR / "jieba_pos_hmm.bin"
    pack(entries, out, POS_HMM_MAGIC)
    print(f"wrote {out.relative_to(REPO_ROOT)} ({len(entries):,} entries)")


def main() -> int:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    export_dict()
    export_hmm()
    export_pos_tags()
    export_pos_hmm()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
