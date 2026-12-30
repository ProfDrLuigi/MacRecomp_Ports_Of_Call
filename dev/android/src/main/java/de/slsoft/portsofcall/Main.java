package de.slsoft.portsofcall;
import android.app.*;
import android.content.*;
import android.content.res.Configuration;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.os.*;
import android.view.*;
import android.view.inputmethod.*;
import android.webkit.*;
import android.widget.*;
import java.util.*;
import java.io.*;
import java.util.concurrent.*;
import java.nio.charset.StandardCharsets;

public class Main extends Activity {
    static { System.loadLibrary("ports"); }
    static native int disk(String root,byte[] image,byte[] table);
    static native int startCore(String root,int language);
    static native int send(int kind,int a,int b,int c);
    static native int relief(int[] pixels);
    static native int globe(int[] pixels,int lon,int lat);
    static native int world(int[] pixels);
    static native int frame(int n,int[] pixels,short[] pcm,int smooth);
    static native int save(byte[] bytes);
    static native byte[] notice();
    static final ExecutorService worker=Executors.newSingleThreadExecutor();
    SharedPreferences prefs;
    Data data;
    Board board;
    FrameLayout view;
    WebView reader;
    boolean ready,loaded,active,sound,hd,autoPlay;
    String status="";
    int volume,fx;
    static final int gold=0xffffc471,cream=0xfffff1d6,navy=0xff071827;
    int dp(int n){return Math.round(n*getResources().getDisplayMetrics().density);}
    String t(String k){return data.t(k);}
    protected void onCreate(Bundle bundle){
        super.onCreate(bundle);
        if(android.os.Build.VERSION.SDK_INT>=33)
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(0,this::handleBack);
        view=new FrameLayout(this);view.setBackgroundColor(navy);
        view.setOnApplyWindowInsetsListener((v,i)->{
            Insets a=Build.VERSION.SDK_INT>=Build.VERSION_CODES.R
                ? i.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.displayCutout()|WindowInsets.Type.ime())
                : i.getSystemWindowInsets();
            v.setPadding(a.left,a.top,a.right,a.bottom);return i;
        });
        setContentView(view);
        prefs=getSharedPreferences("settings",0);
        try{data=new Data(this);}catch(Exception e){throw new RuntimeException(e);}
        data.lang=prefs.getInt("language",0);hd=prefs.getBoolean("hd",true);
        sound=prefs.getBoolean("sound",true);volume=prefs.getInt("volume",45);fx=prefs.getInt("fx",100);
        prepare();
    }
    void prepare(){
        status="work.zip  ·  98.5 MiB …";launcher();
        worker.execute(()->{
            try{
                data.media();boolean has=data.ready();
                runOnUiThread(()->{if(isDestroyed())return;loaded=has;ready=true;status="";launcher();});
            }catch(Exception e){
                runOnUiThread(()->{if(!isDestroyed())new AlertDialog.Builder(this).setTitle("work.zip").setMessage(e.toString()).setCancelable(false)
                    .setPositiveButton(t("Erneut versuchen"),(d,i)->prepare()).setNegativeButton(t("Ports of Call beenden"),(d,i)->finish()).show();});
            }
        });
    }
    void remember(){
        prefs.edit().putInt("language",data.lang).putBoolean("hd",hd).putBoolean("sound",sound).putInt("volume",volume).putInt("fx",fx).apply();
    }
    TextView text(String s,int size,int color){
        TextView v=new TextView(this);v.setText(s);v.setTextSize(size);v.setTextColor(color);v.setGravity(Gravity.CENTER_VERTICAL);return v;
    }
    Button button(String label,Runnable action,boolean primary){
        Button b=new Button(this);b.setText(label);b.setAllCaps(false);b.setTextColor(cream);b.setTextSize(15);
        GradientDrawable bg=new GradientDrawable();bg.setCornerRadius(dp(9));bg.setStroke(dp(1),gold);
        bg.setColor(primary?0xff127252:0xff143650);b.setBackground(bg);
        b.setOnClickListener(v->action.run());return b;
    }
    void add(LinearLayout l,View child,int height){
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,dp(height));lp.bottomMargin=dp(8);l.addView(child,lp);
    }
    LinearLayout column(){
        LinearLayout layout=new LinearLayout(this);layout.setOrientation(LinearLayout.VERTICAL);return layout;
    }
    void launcher(){
        if(board!=null||reader!=null)return;
        view.removeAllViews();
        ScrollView scroll=new ScrollView(this);scroll.setFillViewport(true);view.addView(scroll);
        LinearLayout box=column();box.setGravity(Gravity.CENTER_VERTICAL);
        boolean wide=getResources().getConfiguration().orientation==Configuration.ORIENTATION_LANDSCAPE;
        if(wide)box.setOrientation(LinearLayout.HORIZONTAL);
        int pad=dp(wide?10:16);
        box.setPadding(dp(18),pad,dp(18),pad);scroll.addView(box);
        ImageView art=new ImageView(this);
        if(ready)art.setImageBitmap(BitmapFactory.decodeFile(new File(data.work,"Launcher.png").getPath()));
        else art.setImageResource(getApplicationInfo().icon);
        art.setAdjustViewBounds(true);
        String version=t("Spielversion")+" 1.1",appVersion=t("App-Version")+" 1.0.0";
        if(wide){
            LinearLayout preview=column();
            box.addView(preview,new LinearLayout.LayoutParams(0,-2,1.3f));
            art.setMaxHeight(dp(Math.max(100,getResources().getConfiguration().screenHeightDp-86)));
            preview.addView(art,new LinearLayout.LayoutParams(-1,-2));
            TextView versions=text(version+"   ·   "+appVersion,14,cream);
            versions.setGravity(Gravity.CENTER);
            preview.addView(versions,new LinearLayout.LayoutParams(-1,dp(40)));
        }else add(box,art,194);
        LinearLayout c=column();
        if(wide){c.setPadding(dp(20),0,0,0);box.addView(c,new LinearLayout.LayoutParams(0,-2,1));}else box.addView(c);
        TextView title=text("Ports of Call",29,gold);title.setTypeface(Typeface.DEFAULT_BOLD);add(c,title,39);
        if(!wide)add(c,text(version+"\n"+appVersion,14,cream),44);
        if(!ready){add(c,text(status,16,gold),38);add(c,new ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal){{setIndeterminate(true);}},8);return;}
        Spinner lang=new Spinner(this);lang.setAdapter(new ArrayAdapter<String>(this,android.R.layout.simple_spinner_dropdown_item,Arrays.copyOfRange(data.names,1,data.names.length)));
        lang.setSelection(data.lang);lang.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener(){
            public void onNothingSelected(AdapterView<?> v){}
            public void onItemSelected(AdapterView<?> v,View child,int n,long id){if(n!=data.lang){data.lang=n;remember();launcher();}}
        });add(c,lang,44);
        LinearLayout opts=new LinearLayout(this);
        CheckBox high=new CheckBox(this);high.setText("HD");high.setChecked(hd);high.setOnCheckedChangeListener((v,b)->{hd=b;remember();});
        CheckBox audio=new CheckBox(this);audio.setText(t("Ton"));audio.setChecked(sound);audio.setOnCheckedChangeListener((v,b)->{sound=b;remember();});
        opts.addView(high,new LinearLayout.LayoutParams(0,-1,1));opts.addView(audio,new LinearLayout.LayoutParams(0,-1,1));add(c,opts,40);
        add(c,button(t("Spielen"),()->{if(loaded)play();else pick(true);},true),49);
        add(c,button((loaded?"✓  ":"")+t("Importieren")+"  ·  ADF / ZIP",()->pick(false),false),46);
        add(c,button(t("Handbuch"),this::manual,false),46);
    }
    void pick(boolean play){
        autoPlay=play;
        startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE),31);
    }
    protected void onActivityResult(int request,int result,Intent intent){
        super.onActivityResult(request,result,intent);
        if(request!=31||result!=RESULT_OK||intent==null||intent.getData()==null)return;
        ready=false;status=t("Importieren")+" …";launcher();
        worker.execute(()->{
            try{
                if(!data.importUri(intent.getData()))throw new IOException(t("Keine passende Amiga-Diskette gefunden. Prüfe die Spielversion und ob alle Dateien vollständig sind."));
                runOnUiThread(()->{if(isDestroyed())return;ready=loaded=true;if(autoPlay)play();else launcher();});
            }catch(Exception e){runOnUiThread(()->{ready=true;launcher();warn(e.getMessage());});}
        });
    }
    void warn(String s){if(!isDestroyed())Toast.makeText(this,s,Toast.LENGTH_LONG).show();}
    void manual(){
        if(board!=null)board.pausePlay();
        reader=new WebView(this);
        reader.getSettings().setJavaScriptEnabled(true);
        reader.getSettings().setAllowFileAccess(false);
        reader.getSettings().setBlockNetworkLoads(true);
        reader.setWebViewClient(new WebViewClient());
        view.removeAllViews();view.addView(reader);
        reader.loadUrl("file:///android_asset/index.html#app-"+data.codes[data.lang+1]);
    }
    void play(){
        if(startCore(data.root.getPath(),data.lang)==0){warn("ADF / ZIP");return;}
        board=new Board(this);view.removeAllViews();view.addView(board);
        board.resumePlay();
    }
    void menu(){
        if(board==null||reader!=null)return;
        board.pausePlay();
        LinearLayout l=column();l.setPadding(dp(20),dp(6),dp(20),dp(6));
        ScrollView scroll=new ScrollView(this);scroll.addView(l);
        AlertDialog dlg=new AlertDialog.Builder(this).setView(scroll).create();
        int[] ids={2,3,4,0};String[] names={"Laden …","Speichern","Speichern unter …","Spielinfo …"};
        for(int i=0;i<ids.length;i++){
            int cmd=ids[i];if((board.state&(1<<cmd))==0)continue;
            add(l,button(t(names[i]),()->{send(1,cmd,0,0);dlg.dismiss();},false),46);
        }
        CheckBox high=new CheckBox(this);high.setText("HD");high.setChecked(hd);high.setOnCheckedChangeListener((v,b)->hd=b);add(l,high,40);
        CheckBox audio=new CheckBox(this);audio.setText(t("Ton"));audio.setChecked(sound);audio.setOnCheckedChangeListener((v,b)->sound=b);add(l,audio,40);
        for(int i=0;i<2;i++){
            int k=i;add(l,text(t(k==0?"Musik":"Effekte"),14,gold),23);
            SeekBar slider=new SeekBar(this);slider.setProgress(k==0?volume:fx);
            slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
                public void onStartTrackingTouch(SeekBar s){}
                public void onStopTrackingTouch(SeekBar s){}
                public void onProgressChanged(SeekBar s,int v,boolean user){if(k==0)volume=v;else fx=v;}
            });add(l,slider,36);
        }
        add(l,button(t("Handbuch"),()->{manual();dlg.dismiss();},false),44);
        add(l,button(t("Zurück zum Spiel"),dlg::dismiss,true),46);
        add(l,button(t("Spiel beenden …"),()->{end();dlg.dismiss();},false),46);
        dlg.setOnDismissListener(d->{remember();if(board!=null&&reader==null)board.resumePlay();});dlg.show();
    }
    void end(){
        if(board==null)return;
        board.release();board=null;launcher();
    }
    // Android 10–12 dispatch Back here. Android 13+ uses the callback registered in onCreate.
    @android.annotation.SuppressLint("GestureBackNavigation")
    @Override public void onBackPressed(){handleBack();}
    private void handleBack(){
        if(reader!=null){view.removeAllViews();reader.destroy();reader=null;if(board!=null){view.addView(board);board.resumePlay();}else launcher();}
        else if(board!=null)menu();else finish();
    }
    public void onConfigurationChanged(Configuration c){super.onConfigurationChanged(c);launcher();}
    protected void onPause(){active=false;if(board!=null)board.pausePlay();super.onPause();}
    protected void onResume(){super.onResume();active=true;if(board!=null&&reader==null)board.resumePlay();}
    protected void onDestroy(){if(board!=null)board.release();if(reader!=null)reader.destroy();super.onDestroy();}
}
