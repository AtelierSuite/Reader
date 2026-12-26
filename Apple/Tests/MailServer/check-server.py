#!/usr/bin/env python3
"""Starts the test server on a free port and checks it with Python's own IMAP client."""
import email
import imaplib
import re
import ssl
import subprocess
import sys
import time
from email import policy
from pathlib import Path

DIRECTORY = Path(__file__).resolve().parent
HEADERS = "(UID BODY.PEEK[HEADER.FIELDS (FROM SUBJECT LIST-ID)])"


def uids(client, *criteria):
    return client.uid("SEARCH", *criteria)[1][0].split()


def check(port):
    context = ssl.create_default_context(cafile=DIRECTORY / "Certificates" / "ca.pem")
    client = imaplib.IMAP4_SSL("localhost", port, ssl_context=context)
    try:
        client.login("reader@mail.test", "wrong")
        raise AssertionError("A wrong password was accepted")
    except imaplib.IMAP4.error:
        pass
    client.login("reader@mail.test", "test1234")
    assert client.select("INBOX", readonly=True)[0] == "OK"
    count = len(uids(client, "ALL"))
    assert count >= 12
    assert uids(client, "UID", "3:5") == [b"3", b"4", b"5"]
    headers = email.message_from_bytes(client.uid("FETCH", "1", HEADERS)[1][0][1])
    assert headers.keys() == ["From", "Subject", "List-Id"], headers.keys()
    parts = [part for part in client.uid("FETCH", "1:12", "(UID BODY.PEEK[])")[1] if isinstance(part, tuple)]
    assert len(parts) == 12
    for _, content in parts:
        message = email.message_from_bytes(content, policy=policy.default)
        assert message["Subject"].startswith(("#", "第"))
        assert message.get_body(("html", "plain")).get_content().strip()
    deadline = time.monotonic() + 10
    while len(uids(client, "ALL")) == count:
        assert time.monotonic() < deadline, "No new message arrived"
        time.sleep(0.2)
    client.logout()


server = subprocess.Popen([sys.executable, DIRECTORY / "server.py", "--port", "0", "--interval", "1"],
                          stdout=subprocess.PIPE, text=True)
try:
    for line in server.stdout:
        listening = re.search(r"listening on localhost:(\d+)", line)
        if listening:
            check(int(listening.group(1)))
            print("Mail server checks passed")
            break
    else:
        sys.exit("The server did not start")
finally:
    server.terminate()
    server.wait()
