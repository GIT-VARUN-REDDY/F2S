from PIL import Image, ImageOps, ImageDraw, ImageFont, ImageEnhance
from pathlib import Path
import numpy as np, math, struct, io, subprocess, sys, os, wave

ROOT=Path("apps/web/public")
OUT=Path(".promo-render")
W,H,FPS=720,1280,24
DURATION=15
SR=48000
FONT=Path("C:/Windows/Fonts")
I=lambda name: Image.open(ROOT/name).convert("RGB")
def font(size, bold=False):
    return ImageFont.truetype(str(FONT/("segoeuib.ttf" if bold else "segoeui.ttf")),size)
def asset(name, size):
    return ImageOps.fit(I(name),size,Image.Resampling.LANCZOS)
art=Image.open(OUT/"original-art.png").convert("RGB")
tiles=[asset(n,(580,370)) for n in ["images/games/tictactoe.jpg","images/watch-party.jpg","images/pair-space.jpg"]]
logo=Image.open(OUT/"promo-logo.png").convert("RGBA")
logo=logo.crop(logo.getchannel("A").point(lambda value: 255 if value > 24 else 0).getbbox())
logo.thumbnail((360,158),Image.Resampling.LANCZOS)
ys,xs=np.ogrid[:H,:W]
glow=np.exp(-((xs-430)**2/210000+(ys-550)**2/320000))
bg=np.zeros((H,W,3),dtype=np.uint8)
for c,(base,amp) in enumerate([(9,24),(8,13),(23,47)]): bg[:,:,c]=base+amp*glow
base=Image.fromarray(bg)

