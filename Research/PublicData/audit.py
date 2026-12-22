#!/usr/bin/env python3
"""Reproduce the external corpus notes. No inference or external code execution.

Requires Python 3.11+ and duckdb. Reads only files in PublicSources.json.
The optional evidence file contains file names and 1-based data rows, never text.
"""
import argparse
import csv
import hashlib
import json
import re
import tempfile
import unicodedata
import urllib.parse
import urllib.request
from collections import Counter, defaultdict
from pathlib import Path

import duckdb


HERE = Path(__file__).resolve().parent
PINS = json.loads((HERE / "PublicSources.json").read_bytes())
DB = duckdb.connect(config={"threads": 1, "memory_limit": "660MB",
                            "autoload_known_extensions": False,
                            "autoinstall_known_extensions": False})


def sha(path):
    with path.open("rb") as fp:
        return hashlib.file_digest(fp, "sha256").hexdigest()


def sources(folder, fetch):
    """Refuse partial snapshots or alternate unpinned versions."""
    for key, pin in PINS.items():
        base = {"github": "https://raw.githubusercontent.com/{repo}/{revision}",
                "hf": "https://huggingface.co/datasets/{repo}/resolve/{revision}"}[pin["host"]]
        for name, info in pin["files"].items():
            path = folder / key / name
            if not path.resolve().is_relative_to(folder.resolve()):
                raise ValueError(f"Outside the data directory at {path}")
            if fetch and not path.exists():
                url = base.format(**pin) + "/" + urllib.parse.quote(name)
                path.parent.mkdir(parents=True, exist_ok=True)
                with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as fp:
                    temp = Path(fp.name)
                try:
                    with urllib.request.urlopen(url, timeout=120) as src, temp.open("wb") as fp:
                        while block := src.read(1024 * 1024):
                            fp.write(block)
                            if fp.tell() > info["size"]:
                                raise ValueError(f"Oversize response for {path}")
                    if temp.stat().st_size != info["size"] or sha(temp) != info["sha256"]:
                        raise ValueError(f"Download differs for {path}")
                    temp.replace(path)
                finally:
                    temp.unlink(missing_ok=True)
            elif not path.is_file() or path.stat().st_size != info["size"] or sha(path) != info["sha256"]:
                raise ValueError(f"Missing or different file at {path}")


def records(path):
    if path.suffix == ".jsonl":
        with path.open(encoding="utf-8") as fp:
            for line in fp:
                yield json.loads(line)
    elif path.suffix == ".json":
        yield from json.loads(path.read_bytes())
    else:
        columns = "id, rendition_id, category, transcript, final_text" if "corpus-" in path.parent.name else "*"
        cur = DB.execute(f"SELECT {columns} FROM read_parquet(?)", [str(path)])
        keys = [x[0] for x in cur.description]
        while rows := cur.fetchmany(1024):
            for row in rows:
                yield dict(zip(keys, row))


def rows(folder, key, prefix):
    for name in sorted(PINS[key]["files"]):
        if name.startswith(prefix):
            for i, record in enumerate(records(folder / key / name), 1):
                yield f"{key}/{name}", i, record


def norm(text):
    return " ".join(re.findall(r"\w+", unicodedata.normalize("NFC", text).casefold()))


def words(text):
    s = unicodedata.normalize("NFC", text or "").casefold().replace("’", "'")
    return re.findall(r"\w+(?:'\w+)?", s)


def distance(x, y):
    if x == y:
        return 0
    prev = list(range(len(y) + 1))
    for j, a in enumerate(x, 1):
        curr = [j]
        for i, b in enumerate(y, 1):
            curr.append(min(prev[i] + 1, curr[-1] + 1, prev[i-1] + (a != b)))
        prev = curr
    return prev[-1]


def digest(value):
    return hashlib.sha256(value.encode("utf-8")).digest()


def extract(key, r):
    if key == "dict":
        return r["input"], r.get("output", r.get("expected"))
    if key == "sotto":
        return r["input"], r["output"]
    if key == "handy":
        user, assistant = r["messages"]
        if [user["role"], assistant["role"]] != ["user", "assistant"]:
            raise ValueError("Unexpected chat format")
        return user["content"], assistant["content"]
    if key == "fleet":
        return " ".join(r["words"]), r["clean"]
    if key == "duct":
        return r["dictated"], r["final_text"]
    if key == "gensec":
        return r["hypothesis"][0], r["transcription"]
    if key == "hypost":
        return r["input"][0], r["output"]
    raise KeyError(key)


