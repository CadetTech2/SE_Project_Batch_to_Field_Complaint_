"""End-to-end local SQLite API tests. Run: python backend/test_api.py"""
import base64, json, os, pathlib, subprocess, sys, tempfile, time, urllib.request, urllib.error, unittest, socket

class TestAPI(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp=tempfile.TemporaryDirectory()
        with socket.socket() as sock:
            sock.bind(("127.0.0.1",0));cls.port=sock.getsockname()[1]
        cls.base=f"http://127.0.0.1:{cls.port}"
        cls.proc=subprocess.Popen([sys.executable,str(pathlib.Path(__file__).with_name("server.py")),"--port",str(cls.port)],env={**os.environ,"VG_DB":cls.temp.name+"/test.sqlite3","VG_FIREBASE":"0"},stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        for _ in range(100):
            try: urllib.request.urlopen(cls.base+"/health",timeout=.5);break
            except Exception:time.sleep(.1)
        else:raise RuntimeError("Test API did not start")
    @classmethod
    def tearDownClass(cls):
        cls.proc.terminate();cls.proc.wait();cls.temp.cleanup()
    def call(self,path,body=None,token="",status=200):
        req=urllib.request.Request(self.base+path,data=json.dumps(body).encode() if body is not None else None,headers={"Content-Type":"application/json","Authorization":"Bearer "+token})
        try:
            with urllib.request.urlopen(req,timeout=5) as r: code=r.status;data=json.load(r)
        except urllib.error.HTTPError as e:code=e.code;data=json.load(e)
        self.assertEqual(code,status,data)
        return data.get("result",data)
    def login(self,role):return self.call("/login",{"email":role+"@vgreen.local","password":"Demo@123"})["token"]
    def op(self,t,action,expected=200,**fields):return self.call("/operation",{"action":action,**fields},t,expected)
    def test_full_workflow(self):
        a=self.login("admin");p=self.login("production");q=self.login("qc");d=self.login("dealer");f=self.login("farmer");field=self.login("field")
        self.call("/snapshot",status=401)
        self.call("/login",{"email":"admin@vgreen.local","password":"bad"},status=401)
        self.op(f,"product",403,name="No",category="test",description="test")
        user=self.op(a,"user",name="Test staff",email="test@vgreen.local",role="Field Team",active=True,password="TempPass123")
        t=self.call("/login",{"email":"test@vgreen.local","password":"TempPass123"})["token"]
        self.op(a,"user",id=user["id"],name="Test staff",email="test@vgreen.local",role="Field Team",active=False,password="")
        self.call("/snapshot",token=t,status=401)
        prod=self.op(p,"product",name="Test nutrition",category="Fertilizer",description="Test")
        batch=self.op(p,"batch",productId=prod["id"],number="TEST-001",productionDate="2026-01-01",details="test")
        self.op(p,"batch",409,productId=prod["id"],number="TEST-001",productionDate="2026-01-01",details="test")
        self.op(p,"production",batchId=batch["id"],date="2026-01-02",details="Packed",rawMaterial="Supplier")
        self.op(q,"qc",batchId=batch["id"],test="Moisture",measurement="2%",date="2026-01-02",status="Pass",remarks="OK")
        tr=self.call("/trace?key=vg%3Abatch%3A"+batch["id"],token=d)
        self.assertEqual(tr["batch"]["number"],"TEST-001");self.assertEqual(len(tr["qc"]),1)
        self.call("/trace?key=BAD-QR",token=d,status=404)
        def tx(token,kind,ref,qty,src="",dest="",code=200,**kw):
            return self.op(token,"transaction",code,kind=kind,reference=ref,quantity=qty,batchId=batch["id"],source=src,destination=dest,date="2026-01-03",notes="",**kw)
        tx(p,"Initial stock","INIT-T",100)
        tx(p,"Initial stock","INIT-T2",20,code=409)
        tx(p,"Dispatch","D-T",101,"factory","USR-008",code=409)
        tx(p,"Dispatch","D-T",40,"factory","USR-008")
        tx(p,"Dispatch","D-T",1,"factory","USR-008",code=409)
        tx(d,"Receipt","R-T",40,dispatchReference="D-T")
        tx(d,"Receipt","R-T2",1,code=409,dispatchReference="D-T")
        tx(d,"Sale","S-T",15,"USR-008","Customer A")
        tx(d,"Sale","S-T2",26,"USR-008","Customer A",code=409)
        snap=self.call("/snapshot",token=d)
        self.assertEqual(next(x for x in snap["inventory"] if x["batchId"]==batch["id"])["quantity"],25)
        self.assertTrue(all(x["location"]=="USR-008" for x in snap["inventory"]))
        payload=dict(farmer="Test grower",contact="Test contact",productId=prod["id"],batchId=batch["id"],crop="Wheat",location="Mianwali",dealerId="DLR-001",source="Dealer",dose=2,unit="kg/acre",applicationDate="2026-01-03",method="Broadcast",season="Rabi",description="Field concern",evidence=[{"name":"image.png","data":"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVQIHWP4DwABAQEAG7buVgAAAABJRU5ErkJggg=="}])
        self.op(f,"complaint",400,**{**payload,"dose":0})
        c=self.op(f,"complaint",**payload)
        self.assertTrue(any(x["id"]==c["id"] for x in self.call("/snapshot",token=f)["complaints"]))
        self.assertFalse(any(x["id"]==c["id"] for x in self.call("/snapshot",token=d)["complaints"]))
        eid=c["evidence"][0]["id"]
        self.call("/evidence?id="+eid,token=d,status=403)
        self.assertEqual(self.call("/evidence?id="+eid,token=f)["mime"],"image/png")
        self.op(d,"investigation",403,id=c["id"],event="Assign",assignee="USR-004")
        self.op(q,"investigation",id=c["id"],event="Assign",assignee="USR-004")
        self.op(q,"investigation",id=c["id"],event="Findings",findings="Investigate application and batch records.")
        self.op(q,"investigation",id=c["id"],event="Corrective action",correctiveAction="Review field application.")
        self.op(q,"investigation",id=c["id"],event="Resolve",resolution="Reviewed and recorded.")
        self.op(q,"investigation",id=c["id"],event="Status",status="Closed")
        reopened=self.op(q,"investigation",id=c["id"],event="Reopen",reason="Further evidence")
        self.assertEqual(reopened["status"],"Reopened");self.assertEqual(len(reopened["history"]),7)
        self.call("/logout",{},token=f)
        self.call("/snapshot",token=f,status=401)
        self.proc.terminate();self.proc.wait()
        self.__class__.proc=subprocess.Popen([sys.executable,str(pathlib.Path(__file__).with_name("server.py")),"--port",str(self.port)],env={**os.environ,"VG_DB":self.temp.name+"/test.sqlite3","VG_FIREBASE":"0"},stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        for _ in range(100):
            try: urllib.request.urlopen(self.base+"/health",timeout=.5);break
            except Exception:time.sleep(.1)
        a=self.login("admin");snap=self.call("/snapshot",token=a)
        self.assertTrue(any(x["id"]==c["id"] and x["status"]=="Reopened" for x in snap["complaints"]))
        self.assertEqual(next(x for x in snap["inventory"] if x["batchId"]==batch["id"] and x["location"]=="factory")["quantity"],60)
if __name__=="__main__":unittest.main(verbosity=2)
