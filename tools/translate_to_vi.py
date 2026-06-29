#!/usr/bin/env python3
from __future__ import annotations

import json
import re
import sys
import time
import urllib.parse
import urllib.request
from collections import Counter
from pathlib import Path
from typing import Iterable


ROOT = Path(__file__).resolve().parents[1]
SOURCE_ROOT = ROOT / "extracted-en-US"
TARGET_ROOT = ROOT / "translated-vi-VN"
CACHE_PATH = ROOT / ".translation-cache-en-vi.json"

LANG_SOURCE = "en"
LANG_TARGET = "vi"
TOKEN_PREFIX = "VNTOKEN"
TOKEN_RE = re.compile(r"VNTOKEN\d{4}")

JSON_TARGETS = (
    (SOURCE_ROOT / "ion-dist" / "en-US.json", TARGET_ROOT / "ion-dist" / "vi-VN.json"),
    (SOURCE_ROOT / "desktop-shell" / "en-US.json", TARGET_ROOT / "desktop-shell" / "vi-VN.json"),
    (SOURCE_ROOT / "statsig" / "en-US.json", TARGET_ROOT / "statsig" / "vi-VN.json"),
)
LOCALIZABLE_SOURCE = SOURCE_ROOT / "macos" / "Localizable.strings"
LOCALIZABLE_TARGET = TARGET_ROOT / "macos" / "Localizable.strings"

MANUAL_OVERRIDES = {
    ("ion-dist", "9VQSbE/1G7"): "Bạn dự định <format>sử dụng Claude</format> như thế nào?",
    (
        "ion-dist",
        "MIdKd+M0nR",
    ): "Bạn đồng ý rằng Anthropic sẽ tính phí thẻ của bạn với số tiền ở trên ngay bây giờ và định kỳ hàng tháng cho đến khi bạn hủy theo <terms>điều khoản</terms> của chúng tôi.",
    (
        "ion-dist",
        "Rsu0mZKoZC",
    ): "Bạn đồng ý rằng Anthropic sẽ tính phí thẻ của bạn với số tiền ở trên ngay bây giờ và định kỳ hàng tháng cho đến khi bạn hủy theo <terms>điều khoản</terms> của chúng tôi, bao gồm cả việc thực hiện quyền hủy đăng ký trong vòng 14 ngày kể từ ngày đăng ký. Nếu bạn hủy trong 14 ngày đó, người dùng đủ điều kiện sẽ được hoàn tiền theo tỷ lệ.",
    (
        "ion-dist",
        "Z/kXN1TcVJ",
    ): "Giao nhiệm vụ cho Claude và quay lại khi công việc hoàn tất.{br}<muted>Nhận bản dùng thử miễn phí {trialDays} ngày, không cần thẻ tín dụng.</muted>",
    (
        "ion-dist",
        "ZS3QbATA1D",
    ): "Bạn đồng ý rằng Anthropic sẽ tính phí thẻ của bạn với số tiền ở trên ngay bây giờ và định kỳ hàng năm cho đến khi bạn hủy theo <terms>điều khoản</terms> của chúng tôi.",
}


class Protector:
    def __init__(self) -> None:
        self.items: list[str] = []

    def token(self, value: str) -> str:
        token = f"{TOKEN_PREFIX}{len(self.items):04d}"
        self.items.append(value)
        return token

    def restore(self, value: str) -> str:
        for index, item in enumerate(self.items):
            value = value.replace(f"{TOKEN_PREFIX}{index:04d}", item)
        return value


def read_json(path: Path) -> dict[str, object]:
    with path.open("r", encoding="utf-8") as handle:
        data = json.load(handle)
    if not isinstance(data, dict):
        raise SystemExit(f"Unsupported JSON structure: {path}")
    return data


