from PIL import Image, ImageDraw, ImageFilter
import os
S=1024
def art(d,o,k):
    f=lambda *v:[ (x*k+o) for x in v]
    d.rounded_rectangle(f(270,470,754,860),radius=18*k,fill='#FDFDFB')
    for y,w in((560,330),(630,390),(700,240)): d.rounded_rectangle(f(320,y,320+w,y+26),radius=13*k,fill='#1B1A19')
    n=16
    for i in range(n):
        x=270+i*(484/n); d.polygon([tuple(f(x,852)),tuple(f(x+484/n,852)),tuple(f(x+242/n,884))],fill='#FDFDFB')
    d.rounded_rectangle(f(170,260,854,500),radius=88*k,fill='#FFFFFF')
    d.rounded_rectangle(f(232,440,792,466),radius=13*k,fill='#26272A')
    d.ellipse(f(232,322,276,366),fill='#23B26D')
def bg(size,round_):
    im=Image.new('RGB',(size,size))
    px=ImageDraw.Draw(im)
    for y in range(size):
        t=y/size; px.line([(0,y),(size,y)],fill=(255,int(122-46*t),int(64-34*t)))
    if not round_: return im.convert('RGBA')
    m=Image.new('L',(size,size),0); ImageDraw.Draw(m).rounded_rectangle([0,0,size-1,size-1],radius=int(size*.235),fill=255)
    out=Image.new('RGBA',(size,size)); out.paste(im,(0,0),m); return out
full=bg(S,True); art(ImageDraw.Draw(full),0,1)
os.makedirs('assets',exist_ok=True); full.resize((512,512),Image.LANCZOS).save('assets/icon.png')
R='android/app/src/main/res/'
for n,s in(('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)):
    full.resize((s,s),Image.LANCZOS).save(f'{R}mipmap-{n}/ic_launcher.png')
fg=Image.new('RGBA',(S,S)); k=.62; art(ImageDraw.Draw(fg),S*(1-k)/2,k); fg.resize((432,432),Image.LANCZOS).save(f'{R}drawable/ic_fg.png')
os.makedirs(R+'mipmap-anydpi-v26',exist_ok=True)
open(R+'mipmap-anydpi-v26/ic_launcher.xml','w').write('<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android"><background android:drawable="@color/ic_bg"/><foreground android:drawable="@drawable/ic_fg"/></adaptive-icon>\n')
open(R+'values/colors.xml','w').write('<?xml version="1.0" encoding="utf-8"?>\n<resources><color name="ic_bg">#FF6A35</color></resources>\n')
