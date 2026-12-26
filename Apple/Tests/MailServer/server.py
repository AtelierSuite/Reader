#!/usr/bin/env python3
"""Read-only IMAP server over TLS that receives a random email on a fixed interval."""
import argparse
import asyncio
import random
import ssl
import subprocess
from datetime import datetime, timedelta, timezone
from pathlib import Path

from inbox import Mailbox, log
from messages import KINDS
from session import Session

DIRECTORY = Path(__file__).resolve().parent
CERTIFICATES = DIRECTORY / "Certificates"


def parse_options():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.ArgumentDefaultsHelpFormatter)
    parser.add_argument("--port", type=int, default=1993)
    parser.add_argument("--interval", type=float, default=15, help="seconds between messages")
    parser.add_argument("--backlog", type=int, default=12, help="messages already in the inbox at launch")
    parser.add_argument("--user", default="reader@mail.test")
    parser.add_argument("--password", default="test1234")
    parser.add_argument("--random-seed", type=int, help="repeat the same sequence of messages")
    return parser.parse_args()


def fill(mailbox, count):
    now = datetime.now(timezone.utc).astimezone()
    for index in range(count):
        kind = KINDS[index][0] if index < len(KINDS) else None
        mailbox.deliver(now - timedelta(hours=count - index), kind)


async def main():
    options = parse_options()
    if not (CERTIFICATES / "server.pem").exists():
        subprocess.run([DIRECTORY / "make-certificate.sh"], check=True)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(CERTIFICATES / "server.pem", CERTIFICATES / "server.key")
    mailbox = Mailbox(random.Random(options.random_seed))
    fill(mailbox, options.backlog)

    async def accept(reader, writer):
        await Session(mailbox, options.user, options.password).run(reader, writer)

    server = await asyncio.start_server(accept, "127.0.0.1", options.port, ssl=context)
    log(f"listening on localhost:{server.sockets[0].getsockname()[1]}, one message every {options.interval:g}s")
    log(f"sign in as {options.user} with password {options.password}")
    log(f'trust it once: xcrun simctl keychain <simulator> add-root-cert "{CERTIFICATES / "ca.pem"}"')
    while True:
        await asyncio.sleep(options.interval)
        mailbox.deliver()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
