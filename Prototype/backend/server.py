"""VAN-VGreen local API. No external Python dependencies in SQLite mode."""
import urllib.error
import argparse, base64, binascii, copy, datetime as dt, hashlib, hmac, json, os, secrets, sqlite3, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse, parse_qs

ROOT=Path(__file__).resolve().parent
DB=Path(os.environ.get("VG_DB",str(ROOT/"data"/"vgreen.sqlite3")))
ROLES=("Admin","Management","Production","QC","Sales / Dispatch","Distributor","Sub-distributor","Dealer","Field Team","Farmer / Customer","R&D")
STAFF={"Admin","Management","Production","QC","Sales / Dispatch","Field Team","R&D"}
INV={"Admin","Production","Sales / Dispatch","Distributor","Sub-distributor","Dealer"}
REGISTER={"Admin","Field Team","Dealer","Farmer / Customer"}
INVESTIGATE={"Admin","Management","QC","Field Team","R&D"}
ANALYTICS={"Admin","Management","Production","QC","R&D","Field Team","Sales / Dispatch"}
STATUS=("Submitted","Assigned","Under investigation","Resolved","Closed","Reopened")
SESSIONS={}
LOCK=threading.RLock()
DEMO_PASSWORD="Demo@123"
FIREBASE=os.environ.get("VG_FIREBASE")=="1"
if FIREBASE:
    import firebase_store as fb
class ApiError(Exception):
    def __init__(self,message,status=400): super().__init__(message); self.status=status
def require(condition,msg,status=400):
    if not condition: raise ApiError(msg,status)
def now(): return dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")
def ident(prefix): return prefix+"-"+secrets.token_hex(5).upper()
def password_hash(p,salt=None):
    salt=salt or secrets.token_hex(16)
    return salt+"$"+hashlib.pbkdf2_hmac("sha256",p.encode(),bytes.fromhex(salt),180000).hex()
def verify(p,stored): return hmac.compare_digest(password_hash(p,stored.split("$")[0]),stored)
def txt(d,key,maxlen=500,required=True):
    v=d.get(key,"")
    require(isinstance(v,str),f"{key} must be text.")
    v=v.strip()
    require((bool(v) or not required) and len(v)<=maxlen,f"Enter a valid {key} (max {maxlen} characters).")
    return v
def positive(d,k):
    v=d.get(k)
    require(not isinstance(v,bool),f"{k} must be a positive number.")
    try: n=float(v)
    except (ValueError,TypeError): raise ApiError(f"{k} must be a positive number.")
    require(0<n<=1e9 and n==n and round(n,3)==n,f"{k} must be positive, with at most 3 decimal places.")
    return n
def date(d,k,not_future=True):
    v=txt(d,k,10)
    try: t=dt.date.fromisoformat(v)
    except ValueError: raise ApiError(f"{k} must be YYYY-MM-DD.")
    require(not not_future or t<=dt.date.today(),f"{k} cannot be in the future.")
    return v
def audit(u,old=None):
    return {"createdBy":(old or {}).get("createdBy",u["id"]),"createdAt":(old or {}).get("createdAt",now()),"updatedBy":u["id"],"updatedAt":now()}
def find(state,table,id):
    row=next((x for x in state[table] if x["id"]==id),None)
    require(row is not None,f"{table.rstrip('s').title()} not found.",404)
    return row
def can(u,roles): require(u["role"] in roles,"Access denied for this role.",403)
def public_user(u): return {k:v for k,v in u.items() if k!="password"}
def is_staff(u): return u["role"] in STAFF
def visible_complaint(u,c): return is_staff(u) or c["createdBy"]==u["id"]
def scope(u): return "*" if u["role"] in {"Admin","Sales / Dispatch"} else ("factory" if u["role"]=="Production" else u["id"])
def allowed_location(u,loc): return scope(u)=="*" or scope(u)==loc
def batch_lookup(s,key):
    key=key.strip()
    if key.lower().startswith("vg:batch:"): key=key[9:]
    b=next((b for b in s["batches"] if key.lower() in (b["number"].lower(),b["id"].lower())),None)
    require(b is not None,"Batch not found or invalid QR code.",404); return b
