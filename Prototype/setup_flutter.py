"""Generate standard Flutter platform runner files, preserving app source."""
import pathlib, shutil, subprocess, tempfile
from xml.etree import ElementTree as ET
root=pathlib.Path(__file__).resolve().parent
flutter=shutil.which("flutter") or shutil.which("flutter.bat")
if not flutter:
    raise SystemExit("Flutter SDK not on PATH. Install Flutter stable, then run flutter doctor.")
with tempfile.TemporaryDirectory() as tmp:
    scaffold=pathlib.Path(tmp)/"van_vgreen"
    subprocess.run([flutter,"create","--no-pub","--platforms=android,web","--project-name","van_vgreen","--org","pk.edu.namal.vgreen",str(scaffold)],check=True,shell=False)
    for name in ("android","web",".metadata"):
        src=scaffold/name;dst=root/name
        if src.is_dir():shutil.copytree(src,dst,dirs_exist_ok=True,ignore=shutil.ignore_patterns("index.html","manifest.json") if name=="web" else None)
        elif not dst.exists():shutil.copy2(src,dst)
android=root/"android"/"app"/"src"
ns="http://schemas.android.com/apk/res/android";ET.register_namespace("android",ns)
manifest=android/"main"/"AndroidManifest.xml";tree=ET.parse(manifest);r=tree.getroot()
for permission in ("android.permission.INTERNET","android.permission.CAMERA"):
    if not any(x.get("{"+ns+"}name")==permission for x in r.findall("uses-permission")):
        ET.SubElement(r,"uses-permission",{"{"+ns+"}name":permission})
tree.write(manifest,encoding="utf-8",xml_declaration=True)
manifest=android/"debug"/"AndroidManifest.xml";tree=ET.parse(manifest);r=tree.getroot();app=r.find("application")
if app is None:app=ET.SubElement(r,"application")
app.set("{"+ns+"}usesCleartextTraffic","true")
tree.write(manifest,encoding="utf-8",xml_declaration=True)
subprocess.run([flutter,"pub","get"],cwd=root,check=True)
print("Ready. Start the backend in one terminal, then run flutter run -d chrome --web-port 8090.")
