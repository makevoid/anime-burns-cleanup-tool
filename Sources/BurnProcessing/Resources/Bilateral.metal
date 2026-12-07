// Adapted from Burn Inspector's MIT-licensed WebGPU kernel (c) 2026 yzrkbys.
#include <metal_stdlib>
using namespace metal;
struct Params {
    uint width, height, count;
    int radius, stride;
    uint dither, maps;
    float invL, invC, invS, lumaBoost, chromaBoost;
};
float3 rgb(uint p) { return float3(p & 255, (p >> 8) & 255, (p >> 16) & 255); }
uint pack(float3 c, uint a) { uint3 v = uint3(clamp(rint(c), 0.0f, 255.0f)); return v.x | (v.y << 8) | (v.z << 16) | (a << 24); }
float3 ycc(float3 c) { return float3(dot(c, float3(.299,.587,.114)), dot(c,float3(-.168736,-.331264,.5))+128, dot(c,float3(.5,-.418688,-.081312))+128); }
float3 toRGB(float3 c) { float cb = c.y-128, cr = c.z-128; return float3(c.x+1.402*cr,c.x-.344136*cb-.714136*cr,c.x+1.772*cb); }
int reflect(int c, int limit) { if(c<0)c=-c; else if(c>=limit)c=2*limit-2-c; return clamp(c,0,limit-1); }
float hash01(uint x, uint y, uint c) { uint h=x*374761393u+y*668265263u+c*1442695041u; h=(h^(h>>13))*1274126177u; return float(h^(h>>16))/4294967296.0f; }
kernel void bilateral(device const uint *src [[buffer(0)]], device uint *clean [[buffer(1)]], device uint *boost [[buffer(2)]], device uint *map [[buffer(3)]], constant Params &p [[buffer(4)]], uint i [[thread_position_in_grid]]) {
    if(i>=p.count)return;
    int x=i%p.width,y=i/p.width,w=p.width,h=p.height;
    float3 center=ycc(rgb(src[i])),smooth=0;
    float lo=255,hi=0;
    for(int dy=-1;dy<=1;dy++)for(int dx=-1;dx<=1;dx++) {
        float3 c=ycc(rgb(src[clamp(y+dy,0,h-1)*w+clamp(x+dx,0,w-1)]));
        lo=min(lo,c.x); hi=max(hi,c.x);
        if(p.maps)smooth+=c*float((dx==0?2:1)*(dy==0?2:1))*.0625f;
    }
    float edge=clamp((hi-lo-8)/10,0.0f,1.0f),ws=0;
    float3 sum=0;
    for(int dy=-p.radius;dy<=p.radius;dy+=p.stride)for(int dx=-p.radius;dx<=p.radius;dx+=p.stride) {
        float3 c=ycc(rgb(src[reflect(y+dy,h)*w+reflect(x+dx,w)])),d=c-center;
        float e=-d.x*d.x*p.invL-(d.y*d.y+d.z*d.z)*p.invC;
        if(e>-14) { float wt=exp(-float(dx*dx+dy*dy)*p.invS)*exp(e); sum+=c*wt; ws+=wt; }
    }
    float3 base=ws>1e-8?sum/ws:center;
    float3 c=toRGB(mix(base,center,edge));
    if(p.dither && edge<.5)for(uint ch=0;ch<3;ch++)c[ch]+=(hash01(x,y,ch)-hash01(x,y,ch+3))*.45;
    uint a=src[i]>>24;
    clean[i]=pack(c,a);
    if(p.maps) {
        float3 res=smooth-base;
        boost[i]=pack(toRGB(base+res*float3(p.lumaBoost,p.chromaBoost,p.chromaBoost)),a);
        map[i]=pack(toRGB(float3(128+(center.x-128)*.18+res.x*p.lumaBoost*1.15,128+res.y*p.chromaBoost*1.15,128+res.z*p.chromaBoost*1.15)),a);
    }
}