def stock(s,batch,loc):
    return next((x for x in s["inventory"] if x["batchId"]==batch and x["location"]==loc),None)
def balance(s,batch,loc): return (stock(s,batch,loc) or {}).get("quantity",0)
def adjust(s,batch,loc,delta,u):
    q=round(balance(s,batch,loc)+delta,3); require(q>=0,"Insufficient available stock.",409)
    row=stock(s,batch,loc)
    if row: row.update(quantity=q,**audit(u,row))
    else: s["inventory"].append({"id":ident("INV"),"batchId":batch,"location":loc,"quantity":q,**audit(u)})
def history(c,u,action,**extra):
    c["history"].append({"id":ident("HST"),"by":u["name"],"userId":u["id"],"at":now(),"action":action,**extra})
    c.update(audit(u,c))
def seed():
    s={k:[] for k in ("users","products","batches","production","qc","dealers","inventory","transactions","complaints","customers")}
    for i,(role,email,name) in enumerate([
        ("Admin","admin","System Administrator"),("Management","management","Management"),
        ("Production","production","Production Officer"),("QC","qc","Quality Officer"),
        ("Sales / Dispatch","sales","Dispatch Officer"),("Distributor","distributor","Regional Distributor"),
        ("Sub-distributor","subdistributor","Local Distributor"),("Dealer","dealer","Green Fields Dealer"),
        ("Field Team","field","Field Officer"),("Farmer / Customer","farmer","Sample Farmer"),("R&D","rd","Research Officer")]):
        s["users"].append({"id":f"USR-{i+1:03}","name":name,"email":email+"@vgreen.local","password":password_hash(DEMO_PASSWORD),"role":role,"active":True,"createdAt":now(),"createdBy":"seed","updatedAt":now(),"updatedBy":"seed"})
    u=s["users"][0]
    for id,name,category,description in [("PRD-001","VGreen Growth Plus","Fertilizer","Demo crop nutrition product."),("PRD-002","VGreen Soil Care","Soil conditioner","Demo soil-support product."),("PRD-003","VGreen Micro Mix","Micronutrient","Demo micronutrient product.")]:
        s["products"].append(dict(id=id,name=name,category=category,description=description,**audit(u)))
    for i in range(3):
        b=dict(id=f"BAT-{i+1:03}",number=f"VG-2026-{101+i}",productId=f"PRD-{i+1:03}",productionDate="2026-10-01",details="Demonstration production lot",initialStock=600,**audit(u)); s["batches"].append(b)
        s["production"].append(dict(id=ident("PRO"),batchId=b["id"],date="2026-10-01",details="Blended and packed; demonstration data.",rawMaterial="Sample supplier A",**audit(u)))
        s["qc"].append(dict(id=ident("QC"),batchId=b["id"],test="Moisture",measurement="2.1%",date="2026-10-02",status="Pass",remarks="Sample result",**audit(u)))
        adjust(s,b["id"],"factory",500,u); adjust(s,b["id"],"USR-008",100,u)
        s["transactions"].extend([dict(id=ident("TX"),reference=f"INIT-{i+1}",kind="Initial stock",batchId=b["id"],quantity=600,source="",destination="factory",date="2026-10-01",notes="Demo",**audit(u)),dict(id=ident("TX"),reference=f"DSP-{i+1}",kind="Dispatch",batchId=b["id"],quantity=100,source="factory",destination="USR-008",date="2026-10-03",notes="Demo",**audit(u)),dict(id=ident("TX"),reference=f"REC-{i+1}",kind="Receipt",batchId=b["id"],quantity=100,source="factory",destination="USR-008",dispatchReference=f"DSP-{i+1}",date="2026-10-04",notes="Demo",**audit(u))])
    s["dealers"].append(dict(id="DLR-001",name="Green Fields Dealer",location="Mianwali",phone="Demo contact",userId="USR-008",**audit(u)))
    for i,(crop,loc,status,season) in enumerate([("Wheat","Mianwali","Submitted","Rabi"),("Wheat","Mianwali","Under investigation","Rabi"),("Cotton","Karak","Resolved","Kharif"),("Wheat","Bhakkar","Assigned","Rabi")]):
        c=dict(id=f"CMP-{i+1:03}",customerId=f"CUS-{i+1:03}",farmer=f"Sample grower {i+1}",contact="Demo contact",productId="PRD-001" if i<3 else "PRD-002",batchId="BAT-001" if i<3 else "BAT-002",crop=crop,location=loc,dealerId="DLR-001",source="Green Fields Dealer",dose=2.5,unit="kg/acre",applicationDate="2026-10-15",method="Broadcast",season=season,description="Reported uneven crop response (fictional sample).",status=status,assignee="",findings="",correctiveAction="",resolution="Sample resolved." if status=="Resolved" else "",evidence=[],history=[],**audit(s["users"][8]))
        s["customers"].append(dict(id=c["customerId"],name=c["farmer"],contact=c["contact"],**audit(u)))
        history(c,s["users"][8],"Complaint registered"); s["complaints"].append(c)
    return s
