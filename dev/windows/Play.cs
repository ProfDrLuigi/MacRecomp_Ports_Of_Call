using System;
using System.IO;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Drawing2D;
using System.Windows.Forms;
using System.Runtime.InteropServices;
using System.Diagnostics;
using System.Text;

class Play:Form{
    [DllImport("PortsCore.dll")]static extern void effects(short[] samples,int n,int level);
    [DllImport("winmm.dll",CharSet=CharSet.Unicode)]static extern int mciSendString(string command,StringBuilder result,int n,IntPtr window);
    readonly int[] pixels=new int[140000];
    readonly short[] samples=new short[4800];
    readonly Bitmap frame=new Bitmap(320,200,PixelFormat.Format32bppArgb);
    readonly Timer timer=new Timer{Interval=10};
    readonly Stopwatch clock=new Stopwatch();
    Hd hd;
    bool paused,smooth,audio,full,holding,closing;
    int state,track;
    long last;
    ContextMenuStrip menu=new ContextMenuStrip();
    Rectangle BoundsGame(){
        int w=Math.Min(ClientSize.Width,ClientSize.Height*8/5),h=w*5/8;
        return new Rectangle((ClientSize.Width-w)/2,(ClientSize.Height-h)/2,w,h);
    }
    internal Play(bool fullscreen,bool smoothText,bool sound){
        Text="Ports of Call";Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        this.audio=sound;smooth=smoothText;DoubleBuffered=true;KeyPreview=true;
        BackColor=Color.Black;ClientSize=new Size(960,600);MinimumSize=new Size(480,328);
        StartPosition=FormStartPosition.CenterScreen;
        if(Core.openGame(".",Core.lang)==0)throw new Exception("ADF");
        hd=new Hd();
        menu.Opening+=(s,e)=>{paused=true;StopTrack();MakeMenu();};
        menu.Closed+=(s,e)=>{paused=false;last=clock.ElapsedMilliseconds;};
        ContextMenuStrip=menu;
        Shown+=(s,e)=>{if(fullscreen)ToggleFull();clock.Start();timer.Start();};
        timer.Tick+=(s,e)=>Step();
        Deactivate+=(s,e)=>{holding=false;Core.command(0,0,0,0);StopTrack();};
        FormClosing+=(s,e)=>{
            closing=true;timer.Stop();StopTrack();
            try{Core.Save();}catch(Exception ex){MessageBox.Show(ex.Message,Text);}
        };
    }
    protected override void Dispose(bool disposing){
        if(disposing){timer.Dispose();effects(null,0,0);StopTrack();Core.closeGame();frame.Dispose();if(hd!=null)hd.Dispose();}
        base.Dispose(disposing);
    }
    void ToggleFull(){
        full=!full;WindowState=FormWindowState.Normal;
        FormBorderStyle=full?FormBorderStyle.None:FormBorderStyle.Sizable;
        if(full)WindowState=FormWindowState.Maximized;else{ClientSize=new Size(960,600);CenterToScreen();}
    }
    void MakeMenu(){
        menu.Items.Clear();
        foreach(int id in new[]{2,3,4,0}){
            int k=id;var item=menu.Items.Add(Core.T(new[]{"Spielinfo …","","Laden …","Speichern","Speichern unter …"}[k]),null,(s,e)=>Core.command(1,k));
            item.Enabled=(state&(1<<k))!=0;
        }
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(Core.T("Handbuch")+"  F1",null,(s,e)=>Core.Manual());
        menu.Items.Add(Core.T("Vollbild")+"  F11",null,(s,e)=>ToggleFull());
        menu.Items.Add((smooth?"✓ ":"")+"HD",null,(s,e)=>smooth=!smooth);
        menu.Items.Add((audio?"✓ ":"")+Core.T("Ton"),null,(s,e)=>audio=!audio);
        for(int i=0;i<2;i++){
            int idx=i;var levels=new ToolStripMenuItem(Core.T(i==0?"Musik":"Effekte"));
            for(int j=0;j<=100;j+=10){
                int v=j;levels.DropDownItems.Add(j+"%",null,(s,e)=>{audio=true;if(idx==0)Launcher.music=v;else Launcher.fx=v;});
            }
            menu.Items.Add(levels);
        }
        menu.Items.Add(Core.T("Spiel beenden …"),null,(s,e)=>Close());
    }
    static int Mci(string s){return mciSendString(s,null,0,IntPtr.Zero);}
    void StopTrack(){if(track!=0)Mci("close pocmusic");track=0;}
    void Sound(){
        int t=(state>>18)&3;if(t==3||!audio||Launcher.music==0)t=0;
        if(t==track)return;StopTrack();if(t==0)return;
        track=t;
        string file=Path.GetFullPath(@"Work\Music\Global "+(t==1?"Routes":"Horizons")+".m4a");
        if(Mci("open \""+file+"\" type mpegvideo alias pocmusic")==0){
            Mci("setaudio pocmusic volume to "+(Launcher.music*10));Mci("play pocmusic repeat");
        }
    }
    void Step(){
        long now=clock.ElapsedMilliseconds;
        if(paused||!ContainsFocus||closing){last=now;return;}
        int n=(int)Math.Min(5,(now-last)/20);if(n<1)return;
        last=now-last>100?now:last+n*20;
        state=Core.advanceGame(n,pixels,samples,smooth?2:Core.lang>1?1:0);
        if(state<0){timer.Stop();if(state==-2)MessageBox.Show(Core.Notice());Close();return;}
        if((state&(1<<17))!=0){
            paused=true;var a=MessageBox.Show(this,Core.Notice(),Text,MessageBoxButtons.YesNo);
            Core.command(3,a==DialogResult.Yes?1:0);paused=false;last=clock.ElapsedMilliseconds;
        }
        if(audio)effects(samples,n,Launcher.fx);
        Sound();Invalidate();
    }
    internal void Test(){
        for(int i=0;i<610;i+=5){state=Core.advanceGame(5,pixels,samples,2);if(state<0)throw new Exception(Core.Notice());}
        using(var b=new Bitmap(960,600)){
            DrawToBitmap(b,ClientRectangle);b.Save("first.png",ImageFormat.Png);
        }
    }
    protected override void OnPaint(PaintEventArgs ev){
        var r=BoundsGame();if(r.Width<=0)return;
        var g=ev.Graphics;
        var rows=frame.LockBits(new Rectangle(0,0,320,200),ImageLockMode.WriteOnly,PixelFormat.Format32bppArgb);
        Marshal.Copy(pixels,0,rows.Scan0,64000);frame.UnlockBits(rows);
        g.InterpolationMode=InterpolationMode.NearestNeighbor;g.PixelOffsetMode=PixelOffsetMode.Half;
        g.DrawImage(frame,r,0,0,320,200,GraphicsUnit.Pixel);
        float k=r.Width/320f;
        g.TextRenderingHint=System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        if(hd!=null)hd.Draw(g,pixels,r);
        for(int i=64001;i<pixels[64000];){
            float x=r.X+pixels[i++]*k,y=r.Y+pixels[i++]*k,w=pixels[i++]*k,h=pixels[i++]*k;
            var color=Color.FromArgb(pixels[i++]);var b=new StringBuilder();
            while(pixels[i]!=0)b.Append((char)pixels[i++]);i++;
            string s=Core.Translate(b.ToString());
            using(var font=new Font("Segoe UI",Math.Max(6,h*.88f),FontStyle.Regular,GraphicsUnit.Pixel))
            using(var brush=new SolidBrush(color)){
                var size=g.MeasureString(s,font,10000,StringFormat.GenericTypographic);
                var save=g.Save();g.TranslateTransform(x,y);g.ScaleTransform(Math.Min(1,w/Math.Max(1,size.Width)),Math.Min(1,h/Math.Max(1,size.Height)));
                g.DrawString(s,font,brush,0,0,StringFormat.GenericTypographic);g.Restore(save);
            }
        }
    }
    void Pointer(MouseEventArgs e){
        var r=BoundsGame();
        if(r.Width>0)Core.command(0,Math.Max(0,Math.Min(319,(e.X-r.X)*320/r.Width)),Math.Max(0,Math.Min(199,(e.Y-r.Y)*200/r.Height)),holding?1:0);
    }
    protected override void OnMouseDown(MouseEventArgs e){if(e.Button==MouseButtons.Left&&BoundsGame().Contains(e.Location)){Capture=holding=true;Pointer(e);}base.OnMouseDown(e);}
    protected override void OnMouseUp(MouseEventArgs e){if(holding){Capture=holding=false;Pointer(e);}base.OnMouseUp(e);}
    protected override void OnMouseMove(MouseEventArgs e){Pointer(e);base.OnMouseMove(e);}
    protected override bool ProcessCmdKey(ref Message m,Keys k){
        switch(k){
        case Keys.F1:Core.Manual();break;
        case Keys.F11:ToggleFull();break;
        case Keys.Control|Keys.O:Core.command(1,2);break;
        case Keys.Control|Keys.S:Core.command(1,3);break;
        case Keys.Control|Keys.Shift|Keys.S:Core.command(1,4);break;
        case Keys.Escape:Core.command(2,27);break;
        case Keys.Enter:Core.command(2,13);break;
        case Keys.Left:Core.command(2,256);break;
        case Keys.Right:Core.command(2,257);break;
        case Keys.Tab:Core.command(2,9);break;
        default:return base.ProcessCmdKey(ref m,k);}
        return true;
    }
    protected override void OnKeyPress(KeyPressEventArgs e){if(e.KeyChar<=255)Core.command(2,e.KeyChar);e.Handled=true;}
}
