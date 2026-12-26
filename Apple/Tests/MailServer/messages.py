import time
from email import policy
from email.header import Header
from email.message import EmailMessage
from email.mime.text import MIMEText
from email.utils import format_datetime

RUN_ID = f"{int(time.time()):x}"
TOPICS = ["Compilers", "Tide pools", "Night trains", "Sourdough", "Paper maps", "Synthesizers", "Lighthouses", "Typography"]
ANGLES = ["a field guide", "what changed this week", "five short reads", "the long view", "notes from readers", "an honest review"]
SENTENCES = [
    "The first version took a weekend and the second took a year.",
    "Nobody expected the smallest detail to matter this much.",
    "Readers wrote in with better answers than ours.",
    "We measured it twice, and the numbers held up.",
    "There is a simpler way, and it was there all along.",
    "Next week we look at what happens when it fails.",
]
JP_TOPICS = ["夜行列車", "喫茶店", "活版印刷", "灯台", "山歩き"]


def stamp(message, sender, subject, number, when, list_id=None, unsubscribe=True):
    message["From"], message["To"] = sender, "reader@mail.test"
    message["Subject"] = subject
    message["Date"] = format_datetime(when)
    message["Message-ID"] = f"<{RUN_ID}-{number}@mail.test>"
    if list_id:
        message["List-Id"] = list_id
    if unsubscribe:
        message["List-Unsubscribe"] = "<https://example.com/unsubscribe>"
    return message


def article_html(topic, number, generator):
    paragraphs = "".join(f"<p>{line}</p>" for line in generator.sample(SENTENCES, 3))
    tracked = f"https://click.example.com/r?url=https%3A%2F%2Fexample.com%2Fread%2F{number}%3Futm_source%3Dmail"
    return f"""<html><body>
<div style="display:none">PREHEADER-SHOULD-BE-HIDDEN</div>
<table role="presentation" width="600"><tr><td>
<h1>{topic}</h1>{paragraphs}
<img src="https://picsum.photos/seed/{number}/600/300" width="600" height="300" alt="{topic}">
<p><a href="{tracked}">Read the full story</a></p>
<ul><li>Message number {number}</li><li>Déjà vu — “quotes” and 絵文字 🌸</li></ul>
</td></tr></table>
<img src="https://track.example.com/open.gif?id={number}" width="1" height="1">
<p>You received this email because you subscribed. <a href="https://example.com/unsubscribe">Unsubscribe</a></p>
</body></html>"""


def html_list(number, when, generator):
    topic = generator.choice(TOPICS)
    message = EmailMessage(policy=policy.SMTP)
    message.set_content(f"{topic}\n\nPlain fallback for message {number}.")
    message.add_alternative(article_html(topic, number, generator), subtype="html", cte="quoted-printable")
    return stamp(message, "Weekly Dispatch <hello@dispatch.test>", f"#{number} {topic}: {generator.choice(ANGLES)}",
                 number, when, '"Weekly Dispatch" <weekly.dispatch.test>')


def view_in_browser(number, when, generator):
    topic = generator.choice(TOPICS)
    link = f'<body><p><a href="https://example.com/issues/{RUN_ID}-{number}">View in browser</a></p>'
    message = EmailMessage(policy=policy.SMTP)
    message.set_content(article_html(topic, number, generator).replace("<body>", link), subtype="html", cte="base64")
    return stamp(message, "Daily Brew <brew@brew.test>", f"#{number} {topic} ☕️", number, when,
                 "<daily.brew.test>")


def japanese(number, when, generator):
    topic = generator.choice(JP_TOPICS)
    body = (f"<html><body><h1>{topic}</h1><p>今週は{topic}についてお届けします。</p>"
            f"<p>メール番号は{number}です。</p></body></html>")
    message = MIMEText(body, "html", "iso-2022-jp")
    sender = f"{Header('週刊テスト便り', 'iso-2022-jp').encode()} <tayori@tayori.test>"
    return stamp(message, sender, Header(f"第{number}号 {topic}", "iso-2022-jp"), number, when,
                 "<tayori.tayori.test>")


def plain_sender(number, when, generator):
    message = EmailMessage(policy=policy.SMTP)
    message.set_content("\n\n".join([f"Plain text letter {number}."] + generator.sample(SENTENCES, 2)))
    return stamp(message, "Plain Letters <letters@plain.test>", f"#{number} {generator.choice(TOPICS)}, in plain text",
                 number, when)


