# 굽힌 PNG를 두 앱의 아이콘 파일로 내보낸다: node render.js && python3 apply.py
import re,glob,os
from PIL import Image
H=os.path.dirname(os.path.abspath(__file__)); APPS=os.path.join(H,'..','..','..','..','apps')
def src(n,k): return Image.open(os.path.join(H,f'{n}_{k}.png')).convert('RGBA')
def out(im,path,size,rgb=False):
    r=im.resize((size,size),Image.LANCZOS)
    if rgb: r=r.convert('RGB')
    r.save(path); print(size,os.path.relpath(path,APPS))
def mac(im):  # macOS: 둥근 사각형을 824px로 줄이고 둘레를 투명하게
    c=Image.new('RGBA',(1024,1024),(0,0,0,0)); c.paste(im.resize((824,824),Image.LANCZOS),(100,100)); return c
def ico(im,path,sizes): im.save(path,sizes=[(s,s) for s in sizes]); print('ico',os.path.relpath(path,APPS))
for app,n in [('yggdrasill','teacher'),('yggdrasill_student','student')]:
    A=os.path.join(APPS,app); rnd,bleed=src(n,'round'),src(n,'bleed')
    for f in glob.glob(os.path.join(A,'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-*.png')):
        m=re.search(r'Icon-App-([\d.]+)x[\d.]+@(\d)x',f); out(bleed,f,round(float(m.group(1))*int(m.group(2))),rgb=True)
    for f in glob.glob(os.path.join(A,'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_*.png')):
        out(mac(rnd),f,int(re.search(r'_(\d+)\.png',f).group(1)))
    ico(rnd,os.path.join(A,'windows/runner/resources/app_icon.ico'),[16,24,32,48,64,128,256])
T=os.path.join(APPS,'yggdrasill'); rnd,bleed=src('teacher','round'),src('teacher','bleed')
for d,s in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
    out(rnd,os.path.join(T,f'android/app/src/main/res/mipmap-{d}/ic_launcher.png'),s)
out(rnd,os.path.join(T,'web/icons/Icon-192.png'),192); out(rnd,os.path.join(T,'web/icons/Icon-512.png'),512)
out(bleed,os.path.join(T,'web/icons/Icon-maskable-192.png'),192,rgb=True); out(bleed,os.path.join(T,'web/icons/Icon-maskable-512.png'),512,rgb=True)
out(rnd,os.path.join(T,'web/favicon.png'),32); out(rnd,os.path.join(T,'assets/icons/app_icon.png'),1024)
out(bleed,os.path.join(T,'ios/YggdrasillWatchApp Watch App/Assets.xcassets/AppIcon.appiconset/WatchAppIcon-1024.png'),1024,rgb=True)