def inspect_spans(src, tgt, counts, flag, path, i):
    """Find review candidates, without assuming the recognizer or the writer was right."""
    src_numbers = re.findall("[0-9]+", src)
    tgt_numbers = re.findall("[0-9]+", tgt)
    changed = (len(src_numbers) == len(tgt_numbers) == 1 and src_numbers != tgt_numbers
               and 2 <= len(src_numbers[0]) == len(tgt_numbers[0]) <= 4)
    holes = src.casefold().count("<unk>")
    counts.update(one_number_changed=changed, unknown_source_rows=holes > 0,
                  unknown_source_markers=holes, unknown_target_rows="<unk>" in tgt.casefold())
    if changed:
        flag(path, i, "one_number_changed")
    if holes:
        flag(path, i, "unknown_in_transcript")
    if path.startswith(("handy/", "sotto/")):
        # A period may alter the magnitude, or just be part of a version label.
        digits = r"[0-9]+"
        def plain(text):
            return re.sub(r"(?<=[0-9]),(?=[0-9]{3}\b)", "", text)
        a = re.findall(digits, plain(src))
        b = plain(tgt)
        decimal = (a != re.findall(digits, b) and
                   a == re.findall(digits, re.sub(r"(?<=[0-9])\.(?=[0-9])", "", b)))
        counts["possible_missing_point"] += int(decimal)
        if decimal:
            flag(path, i, "possible_missing_point")
    if path.startswith("handy/"):
        changed_terminal = (src.strip().endswith("?") and tgt.strip().endswith(".") and "?" not in tgt)
        counts["question_to_period"] += int(changed_terminal)
        if changed_terminal:
            flag(path, i, "question_to_period")


def has_negation(terms):
    cues = {"not", "no", "never", "nothing", "none", "nobody", "neither", "nor",
            "nowhere", "without", "cannot"}
    return any(s in cues or s.endswith("n't") for s in terms)


# Pairs are exact Unicode strings. A held-out row counts once even if a training
# pair appears many times. Matching only a target has a different interpretation.
# Exploratory English word lists for studying order effects in the Handy splits.
# A reference can keep a name without endorsing it. Count mentions only.
ALTERNATIVES = {
    'day': 'monday tuesday wednesday thursday friday saturday sunday',
    'month': 'january february march april may june july august september october november december',
    'city': 'warsaw london oslo vienna seattle munich dublin singapore lisbon chicago frankfurt madrid boston paris zurich austin sydney prague toronto',
    'person': 'priya aisha noah omar sofia john elena lucas fatima diego lena clara sarah mei susan ravi arjun hugo michael beatriz carlos yuki nadia ingrid tom jane rahul hannah kwame',
}
ALTERNATIVES = {k:set(v.split()) for k,v in ALTERNATIVES.items()}


def choice_positions(folder, prefix):
    groups = defaultdict(Counter)
    matches = 0
    for _, _, row in rows(folder, "handy", prefix):
        source, target = extract("handy", row)
        spoken, written = words(source), set(words(target))
        used = False
        for group, lex in ALTERNATIVES.items():
            terms = [v for v in spoken if v in lex]
            want = written & lex
            if len(set(terms)) < 2 or len(want) != 1 or not want < set(terms):
                continue
            used = True
            for key in ("all", group):
                groups[key].update(comparisons=1, first=terms[0] in want, last=terms[-1] in want,
                                   other=not (terms[0] in want or terms[-1] in want))
        matches += int(used)
    return dict(rows=matches, **groups)


