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
struct Msg{U magic,epoch,seq,id,count,enabled,settings,bits;};
constexpr U magic=0x3253435a;
static U epoch,seq,last,owner=999,rxEpoch,seen,applied,issued;
static int prev=-1;
static Msg queue[32];
static DWORD arrived[32];
static unsigned len;
static bool online,enabled;
static DWORD ping;
// Only id=0 heartbeats use this field. Effect packets retain their options.
static U progress;
static U clockSample(){
 U interval=field<U>(z,0x3a2364);
 float elapsed=field<float>(z,0x76756c);
 if(!interval||!(elapsed>0))return 0;
 return elapsed>=interval?1000000u:U(double(elapsed)*1000000.0/interval);
}
static void showClock(){
 U interval=field<U>(z,0x3a2364);
 // The ASI also checks this accumulator for local random triggers.
 // Leave headroom for frame time. Never extrapolate on lost packets.
 float cap=interval>500?float(interval-500):0.f;
 float desired=float(double(interval)*progress/1000000.0);
 field<float>(z,0x76756c)=desired<cap?desired:cap;
}
static P items[2048];
static U counters[2048],ids[2048],count;
static U key(const char* a){
 U x=2166136261u;
 for(int i=0;i<192;i++){if(!a[i])return i?x:0;x=(x^(BYTE)a[i])*16777619u;}
 return 0;
}
// ZChaosSA 23.09.11.1. Only the seven effect filters from the
// original filter menu and difficulty. No display/input fields.
static constexpr U switches[]={0x767531,0x76754c,0x3a2380,0x3a2381,0x767524,0x767572,0x76755d};
static U globalSettings(){
 U g=field<U>(z,0x3a2360)&7;
 for(U i=0;i<7;i++)if(z[switches[i]])g|=8u<<i;
 return g;
}
static void setGlobal(U g){
 field<U>(z,0x3a2360)=g&7;
 for(U i=0;i<7;i++)z[switches[i]]=(g>>(3+i))&1;
}
// Low 28 bits: timer (ms). Upper nibble: manual enable and cycle type.
static U options(P p){
 return (field<U>(p,0)&0xfffffff)|((U(p[0x20]!=0))<<28)|((field<U>(p,0x3c)&7)<<29);
}
static void setOptions(P p,U bits){
 field<U>(p,0)=bits&0xfffffff;p[0x20]=(bits>>28)&1;field<U>(p,0x3c)=bits>>29;
}
struct Pair{U id,bits;};
static U localGlobal,remoteGlobal,lastGlobal,revision,remoteRevision;
static U localOpts[2048],appliedOpts[2048],dirty[2048];
static bool saved,haveSettings;
static DWORD nextCheck,nextFull;
static void restorePrefs(){
 if(saved){
  setGlobal(localGlobal);
  for(U i=0;i<count;i++)setOptions(items[i],localOpts[i]);
 }
 saved=haveSettings=false;remoteRevision=0;memset(dirty,0,sizeof dirty);
}
static int indexOf(U id){
 int found=-1;
 for(U i=0;i<count;i++)if(ids[i]==id){if(found>=0)return -1;found=i;}
 return found;
}
static void usePrefs(){
 if(!haveSettings)return;
 if(!saved){
  localGlobal=globalSettings();
  for(U i=0;i<count;i++)localOpts[i]=options(items[i]);
  saved=true;
 }
 if(globalSettings()!=remoteGlobal)setGlobal(remoteGlobal);
 for(U i=0;i<count;i++)if(dirty[i]&&options(items[i])!=appliedOpts[i])setOptions(items[i],appliedOpts[i]);
}
static void emit(const void* data,U n){
 BYTE packet[1024];packet[0]=249;memcpy(packet+1,data,n);
 ((void(__thiscall*)(P,BYTE,const BYTE*,unsigned))(c+0x159f70))(s+0x128,0,packet,n+1);
}
static void publishPrefs(DWORD now,bool force){
 if(!force&&int32_t(now-nextCheck)<0)return;
 nextCheck=now+250;
 U g=globalSettings();if((g&7)>4)return;
 bool full=force||int32_t(now-nextFull)>=0;
 if(full)nextFull=now+3000;
 struct Block{Msg header;Pair rows[100];} block{};
 block.header={magic,epoch,++revision,0,count,1,g,0};
 U n=0;
 for(U i=0;i<count;i++){
  U bits=options(items[i]);
  if(!full&&bits==appliedOpts[i])continue;
  appliedOpts[i]=bits;
  block.rows[n++]={ids[i],bits};
  if(n==100){emit(&block,sizeof block);n=0;}
 }
 if(n||g!=lastGlobal)emit(&block,sizeof(Msg)+n*sizeof(Pair));
 lastGlobal=g;
}
static void receive(BYTE from,P r){
 if(!r||role()!=2||from!=s[0x1b5])return;
 P a=field<P>(r,0),b=field<P>(r,4);
 auto n=uintptr_t(b)-uintptr_t(a);
 if(!a||n<sizeof(Msg)||n>sizeof(Msg)+800||(n-sizeof(Msg))%sizeof(Pair))return;
 Msg m;memcpy(&m,a,sizeof m);
 if(m.magic!=magic||!m.epoch||m.enabled>1||m.count!=count||!count||
    m.settings>1023||(m.settings&7)>4||(m.id&&n!=sizeof(Msg)))return;
 if(m.epoch!=rxEpoch){progress=0;seen=len=0;rxEpoch=m.epoch;remoteRevision=0;memset(dirty,0,sizeof dirty);}
 if(!m.id&&m.seq<remoteRevision)return;
 last=GetTickCount();online=true;
 if(!m.id){
  enabled=m.enabled;remoteRevision=m.seq;
  if(n==sizeof(Msg)&&m.bits<=1000000)progress=m.bits;
  if(!enabled){progress=0;len=0;return;}
  haveSettings=true;remoteGlobal=m.settings;
  for(U off=sizeof(Msg);off<n;off+=sizeof(Pair)){
   Pair p;memcpy(&p,a+off,sizeof p);
   int i=indexOf(p.id);
   if(i>=0&&(p.bits&0xfffffff)<=86400000){appliedOpts[i]=p.bits;dirty[i]=1;}
  }
  return;
 }
 if(!m.enabled||m.seq<=seen||len>=32||(m.bits&0xfffffff)>86400000)return;
 if(!haveSettings){remoteGlobal=m.settings;haveSettings=true;enabled=true;}
 if(!enabled)return;
 seen=m.seq;arrived[len]=last;queue[len++]=m;
}

