from PIL import Image,ImageDraw,ImageFilter
from pathlib import Path
import math
out=Path('/tmp/pairzee-packs')
S=384
palettes={
  'pink':((249,201,229),(217,111,174),(92,37,84)),
  'lav':((221,203,255),(152,115,228),(64,38,119)),
  'sky':((205,236,255),(111,165,239),(39,67,121)),
  'mint':((181,244,227),(77,180,161),(31,91,80)),
  'gold':((255,232,172),(241,169,93),(110,63,23)),
}
assets={
'hi':('pink','hello'),'heart':('pink','love'),'joy':('gold','joy'),'yay':('mint','yay'),
'sad':('sky','sad'),'comfort':('lav','comfort'),'thinking':('lav','think'),'kiss':('pink','kiss'),
'laugh':('gold','laugh'),'oops':('mint','oops'),'sleep':('sky','sleep'),'dream':('lav','sleep'),
'call':('mint','phone'),'hug':('pink','hug'),'game':('lav','game'),
}
motion={'wave':('pink','hello'),'bounce':('gold','joy'),'pulse':('pink','love'),
'rain':('sky','sad'),'lol':('gold','laugh'),'zzz':('lav','sleep')}

def blend(x,y,t):return tuple(round(a*(1-t)+b*t) for a,b in zip(x,y))
def heart(d,x,y,s,c):
 d.ellipse((x-s,y-s*.7,x+1,y+s*.45),fill=c);d.ellipse((x-1,y-s*.7,x+s,y+s*.45),fill=c)
 d.polygon([(x-s*.91,y-.1*s),(x+s*.91,y-.1*s),(x,y+s)],fill=c)
def star(d,x,y,s,c):
 d.polygon([(x,y-s),(x+s*.22,y-s*.22),(x+s,y),(x+s*.22,y+s*.22),(x,y+s),
 (x-s*.22,y+s*.22),(x-s,y),(x-s*.22,y-s*.22)],fill=c)