def connect():
    DB.parent.mkdir(parents=True,exist_ok=True)
    con=sqlite3.connect(DB,timeout=20)
    con.execute("CREATE TABLE IF NOT EXISTS state (id INTEGER PRIMARY KEY CHECK(id=1), data TEXT NOT NULL)")
    con.execute("CREATE TABLE IF NOT EXISTS evidence (id TEXT PRIMARY KEY, mime TEXT NOT NULL, data BLOB NOT NULL)")
    return con
class SQLiteStore:
    def __enter__(self):
        self.con=connect(); self.con.execute("BEGIN IMMEDIATE");return self
    def __exit__(self,typ,exc,tb):
        if typ:self.con.rollback()
        self.con.close()
    def load(self):
        row=self.con.execute("SELECT data FROM state WHERE id=1").fetchone()
        return json.loads(row[0]) if row else None
    def save(self,data):self.con.execute("INSERT OR REPLACE INTO state VALUES (1,?)",(json.dumps(data),))
    def put(self,id,mime,raw):self.con.execute("INSERT INTO evidence VALUES (?,?,?)",(id,mime,raw))
    def get(self,id):return self.con.execute("SELECT mime,data FROM evidence WHERE id=?",(id,)).fetchone()
    def commit(self):self.con.commit()
def store():return fb.FirebaseStore() if FIREBASE else SQLiteStore()
def initialize():
    with store() as con:
        if con.load() is None:
            data=seed()
            if FIREBASE:fb.seed_auth(data["users"],DEMO_PASSWORD)
            con.save(data);con.commit()
def login(s,d):
    email=txt(d,"email",200).lower(); pw=txt(d,"password",200)
    u=next((u for u in s["users"] if u["email"]==email),None)
    require(u and u["active"],"Invalid credentials or inactive account.",401)
    if FIREBASE:
        try: valid=fb.login_firebase(email,pw)==u["id"]
        except urllib.error.HTTPError: valid=False
        require(valid,"Invalid credentials or inactive account.",401)
    else:require(verify(pw,u["password"]),"Invalid credentials or inactive account.",401)
    t=secrets.token_urlsafe(32); SESSIONS[t]=(u["id"],dt.datetime.now().timestamp()+12*3600)
    return {"token":t,"user":public_user(u)}
def authenticate(s,token):
    entry=SESSIONS.get(token)
    require(entry and entry[1]>dt.datetime.now().timestamp(),"Please sign in again.",401)
    u=find(s,"users",entry[0]); require(u["active"],"Account is inactive.",401); return u