def compare(folder, key, parts, flag):
    pairs, variants, target_words = Counter(), defaultdict(set), set()
    fleet_raw, fleet_norm = set(), set()
    if key == "handy":
        for _, _, r in rows(folder, "fleet", "data/test."):
            src = extract("fleet", r)[0]
            fleet_raw.add(src)
            fleet_norm.add(norm(src))
    train = Counter()
    for path, i, r in rows(folder, key, parts["train"]):
        src, tgt = extract(key, r)
        if key not in ("gensec", "hypost"):
            inspect_spans(src, tgt, train, flag, path, i)
        a, b = digest(src), digest(tgt)
        pairs[a, b] += 1
        variants[a].add(b)
        x, y = norm(src), norm(tgt)
        target_words.add(digest(y))
        long = len(src.split()) >= 200
        train.update(same_lexical_content=x == y, input_300_plus=len(x.split()) >= 300,
                     words_200_plus=long, unchanged_200_plus=long and src == tgt)
        train.update(rows=1, unchanged=src == tgt, unchanged_trimmed=src.strip() == tgt.strip(),
                     empty_target=not tgt.strip())
        if key == "handy":
            overlap = norm(src) in fleet_norm
            train.update(in_fleet_test=src in fleet_raw, normalized_in_fleet_test=overlap)
            if overlap:
                flag(path, i, "normalized_input_in_fleet_test")
    train.update(unique_inputs=len(variants), unique_pairs=len(pairs),
                 conflicting_inputs=sum(len(v) > 1 for v in variants.values()))
    if train["conflicting_inputs"]:
        for path, i, r in rows(folder, key, parts["train"]):
            if len(variants[digest(extract(key, r)[0])]) > 1:
                flag(path, i, "input_has_multiple_training_targets")
    result = {"train": dict(train)}
    for split, prefix in parts.items():
        if split == "train":
            continue
        seen = set()
        counts = Counter()
        for path, i, r in rows(folder, key, prefix):
            src, tgt = extract(key, r)
            if key not in ("gensec", "hypost"):
                inspect_spans(src, tgt, counts, flag, path, i)
            a, b = digest(src), digest(tgt)
            seen.add(a)
            dup = (a, b) in pairs
            shared = digest(norm(tgt)) in target_words
            long = len(src.split()) >= 200
            counts.update(words_200_plus=long, unchanged_200_plus=long and src == tgt)
            counts.update(rows=1, unchanged=src == tgt, exact_input_in_train=a in variants,
                          exact_pair_in_train=dup, lexical_target_in_train=shared,
                          lexical_target_5plus_in_train=shared and len(norm(tgt).split()) >= 5)
            if dup:
                flag(path, i, "exact_pair_in_train")
            elif a in variants:
                flag(path, i, "exact_input_in_train_different_target")
            if shared and not dup:
                flag(path, i, "same_lexical_target_as_train")
        result[split] = dict(counts, unique_inputs=len(seen))
    return result


def linked(folder, output, flag):
    held = {r["id"]: extract("dict", r) for _, _, r in rows(folder, "dict", "heldout-")}
    bench = [(r["id"], extract("dict", r)) for _, _, r in rows(folder, "dict", "benchmark-")]
    output["dict"]["benchmark"] = dict(rows=len(bench), distinct_ids=len(dict(bench)),
                                       in_heldout=sum(held.get(k) == pair for k, pair in bench))
    for split, alt in [("train", "train.jsonl"), ("validation", "val.jsonl")]:
        def tally(prefix):
            return Counter((digest(r["input"]), digest(r["output"]))
                           for _, _, r in rows(folder, "sotto", prefix))
        main, other = tally("data/" + split), tally(alt)
        output["sotto"][split].update(jsonl_rows=other.total(),
                                       parquet_only=(main-other).total(),
                                       jsonl_only=(other-main).total())
    parts = Counter()
    fleet_groups = {}
    for split in ("train", "test", "validation"):
        groups = set()
        polarity = Counter()
        marks = {name: [] for name in ("fr", "es", "fr_adjacent", "fr_double_question",
                                       "fr_extra_question", "es_unclosed", "es_lost_question")}
        for path, i, r in rows(folder, "fleet", f"data/{split}."):
            if split == "test":
                parts[f"{r['lang']}-{r['part']}"] += 1
            groups.add(r["src"])
            lang, clean, raw = r["lang"], r["clean"], " ".join(r["words"])
            if lang in ("fr", "es"):
                marks[lang].append(r["src"])
            if lang == "fr" and re.search(r"[,;.:!?]\s+[;:!?]", clean):
                marks["fr_adjacent"].append(r["src"])
                flag(path, i, "fr_adjacent_marks")
                if "? ?" in clean:
                    marks["fr_double_question"].append(r["src"])
                    if clean.count("?") > raw.count("?"):
                        marks["fr_extra_question"].append(r["src"])
            if lang == "es" and "¿" in clean and "?" not in clean:
                marks["es_unclosed"].append(r["src"])
                flag(path, i, "es_unclosed_question")
                if "?" in raw:
                    marks["es_lost_question"].append(r["src"])
            kept = " ".join(w for w, remove in zip(r["words"], r["delete"]) if not remove)
            if len(r["words"]) != len(r["delete"]) or words(kept) != words(r["clean"]):
                raise ValueError(f"Unaligned Fleet delete labels at {r['id']}")
            if r["part"] == "A" and r["lang"] == "en":
                deleted = " ".join(w for w, remove in zip(r["words"], r["delete"]) if remove)
                hit = has_negation(words(deleted))
                last = hit and not has_negation(words(kept))
                polarity.update(english_a=1, deleted_negative_cue=int(hit), no_negative_cue_left=int(last))
                if hit:
                    flag(path, i, "no_negative_cue_left" if last else "negative_cue_also_kept")
        output["fleet"][split]["marks"] = {
            k: {"rows": len(v), "sources": len(set(v))} for k, v in marks.items()
        }
        output["fleet"][split].update(polarity)
        fleet_groups[split] = groups
    output["fleet"]["delete_labels_reproduce_words"] = True
    output["fleet"]["test_language_part"] = dict(parts)
    for split in ("test", "validation"):
        output["fleet"][split]["unique_src_in_train"] = len(fleet_groups[split] & fleet_groups["train"])
    text = {r["id"]: r for _, _, r in rows(folder, "duct", "data/test-")}
    output["duct"]["test"]["lists_no_dictionary"] = sum(bool(t["lists"] and not t["dictionary"])
                                                        for t in text.values())
    join = Counter()
    ids = set()
    for path, i, r in rows(folder, "audio", "data/corpus-"):
        ids.add(r["rendition_id"])
        target = text.get(r["rendition_id"])
        join["audio_rows"] += 1
        if not target:
            flag(path, i, "unmatched_rendition")
            continue
        same = target["final_text"] == r["final_text"]
        join.update(joined=1, lists=r["category"] == "list", different_targets=not same,
                    different_list_option=(not same and r["category"] == "list" and not target["lists"]),
                    same_lists_no_dictionary=bool(same and target["lists"] and not target["dictionary"]))
        if not same:
            flag(path, i, "speech_text_target_difference")
    output["audio"] = dict(join, unique_renditions=len(ids))