def frame(tag,pal,mode,phase=0,animated=False):
 light,base,ink=palettes[pal]
 im=Image.new('RGBA',(S,S));d=ImageDraw.Draw(im)
 if animated:
  for y in range(S):
   d.line((0,y,S,y),fill=blend((255,247,251),blend(light,(255,255,255),.38),y/(S-1)))
  d.rounded_rectangle((14,14,369,369),radius=48,outline=(255,255,255,210),width=4)
 dy=round(13*math.sin(phase)) if animated and tag in ('bounce','lol','wave') else 0
 shadow=Image.new('RGBA',im.size);sd=ImageDraw.Draw(shadow)
 sd.ellipse((83,294,301,326),fill=(*ink,35))
 im.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(13)));d=ImageDraw.Draw(im)
 mask=Image.new('L',im.size);md=ImageDraw.Draw(mask)
 md.rounded_rectangle((76,82+dy,308,306+dy),radius=108,fill=255)
 grad=Image.new('RGBA',im.size); gd=ImageDraw.Draw(grad)
 for y in range(80+dy,308+dy):
  t=(y-80-dy)/228
  gd.line((70,y,315,y),fill=blend(light,base,min(1,t*.97)))
 im.paste(grad,(0,0),mask);d=ImageDraw.Draw(im)
 d.rounded_rectangle((76,82+dy,308,306+dy),radius=108,outline=(*ink,180),width=3)
 d.arc((84,90+dy,300,298+dy),195,310,fill=(255,255,255,208),width=5)
 d.ellipse((105,112+dy,152,131+dy),fill=(255,255,255,155))
 d.ellipse((157,105+dy,170,115+dy),fill=(255,255,255,185))
 for x in (136,248):
  d.ellipse((x-21,225+dy,x+21,245+dy),fill=(*blend(base,(252,79,136),.35),144))
 for x in (153,231):
  if mode in ('sleep','sad','kiss'):
   d.arc((x-13,195+dy,x+13,211+dy),10,170,fill=ink,width=5)
  elif mode in ('joy','yay','laugh'):
   d.arc((x-13,195+dy,x+13,213+dy),190,350,fill=ink,width=5)
  elif mode=='love':
   heart(d,x,204+dy,13,(204,59,128))
  else:
   d.ellipse((x-6,194+dy,x+6,211+dy),fill=ink)
   d.ellipse((x-3,196+dy,x+1,201+dy),fill=(255,255,255))
 if mode in ('laugh','yay','oops'):
  d.ellipse((177,218+dy,207,247+dy),fill=ink)
  if mode!='oops':d.arc((181,231+dy,203,245+dy),15,165,fill=(252,121,166),width=5)
 elif mode in ('sad','sleep'):
  d.arc((179,232+dy,205,248+dy),180,360,fill=ink,width=5)
 elif mode=='kiss':
  d.ellipse((186,226+dy,198,235+dy),fill=ink)
 else:
  d.arc((176,212+dy,208,239+dy),15,165,fill=ink,width=5)
 badge=(219,94,158)
 if mode in ('love','kiss','hug','comfort'):
  n=22+round(6*math.sin(phase)) if animated else 21
  heart(d,302,100+dy,n,badge);heart(d,71,226+dy,13,blend(base,(234,76,144),.6))
 elif mode in ('yay','joy','think','laugh'):
  star(d,310,102+dy,20,base);star(d,74,150+dy,13,blend(base,ink,.14))
  star(d,296,66,8,base)
 elif mode=='sad':
  for i,x in enumerate((75,302,325)):
   t=int(10*math.sin(phase+i)) if animated else 0
   d.ellipse((x,138+16*i+t,x+8,157+16*i+t),fill=(99,158,230))
 elif mode=='sleep':
  x,y=294,95+(int(7*math.sin(phase)) if animated else 0)
  d.ellipse((x,y,x+43,y+43),fill=(247,187,105))
  d.ellipse((x+13,y-7,x+49,y+28),fill=(*blend(light,(255,255,255),.35),255) if animated else (0,0,0,0))
  star(d,282,81,9,base)
 elif mode=='hello':
  x=311+round(9*math.sin(phase)) if animated else 311
  d.arc((x-13,97+dy,x+14,140+dy),285,70,fill=ink,width=5)
  d.arc((x+5,87+dy,x+34,145+dy),295,65,fill=base,width=5)
 elif mode in ('phone','game'):
  d.rounded_rectangle((273,85,342,140),radius=19,fill=(*ink,255))
  if mode=='game':
   d.line((286,112,304,112),fill=light,width=5);d.line((295,103,295,121),fill=light,width=5)
   d.ellipse((315,106,324,115),fill=light);d.ellipse((326,114,335,123),fill=light)
  else:
   d.arc((289,94,327,127),30,140,fill=light,width=7)
   d.ellipse((290,112,301,120),fill=light);d.ellipse((315,112,326,120),fill=light)
 elif mode=='oops':
  d.rounded_rectangle((303,85,310,116),radius=3,fill=ink);d.ellipse((303,121,311,130),fill=ink)
 return im.resize((144,144),Image.Resampling.LANCZOS)

for tag,(pal,mode) in assets.items():
 frame(tag,pal,mode).save(out/f'mochi-{tag}.png',optimize=True)
for tag,(pal,mode) in motion.items():
 frames=[frame(tag,pal,mode,i*2*math.pi/12,True).convert('RGB').convert('P',palette=Image.Palette.ADAPTIVE,colors=96) for i in range(12)]
 frames[0].save(out/f'mochi-{tag}.gif',save_all=True,append_images=frames[1:],duration=110,loop=0,optimize=True)
for p in sorted([*out.glob('*.png'),*out.glob('*.gif')]):
 im=Image.open(p)
 assert p.stat().st_size < 262144 and im.size==(144,144)
 assert p.suffix=='.png' or im.n_frames>1
 print(p.name,p.stat().st_size,im.n_frames)
m=Image.new('RGB',(5*154,5*174),'#faf2fb');d=ImageDraw.Draw(m)
for i,p in enumerate(sorted([*out.glob('*.png'),*out.glob('*.gif')])):
 im=Image.open(p).convert('RGBA');x=(i%5)*154+5;y=(i//5)*174+2
 m.paste(im,(x,y),im);d.text((x+4,y+148),p.stem,fill='#442441')
m.save(out/'contact.jpg',quality=93)
