#include <jni.h>
#include <stdint.h>
#include <string.h>
int installed(const char *);
int installDisk(const char *,const uint8_t *,int,const uint8_t *,int);
int snapshot(uint8_t *);
void closeGame(void);
int openGame(const char *,int);
void command(int,int,int,int);
int advanceGame(int,int *,int16_t *,int);
const char *messageText(void);
#define API(name) JNIEXPORT jint JNICALL Java_de_slsoft_portsofcall_Main_##name
static _Thread_local JNIEnv *calling;
int digest(const uint8_t *p,int n,uint8_t out[32]){
    JNIEnv *env=calling;
    jclass md=(*env)->FindClass(env,"java/security/MessageDigest");
    jmethodID get=(*env)->GetStaticMethodID(env,md,"getInstance","(Ljava/lang/String;)Ljava/security/MessageDigest;");
    jstring alg=(*env)->NewStringUTF(env,"SHA-256");
    jobject obj=(*env)->CallStaticObjectMethod(env,md,get,alg);
    jbyteArray buf=(*env)->NewByteArray(env,n);
    if(!buf||!obj)return 0;
    (*env)->SetByteArrayRegion(env,buf,0,n,(const jbyte*)p);
    jmethodID hash=(*env)->GetMethodID(env,md,"digest","([B)[B");
    jbyteArray sum=(*env)->CallObjectMethod(env,obj,hash,buf);
    if(!sum)return 0;
    (*env)->GetByteArrayRegion(env,sum,0,32,(jbyte*)out);
    (*env)->DeleteLocalRef(env,buf);
    (*env)->DeleteLocalRef(env,sum);
    (*env)->DeleteLocalRef(env,alg);
    (*env)->DeleteLocalRef(env,obj);
    (*env)->DeleteLocalRef(env,md);
    return 1;
}
API(disk)(JNIEnv *env,jclass c,jstring root,jbyteArray data,jbyteArray table){
    const char *path=(*env)->GetStringUTFChars(env,root,NULL);
    calling=env;
    int ok;
    if(data&&table){
        jbyte *a=(*env)->GetByteArrayElements(env,data,NULL),*b=(*env)->GetByteArrayElements(env,table,NULL);
        ok=installDisk(path,(uint8_t*)a,(*env)->GetArrayLength(env,data),(uint8_t*)b,(*env)->GetArrayLength(env,table));
        (*env)->ReleaseByteArrayElements(env,data,a,JNI_ABORT);
        (*env)->ReleaseByteArrayElements(env,table,b,JNI_ABORT);
    }else ok=installed(path);
    calling=NULL;
    (*env)->ReleaseStringUTFChars(env,root,path);
    return ok;
}
API(startCore)(JNIEnv *env,jclass c,jstring root,jint lang){
    const char *path=(*env)->GetStringUTFChars(env,root,NULL);
    int ok=openGame(path,lang);
    (*env)->ReleaseStringUTFChars(env,root,path);return ok;
}
API(frame)(JNIEnv *env,jclass c,jint n,jintArray pixels,jshortArray sound,jint smooth){
    if((*env)->GetArrayLength(env,pixels)<140000||(*env)->GetArrayLength(env,sound)<4800)return -2;
    jint *px=(*env)->GetIntArrayElements(env,pixels,NULL);
    jshort *samples=(*env)->GetShortArrayElements(env,sound,NULL);
    int state=advanceGame(n,px,samples,smooth);
    (*env)->ReleaseIntArrayElements(env,pixels,px,0);
    (*env)->ReleaseShortArrayElements(env,sound,samples,0);
    return state;
}
API(send)(JNIEnv *env,jclass c,jint kind,jint a,jint b,jint d){command(kind,a,b,d);return 0;}
API(save)(JNIEnv *env,jclass c,jbyteArray buf){
    if(!buf){closeGame();return 0;}
    if((*env)->GetArrayLength(env,buf)<130000)return 0;
    jbyte *p=(*env)->GetByteArrayElements(env,buf,NULL);
    int n=snapshot((uint8_t*)p);(*env)->ReleaseByteArrayElements(env,buf,p,0);return n;
}
JNIEXPORT jbyteArray JNICALL Java_de_slsoft_portsofcall_Main_notice(JNIEnv *env,jclass c){
    const char *s=messageText();int n=strlen(s);
    jbyteArray result=(*env)->NewByteArray(env,n);
    (*env)->SetByteArrayRegion(env,result,0,n,(const jbyte*)s);return result;
}
extern void setWorld(const uint32_t *);
extern void globeMap(uint32_t *,int,int);
API(world)(JNIEnv *env,jclass c,jintArray pixels){
    if((*env)->GetArrayLength(env,pixels)!=1729*910)return -1;
    jint *px=(*env)->GetIntArrayElements(env,pixels,NULL);
    if(!px)return -1;
    setWorld((const uint32_t*)px);
    (*env)->ReleaseIntArrayElements(env,pixels,px,JNI_ABORT);
    return 0;
}
API(globe)(JNIEnv *env,jclass c,jintArray pixels,jint lon,jint lat){
    if((*env)->GetArrayLength(env,pixels)!=576*576)return -1;
    jint *px=(*env)->GetIntArrayElements(env,pixels,NULL);
    if(!px)return -1;
    globeMap((uint32_t*)px,lon,lat);
    (*env)->ReleaseIntArrayElements(env,pixels,px,0);
    return 0;
}
extern int reliefMap(uint32_t *);
API(relief)(JNIEnv *env,jclass c,jintArray pixels){
    if((*env)->GetArrayLength(env,pixels)!=1280*800)return 0;
    jint *px=(*env)->GetIntArrayElements(env,pixels,NULL);
    if(!px)return 0;
    int ok=reliefMap((uint32_t*)px);
    (*env)->ReleaseIntArrayElements(env,pixels,px,0);
    return ok;
}
