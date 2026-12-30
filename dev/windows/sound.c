#include <windows.h>
#include <mmsystem.h>
#include <stdint.h>
static HWAVEOUT sink;
static WAVEHDR buf[12];
static int16_t blocks[12][960];
__declspec(dllexport) void effects(const int16_t *input,int frames,int volume){
    if(!input){
        if(sink){
            waveOutReset(sink);
            for(int i=0;i<12;i++)if(buf[i].dwFlags&WHDR_PREPARED)waveOutUnprepareHeader(sink,buf+i,sizeof(WAVEHDR));
            waveOutClose(sink);sink=NULL;
            memset(buf,0,sizeof buf);
        }
        return;
    }
    if(!sink){
        WAVEFORMATEX fmt={WAVE_FORMAT_PCM,1,48000,96000,2,16,0};
        if(waveOutOpen(&sink,WAVE_MAPPER,&fmt,0,0,CALLBACK_NULL))return;
    }
    for(int f=0;f<frames;f++)for(int i=0;i<12;i++)if(!(buf[i].dwFlags&WHDR_INQUEUE)){
        if(!(buf[i].dwFlags&WHDR_PREPARED)){
            buf[i].lpData=(LPSTR)blocks[i];buf[i].dwBufferLength=sizeof blocks[i];
            if(waveOutPrepareHeader(sink,buf+i,sizeof(WAVEHDR)))return;
        }
        for(int j=0;j<960;j++)blocks[i][j]=(int16_t)(input[f*960+j]*volume/100);
        waveOutWrite(sink,buf+i,sizeof(WAVEHDR));break;
    }
}
