import re
import ssl

from inbox import log, section


class Session:
    def __init__(self, mailbox, user, password):
        self.mailbox = mailbox
        self.credentials = [user, password]
        self.logged_in = False
        self.selected = False

    async def run(self, reader, writer):
        log("client connected")
        writer.write(b"* OK Reader test IMAP server ready\r\n")
        try:
            while True:
                await writer.drain()
                line = (await reader.readline()).decode("utf-8", "replace").rstrip("\r\n")
                if not line:
                    break
                tag, _, command = line.partition(" ")
                verb, _, arguments = command.partition(" ")
                log(f"C: {tag} LOGIN ***" if verb.upper() == "LOGIN" else f"C: {line}")
                if verb.upper() == "UID":
                    verb, _, arguments = arguments.partition(" ")
                verb = verb.upper()
                status, replies = self.respond(verb, arguments)
                for reply in replies:
                    writer.write(b"* " + reply + b"\r\n")
                writer.write(f"{tag} {status}\r\n".encode())
                log(f"S: {tag} {status} ({len(replies)} untagged)")
                if verb == "LOGOUT":
                    await writer.drain()
                    break
        except (ConnectionError, ssl.SSLError) as error:
            log(f"connection error: {error}")
        finally:
            writer.close()
            log("client disconnected")

    def respond(self, verb, arguments):
        completed = f"OK {verb} completed"
        if verb == "CAPABILITY":
            return completed, [b"CAPABILITY IMAP4rev1"]
        if verb == "NOOP":
            return completed, []
        if verb == "LOGOUT":
            return completed, [b"BYE see you"]
        if verb == "LOGIN":
            return self.login(arguments)
        if not self.logged_in:
            return "NO Log in first", []
        if verb == "LIST":
            return completed, [b'LIST (\\HasNoChildren) "/" "INBOX"']
        if verb in ("SELECT", "EXAMINE"):
            return self.select(arguments)
        if not self.selected:
            return "BAD Select a mailbox first", []
        if verb == "SEARCH":
            return self.search(arguments)
        if verb == "FETCH":
            return completed, self.fetch(arguments)
        return "BAD Unsupported command", []

    def login(self, arguments):
        values = [re.sub(r"\\(.)", r"\1", quoted) or bare
                  for quoted, bare in re.findall(r'"((?:\\.|[^"\\])*)"|(\S+)', arguments)]
        self.logged_in = values == self.credentials
        if not self.logged_in:
            return "NO [AUTHENTICATIONFAILED] Invalid credentials", []
        return "OK LOGIN completed", []

    def select(self, arguments):
        self.selected = arguments.strip('"').upper() == "INBOX"
        if not self.selected:
            return "NO No such mailbox", []
        count = len(self.mailbox.messages)
        return "OK [READ-ONLY] completed", [
            f"{count} EXISTS".encode(),
            b"0 RECENT",
            b"FLAGS (\\Seen)",
            f"OK [UIDVALIDITY {self.mailbox.uid_validity}] UIDs valid".encode(),
            f"OK [UIDNEXT {count + 1}] Predicted next UID".encode(),
        ]

    def search(self, arguments):
        match = re.fullmatch(r"(?:ALL|UID (\S+))", arguments, re.I)
        if not match:
            return "BAD Unsupported search", []
        uids = self.mailbox.uids(match.group(1) or "1:*")
        return "OK SEARCH completed", [" ".join(["SEARCH", *map(str, uids)]).encode()]

    def fetch(self, arguments):
        sequence, _, items = arguments.partition(" ")
        body = re.search(r"BODY(?:\.PEEK)?(\[[^\]]*\])", items, re.I)
        replies = []
        for uid in self.mailbox.uids(sequence):
            reply = f"{uid} FETCH (UID {uid}".encode()
            if body:
                content = section(self.mailbox.messages[uid - 1], body.group(1))
                reply += f" BODY{body.group(1)} {{{len(content)}}}\r\n".encode() + content
            replies.append(reply + b")")
        return replies
