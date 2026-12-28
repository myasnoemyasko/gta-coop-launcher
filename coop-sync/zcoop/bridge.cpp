#include <windows.h>
#include <stdint.h>
#include <string.h>
using P=BYTE*;
using U=uint32_t;
using H=void(*)(BYTE,P);
template<class T>T& field(P p,int n){return *(T*)(p+n);}
static P z,c,s;
static H* slot;
static int role(){return !s||field<int>(s,0x178)!=2?0:s[0x1b4]==s[0x1b5]?1:2;}
struct Msg{U magic,epoch,seq,id,count,enabled;};
constexpr U magic=0x3153435a;
static U epoch,seq,last,owner=999,rxEpoch,seen,applied,issued;
static int prev=-1;
static Msg queue[32];
static DWORD arrived[32];
static unsigned len;
static bool online,enabled;
static DWORD ping;
static P items[2048];
static U counters[2048],ids[2048],count;
static U key(const char* a){
 U x=2166136261u;
 for(int i=0;i<192;i++){if(!a[i])return i?x:0;x=(x^(BYTE)a[i])*16777619u;}
 return 0;
}
static void receive(BYTE from,P r){
 if(!r||role()!=2||from!=s[0x1b5])return;
 P a=field<P>(r,0),b=field<P>(r,4);
 if(!a||uintptr_t(b)-uintptr_t(a)!=sizeof(Msg))return;
 Msg m;memcpy(&m,a,sizeof m);
 if(m.magic!=magic||!m.epoch||m.enabled>1||m.count!=count||!count)return;
 if(m.epoch!=rxEpoch){seen=len=0;rxEpoch=m.epoch;}
 last=GetTickCount();online=true;enabled=m.enabled;
 if(!m.id){if(!enabled)len=0;return;}
 if(!enabled||m.seq<=seen||len>=32)return;
 seen=m.seq;arrived[len]=last;queue[len++]=m;
}
static bool following;
static void follow(bool value){
 if(z&&!!z[0x767527]!=value)((void(*)())(z+0xaf890))();
 following=value;
}
static void send(U id){
 Msg m{magic,epoch,id?++seq:seq,id,count,z[0x767527]?1u:0u};
 BYTE packet[1+sizeof m];packet[0]=249;memcpy(packet+1,&m,sizeof m);
 ((void(__thiscall*)(P,BYTE,const BYTE*,unsigned))(c+0x159f70))(s+0x128,0,packet,sizeof packet);
}
static bool module(P p,U stamp,U size){
 if(!p)return false;
 auto h=(IMAGE_NT_HEADERS*)(p+((IMAGE_DOS_HEADER*)p)->e_lfanew);
 return h->FileHeader.TimeDateStamp==stamp&&h->OptionalHeader.SizeOfImage==size;
}
static bool bind(){
 z=(P)GetModuleHandleA("ZChaosSA.asi");c=(P)GetModuleHandleA("coop.asi");
 if(!module(z,0x64ffb865,0x14fe000)||!module(c,0x6B2BD99F,7380992)||
 memcmp(z+0x84630,"\x53\x8b\xdc\x83\xec\x08",6)||
 memcmp(z+0xaf890,"\x53\x8b\xdc\x83\xec\x08",6)||memcmp(z+0x84810,"\xff\x47\x44",3)||
 memcmp(c+0x159f77,"\x8b\x6c\x24\x30",4))return false;
 HMODULE keep;
 if(!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_PIN,(LPCSTR)receive,&keep))return false;
 s=((P(*)())(c+0x15a9c0))();
 if(!s)return false;
 slot=&field<H>(s,0x1e4+4*249);
 return true;
}
static U catalog(){
 auto v=field<P*>(z,0xbf2eec),end=field<P*>(z,0xbf2ef0);
 if(!v||end<=v||end-v>2048)return 0;
 U n=end-v;
 if(n!=count||prev<0||memcmp(items,v,n*sizeof(P))){
  for(U i=0;i<n;i++){
   auto e=v[i];if(!e||!field<char*>(e,16))return 0;
   items[i]=e;ids[i]=key(field<char*>(e,16));counters[i]=field<U>(e,0x44);
  }
 }
 return n;
}
extern "C" __declspec(dllexport) int bridgeStep(int ready){
 if(!slot&&!bind())return -1;
 if(!*slot)*slot=receive;
 if(*slot!=receive)return -2;
 int r=role();DWORD now=GetTickCount();
 if(prev!=r||owner!=s[0x1b5]){
  if(following)follow(false);prev=-1;len=seen=seq=rxEpoch=0;online=false;owner=s[0x1b5];
  epoch=(now^GetCurrentProcessId())|1;ping=now-2000;
 }
 count=catalog();if(!count)return -3;
 prev=r;
 if(r==1){
  bool on=z[0x767527]!=0;
  if(now-ping>=750||enabled!=on){enabled=on;ping=now;send(0);}
  for(U i=0;i<count;i++){
   U value=field<U>(items[i],0x44),delta=value-counters[i];counters[i]=value;
   if(on&&ready&&ids[i]&&delta>0&&delta<=8)for(U j=0;j<delta;j++){send(ids[i]);issued++;}
  }
  return on?11:10;
 }
 if(r!=2)return 0;
 if(!online||now-last>4000){len=0;if(following)follow(false);return 20;}
 if(!enabled){len=0;follow(false);return 21;}
 follow(true);if(z[0x767533])z[0x767533]=0;field<float>(z,0x76756c)=0;
 // Keep short load gaps, but never replay an old effect after a long restart.
 if(!ready)return 22;
 for(unsigned j=0;j<len;j++){
  if(now-arrived[j]>10000)continue;
  P selected=nullptr;
  for(U i=0;i<count;i++)if(ids[i]==queue[j].id){
   if(selected){selected=nullptr;break;}selected=items[i];
  }
  if(selected&&((P(__fastcall*)(P))(z+0x84630))(selected))applied++;
 }
 len=0;return 23;
}
extern "C" __declspec(dllexport) unsigned bridgeEvents(){return prev==1?issued:applied;}
extern "C" __declspec(dllexport) void bridgeStop(){
 if(slot&&GetModuleHandleA("coop.asi")== (HMODULE)c&&*slot==receive)*slot=nullptr;
 slot=nullptr;prev=-1;len=0;online=false;
}
