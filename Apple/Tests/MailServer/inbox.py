import re
import time
from datetime import datetime, timezone

from messages import KINDS


def log(text):
    print(f"{datetime.now():%H:%M:%S} {text}", flush=True)


class Mailbox:
    def __init__(self, generator):
        self.generator = generator
        self.messages = []
        self.uid_validity = int(time.time())

    def deliver(self, when=None, kind=None):
        number = len(self.messages) + 1
        if kind is None:
            kinds, weights = zip(*KINDS)
            kind = self.generator.choices(kinds, weights)[0]
        message = kind(number, when or datetime.now(timezone.utc).astimezone(), self.generator)
        self.messages.append(re.sub(rb"\r?\n", b"\r\n", message.as_bytes()))
        log(f"delivered uid={number} kind={kind.__name__}")

    def uids(self, sequence):
        last = len(self.messages)
        chosen = set()
        for part in sequence.split(","):
            bounds = [last if bound == "*" else int(bound) for bound in part.split(":")]
            chosen.update(range(max(min(bounds), 1), min(max(bounds), last) + 1))
        return sorted(chosen)


def section(raw, item):
    head, _, body = raw.partition(b"\r\n\r\n")
    fields = re.search(r"HEADER\.FIELDS \(([^)]*)\)", item, re.I)
    if fields:
        wanted = {name.lower() for name in fields.group(1).split()}
        headers = re.split(rb"\r\n(?![ \t])", head)
        kept = [header for header in headers if header.split(b":", 1)[0].decode().lower() in wanted]
        return b"".join(header + b"\r\n" for header in kept) + b"\r\n"
    if "[HEADER]" in item.upper():
        return head + b"\r\n\r\n"
    return body if "[TEXT]" in item.upper() else raw