def fluid(folder, flag):
    sources, triples, docs = defaultdict(set), defaultdict(set), defaultdict(set)
    data = list(rows(folder, "fluid", "data/eval-"))
    counts = Counter()
    for _, _, r in data:
        a, b = r["asr_text"], r["clean_target"]
        ctx = (r["prev_text"], a, r["post_text"])
        if b.strip() and b != b.strip():
            counts.update(outer_whitespace=1, leading_whitespace=b != b.lstrip(),
                          trailing_whitespace=b != b.rstrip(),
                          edge_newline=b.startswith("\n") or b.endswith("\n"),
                          outer_whitespace_without_context=not (ctx[0] or ctx[2]))
        numbers = set(re.findall(r"\d+", b)) - set(re.findall(r"\d+", a))
        context = set(re.findall(r"\d+", " ".join((ctx[0] or "", ctx[2] or ""))))
        counts.update(digit_run_absent_from_asr=bool(numbers),
                      all_extra_digit_runs_in_context=bool(numbers) and numbers <= context)
        sources[a].add(b)
        triples[ctx].add(norm(b))
        docs[r["document_id"], ctx].add(norm(b))
        counts.update(rows=1, empty_input=not a.strip(), empty_target=not b.strip(),
                      nonempty_target_with_context=bool(b and (ctx[0] or ctx[2])))
    for path, i, r in data:
        ctx = (r["prev_text"], r["asr_text"], r["post_text"])
        inspect_spans(ctx[1], r["clean_target"], counts, flag, path, i)
        target = r["clean_target"]
        if target.strip() and target != target.strip():
            flag(path, i, "target_outer_whitespace")
        if r["row_id"] == "row_04PW2TJ1QYTY344DMB6BA6VZS8":
            if not all(token in ctx[0] and token in r["clean_target"] and token not in ctx[1]
                       for token in ("Leech", "1941")):
                raise ValueError("Unexpected context for example")
            flag(path, i, "example_name_and_year_from_context")
        if len(sources[ctx[1]]) > 1:
            counts["multiple_target_rows"] += 1
            flag(path, i, "multiple_targets_for_asr_only")
        if len(triples[ctx]) > 1:
            flag(path, i, "multiple_lexical_targets_in_context")
    def conflicts(keys):
        return sum(len(x) > 1 for x in keys.values())
    return dict(counts, documents=len({r["document_id"] for _, _, r in data}),
                distinct_asr=len(sources), multiple_target_inputs=conflicts(sources),
                multiple_lexical_targets_in_context=conflicts(triples),
                multiple_lexical_targets_in_same_document_context=conflicts(docs))