def txt(draw,y,text,size,bold=False,color="#ffffff"):
    draw.text((W//2,y),text,font=font(size,bold),fill=color,anchor="mt",stroke_width=0)
def picture(canvas,source,box,radius=32):
    x,y,w,h=box
    image=ImageOps.fit(source,(w,h),Image.Resampling.LANCZOS)
    mask=Image.new("L",(w,h))
    ImageDraw.Draw(mask).rounded_rectangle((0,0,w-1,h-1),radius,fill=255)
    canvas.paste(image,(x,y),mask)
    ImageDraw.Draw(canvas).rounded_rectangle((x,y,x+w-1,y+h-1),radius,outline="#846bb8",width=2)
def frame(t):
    cut=[0,3.6,6.3,9,11.7,15]
    scene=next(i for i in range(5) if t<cut[i+1])
    local=t-cut[scene]
    f=base.copy()
    d=ImageDraw.Draw(f)
    shift=round(20*max(0,1-local/.34)**3)
    d.ellipse((102,240,620,758),outline="#352653",width=2)
    if scene==0:
        txt(d,113,"F2S  /  FIND2SOME",26,True,"#e1b8ff")
        picture(f,art,(36,221+shift,648,466))
        txt(d,741+shift,"Meet one person.",69,True)
        txt(d,830+shift,"Share one space.",65,True,"#f3bcff")
        txt(d,956,"See where the first hello goes.",32,False,"#ded2ee")
    elif scene<4:
        titles=[("Play together.","Start with a little friendly competition.","01  /  TWO-PLAYER GAMES"),
                ("Watch together.","Share the moment, wherever you are.","02  /  WATCH PARTIES"),
                ("Keep talking.","Chat, send voice notes, or jump on a call.","03  /  PRIVATE CHAT")]
        title,line,label=titles[scene-1]
        txt(d,150,label,25,True,"#e1b8ff")
        picture(f,tiles[scene-1],(55,270+shift,610,420))
        txt(d,748+shift,title,66,True)
        txt(d,853+shift,line,30,False,"#ded2ee")
    else:
        picture(f,art,(83,224+shift,554,368))
        f.paste(logo,((W-logo.width)//2,554),logo)
        txt(d,732,"Find2Some",83,True)
        txt(d,820,"Meet your pair. Find your thing.",34,False,"#ded2ee")
        d.rounded_rectangle((135,927,585,1009),41,fill="#e9b5ff")
        txt(d,945,"Find your pair",39,True,"#180e29")
    d.rounded_rectangle((74,1128,646,1133),3,fill="#47375d")
    d.rounded_rectangle((74,1128,74+max(5,round(572*t/DURATION)),1133),3,fill="#e9b5ff")
    fade=min(1,local/.15,(cut[scene+1]-t)/.14)
    return ImageEnhance.Brightness(f).enhance(.56+.44*fade) if fade<1 else f

seconds=np.arange(SR*DURATION)/SR
sound=np.zeros(len(seconds))
beat=.5
for i in range(30):
    start=int(i*beat*SR)
    n=min(int(.65*SR),len(sound)-start)
    x=np.arange(n)/SR
    note=[57,64,69,71,60,67,72,76,55,62,67,71,53,60,65,69][i%16]
    hz=440*2**((note-69)/12)
    envelope=np.minimum(1,x/.022)*np.exp(-x*6)
    sound[start:start+n]+=.105*envelope*(np.sin(2*np.pi*hz*x)+.26*np.sin(4*np.pi*hz*x))
    if i%2==0:
        sound[start:start+n]+=.16*np.exp(-x*19)*np.sin(2*np.pi*(52*x+2*(1-np.exp(-30*x))))
    if i%4==0:
        bass=55*2**([0,3,-2,-4][(i//8)%4]/12)
        sound[start:start+n]+=.086*np.sin(2*np.pi*bass*x)*np.minimum(1,x/.025)*np.exp(-x*3)
sound*=np.clip((DURATION-seconds)/.65,0,1)
pcm=(np.clip(sound,-1,1)*32767).astype("<i2").tobytes()

def chunk(tag,data): return tag+struct.pack("<I",len(data))+data+b"\0"*(len(data)%2)
def ls(tag,data): return chunk(b"LIST",tag+data)
count=FPS*DURATION
def stream(kind,codec,scale,rate,length,size,rect=(0,0,0,0)):
    return struct.pack("<4s4sIHH8I4h",kind,codec,0,0,0,0,scale,rate,0,length,0,0xffffffff,size,*rect)
vfmt=struct.pack("<IiiHH4sIiiII",40,W,H,1,24,b"MJPG",W*H*3,0,0,0,0)
afmt=struct.pack("<HHIIHH",1,1,SR,SR*2,2,16)
header=ls(b"hdrl",chunk(b"avih",struct.pack("<14I",1000000//FPS,0,0,16,count,0,2,0,W,H,0,0,0,0))+
    ls(b"strl",chunk(b"strh",stream(b"vids",b"MJPG",1,FPS,count,0,(0,0,W,H)))+chunk(b"strf",vfmt))+
    ls(b"strl",chunk(b"strh",stream(b"auds",b"\0"*4,2,SR*2,SR*DURATION,2))+chunk(b"strf",afmt)))
avi=OUT/"F2S-Promo-Updated-Logo.avi"
with avi.open("wb") as f:
    f.write(b"RIFF\0\0\0\0AVI "+header)
    movi=f.tell()
    f.write(b"LIST\0\0\0\0movi")
    index=[]
    for i in range(count):
        photo=io.BytesIO()
        frame(i/FPS).save(photo,"JPEG",quality=83,subsampling=1)
        step=2*SR//FPS
        for tag,data in ((b"00dc",photo.getvalue()),(b"01wb",pcm[i*step:(i+1)*step])):
            index.append(struct.pack("<4sIII",tag,16,f.tell()-movi-8,len(data)))
            f.write(chunk(tag,data))
    end=f.tell()
    f.write(chunk(b"idx1",b"".join(index)))
    total=f.tell()
    f.seek(movi+4); f.write(struct.pack("<I",end-movi-8))
    f.seek(4); f.write(struct.pack("<I",total-8))
print(avi.resolve(),avi.stat().st_size)
