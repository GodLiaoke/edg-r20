#!/usr/bin/env python3
from pathlib import Path
import plistlib,subprocess,platform
root=Path(__file__).resolve().parents[1]
app=root.parent/'Dopamine-ESP-delivery/previews/SakuraPreview.app'
app.mkdir(parents=True,exist_ok=True)
(app/'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier':'local.sakura.preview','CFBundleExecutable':'SakuraPreview','CFBundleName':'Sakura Preview','CFBundlePackageType':'APPL','CFBundleVersion':'1','CFBundleShortVersionString':'1','MinimumOSVersion':'15.0','LSRequiresIPhoneOS':True,'UIDeviceFamily':[1,2],'UILaunchScreen':{}}))
sdk=subprocess.check_output(['xcrun','--sdk','iphonesimulator','--show-sdk-path'],text=True).strip()
subprocess.run(['xcrun','--sdk','iphonesimulator','clang','-target',platform.machine()+'-apple-ios15.0-simulator','-isysroot',sdk,'-fobjc-arc','-fmodules','-framework','UIKit','-framework','Foundation','-framework','QuartzCore','-I'+str(root/'Application/Dopamine/UI'),str(root/'Tests/SakuraPreview.m'),str(root/'Application/Dopamine/UI/DOSakuraView.m'),'-o',str(app/'SakuraPreview')],check=True)
subprocess.run(['codesign','--force','--sign','-',str(app)],check=True)
print('PREVIEW BUILD PASS: shared production UIKit views')
