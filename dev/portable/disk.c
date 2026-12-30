// Accept only a complete known OFS file set. No archive paths become filenames.
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <strings.h>
#include <limits.h>
#include "hashes.h"
#ifdef _WIN32
#include <windows.h>
#include <wincrypt.h>
static int digest(const uint8_t *p,int n,uint8_t out[32]){
    HCRYPTPROV provider=0;
    HCRYPTHASH h=0;
    DWORD size=32;
    int ok=CryptAcquireContextW(&provider,NULL,NULL,PROV_RSA_AES,CRYPT_VERIFYCONTEXT)
        &&CryptCreateHash(provider,CALG_SHA_256,0,0,&h)&&CryptHashData(h,p,n,0)
        &&CryptGetHashParam(h,HP_HASHVAL,out,&size,0)&&size==32;
    if(h)CryptDestroyHash(h);
    if(provider)CryptReleaseContext(provider,0);
    return ok;
}
#else
int digest(const uint8_t *,int,uint8_t *);
#endif
enum {N=9, DiskSize=901120, MemorySize=240992};
typedef struct {uint8_t *p; int n; uint8_t sha[32];} File;
typedef struct {const uint8_t *adf; uint8_t seen[1760]; File f[N+1];} Disk;
static uint32_t be(const uint8_t *p){return (uint32_t)p[0]<<24|p[1]<<16|p[2]<<8|p[3];}
static const uint8_t *block(Disk *d,unsigned i){
    if(i<2||i>=1760||d->seen[i])return NULL;
    d->seen[i]=1;
    const uint8_t *p=d->adf+512*i;
    uint32_t sum=0;
    for(int j=0;j<512;j+=4)sum+=be(p+j);
    return sum?NULL:p;
}
static int directory(Disk *d,const uint8_t *dir,const char *prefix){
    if(!dir)return 0;
    for(int j=6;j<78;j++)for(unsigned i=be(dir+4*j);i;){
        const uint8_t *b=block(d,i);
        if(!b||!b[432]||b[432]>30)return 0;
        char key[64];
        snprintf(key,sizeof key,"%s%.*s",prefix,b[432],(const char*)b+433);
        if(be(b+508)==2 && (!strcasecmp(key,"fonts")||!strcasecmp(key,"fonts/rdk1"))){
            strcat(key,"/");
            if(!directory(d,b,key))return 0;
        }
        if(be(b+508)==0xfffffffd){
            if(!strcasecmp(key,"poc")||!strcasecmp(key,"portsofcallg"))strcpy(key,names[0]);
            if(!strcasecmp(key,"poc.info")||!strcasecmp(key,"portsofcallg.info"))strcpy(key,names[1]);
            for(int k=0;k<N;k++)if(!strcasecmp(names[k],key)){
                File *f=d->f+k;
                unsigned n=be(b+324);
                if(f->p||!n||n>DiskSize||!(f->p=malloc(n)))return 0;
                for(uint32_t s=be(b+16);s;){
                    const uint8_t *h=block(d,s);
                    if(!h||be(h)!=8||be(h+4)!=i||be(h+12)>488||be(h+12)>n-f->n)return 0;
                    memcpy(f->p+f->n,h+24,be(h+12));
                    f->n+=be(h+12);s=be(h+16);
                }
                if(f->n!=n||!digest(f->p,f->n,f->sha))return 0;
            }
        }
        i=be(b+496);
    }
    return 1;
}
static int convert(File *f,const uint8_t *p,unsigned n){
    uint8_t *out=malloc(DiskSize); unsigned used=0;
    if(!out)return 0;
    while(n>=8){
        unsigned at=be(p),len=be(p+4);
        p+=8;n-=8;
        if(at>f->n||len>f->n-at||len>n||len>DiskSize-used){free(out);return 0;}
        for(unsigned j=0;j<len;j++)out[used++]=f->p[at+j]+p[j];
        p+=len;n-=len;
    }
    free(f->p);f->p=out;f->n=used;
    return !n&&digest(out,used,f->sha);
}
static int known(File *f){
    for(int j=0;j<N;j++)if(!f[j].p||memcmp(f[j].sha,expected[j],32))return 0;
    return 1;
}
static int normalize(File *f,const uint8_t *p,int n){
    if(known(f))return 1;
    if(n<1||!p)return 0;
    int profiles=*p++;n--;
    for(int i=0;i<profiles;i++){
        int matches=1;
        const uint8_t *delta[N];int sizes[N];
        for(int j=0;j<N;j++){
            if(n<36||be(p+32)>n-36)return 0;
            if(memcmp(f[j].sha,p,32))matches=0;
            sizes[j]=be(p+32);delta[j]=p+36;
            p+=36+sizes[j];n-=36+sizes[j];
        }
        if(!matches)continue;
        for(int j=0;j<N;j++)if(sizes[j]&&!convert(&f[j],delta[j],sizes[j]))return 0;
        return known(f);
    }
    return 0;
}
// Only executed on the verified program. Relocate the code and data hunks.
static int relocate(File *files){
    const uint8_t *p=files[0].p+32,*end=files[0].p+files[0].n;
    unsigned bases[]={0x10000,0x40000,0x50000};
    File *out=files+N;
    out->p=calloc(1,MemorySize);out->n=MemorySize;
    if(!out->p)return 0;
    for(unsigned i=0;i<2;i++){
        if(end-p<8||be(p)!=1001+i)return 0;
        unsigned n=be(p+4)*4,offset=bases[i]-bases[0];p+=8;
        if(n>MemorySize-offset||end-p<n)return 0;
        uint8_t *section=out->p+offset;
        memcpy(section,p,n);p+=n;
        while(end-p>=4&&be(p)==1004){
            p+=4;
            while(end-p>=4&&be(p)){
                if(end-p<8||be(p+4)>=3)return 0;
                unsigned count=be(p),base=bases[be(p+4)];p+=8;
                while(count--){
                    if(end-p<4||n<4||be(p)>n-4)return 0;
                    uint8_t *q=section+be(p);p+=4;
                    uint32_t v=be(q)+base;
                    for(int j=3;j>=0;j--){q[j]=v;v>>=8;}
                }
            }
            if(end-p<4)return 0;
            p+=4;
        }
        if(end-p<4||be(p)!=1010)return 0;
        p+=4;
    }
    return digest(out->p,out->n,out->sha)&&!memcmp(out->sha,expected[N],32);
}
static const char *filename(int k){
    const char *base[]={"memory.bin","PortsOfCall.info","pictures.dat","sounds.dat","filer.dat","route.dat","7b","8","13"};
    return base[k];
}
int installed(const char *root){
    uint8_t *buf=malloc(DiskSize+1);int ok=buf!=NULL;
    for(int k=0;k<N&&ok;k++){
        char path[PATH_MAX];uint8_t sum[32];
        snprintf(path,sizeof path,"%s/%s",root,filename(k));
        FILE *in=fopen(path,"rb");if(!in){ok=0;break;}
        size_t n=fread(buf,1,DiskSize+1,in);fclose(in);
        ok=n<=DiskSize&&digest(buf,n,sum)&&!memcmp(sum,expected[k?k:N],32);
    }
    free(buf);return ok;
}
int installDisk(const char *root,const uint8_t *adf,int len,const uint8_t *table,int size){
    if(len!=DiskSize||memcmp(adf,"DOS\0",4))return 0;
    Disk d={.adf=adf};
    int ok=directory(&d,block(&d,880),"")&&normalize(d.f,table,size)&&relocate(d.f);
    for(int k=0;k<N&&ok;k++){
        char path[PATH_MAX],tmp[PATH_MAX];
        snprintf(path,sizeof path,"%s/%s",root,filename(k));
        if(snprintf(tmp,sizeof tmp,"%s.part",path)>=(int)sizeof tmp){ok=0;break;}
        File *f=&d.f[k?k:N];
        FILE *out=fopen(tmp,"wb");
        if(!out){ok=0;break;}
        ok=fwrite(f->p,1,f->n,out)==f->n;
        if(fclose(out))ok=0;
#ifdef _WIN32
        if(ok)ok=MoveFileExA(tmp,path,MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH);
#else
        if(ok)ok=!rename(tmp,path);
#endif
        if(!ok)remove(tmp);
    }
    for(int k=0;k<=N;k++)free(d.f[k].p);
    return ok;
}
