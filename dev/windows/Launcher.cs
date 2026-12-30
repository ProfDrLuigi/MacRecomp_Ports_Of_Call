using System;
using System.IO;
using System.Drawing;
using System.Windows.Forms;
using System.Threading.Tasks;
using System.Linq;
using System.Runtime.InteropServices;
using System.Diagnostics;
using System.Text;
using System.Drawing.Imaging;

class Launcher: Form {
    static readonly Color gold=Color.FromArgb(245,193,111),panel=Color.FromArgb(18,47,68);
    PictureBox cover=new PictureBox();
    ComboBox language=new ComboBox();
    CheckBox audio=new CheckBox(),full=new CheckBox(),smooth=new CheckBox();
    Button play=new Button(),manual=new Button(),import=new Button();
    Label version=new Label(),status=new Label();
    bool ready;
    internal static int music=45,fx=100;
    [DllImport("user32.dll")]static extern bool SetProcessDPIAware();
    [STAThread] static int Main(string[] args){
        SetProcessDPIAware();
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        bool test=args.Length>=3&&args[0]=="--smoke";
        string path=test?Path.GetFullPath(args[1]):Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),"Ports of Call");
        Directory.CreateDirectory(Path.Combine(path,"Games"));
        Directory.SetCurrentDirectory(path);
        try{
            Core.Catalog();
            if(test){
                Core.Media(args[2]=="web"?null:args[2]);
                foreach(string file in args.Skip(3))if(!Core.Import(file))throw new Exception("Import "+file);
                if(Core.installed(".")==0)throw new Exception("No data");
                using(var l=new Launcher()){
                    l.LoadCover();
                    l.Show(); Application.DoEvents();
                    using(var b=new Bitmap(l.ClientSize.Width,l.ClientSize.Height)){
                        l.DrawToBitmap(b,l.ClientRectangle);b.Save("launcher.png",ImageFormat.Png);
                    }
                    l.Hide();
                }
                using(var g=new Play(false,true,false)){g.Test();}
                File.WriteAllText("passed.txt","Media + launcher + import + 610 frames");
                return 0;
            }
            Application.Run(new Launcher());return 0;
        }catch(Exception e){
            if(test)File.WriteAllText("error.txt",e.ToString());
            else MessageBox.Show(e.Message,"Ports of Call");
            return 1;
        }
    }
    void Add(Control c,int x,int y,int w,int h,string text){
        c.SetBounds(x,y,w,h);c.Text=text;
        if(c is Button){
            var b=(Button)c;b.FlatStyle=FlatStyle.Flat;b.FlatAppearance.BorderColor=gold;
            b.BackColor=b==play?Color.FromArgb(25,114,80):panel;
            b.Cursor=Cursors.Hand;
        }
        Controls.Add(c);
    }
    Launcher(){
        Text="Ports of Call";Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font=new Font("Segoe UI",10);ClientSize=new Size(810,425);
        FormBorderStyle=FormBorderStyle.FixedSingle;MaximizeBox=false;
        StartPosition=FormStartPosition.CenterScreen;
        BackColor=Color.FromArgb(9,28,44);ForeColor=Color.FromArgb(255,244,218);
        cover.SizeMode=PictureBoxSizeMode.Zoom;cover.BackColor=panel;Add(cover,22,22,510,319,"");
        var title=new Label{Font=new Font("Segoe UI",21,FontStyle.Bold),ForeColor=gold};
        Add(title,554,23,245,48,"Ports of Call");
        version.Font=new Font("Segoe UI",9);Add(version,558,77,238,53,"");
        language.DropDownStyle=ComboBoxStyle.DropDownList;language.Items.AddRange(Core.names);
        Add(language,558,141,228,31,"");Add(smooth,558,188,225,28,"HD");
        Add(audio,558,226,228,28,"");Add(full,558,264,228,28,"");
        status.ForeColor=gold;Add(status,556,309,235,34,"work.zip · 98.5 MiB …");
        Add(manual,22,362,193,42,"");Add(import,229,362,303,42,"");Add(play,558,362,228,42,"");
        int[] s={0,1,1,0,45,100};
        try{int[] input=File.ReadAllLines("settings.txt").Select(int.Parse).ToArray();
            if(input.Length==6&&input[0]>=0&&input[0]<Core.names.Length)s=input;}catch{}
        language.SelectedIndex=s[0];smooth.Checked=s[1]!=0;audio.Checked=s[2]!=0;full.Checked=s[3]!=0;
        music=Math.Max(0,Math.Min(100,s[4]));fx=Math.Max(0,Math.Min(100,s[5]));
        language.SelectedIndexChanged+=(a,b)=>Localize();Localize();
        play.Enabled=import.Enabled=false;
        play.Click+=(a,b)=>StartGame();
        manual.Click+=(a,b)=>Core.Manual();
        import.Click+=(a,b)=>Choose();
        AcceptButton=play;
        Shown+=async (sender,e)=>{if(!ready)await Prepare();};
        FormClosed+=(a,b)=>{if(cover.Image!=null)cover.Image.Dispose();SaveSettings();};
    }
    void Localize(){
        Core.lang=language.SelectedIndex;
        version.Text=Core.T("Spielversion")+" 1.1\r\n"+Core.T("App-Version")+" 1.0.0";
        audio.Text=Core.T("Ton");full.Text=Core.T("Vollbild");
        smooth.Text="HD";
        play.Text=Core.T("Spielen");manual.Text=Core.T("Handbuch");
        import.Text=Core.T("Importieren")+"  ·  ADF / ZIP";
    }
    void SaveSettings(){
        File.WriteAllLines("settings.txt",new[]{Core.lang,smooth.Checked?1:0,audio.Checked?1:0,full.Checked?1:0,music,fx}.Select(i=>i.ToString()).ToArray());
    }
    void LoadCover(){
        using(var image=Image.FromFile(@"Work\Launcher.png"))cover.Image=new Bitmap(image);
        status.Text=Core.installed(".")!=0?"✓  ADF":"ADF / ZIP";
        play.Enabled=import.Enabled=ready=true;
    }
    async Task Prepare(){
        while(!ready){
            try{await Task.Run(()=>Core.Media());if(IsDisposed)return;LoadCover();}
            catch(Exception e){
                if(MessageBox.Show(e.Message,"work.zip",MessageBoxButtons.RetryCancel)!=DialogResult.Retry){Close();return;}
            }
        }
    }
    bool Choose(){
        using(var dlg=new OpenFileDialog{Filter="Amiga (*.adf; *.zip)|*.adf;*.zip",Title=Core.T("Amiga-Diskette auswählen"),RestoreDirectory=true}){
            if(dlg.ShowDialog()!=DialogResult.OK)return false;
            try{if(Core.Import(dlg.FileName)){status.Text="✓  ADF";return true;}}
            catch(Exception e){MessageBox.Show(e.Message,Text);return false;}
            MessageBox.Show(Core.T("Keine passende Amiga-Diskette gefunden. Prüfe die Spielversion und ob alle Dateien vollständig sind."),Text);return false;
        }
    }
    void StartGame(){
        if(!ready||(Core.installed(".")==0&&!Choose()))return;
        SaveSettings();Hide();
        try{using(var game=new Play(full.Checked,smooth.Checked,audio.Checked))game.ShowDialog();}
        finally{Show();Activate();SaveSettings();}
    }
}