def snapshot(s,u):
    st={k:copy.deepcopy(v) for k,v in s.items() if k in ("products","batches","production","qc","dealers")}
    st["me"]=public_user(u)
    st["users"]=[public_user(x) for x in s["users"]] if u["role"]=="Admin" else []
    st["participants"]=[dict(id=x["id"],name=x["name"],role=x["role"]) for x in s["users"] if x["active"] and x["role"] in INV]
    st["assignees"]=[dict(id=x["id"],name=x["name"],role=x["role"]) for x in s["users"] if x["active"] and x["role"] in INVESTIGATE] if u["role"] in INVESTIGATE else []
    st["complaints"]=[c for c in s["complaints"] if visible_complaint(u,c)]
    st["customers"]=s["customers"] if is_staff(u) else []
    st["inventory"]=[x for x in s["inventory"] if u["role"] in INV and allowed_location(u,x["location"])]
    st["transactions"]=[x for x in s["transactions"] if is_staff(u) or (u["role"] in INV and u["id"] in (x["source"],x["destination"]))]
    return st
def trace(s,u,key):
    b=batch_lookup(s,key); p=find(s,"products",b["productId"])
    tx=[x for x in s["transactions"] if x["batchId"]==b["id"] and (is_staff(u) or u["id"] in (x["source"],x["destination"]))]
    return dict(batch=b,product=p,production=[x for x in s["production"] if x["batchId"]==b["id"]],qc=[x for x in s["qc"] if x["batchId"]==b["id"]],transactions=tx,dealers=[x for x in s["dealers"] if any(x["userId"] in (t["source"],t["destination"]) for t in tx)])
def upsert(s,u,table,d,fields,role_set,prefix):
    can(u,role_set); old=find(s,table,d["id"]) if d.get("id") else None
    row={k:txt(d,k,limit,required) for k,limit,required in fields}
    if old: old.update(row,**audit(u,old)); return old
    row.update(id=ident(prefix),**audit(u)); s[table].append(row); return row
def evidence_upload(con,d):
    files=d.get("evidence",[]); require(isinstance(files,list) and len(files)<=5,"Select up to 5 photographs.")
    out=[]
    for f in files:
        require(isinstance(f,dict),"Invalid evidence file.")
        name=Path(txt(f,"name",180)).name
        try: raw=base64.b64decode(f.get("data",""),validate=True)
        except (ValueError,binascii.Error,TypeError): raise ApiError("Invalid encoded evidence.")
        require(0<len(raw)<=3*1024*1024,"Each image must be at most 3 MB.")
        mime="image/jpeg" if raw.startswith(b"\xff\xd8\xff") else "image/png" if raw.startswith(b"\x89PNG\r\n\x1a\n") else "image/webp" if raw[:4]==b"RIFF" and raw[8:12]==b"WEBP" else ""
        require(mime,"Only JPEG, PNG, and WebP photographs are accepted.")
        id=ident("EVD"); con.put(id,mime,raw); out.append({"id":id,"name":name,"mime":mime,"size":len(raw),"uploadedAt":now()})
    return out