static bool following;
static void follow(bool value){
 if(z&&!!z[0x767527]!=value)((void(*)())(z+0xaf890))();
 following=value;
}
static void send(U id,U bits=0){
 Msg m{magic,epoch,id?++seq:revision,id,count,z[0x767527]?1u:0u,globalSettings(),bits};
 emit(&m,sizeof m);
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
  if(saved)restorePrefs();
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
  restorePrefs();if(following)follow(false);prev=-1;len=seen=seq=rxEpoch=0;online=false;owner=s[0x1b5];
  epoch=(now^GetCurrentProcessId())|1;ping=now-2000;
 }
 count=catalog();if(!count)return -3;
 prev=r;
 if(r==1){
  bool on=z[0x767527]!=0;
  if(on)publishPrefs(now,!enabled||ping==now-2000);
  if(now-ping>=(on?200u:750u)||enabled!=on){enabled=on;ping=now;send(0,on?clockSample():0);}
  for(U i=0;i<count;i++){
   U value=field<U>(items[i],0x44),delta=value-counters[i];counters[i]=value;
   if(on&&ready&&ids[i]&&delta>0&&delta<=8)for(U j=0;j<delta;j++){send(ids[i],options(items[i]));issued++;}
  }
  return on?11:10;
 }
 if(r!=2)return 0;
 if(!online||now-last>4000){len=0;restorePrefs();if(following)follow(false);return 20;}
 if(!enabled){len=0;restorePrefs();follow(false);return 21;}
 usePrefs();follow(true);if(z[0x767533])z[0x767533]=0;showClock();
 // Keep short load gaps, but never replay an old effect after a long restart.
 if(!ready)return 22;
 for(unsigned j=0;j<len;j++){
  if(now-arrived[j]>10000)continue;
  P selected=nullptr;
  for(U i=0;i<count;i++)if(ids[i]==queue[j].id){
   if(selected){selected=nullptr;break;}selected=items[i];
  }
  if(selected){
   U old=options(selected),g=globalSettings();
   setGlobal(queue[j].settings);setOptions(selected,queue[j].bits);
   if(((P(__fastcall*)(P))(z+0x84630))(selected))applied++;
   setOptions(selected,old);setGlobal(g);
  }
 }
 len=0;return 23;
}
extern "C" __declspec(dllexport) unsigned bridgeEvents(){return prev==1?issued:applied;}
extern "C" __declspec(dllexport) void bridgeStop(){
 if(slot&&GetModuleHandleA("coop.asi")== (HMODULE)c&&*slot==receive)*slot=nullptr;
 if(saved&&GetModuleHandleA("ZChaosSA.asi")==(HMODULE)z)restorePrefs();
 slot=nullptr;prev=-1;len=0;online=false;
}
