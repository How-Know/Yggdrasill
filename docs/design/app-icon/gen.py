# 조약돌 마크 생성 스크립트: python3 gen.py
import math,random
BG="#F4F1EA"; G="#1E9461"; DK="#0F3D2C"; OR="#F0913A"
def smooth(pts):
    n=len(pts); d=f"M{pts[0][0]:.1f} {pts[0][1]:.1f}"
    for i in range(n):
        p0,p1,p2,p3=pts[(i-1)%n],pts[i],pts[(i+1)%n],pts[(i+2)%n]
        c1=(p1[0]+(p2[0]-p0[0])/6,p1[1]+(p2[1]-p0[1])/6); c2=(p2[0]-(p3[0]-p1[0])/6,p2[1]-(p3[1]-p1[1])/6)
        d+=f" C{c1[0]:.1f} {c1[1]:.1f} {c2[0]:.1f} {c2[1]:.1f} {p2[0]:.1f} {p2[1]:.1f}"
    return d+"Z"
def pebble(cx,cy,w,h,rot=0,seed=0,jit=0.05,taper=0.0,n=28,e=3.2):
    rnd=random.Random(seed); pts=[]; ph=[rnd.uniform(0,6.28) for _ in range(3)]
    for i in range(n):
        t=2*math.pi*i/n; c,s=math.cos(t),math.sin(t)
        x=abs(c)**(2/e)*(1 if c>=0 else -1)*w/2; y=abs(s)**(2/e)*(1 if s>=0 else -1)*h/2
        k=1+jit*(math.sin(2*t+ph[0])+0.6*math.sin(3*t+ph[1])+0.4*math.sin(5*t+ph[2]))
        y*=k*(1+taper*x/(w/2)); x*=1+jit*0.4*math.sin(t+ph[1])
        r=math.radians(rot); pts.append((cx+x*math.cos(r)-y*math.sin(r), cy+x*math.sin(r)+y*math.cos(r)))
    return smooth(pts)
def dot(cx,cy,d,seed=0): return pebble(cx,cy,d,d,0,seed,jit=0.022,e=2.0)
def save(name,shapes,bg=BG,fg=G):
    body="".join(f'<path d="{d}" fill="{c or fg}"/>' for d,c in shapes)
    open(name+'.svg','w').write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><rect width="1024" height="1024" rx="228" fill="{bg}"/>{body}</svg>')
V={}
V['m1_classic']=[(pebble(424,362,300,128,2,1),None),(pebble(512,512,520,132,1.5,2),None),(pebble(512,662,470,130,1,3),None),(dot(700,358,124,4),OR)]
V['m2_brush']=[(pebble(420,366,300,124,-3,31,taper=-0.28,e=2.6),None),(pebble(512,514,520,134,2,32,taper=0.25,e=2.6),None),(pebble(512,664,480,128,-2,33,taper=-0.25,e=2.6),None),(dot(700,352,120,5),OR)]
V['m3_plump']=[(pebble(416,346,300,164,3,41,e=2.4,jit=0.06),None),(pebble(512,514,540,168,-2,42,e=2.4,jit=0.06),None),(pebble(512,684,500,164,2,43,e=2.4,jit=0.06),None),(dot(700,340,146,6),OR)]
V['m4_cairn']=[(pebble(512,726,500,140,-2,11),None),(pebble(500,572,380,128,3,12),None),(pebble(524,430,270,112,-4,13),None),(dot(516,286,132,7),OR)]
V['m5_sunrise']=[(dot(640,372,250,8),OR),(pebble(512,520,540,140,1.5,2),None),(pebble(512,680,480,136,-1,3),None)]
V['m6_big_sun']=[(pebble(380,372,250,128,2,51),None),(pebble(512,524,520,132,-1.5,52),None),(pebble(512,674,470,130,1,53),None),(dot(672,352,176,9),OR)]
for k,v in V.items():
    save(k,v); save(k+'_dark',[(d,(c if c else BG)) for d,c in v],bg=DK)
