"""Optional Firebase LOCAL emulator driver. Requires Firebase Admin SDK.
Never connects to a real cloud project: all emulator hosts must be configured.
"""
import os, json, urllib.request, urllib.error, uuid
import firebase_admin
from firebase_admin import auth, firestore, storage, credentials
from google.auth.credentials import AnonymousCredentials

PROJECT="demo-vgreen"
for env in ("FIRESTORE_EMULATOR_HOST","FIREBASE_AUTH_EMULATOR_HOST","STORAGE_EMULATOR_HOST"):
    if not os.environ.get(env): raise RuntimeError("Set "+env+" to the local emulator address first.")
class LocalCredentials(credentials.Base):
    def get_credential(self):return AnonymousCredentials()
firebase_admin.initialize_app(credential=LocalCredentials(),options={"projectId":PROJECT,"storageBucket":PROJECT+".appspot.com"})
db=firestore.client()
bucket=storage.bucket()
ref=db.collection("local_backend").document("workspace")
def seed_auth(users,password):
    for u in users:
        try: auth.get_user(u["id"])
        except auth.UserNotFoundError:
            auth.create_user(uid=u["id"],email=u["email"],password=password,display_name=u["name"],disabled=not u["active"])
def login_firebase(email,password):
    host=os.environ["FIREBASE_AUTH_EMULATOR_HOST"]
    uri="http://"+host+"/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-key"
    req=urllib.request.Request(uri,data=json.dumps({"email":email,"password":password,"returnSecureToken":True}).encode(),headers={"Content-Type":"application/json"})
    result=json.load(urllib.request.urlopen(req,timeout=10))
    return auth.verify_id_token(result["idToken"])["uid"]
def update_auth(u,pw,new):
    fields={"email":u["email"],"display_name":u["name"],"disabled":not u["active"]}
    if pw: fields["password"]=pw
    if new: auth.create_user(uid=u["id"],**fields)
    else: auth.update_user(u["id"],**fields)
class FirebaseStore:
    def __enter__(self): self.pending=[];self.data=None;return self
    def __exit__(self,typ,exc,tb):
        if typ:
            for id in self.pending:
                try: bucket.blob("evidence/"+id).delete()
                except Exception: pass
    def load(self):
        snap=ref.get()
        return json.loads(snap.to_dict()["json"]) if snap.exists else None
    def save(self,data): self.data=data
    def put(self,id,mime,raw):
        blob=bucket.blob("evidence/"+id);blob.upload_from_string(raw,content_type=mime);self.pending.append(id)
    def get(self,id):
        blob=bucket.get_blob("evidence/"+id)
        return (blob.content_type,blob.download_as_bytes()) if blob else None
    def commit(self):
        if self.data is not None:
            payload=json.dumps(self.data,ensure_ascii=False)
            if len(payload.encode())>850000: raise RuntimeError("Demo Firebase workspace limit reached; migrate to per-record collections.")
            ref.set({"json":payload})
        self.pending=[]