def op(s,u,d,con):
    action=txt(d,"action",60)
    if action=="user":
        can(u,{"Admin"}); old=find(s,"users",d["id"]) if d.get("id") else None
        email=txt(d,"email",200).lower(); require("@" in email and "." in email.split("@")[-1],"Enter a valid email.")
        require(not any(x["email"]==email and x is not old for x in s["users"]),"Email is already registered.",409)
        role=txt(d,"role"); require(role in ROLES,"Invalid role.")
        active=d.get("active",True); require(isinstance(active,bool),"Invalid account status.")
        require(not old or old["id"]!=u["id"] or (role=="Admin" and active),"You cannot deactivate or demote your own administrator account.")
        row=dict(name=txt(d,"name",100),email=email,role=role,active=active)
        pw=txt(d,"password",200,not old)
        if pw: require(len(pw)>=8,"Password must be at least 8 characters."); row["password"]=password_hash(pw)
        if old:
            old.update(row,**audit(u,old))
            if FIREBASE:fb.update_auth(old,pw,False)
            return public_user(old)
        row.update(id=ident("USR"),**audit(u))
        if FIREBASE:fb.update_auth(row,pw,True)
        s["users"].append(row); return public_user(row)
    if action=="product":
        return upsert(s,u,"products",d,[("name",120,True),("category",80,True),("description",1000,True)],{"Admin","Production"},"PRD")
    if action=="batch":
        can(u,{"Admin","Production"}); p=find(s,"products",txt(d,"productId")); old=find(s,"batches",d["id"]) if d.get("id") else None
        num=txt(d,"number",80).upper(); require(not any(x["number"].upper()==num and x is not old for x in s["batches"]),"Duplicate batch number.",409)
        require(not old or old["productId"]==p["id"],"Cannot change the product of an existing batch.")
        row=dict(number=num,productId=p["id"],productionDate=date(d,"productionDate"),details=txt(d,"details",1000))
        if old: old.update(row,**audit(u,old)); return old
        row.update(id=ident("BAT"),initialStock=0,**audit(u)); s["batches"].append(row); return row
    if action in ("production","qc"):
        can(u,{"Admin","Production"} if action=="production" else {"Admin","QC"})
        b=find(s,"batches",txt(d,"batchId")); old=find(s,action,d["id"]) if d.get("id") else None
        row=dict(batchId=b["id"],date=date(d,"date"))
        require(row["date"]>=b["productionDate"],"Record date cannot precede production date.")
        if action=="production": row.update(details=txt(d,"details",1000),rawMaterial=txt(d,"rawMaterial",300,False))
        else:
            status=txt(d,"status"); require(status in ("Pass","Fail","Pending"),"Invalid QC status.")
            row.update(test=txt(d,"test"),measurement=txt(d,"measurement"),status=status,remarks=txt(d,"remarks",1000,False))
        if old: old.update(row,**audit(u,old)); return old
        row.update(id=ident("PRO" if action=="production" else "QC"),**audit(u)); s[action].append(row); return row
    if action=="dealer":
        can(u,{"Admin","Sales / Dispatch"}); participant=find(s,"users",txt(d,"userId"))
        require(participant["role"] in {"Dealer","Distributor","Sub-distributor"},"Select a distribution participant.")
        old=find(s,"dealers",d["id"]) if d.get("id") else None
        require(not any(x["userId"]==participant["id"] and x is not old for x in s["dealers"]),"Participant already has a dealer record.")
        row=dict(name=txt(d,"name"),location=txt(d,"location"),phone=txt(d,"phone"),userId=participant["id"])
        if old: old.update(row,**audit(u,old)); return old
        row.update(id=ident("DLR"),**audit(u)); s["dealers"].append(row); return row
    if action=="transaction":
        can(u,INV); kind=txt(d,"kind"); require(kind in ("Initial stock","Dispatch","Receipt","Sale"),"Invalid transaction type.")
        ref=txt(d,"reference",80).upper(); require(not any(x["reference"]==ref for x in s["transactions"]),"Duplicate transaction reference.",409)
        b=batch_lookup(s,txt(d,"batchId")); q=positive(d,"quantity"); day=date(d,"date"); require(day>=b["productionDate"],"Transaction date cannot precede production.")
        source=txt(d,"source",100,False); dest=txt(d,"destination",100,False); dispatch_ref=""
        if kind=="Initial stock":
            can(u,{"Admin","Production"}); require(b["initialStock"]==0,"Initial stock has already been recorded.",409)
            source=""; dest="factory"; b["initialStock"]=q; b.update(audit(u,b)); adjust(s,b["id"],dest,q,u)
        elif kind=="Dispatch":
            require(allowed_location(u,source),"You cannot dispatch from another participant's inventory.",403)
            require(source!=dest and dest!="factory","Choose a different receiving participant.")
            receiver=find(s,"users",dest); require(receiver["active"] and receiver["role"] in {"Distributor","Sub-distributor","Dealer"},"Invalid receiving participant.")
            adjust(s,b["id"],source,-q,u)
        elif kind=="Receipt":
            dispatch_ref=txt(d,"dispatchReference",80).upper()
            dispatch=next((x for x in s["transactions"] if x["reference"]==dispatch_ref and x["kind"]=="Dispatch"),None)
            require(dispatch,"Dispatch reference not found.",404)
            require(dispatch["batchId"]==b["id"],"Dispatch belongs to a different batch.")
            source,dest=dispatch["source"],dispatch["destination"]
            require(allowed_location(u,dest),"You cannot receive for another participant.",403)
            require(day>=dispatch["date"],"Receipt date cannot precede dispatch.")
            received=sum(x["quantity"] for x in s["transactions"] if x.get("dispatchReference")==dispatch_ref)
            require(q<=round(dispatch["quantity"]-received,3),"Receipt exceeds outstanding dispatched quantity.",409)
            adjust(s,b["id"],dest,q,u)
        else:
            can(u,{"Admin","Dealer"}); require(allowed_location(u,source),"Cannot sell another participant's stock.",403)
            require(source!="factory" and find(s,"users",source)["role"]=="Dealer","Sale must be from a dealer.")
            dest=txt(d,"destination",150); adjust(s,b["id"],source,-q,u)
        row=dict(id=ident("TX"),reference=ref,kind=kind,batchId=b["id"],quantity=q,source=source,destination=dest,dispatchReference=dispatch_ref,date=day,notes=txt(d,"notes",500,False),**audit(u))
        s["transactions"].append(row); return row
    if action=="complaint":
        can(u,REGISTER); b=batch_lookup(s,txt(d,"batchId")); require(txt(d,"productId")==b["productId"],"Selected product does not match batch.")
        farmer=txt(d,"farmer",120); contact=txt(d,"contact",120); dealer=txt(d,"dealerId",100,False)
        if dealer: find(s,"dealers",dealer)
        customer=next((x for x in s["customers"] if x["name"].lower()==farmer.lower() and x["contact"]==contact),None)
        if not customer:
            customer=dict(id=ident("CUS"),name=farmer,contact=contact,**audit(u)); s["customers"].append(customer)
        app_date=date(d,"applicationDate"); require(app_date>=b["productionDate"],"Application date cannot precede batch production.")
        season=txt(d,"season"); require(season in ("Rabi","Kharif","Other"),"Select a season.")
        row=dict(id=ident("CMP"),customerId=customer["id"],farmer=farmer,contact=contact,productId=b["productId"],batchId=b["id"],crop=txt(d,"crop",100),location=txt(d,"location",150),dealerId=dealer,source=txt(d,"source",150),dose=positive(d,"dose"),unit=txt(d,"unit",40),applicationDate=app_date,method=txt(d,"method",120),season=season,description=txt(d,"description",2000),status="Submitted",assignee="",findings="",correctiveAction="",resolution="",history=[],evidence=evidence_upload(con,d),**audit(u))
        history(row,u,"Complaint registered"); s["complaints"].append(row); return row
    if action=="investigation":
        can(u,INVESTIGATE); c=find(s,"complaints",txt(d,"id")); event=txt(d,"event")
        if event=="Assign":
            require(c["status"] in ("Submitted","Assigned","Reopened","Under investigation"),"Closed complaints must be reopened first.")
            a=find(s,"users",txt(d,"assignee")); require(a["active"] and a["role"] in INVESTIGATE,"Invalid investigator.")
            c["assignee"]=a["id"]
            if c["status"]!="Under investigation": c["status"]="Assigned"
            history(c,u,"Assigned",assignee=a["name"])
        elif event=="Findings":
            require(c["status"] not in ("Resolved","Closed"),"Reopen the complaint before changing findings.")
            c["findings"]=txt(d,"findings",3000); c["status"]="Under investigation"; history(c,u,"Findings recorded",details=c["findings"])
        elif event=="Corrective action":
            require(c["status"] not in ("Resolved","Closed"),"Reopen the complaint first.")
            c["correctiveAction"]=txt(d,"correctiveAction",2000); history(c,u,event,details=c["correctiveAction"])
        elif event=="Status":
            st=txt(d,"status"); transitions={"Submitted":{"Under investigation"},"Assigned":{"Under investigation"},"Reopened":{"Under investigation"},"Resolved":{"Closed"}}
            require(st in transitions.get(c["status"],set()),"Invalid transition. Use Assign, Resolve or Reopen where applicable.")
            old=c["status"]; c["status"]=st; history(c,u,"Status changed",details=old+" → "+st)
        elif event=="Resolve":
            require(c["status"]=="Under investigation" and c["findings"],"Record investigation findings before resolution.")
            c["resolution"]=txt(d,"resolution",2500); c["status"]="Resolved"; history(c,u,"Resolved",details=c["resolution"])
        elif event=="Reopen":
            require(c["status"] in ("Resolved","Closed"),"Only resolved or closed complaints can be reopened.")
            reason=txt(d,"reason",1000); c["status"]="Reopened"; history(c,u,"Reopened",details=reason)
        else: raise ApiError("Unknown investigation action.")
        return c
    raise ApiError("Unknown operation.",404)