def write_json(path: Path, data: dict[str, object]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as handle:
        json.dump(data, handle, ensure_ascii=False, indent=2)
        handle.write("\n")


def load_cache() -> dict[str, str]:
    if not CACHE_PATH.is_file():
        return {}
    with CACHE_PATH.open("r", encoding="utf-8") as handle:
        data = json.load(handle)
    return data if isinstance(data, dict) else {}


def save_cache(cache: dict[str, str]) -> None:
    with CACHE_PATH.open("w", encoding="utf-8", newline="\n") as handle:
        json.dump(cache, handle, ensure_ascii=False, indent=2, sort_keys=True)
        handle.write("\n")


def has_letters(value: str) -> bool:
    return bool(re.search(r"[A-Za-z]", value))


def find_matching_brace(value: str, start: int) -> int:
    depth = 0
    for index in range(start, len(value)):
        char = value[index]
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return index
    return -1


def split_top_level_commas(value: str, limit: int) -> list[str]:
    parts: list[str] = []
    start = 0
    depth = 0
    for index, char in enumerate(value):
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
        elif char == "," and depth == 0:
            parts.append(value[start:index])
            start = index + 1
            if len(parts) == limit:
                break
    parts.append(value[start:])
    return parts


def protect_options(value: str, protector: Protector) -> str:
    output: list[str] = []
    index = 0
    while index < len(value):
        if value[index].isspace():
            output.append(value[index])
            index += 1
            continue

        selector_start = index
        while index < len(value) and not value[index].isspace() and value[index] != "{":
            index += 1
        selector = value[selector_start:index]
        if selector:
            output.append(protector.token(selector))

        while index < len(value) and value[index].isspace():
            output.append(value[index])
            index += 1

        if index < len(value) and value[index] == "{":
            end = find_matching_brace(value, index)
            if end == -1:
                output.append(value[index:])
                break
            body = value[index + 1 : end]
            output.append("{")
            output.append(protect_icu_text(body, protector))
            output.append("}")
            index = end + 1
        elif selector:
            continue
        else:
            output.append(value[index])
            index += 1

    return "".join(output)


def protect_placeholder(value: str, protector: Protector) -> str:
    parts = split_top_level_commas(value, 2)
    if len(parts) < 2:
        stripped = value.strip()
        if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_.$/-]*", stripped):
            return protector.token("{" + value + "}")
        if value.startswith("{") and value.endswith("}"):
            return "{" + protect_icu_text(value, protector) + "}"
        return "{" + protect_icu_text(value, protector) + "}"

    if len(parts) < 3:
        return protector.token("{" + value + "}")

    variable, formatter, rest = parts[0], parts[1], parts[2]
    formatter_name = formatter.strip()
    if formatter_name not in {"plural", "select", "selectordinal"}:
        return protector.token("{" + value + "}")

    variable_stripped = variable.strip()
    formatter_stripped = formatter.strip()
    variable_out = variable.replace(variable_stripped, protector.token(variable_stripped), 1)
    formatter_out = formatter.replace(formatter_stripped, protector.token(formatter_stripped), 1)
    return "{" + variable_out + "," + formatter_out + "," + protect_options(rest, protector) + "}"


def protect_icu_text(value: str, protector: Protector) -> str:
    output: list[str] = []
    index = 0
    while index < len(value):
        if value[index] == "{":
            end = find_matching_brace(value, index)
            if end == -1:
                output.append(value[index])
                index += 1
                continue
            output.append(protect_placeholder(value[index + 1 : end], protector))
            index = end + 1
            continue
        output.append(value[index])
        index += 1
    return "".join(output)


def protect_regexes(value: str, protector: Protector) -> str:
    patterns = [
        r"</?[A-Za-z][A-Za-z0-9]*(?:\s+[^<>]*?)?>",
        r"https?://[^\s<>)]+",
        r"`[^`]+`",
        r"%(\d+\$)?[+#\- 0]*(\d+|\*)?(\.(\d+|\*))?[A-Za-z@]",
        r"\$[A-Za-z_][A-Za-z0-9_]*",
        r"\\[nrt]",
    ]
    for pattern in patterns:
        value = re.sub(pattern, lambda match: protector.token(match.group(0)), value)
    return value


def protect_text(value: str) -> tuple[str, Protector, str, str]:
    leading = re.match(r"^\s*", value).group(0)
    trailing = re.search(r"\s*$", value).group(0)
    core = value[len(leading) : len(value) - len(trailing) if trailing else len(value)]
    protector = Protector()
    core = protect_regexes(core, protector)
    core = protect_icu_text(core, protector)
    return core, protector, leading, trailing


def translate_request(text: str) -> str:
    params = urllib.parse.urlencode(
        {
            "client": "gtx",
            "sl": LANG_SOURCE,
            "tl": LANG_TARGET,
            "dt": "t",
            "q": text,
        }
    )
    url = f"https://translate.googleapis.com/translate_a/single?{params}"
    with urllib.request.urlopen(url, timeout=45) as response:
        data = json.loads(response.read().decode("utf-8"))
    return "".join(part[0] for part in data[0] if part and part[0])


def translate_with_retries(text: str) -> str:
    last_error: Exception | None = None
    for attempt in range(5):
        try:
            return translate_request(text)
        except Exception as exc:  # noqa: BLE001
            last_error = exc
            time.sleep(1.5 * (attempt + 1))
    raise RuntimeError(f"Translation request failed: {last_error}") from last_error


def parse_batch_result(raw: str, expected: int) -> list[str] | None:
    matches = list(re.finditer(r"\[\[(\d+)]]\s*(.*?)(?=\n\[\[\d+]]|\Z)", raw, re.S))
    if len(matches) != expected:
        return None
    results = [""] * expected
    for match in matches:
        index = int(match.group(1))
        if index < 0 or index >= expected:
            return None
        results[index] = match.group(2).strip()
    return results


def translate_batch(protected_values: list[str]) -> list[str]:
    if not protected_values:
        return []
    payload = "\n".join(f"[[{index}]] {value}" for index, value in enumerate(protected_values))
    raw = translate_with_retries(payload)
    parsed = parse_batch_result(raw, len(protected_values))
    if parsed is not None:
        return parsed
    return [translate_with_retries(value).strip() for value in protected_values]


