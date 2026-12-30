package de.slsoft.portsofcall;
import android.content.*;
import android.graphics.*;
import android.media.*;
import android.os.*;
import android.view.*;
import android.view.inputmethod.*;
import android.text.*;
import android.app.*;
import java.nio.charset.StandardCharsets;
import java.io.*;

final class Board extends View implements Runnable {
    final Main host;
    final Hd hd;
    final int[] pixels=new int[140000];
    final short[] sound=new short[4800];
    final Bitmap bitmap=Bitmap.createBitmap(320,200,Bitmap.Config.ARGB_8888);
    final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    final RectF area=new RectF();
    final InputMethodManager keyboard;
    MediaPlayer player;
    AudioTrack effects;
    int state=0,track=0;
    boolean paused=true,typing,prompt;
    long last;
    Board(Main main){
        super(main);host=main;hd=new Hd(main.data);keyboard=main.getSystemService(InputMethodManager.class);
        setFocusable(true);setFocusableInTouchMode(true);setKeepScreenOn(true);
        paint.setTypeface(Typeface.createFromFile(new File(host.data.work,"HD/Fonts/NotoSans-Regular.ttf")));
    }
    void music(){
        int t=host.sound?(state>>18)&3:0;
        if(t==3||host.volume==0)t=0;
        if(track==t)return;
        if(player!=null){player.release();player=null;}
        track=t;if(track==0)return;
        try{
            player=new MediaPlayer();
            player.setDataSource(new File(host.data.work,"Music/Global "+(t==1?"Routes":"Horizons")+".m4a").getPath());
            player.setLooping(true);player.setVolume(host.volume*.01f,host.volume*.01f);
            player.setOnPreparedListener(p->{if(player==p&&!paused)p.start();});
            player.prepareAsync();
        }catch(Exception e){host.warn(e.getMessage());}
    }
    void resumePlay(){
        if(!paused||!host.active||prompt)return;
        paused=false;last=SystemClock.uptimeMillis();requestFocus();postOnAnimation(this);
        if(typing)keyboard.showSoftInput(this,0);
    }
    void pausePlay(){
        if(paused)return;
        paused=true;removeCallbacks(this);Main.send(0,0,0,0);
        keyboard.hideSoftInputFromWindow(getWindowToken(),0);
        if(player!=null){player.release();player=null;}track=0;
        if(effects!=null){effects.release();effects=null;}
        try{host.data.checkpoint();}catch(Exception e){host.warn(e.toString());}
    }
    void release(){pausePlay();Main.save(null);}
    public void run(){
        if(paused)return;
        long now=SystemClock.uptimeMillis();int n=(int)Math.min(5,(now-last)/20);
        if(n>0){
            last=now-last>100?now:last+n*20;
            if(host.hd)hd.register();
            state=Main.frame(n,pixels,sound,host.hd?2:host.data.lang>1?1:0);
            if(state<0){if(state==-2)host.warn(notice());host.end();return;}
            bitmap.setPixels(pixels,0,320,0,0,320,200);
            if((state&(1<<17))!=0){
                prompt=true;pausePlay();
                new AlertDialog.Builder(host).setMessage(notice()).setCancelable(false)
                    .setPositiveButton(android.R.string.ok,(d,i)->answer(1)).setNegativeButton(android.R.string.cancel,(d,i)->answer(0)).show();
                return;
            }
            boolean input=(state&(1<<16))!=0;
            if(typing!=input){
                typing=input;keyboard.restartInput(this);
                if(input)keyboard.showSoftInput(this,0);else keyboard.hideSoftInputFromWindow(getWindowToken(),0);
            }
            music();
            if(host.sound&&host.fx>0){
                if(effects==null){
                    effects=new AudioTrack(AudioManager.STREAM_MUSIC,48000,AudioFormat.CHANNEL_OUT_MONO,AudioFormat.ENCODING_PCM_16BIT,
                        Math.max(15360,AudioTrack.getMinBufferSize(48000,AudioFormat.CHANNEL_OUT_MONO,AudioFormat.ENCODING_PCM_16BIT)),AudioTrack.MODE_STREAM);
                    effects.setVolume(host.fx*.01f);effects.play();
                }
                effects.write(sound,0,n*960,AudioTrack.WRITE_NON_BLOCKING);
            }
            invalidate();
        }
        postOnAnimation(this);
    }
    String notice(){return host.data.translate(new String(Main.notice(),StandardCharsets.ISO_8859_1));}
    void answer(int value){Main.send(3,value,0,0);prompt=false;resumePlay();}
    @Override public boolean onCheckIsTextEditor(){return typing;}
    @Override public InputConnection onCreateInputConnection(EditorInfo info){
        info.inputType=InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS|InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD;
        info.imeOptions=EditorInfo.IME_ACTION_DONE|EditorInfo.IME_FLAG_NO_EXTRACT_UI;
        return new BaseInputConnection(this,false){
            public boolean commitText(CharSequence str,int cursor){for(int i=0;i<str.length();i++)if(str.charAt(i)<=255)Main.send(2,str.charAt(i),0,0);return true;}
            public boolean deleteSurroundingText(int left,int right){Main.send(2,8,0,0);return true;}
            public boolean performEditorAction(int action){Main.send(2,13,0,0);return true;}
        };
    }
    @Override public boolean onKeyDown(int code,KeyEvent e){
        int key=code==KeyEvent.KEYCODE_ENTER?13:code==KeyEvent.KEYCODE_DEL?8:code==KeyEvent.KEYCODE_ESCAPE?27:e.getUnicodeChar();
        if(key>0&&key<256){Main.send(2,key,0,0);return true;}return super.onKeyDown(code,e);
    }
    @Override public boolean onTouchEvent(MotionEvent e){
        if(paused||area.width()==0)return false;
        int a=e.getActionMasked();
        if(a==MotionEvent.ACTION_DOWN&&!area.contains(e.getX(),e.getY())){host.menu();return true;}
        int x=Math.max(0,Math.min(319,(int)((e.getX()-area.left)*320/area.width())));
        int y=Math.max(0,Math.min(199,(int)((e.getY()-area.top)*200/area.height())));
        Main.send(0,x,y,(a==MotionEvent.ACTION_CANCEL||a==MotionEvent.ACTION_UP)?0:1);return true;
    }
    @Override protected void onDraw(Canvas c){
        c.drawColor(0xff02080c);
        float k=Math.min(getWidth()/320f,getHeight()/200f);
        if(k<=0)return;
        float x=(getWidth()-320*k)/2,y=(getHeight()-200*k)/2;
        area.set(x,y,x+320*k,y+200*k);
        if(x>host.dp(25)){paint.setColor(Main.gold);paint.setTextSize(host.dp(20));c.drawText("☰",(x-paint.measureText("☰"))*.5f,getHeight()*.5f,paint);}
        c.save();c.translate(x,y);c.scale(k,k);c.clipRect(0,0,320,200);
        c.drawBitmap(bitmap,null,new RectF(0,0,320,200),null);
        hd.draw(c,pixels,k);
        for(int i=64001;i<pixels[64000];){
            int a=pixels[i++],b=pixels[i++],w=pixels[i++],h=pixels[i++];
            paint.setColor(pixels[i++]);int start=i;while(pixels[i]!=0)i++;
            String s=host.data.translate(new String(pixels,start,i-start));i++;
            paint.setTextScaleX(1);paint.setTextSize(h*.86f);
            paint.setTextScaleX(Math.min(1,w/Math.max(1,paint.measureText(s))));
            c.drawText(s,a,b+h*.5f-(paint.descent()+paint.ascent())*.5f,paint);
        }
        c.restore();
    }
}
