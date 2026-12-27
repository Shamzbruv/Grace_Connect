"""Loopback-only synthetic account rehearsal. No production client or network integration."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from http.cookies import SimpleCookie
from pathlib import Path
from urllib.parse import parse_qs
from html import escape
import hashlib, hmac, json, os, secrets, time, sys

HOST = "127.0.0.1:3046"
CHURCH = "Harbour Light Fellowship · Fictional review church"
ROLES = ("member", "administrator")
EVENTS = ["Sunday worship · 10 am · Main hall", "Wednesday prayer · 6 pm · Chapel",
          "Saturday pantry team · 9 am · Community room"]
SESSIONS = {}
NOTICES = ["Welcome to Harbour Light. This week we are collecting school supplies."]
CREDS = Path.home() / ".graceconnect-review" / "accounts.json"

def credentials():
    CREDS.parent.mkdir(mode=0o700, exist_ok=True)
    if not CREDS.exists():
        with os.fdopen(os.open(CREDS,os.O_CREAT|os.O_EXCL|os.O_WRONLY,0o600),"w") as f:
            json.dump({r:{"email":r+"@harbour.example.invalid","password":secrets.token_urlsafe(24)} for r in ROLES},f,indent=2)
    if CREDS.is_symlink() or CREDS.stat().st_mode & 0o077 or CREDS.stat().st_uid!=os.getuid():
        raise PermissionError("Private credentials required")
    return json.loads(CREDS.read_text())

def digest(password,salt):
    return hashlib.scrypt(password.encode(),salt=salt,n=16384,r=8,p=1)

def accounts():
    result={}
    for role,record in credentials().items():
        salt=secrets.token_bytes(16)
        result[record["email"]]=(role,salt,digest(record["password"],salt))
    return result

class Demo(BaseHTTPRequestHandler):
    users={}
    def log_message(self,*unused):
        pass
    def send(self,body,status=200,cookie=None):
        doc=('<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
             '<title>Grace Connect review church</title><style>body{background:#092c33;color:#fff8ea;font:18px/1.6 system-ui;margin:auto;padding:2rem;max-width:40rem}input,button{box-sizing:border-box;display:block;padding:12px;width:100%;border-radius:12px;border:0;font:inherit;margin:10px 0 18px}button{color:#062e39;background:#f4ce8d}h1{font:36px Georgia}article{padding:1rem;background:#14414a;border-radius:12px}</style>'
             '<main><small>GRACE CONNECT · ISOLATED REHEARSAL</small><h1>'+CHURCH+'</h1>'+body+'</main></html>').encode()
        self.send_response(status)
        self.send_header("Content-Type","text/html; charset=utf-8")
        self.send_header("Cache-Control","no-store")
        self.send_header("Content-Security-Policy","default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'")
        if cookie is not None:self.send_header("Set-Cookie","review="+cookie+"; HttpOnly; SameSite=Strict; Path=/; Max-Age="+("1800" if cookie else "0"))
        self.send_header("Content-Length",str(len(doc)))
        self.end_headers()
        self.wfile.write(doc)
    def do_GET(self):
        self.route(False)
    def do_POST(self):
        self.route(True)
    def route(self,post):
        if self.headers.get("Host")!=HOST or (post and self.headers.get("Origin")!="http://"+HOST):
            return self.send("Access denied",403)
        jar=SimpleCookie(self.headers.get("Cookie",""))
        token=jar["review"].value if "review" in jar else ""
        role,expiry=SESSIONS.get(token,(None,0))
        if expiry<time.time():role=None
        cookie=None
        if post:
            n=int(self.headers.get("Content-Length","0"))
            if n<1 or n>2048:return self.send("Invalid form",400)
            form=parse_qs(self.rfile.read(n).decode())
            if self.path=="/login":
                record=self.users.get(form.get("email",[""])[0])
                if not record or not hmac.compare_digest(record[2],digest(form.get("password",[""])[0],record[1])):
                    return self.send("Access denied",403)
                role=record[0]
                cookie=secrets.token_urlsafe(32)
                SESSIONS[cookie]=(role,time.time()+1800)
            elif self.path=="/logout":
                SESSIONS.pop(token,None)
                cookie=""
                role=None
            elif self.path=="/notice" and role=="administrator":
                text=form.get("body",[""])[0].strip()
                if text:NOTICES.insert(0,text[:250])
            else:return self.send("Access denied",403)
        elif self.path!="/":return self.send("Unavailable",404)
        if not role:
            return self.send('<form method="post" action="/login"><label>Email<input type="email" required name="email"></label><label>Password<input type="password" required name="password"></label><button>Sign in</button></form>',cookie=cookie)
        page='<p>Signed in as '+role+'</p><h2>This week</h2><ul>'+''.join('<li>'+s+'</li>' for s in EVENTS)+'</ul>'
        page+='<h2>Notices</h2><article>'+''.join('<p>'+escape(s)+'</p>' for s in NOTICES[:10])+'</article>'
        if role=="administrator":page+='<h2>Church administration</h2><p>18 fictional members · 3 ministries</p><form method="post" action="/notice"><label>Local notice<input name="body" maxlength="250" required></label><button>Save in this demo only</button></form>'
        self.send(page+'<form method="post" action="/logout"><button name="exit" value="1">Sign out</button></form>',cookie=cookie)

if __name__=="__main__":
    Demo.users=accounts()
    if "--verify" in sys.argv:
        import threading,http.client,urllib.parse
        server=ThreadingHTTPServer(("127.0.0.1",0),Demo)
        threading.Thread(target=server.serve_forever,daemon=True).start()
        def request(path,form=None,cookie=""):
            c=http.client.HTTPConnection(*server.server_address)
            c.request("POST" if form else "GET",path,urllib.parse.urlencode(form) if form else None,
                      {"Host":HOST,"Origin":"http://"+HOST,"Cookie":cookie})
            r=c.getresponse()
            return r.status,r.getheader("Set-Cookie","").split(";")[0],r.read()
        assert request("/login",{"email":"bad"})[0]==403
        for role,data in credentials().items():
            status,cookie,html=request("/login",data)
            assert status==200 and role.encode() in html and cookie
            assert request("/notice",{"body":"Welcome"},cookie)[0]==(200 if role=="administrator" else 403)
            for path in ["real-church","messages","pastoral","billing","users","../accounts.json"]:
                assert request("/"+path,None,cookie)[0]==404
            request("/logout",{"exit":1},cookie)
            assert b'Signed in as' not in request("/",None,cookie)[2]
        server.shutdown()
        print("Two private local logins, role isolation, blocked paths and logout passed")
    else:
        ThreadingHTTPServer(("127.0.0.1",3046),Demo).serve_forever()
