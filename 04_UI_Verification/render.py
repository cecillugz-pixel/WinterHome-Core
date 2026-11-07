from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
im=Image.new('RGBA',(2430,1000),(56,58,57,255))
fontpath='/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'
cache={}
root=next(Path('work').glob('*/01*/Contents/mods/*/42/media/textures'))
def font(size):return ImageFont.truetype(fontpath,max(8,round(size)))
def rgb(r,g,b,a):return tuple(max(0,min(255,round(float(v)*255))) for v in (r,g,b,a))
for line in Path('checks/draw.tsv').read_text().splitlines():
 k,x,y,w,h,v,r,g,b,a=line.split('\t');x,y,w,h=map(float,(x,y,w,h));color=rgb(r,g,b,a)
 layer=Image.new('RGBA',im.size);d=ImageDraw.Draw(layer)
 if k=='rect' and w>0 and h>0:d.rectangle((round(x),round(y),round(x+w-1),round(y+h-1)),fill=color)
 elif k=='border':d.rectangle((round(x),round(y),round(x+w-1),round(y+h-1)),outline=color)
 elif k=='text':d.text((round(x),round(y)),v,font=font(h),fill=color,anchor='lt')
 elif k=='texture' and w>0 and h>0:
  if v not in cache: cache[v]=next(Path('work').rglob(Path(v).name if v.endswith('.png') else v+'.png'),None)
  p=cache[v]
  if p:
   tile=Image.open(p).convert('RGBA').resize((max(1,round(w)),max(1,round(h))))
   channels=tile.split();tile=Image.merge('RGBA',tuple(c.point(lambda z,f=f:int(z*f)) for c,f in zip(channels,map(float,(r,g,b,a)))))
   layer.alpha_composite(tile,(round(x),round(y)))
 im=Image.alpha_composite(im,layer)
d=ImageDraw.Draw(im)
d.text((20,12),'离线布局核验 · 使用修改后的 Lua 布局与原包素材（车辆模型需游戏内显示）',font=font(21),fill=(235,224,204))
d.text((1640,240),'3D 车辆预览区域',font=font(22),fill=(151,148,138))
im.convert('RGB').save('checks/UI_layout_preview.png')