def recognition(folder, key, flag):
    placeholders = {}
    counts = Counter()
    training_first, training_five = set(), set()
    for split in ("train", "test"):
        prefix = ("data/" if key == "gensec" else "") + split
        dummy = Counter()
        for path, i, r in rows(folder, key, prefix):
            if key == "gensec":
                hyps, ref = r["hypothesis"], r["transcription"]
                if r["input1"] is None:
                    counts[f"{split}_input1_null"] += 1
                    flag(path, i, "null_input1")
                if ref.startswith("placeholder") and r["source"] == "all_et05_real":
                    dummy[tuple(hyps), ref] += 1
                    flag(path, i, "placeholder_reference")
                    continue
            else:
                hyps, ref = r["input"], r["normalized_output"]
            first = digest(json.dumps([hyps[0], ref], ensure_ascii=False))
            full = digest(json.dumps([hyps, ref], ensure_ascii=False))
            if split == "train":
                training_first.add(first)
                training_five.add(full)
            else:
                if first in training_first:
                    counts["first_and_reference_shared"] += 1
                    flag(path, i, "shared_first_and_recognition_reference")
                if full in training_five:
                    counts.update(all_five_and_reference_shared=1,
                                  shared_five_with_5plus_reference=len(ref.split()) >= 5)
                    flag(path, i, "shared_all_five_and_recognition_reference")
                target = words(ref)
                errors = [distance(words(h), target) for h in hyps]
                if len(errors) != 5:
                    raise ValueError(f"Expected five alternatives at {path} row {i}")
                counts.update(scored=1, words=len(target), first_errors=errors[0],
                              oracle_errors=min(errors), oracle_improves=min(errors) < errors[0])
        placeholders[split] = dummy
    result = dict(counts)
    if key == "gensec":
        a, b = placeholders["train"], placeholders["test"]
        result.update(placeholder_train=a.total(), placeholder_test=b.total(),
                      shared_placeholder_rows=(a & b).total(), shared_placeholder_groups=len(a & b))
    return result


def fleurs(folder):
    # Match the Mac draw using the public tables. Keep one reading per prompt
    # per locale, up to 80 per recorded label, then fill to 160 if needed.
    details, selected = {}, set()
    for locale in ("en_us", "fr_fr", "de_de", "nl_nl"):
        path = folder / "fleurs" / "data" / locale / "test.tsv"
        table = [line.split("\t") for line in path.read_text(encoding="utf-8").splitlines()]
        ordered = sorted(table, key=lambda a: digest("Zeg-FLEURS-a1|" + locale + "|" + a[1]))
        used, tally = set(), Counter()
        for limit in [80, 160]:
            for record in ordered:
                uid, name, gender = record[0], record[1], record[6]
                if len(used) < 160 and uid not in used and tally[gender] < limit:
                    selected.add(locale + "-" + Path(name).stem)
                    used.add(uid)
                    tally[gender] += 1
        details[locale] = dict(rows=len(table), prompts=len({r[0] for r in table}),
                               labels=dict(Counter(r[6] for r in table)), sample=dict(tally))
    return details, selected


def vesper(folder, flag, selected):
    counts, ids, stems = Counter(), set(), set()
    for path, i, r in rows(folder, "vesper", "data/transcripts."):
        ids.add(r["sample_id"])
        stems.add(r["sample_id"].split("--")[0])
        counts.update(rows=1, error=bool(r["error"]), missing_reference=not r["reference_normalized"])
        clean = r["cleaned_text"]
        if clean is None:
            continue
        raw = r["hypothesis_raw"]
        same = words(raw) == words(clean)
        counts.update(clean_field=1, nonempty=bool(clean), exact=raw == clean, lexical_equal=same)
        if r["asr_model"] == "nvidia/parakeet-tdt-0.6b-v3":
            counts.update(parakeet_v3_with_clean=1, parakeet_v3_exact=raw == clean)
        if same:
            flag(path, i, "same_lexical_content_after_cleanup")
        before, after = r["raw_score"] or {}, r["cleaned_score"] or {}
        if (not r["error"] and r["reference_normalized"] and before.get("wordErrorRate")
                and before["wordErrorRate"]["referenceUnits"] and after.get("wordErrorRate")):
            counts.update(paired=1, equal_scores=before == after)
    return dict(counts, sample_ids=len(ids), sample_stems=len(stems), paired_fleurs_stems=len(selected & stems))


