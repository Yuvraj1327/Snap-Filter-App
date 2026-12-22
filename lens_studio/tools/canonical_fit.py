# Fits the ellipsoid reference head / jaw to MediaPipe's canonical face mesh to pick the hair/beard
# offsets and scales recorded in mobile/assets/models/3d/fit.json. Pure stdlib, prints a table.
# usage: python3 canonical_fit.py   (needs canonical_face_model.obj from the MediaPipe repo in the cwd;
#        it is NOT bundled here: download it yourself from the MediaPipe repository)
import math,random
V=[]
for l in open('canonical_face_model.obj'):
    if l.startswith('v '):
        V.append(tuple(float(x) for x in l.split()[1:4]))
print(len(V))
for i in (1,2,10,152,234,454,61,291,0,17,13,14,199,168,6,4,127,356,93,323,132,361,58,288,172,397,136,365,150,379,148,377,152):
    print(i,V[i])
HEAD_C=(0,0,0); HEAD_R=(7.8,11.5,9.5)      # glTF x,y,z in cm
JAW_C=(0,-4.0,1.2); JAW_R=(7.1,7.8,8.8)
def resid(pts,C,R,oy,oz,k):
    s=0;
    for p in pts:
        q=((p[0])/k-C[0], (p[1]-oy)/k-C[1], (p[2]-oz)/k-C[2])
        f=math.sqrt((q[0]/R[0])**2+(q[1]/R[1])**2+(q[2]/R[2])**2)
        s+=(f-1)**2
    return s/len(pts)
def fit(pts,C,R):
    best=None
    for k in [0.8+0.01*i for i in range(0,50)]:
        for oy in [-8+0.25*i for i in range(0,64)]:
            for oz in [-8+0.25*i for i in range(0,64)]:
                r=resid(pts,C,R,oy,oz,k)
                if best is None or r<best[0]: best=(r,oy,oz,k)
    return best
upper=[p for p in V if p[1]>=1.0]
lower=[p for p in V if p[1]<=-1.5]
print(len(upper),len(lower))
print('hair',fit(upper,HEAD_C,HEAD_R))
print('beard',fit(lower,JAW_C,JAW_R))
print('---- fixed k')
def fit_k(pts,C,R,k):
    best=None
    for oy in [-12+0.1*i for i in range(0,240)]:
        for oz in [-12+0.1*i for i in range(0,240)]:
            r=resid(pts,C,R,oy,oz,k)
            if best is None or r<best[0]: best=(r,oy,oz)
    return best
fore=[p for p in V if p[1]>=3.0]
for k in (1.0,1.05,1.1):
    print('hair upper k',k,fit_k(upper,HEAD_C,HEAD_R,k),' forehead',fit_k(fore,HEAD_C,HEAD_R,k))
    print('beard k',k,fit_k(lower,JAW_C,JAW_R,k))
print('---- anchored y')
def fit_z(pts,C,R,oy,k=1.0):
    best=None
    for i in range(-150,150):
        oz=i*0.05
        r=resid(pts,C,R,oy,oz,k)
        if best is None or r<best[0]: best=(r,oz)
    return best
temple=[p for p in V if p[1]>=2.0]
for oy in (2.4,2.66,3.0):
    print('hair oy',oy,fit_z(temple,HEAD_C,HEAD_R,oy),' forehead only',fit_z(fore,HEAD_C,HEAD_R,oy))
for oy in (2.0,2.45,2.9):
    print('beard oy',oy,fit_z(lower,JAW_C,JAW_R,oy))
# residual in mm per region for chosen
def report(pts,C,R,oy,oz,k=1.0):
    d=[]
    for p in pts:
        q=((p[0])/k-C[0],(p[1]-oy)/k-C[1],(p[2]-oz)/k-C[2])
        f=math.sqrt(sum((q[i]/R[i])**2 for i in range(3)))
        d.append((f-1)*10*min(R))  # approx mm
    d.sort(); n=len(d)
    return ('p5',round(d[n//20],1),'median',round(d[n//2],1),'p95',round(d[-n//20],1))
print('hair chosen',report(temple,HEAD_C,HEAD_R,2.66,-3.9))
print('beard chosen',report(lower,JAW_C,JAW_R,2.45,-4.3))
