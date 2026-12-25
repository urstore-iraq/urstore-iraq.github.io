#include <zlib.h>
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>
#include <unordered_map>
#include <algorithm>
#include <map>
using namespace std;typedef const uint8_t*P;typedef uint64_t u64;typedef int64_t i64;
static inline u64 vi(P&p){u64 r=0;int s=0;for(;;){uint8_t c=*p++;r|=(u64)(c&127)<<s;if(c<128)return r;s+=7;}}
static inline i64 zz(u64 n){return (i64)(n>>1)^-(i64)(n&1);}
struct F{int f,w;P b,e;u64 v;};
static bool nx(P&p,P e,F&o){if(p>=e)return false;u64 k=vi(p);o.f=k>>3;o.w=k&7;if(o.w==0)o.v=vi(p);else if(o.w==2){u64 l=vi(p);o.b=p;p+=l;o.e=p;}else if(o.w==1){o.b=p;p+=8;}else{o.b=p;p+=4;}return true;}
vector<i64> nid;vector<int32_t> nla,nlo;
static bool loc(i64 id,int32_t&a,int32_t&o){auto it=lower_bound(nid.begin(),nid.end(),id);if(it==nid.end()||*it!=id)return false;size_t i=it-nid.begin();a=nla[i];o=nlo[i];return true;}
static const char*KEEP[]={"name","name:ar","name:ku","name:ckb","name:en","highway","oneway","junction","place","amenity","shop","tourism","office","leisure","landuse","natural","waterway","building","railway","aeroway","healthcare","historic","boundary","admin_level","religion","surface","access","service","type","public_transport","man_made","population","bridge","tunnel","ref"};
static string cl(string s){for(char&c:s)if(c=='\t'||c=='\n'||c=='\r'||c=='\x01')c=' ';return s;}
map<string,long> cnt;
int main(int c,char**v){FILE*f=fopen(v[1],"rb");FILE*fn=fopen("nodes.tsv","w"),*fw=fopen("ways.tsv","w"),*fr=fopen("rels.tsv","w");nid.reserve(20000000);vector<uint8_t>hb,raw;
 for(;;){uint8_t l[4];if(fread(l,1,4,f)<4)break;uint32_t n=l[0]<<24|l[1]<<16|l[2]<<8|l[3];hb.resize(n);fread(hb.data(),1,n,f);P p=hb.data(),e=p+n;F o;string ty;u64 sz=0;while(nx(p,e,o)){if(o.f==1)ty.assign((char*)o.b,o.e-o.b);if(o.f==3)sz=o.v;}hb.resize(sz);fread(hb.data(),1,sz,f);if(ty!="OSMData")continue;p=hb.data();e=p+sz;P zb=0,ze=0;u64 rs=0;while(nx(p,e,o)){if(o.f==2)rs=o.v;if(o.f==3){zb=o.b;ze=o.e;}}raw.resize(rs);uLongf dl=rs;uncompress(raw.data(),&dl,zb,ze-zb);
  P q=raw.data(),qe=q+rs;vector<string>st;vector<pair<P,P>>gr;i64 gran=100,la0=0,lo0=0;while(nx(q,qe,o)){if(o.f==1){P a=o.b,b=o.e;F s;while(nx(a,b,s))st.emplace_back((char*)s.b,s.e-s.b);}else if(o.f==2)gr.push_back({o.b,o.e});else if(o.f==17)gran=o.v;else if(o.f==19)la0=o.v;else if(o.f==20)lo0=o.v;}
  vector<char>keep(st.size(),0);for(size_t i=0;i<st.size();i++)for(auto k:KEEP)if(st[i]==k)keep[i]=1;
  for(auto&g:gr){P a=g.first,b=g.second;F s;while(nx(a,b,s)){
   if(s.f==2){P x=s.b,y=s.e;F t;P ib=0,ie=0,ab=0,ae=0,ob=0,oe=0,kb=0,ke=0;while(nx(x,y,t)){if(t.f==1){ib=t.b;ie=t.e;}if(t.f==8){ab=t.b;ae=t.e;}if(t.f==9){ob=t.b;oe=t.e;}if(t.f==10){kb=t.b;ke=t.e;}}i64 id=0,la=0,lo=0;while(ib<ie){id+=zz(vi(ib));la+=zz(vi(ab));lo+=zz(vi(ob));int32_t A=(la0+gran*la)/100,O=(lo0+gran*lo)/100;nid.push_back(id);nla.push_back(A);nlo.push_back(O);if(kb<ke){string T;bool nm=false;for(;;){u64 k=vi(kb);if(!k)break;u64 w=vi(kb);if(keep[k]){T+="\t"+st[k]+"="+cl(st[w]);if(st[k].compare(0,4,"name")==0)nm=true;}}if(nm)fprintf(fn,"%d %d%s\n",A,O,T.c_str());}}}
   else if(s.f==3){P x=s.b,y=s.e;F t;vector<uint32_t>K,V;vector<i64>R;u64 id=0;while(nx(x,y,t)){if(t.f==1)id=t.v;if(t.f==2){P z=t.b;while(z<t.e)K.push_back(vi(z));}if(t.f==3){P z=t.b;while(z<t.e)V.push_back(vi(z));}if(t.f==8){P z=t.b;i64 r=0;while(z<t.e){r+=zz(vi(z));R.push_back(r);}}}string T;bool hw=false;for(size_t i=0;i<K.size();i++)if(keep[K[i]]){T+="\t"+st[K[i]]+"="+cl(st[V[i]]);}cnt["ways"]++;
     fprintf(fw,"%llu ",(unsigned long long)id);bool fst=true;for(i64 r:R){int32_t A,O;if(loc(r,A,O)){fprintf(fw,fst?"%d,%d":";%d,%d",A,O);fst=false;}}fprintf(fw,"%s\n",T.c_str());}
   else if(s.f==4){P x=s.b,y=s.e;F t;vector<uint32_t>K,V,Ro,Ty;vector<i64>M;u64 id=0;while(nx(x,y,t)){if(t.f==1)id=t.v;P z=t.b;if(t.f==2)while(z<t.e)K.push_back(vi(z));if(t.f==3)while(z<t.e)V.push_back(vi(z));if(t.f==8)while(z<t.e)Ro.push_back(vi(z));if(t.f==9){i64 r=0;while(z<t.e){r+=zz(vi(z));M.push_back(r);}}if(t.f==10)while(z<t.e)Ty.push_back(vi(z));}string T;for(size_t i=0;i<K.size();i++)if(keep[K[i]])T+="\t"+st[K[i]]+"="+cl(st[V[i]]);fprintf(fr,"%llu ",(unsigned long long)id);for(size_t i=0;i<M.size();i++)if(Ty[i]==1)fprintf(fr,"%lld%c;",(long long)M[i],st[Ro[i]]=="inner"?'i':'o');fprintf(fr,"%s\n",T.c_str());}
  }}}
 printf("nodes %zu ways %ld sorted %d\n",nid.size(),cnt["ways"],(int)is_sorted(nid.begin(),nid.end()));}