SPLITS = {
    "dict": {"train": "train-", "test": "heldout-"},
    "sotto": {"train": "data/train-", "validation": "data/validation-"},
    "handy": {"train": "handy_editor.", "test": "handy_eval."},
    "duct": {"train": "data/train-", "test": "data/test-"},
    "fleet": {"train": "data/train.", "validation": "data/validation.", "test": "data/test."},
    "gensec": {"train": "data/train-", "test": "data/test-"},
    "hypost": {"train": "train/", "test": "test/"},
}


def group(key, r):
    if key == "fleet":
        return key, r["src"]
    if key in ("duct", "audio"):
        return "duct", r["id" if key == "duct" else "rendition_id"].rsplit("-", 1)[0]
    return None


def fields(key, r):
    if key == "audio":
        return r["transcript"], r["final_text"]
    if key == "fluid":
        return r["asr_text"], r["clean_target"]
    if key == "vesper":
        return r["hypothesis_raw"] or "", r["reference_normalized"] or ""
    return extract(key, r)


def windows(words):
    for i in range(len(words) - 11):
        yield digest(" ".join(words[i:i+12]))


def protect(folder, flag):
    """High-recall screening. A hit is a reason to inspect, never a quality label."""
    held = {**SPLITS, "fluid": {"test": "data/eval-"}, "audio": {"test": "data/corpus-"},
            "vesper": {"test": "data/transcripts."}}
    exact, masked, spans, families = set(), set(), set(), set()
    for key, parts in held.items():
        for split, prefix in parts.items():
            if split == "train":
                continue
            for _, _, r in rows(folder, key, prefix):
                if family := group(key, r):
                    families.add(family)
                for text in fields(key, r):
                    normal = norm(text)
                    tokens = normal.split()
                    if tokens:
                        exact.add(normal)
                    if len(tokens) >= 5:
                        masked.add(re.sub(r"\b\d+\b", "N", normal))
                    spans.update(windows(tokens))
    summary = {}
    for key, parts in SPLITS.items():
        n = Counter()
        for path, i, r in rows(folder, key, parts["train"]):
            s = [norm(t) for t in fields(key, r)]
            family = group(key, r) in families
            same = any(t in exact for t in s)
            broad = any(re.sub(r"\b\d+\b", "N", t) in masked for t in s)
            span = any(w in spans for t in s for w in windows(t.split()))
            if family or same or broad or span:
                n.update(flagged=1, short_only=not (family or broad or span),
                         shared_span=span, family=family)
                for rule, hit in [("same_family", family), ("same_words", same),
                                  ("same_number_mask_5plus", broad), ("shared_12_words", span)]:
                    if hit:
                        flag(path, i, "screen_" + rule)
        summary[key] = dict(n)
    return summary


def audit(folder, flag):
    out = {k: compare(folder, k, v, flag) for k, v in SPLITS.items()}
    linked(folder, out, flag)
    for split, prefix in SPLITS["handy"].items():
        out["handy"][split]["choice_positions"] = choice_positions(folder, prefix)
    out["fluid"] = fluid(folder, flag)
    out["fleurs"], selected = fleurs(folder)
    out["vesper"] = vesper(folder, flag, selected)
    for k in ("gensec", "hypost"):
        out[k]["recognition"] = recognition(folder, k, flag)
    out["screen"] = protect(folder, flag)
    return {"manifest_sha256": sha(HERE / "PublicSources.json"), "results": out}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, help="Local snapshots under the short names from the manifest")
    parser.add_argument("--download", action="store_true", help="Fetch missing pinned files, about 1.03 GB")
    parser.add_argument("--evidence", type=Path, help="Write a new CSV of flags and 1-based data rows")
    parser.add_argument("--check", action="store_true", help="Compare with the bundled findings.json")
    args = parser.parse_args()
    sources(args.folder, args.download)
    if args.evidence:
        with args.evidence.open("x", encoding="utf-8", newline="") as fp:
            writer = csv.writer(fp)
            writer.writerow(["path", "data_row", "rule"])
            result = audit(args.folder, lambda *row: writer.writerow(row))
    else:
        result = audit(args.folder, lambda *row: None)
    print(json.dumps(result, indent=2, sort_keys=True))
    if args.check and result != json.loads((HERE / "findings.json").read_bytes()):
        raise SystemExit("Local counts differ from the accompanying findings")


if __name__ == "__main__":
    main()