def rich_classic(number, when, generator):
    return rich_html(number, when, generator, wrapper_font="16px", layout="table layout")


def column(name, seed, sentence):
    return (f'<td width="300" style="vertical-align:top;padding:10px"><img src="https://picsum.photos/seed/{seed}/280/160" '
            f'width="280" height="160" alt="{name}" style="display:block;line-height:0"><h3>{name}</h3>'
            f'<p style="font-size:14px;color:#555">{sentence}</p></td>')


def rich_html(number, when, generator, wrapper_font="0px", layout="MJML layout"):
    topic = generator.choice(TOPICS)
    cell = f'style="direction:ltr;font-size:{wrapper_font};padding:20px 0;text-align:center;"'
    html = f"""<!doctype html><html><head><style>.btn{{background:#d6336c}} @media(max-width:480px){{.col{{width:100%!important}}}}</style></head>
<body style="background:#f4f4f7;margin:0"><!--[if mso]><table><tr><td>MSO-ONLY-SHOULD-NOT-APPEAR</td></tr></table><![endif]-->
<div style="display:none;max-height:0">PREHEADER-SHOULD-BE-HIDDEN</div>
<div style="margin:0 auto;max-width:600px"><table align="center" border="0" cellpadding="0" cellspacing="0" role="presentation" style="width:100%"><tbody>
<tr><td {cell}><div style="font-size:{wrapper_font};display:inline-block;width:100%"><img src="https://picsum.photos/seed/hero{number}/1200/500" width="600" alt="Hero"></div></td></tr>
<tr><td {cell}><div style="font-size:32px;color:#fff;background:linear-gradient(90deg,#d6336c,#7048e8);padding:24px"><h1>{topic}, by design</h1></div>
<div style="font-size:16px;text-align:left"><p>Hello <strong>bold</strong>, <em>italic</em> and <span style="color:#d6336c;opacity:0.9">coloured</span> readers.</p>
<blockquote style="border-left:4px solid #7048e8;padding-left:12px">{generator.choice(SENTENCES)}</blockquote></div></td></tr>
<tr><td {cell}><table role="presentation"><tr>{column("Left story", f"left{number}", generator.choice(SENTENCES))}{column("Right story", f"right{number}", generator.choice(SENTENCES))}</tr></table></td></tr>
<tr><td {cell}><table class="btn" role="presentation" style="border-radius:8px"><tr><td style="font-size:16px"><a href="https://click.example.com/r?url=https%3A%2F%2Fexample.com%2Frich%2F{number}" style="color:#fff;display:inline-block;padding:12px 32px">Read more</a></td></tr></table></td></tr>
<tr><td {cell}><div style="font-size:14px"><table border="1"><thead><tr><th>Item</th><th>Price</th></tr></thead><tbody><tr><td>Flour</td><td>¥320</td></tr><tr><td>Salt</td><td>¥110</td></tr></tbody></table></div></td></tr>
<tr><td {cell}><div style="font-size:14px"><ol><li>First numbered item</li><li>Second numbered item</li></ol><p>Closing paragraph {number}.</p></div></td></tr>
<tr><td {cell}><div style="font-size:12px"><img src="https://example.com/icon-x.png" width="24" height="24" alt="X"> <a href="https://example.com/unsubscribe">Unsubscribe</a></div></td></tr>
</tbody></table></div><img src="https://track.example.com/o.gif" width="1" height="1"></body></html>"""
    message = EmailMessage(policy=policy.SMTP)
    message.set_content(f"{topic}, by design\n\nPlain fallback.")
    message.add_alternative(html, subtype="html", cte="quoted-printable")
    return stamp(message, "Design Digest <hi@design.test>", f"#{number} {topic}, {layout}", number, when,
                 '"Design Digest" <digest.design.test>')


def personal(number, when, generator):
    message = EmailMessage(policy=policy.SMTP)
    message.set_content(f"PERSONAL-SHOULD-NOT-APPEAR {number}\n")
    return stamp(message, "Robin Test <robin@friends.test>", f"#{number} PERSONAL lunch on Friday?",
                 number, when, unsubscribe=False)


KINDS = [(html_list, 3), (view_in_browser, 2), (japanese, 2), (plain_sender, 2), (rich_html, 1), (rich_classic, 2), (personal, 1)]