def chunk_items(items: list[tuple[str, str]], max_chars: int = 3600, max_items: int = 24) -> Iterable[list[tuple[str, str]]]:
    chunk: list[tuple[str, str]] = []
    size = 0
    for original, protected in items:
        projected = size + len(protected) + 16
        if chunk and (projected > max_chars or len(chunk) >= max_items):
            yield chunk
            chunk = []
            size = 0
        chunk.append((original, protected))
        size += len(protected) + 16
    if chunk:
        yield chunk


def translate_values(values: Iterable[str], cache: dict[str, str]) -> None:
    pending: list[tuple[str, str]] = []
    protectors: dict[str, tuple[Protector, str, str]] = {}

    for value in values:
        if value in cache:
            continue
        if not value or not has_letters(value):
            cache[value] = value
            continue
        protected, protector, leading, trailing = protect_text(value)
        if not protected or not has_letters(protected):
            cache[value] = value
            continue
        pending.append((value, protected))
        protectors[value] = (protector, leading, trailing)

    total = len(pending)
    done = 0
    for chunk in chunk_items(pending):
        originals = [item[0] for item in chunk]
        protected_values = [item[1] for item in chunk]
        translated_values = translate_batch(protected_values)
        for original, translated in zip(originals, translated_values):
            protector, leading, trailing = protectors[original]
            restored = protector.restore(translated)
            cache[original] = leading + restored + trailing
        done += len(chunk)
        if done % 240 == 0 or done == total:
            print(f"translated {done}/{total} new strings", flush=True)
            save_cache(cache)


def unescape_strings_value(value: str) -> str:
    return bytes(value, "utf-8").decode("unicode_escape")


def escape_strings_value(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def read_localizable_values(path: Path) -> list[str]:
    if not path.is_file():
        return []
    raw = path.read_bytes()
    encoding = "utf-16" if raw.startswith((b"\xff\xfe", b"\xfe\xff")) else "utf-8"
    text = raw.decode(encoding)
    return [unescape_strings_value(match.group(2)) for match in re.finditer(r'"((?:\\.|[^"\\])*)"\s*=\s*"((?:\\.|[^"\\])*)";', text)]


def write_localizable(path: Path, source: Path, cache: dict[str, str]) -> None:
    raw = source.read_bytes()
    encoding = "utf-16" if raw.startswith((b"\xff\xfe", b"\xfe\xff")) else "utf-8"
    text = raw.decode(encoding)
    output: list[str] = []
    last = 0
    pattern = re.compile(r'"((?:\\.|[^"\\])*)"\s*=\s*"((?:\\.|[^"\\])*)";')
    for match in pattern.finditer(text):
        output.append(text[last : match.start()])
        key = match.group(1)
        value = unescape_strings_value(match.group(2))
        translated = cache.get(value, value)
        output.append(f'"{key}" = "{escape_strings_value(translated)}";')
        last = match.end()
    output.append(text[last:])
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write("".join(output))


def collect_all_values() -> list[str]:
    values: list[str] = []
    for source, _target in JSON_TARGETS:
        if not source.is_file():
            continue
        values.extend(value for value in read_json(source).values() if isinstance(value, str))
    values.extend(read_localizable_values(LOCALIZABLE_SOURCE))
    return values


def validate_tokens(source: str, translated: str) -> list[str]:
    problems: list[str] = []
    _protected, protector, _leading, _trailing = protect_text(source)
    expected = Counter(protector.items)
    for item, count in expected.items():
        if translated.count(item) < count:
            problems.append(f"missing {item}")
    for token in TOKEN_RE.findall(translated):
        problems.append(f"unrestored token {token}")
    return problems


def write_outputs(cache: dict[str, str]) -> None:
    for source, target in JSON_TARGETS:
        if not source.is_file():
            continue
        domain = source.parent.name
        data = read_json(source)
        translated: dict[str, object] = {}
        problems = 0
        for key, value in data.items():
            if isinstance(value, str):
                new_value = MANUAL_OVERRIDES.get((domain, key), cache.get(value, value))
                issue = validate_tokens(value, new_value)
                if issue:
                    problems += 1
                translated[key] = new_value
            else:
                translated[key] = value
        write_json(target, translated)
        print(f"wrote {target.relative_to(ROOT)} ({len(translated)} keys, {problems} placeholder warnings)")

    if LOCALIZABLE_SOURCE.is_file():
        write_localizable(LOCALIZABLE_TARGET, LOCALIZABLE_SOURCE, cache)
        print(f"wrote {LOCALIZABLE_TARGET.relative_to(ROOT)}")


def main() -> int:
    cache = load_cache()
    values = collect_all_values()
    before = len(cache)
    translate_values(values, cache)
    save_cache(cache)
    print(f"cache entries: {before} -> {len(cache)}")
    write_outputs(cache)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        print("\ninterrupted", file=sys.stderr)
        raise SystemExit(130)