class Handler(BaseHTTPRequestHandler):
    def reply(self,status,payload):
        data=json.dumps(payload,ensure_ascii=False).encode()
        self.send_response(status); self.send_header("Content-Type","application/json; charset=utf-8")
        self.send_header("Access-Control-Allow-Origin","*"); self.send_header("Cache-Control","no-store"); self.send_header("Content-Length",str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_OPTIONS(self):
        self.send_response(204); self.send_header("Access-Control-Allow-Origin","*"); self.send_header("Access-Control-Allow-Headers","Authorization, Content-Type"); self.send_header("Access-Control-Allow-Methods","GET, POST, OPTIONS"); self.end_headers()
    def do_GET(self): self.handle_api()
    def do_POST(self): self.handle_api()
    def handle_api(self):
        try:
            path=urlparse(self.path); params=parse_qs(path.query); d={}
            if self.command=="POST":
                n=int(self.headers.get("Content-Length","0")); require(0<n<=22*1024*1024,"Missing or oversized request.",413)
                try: d=json.loads(self.rfile.read(n))
                except (ValueError,UnicodeError): raise ApiError("Invalid JSON.")
                require(isinstance(d,dict),"Expected JSON object.")
            if path.path=="/health": return self.reply(200,{"status":"ok","storage":"Firebase emulators" if FIREBASE else "SQLite","mode":"local"})
            with LOCK,store() as con:
                s=con.load()
                token=self.headers.get("Authorization","").removeprefix("Bearer ")
                if path.path=="/login" and self.command=="POST": result=login(s,d)
                else:
                    u=authenticate(s,token)
                    if path.path=="/logout" and self.command=="POST": SESSIONS.pop(token,None); result={"message":"Signed out"}
                    elif path.path=="/snapshot" and self.command=="GET": result=snapshot(s,u)
                    elif path.path=="/trace" and self.command=="GET": result=trace(s,u,params.get("key",[""])[0])
                    elif path.path=="/evidence" and self.command=="GET":
                        id=params.get("id",[""])[0]
                        require(any(visible_complaint(u,c) and any(e["id"]==id for e in c["evidence"]) for c in s["complaints"]),"Evidence not found or access denied.",403)
                        row=con.get(id); require(row,"Evidence not found.",404)
                        result={"mime":row[0],"data":base64.b64encode(row[1]).decode()}
                    elif path.path=="/operation" and self.command=="POST":
                        result=op(s,u,d,con); con.save(s)
                    else: raise ApiError("Endpoint not found.",404)
                con.commit()
            self.reply(200,{"result":result})
        except ApiError as e: self.reply(e.status,{"error":str(e)})
        except Exception as e:
            print("API error:",type(e).__name__,str(e),flush=True); self.reply(500,{"error":"Operation failed. No success was recorded; retry or check server."})
if __name__=="__main__":
    parser=argparse.ArgumentParser(); parser.add_argument("--host",default="127.0.0.1"); parser.add_argument("--port",type=int,default=8088); args=parser.parse_args()
    initialize(); print(f"VGreen local API: http://{args.host}:{args.port} (demo accounts; not for production)",flush=True)
    ThreadingHTTPServer((args.host,args.port),Handler).serve_forever()
