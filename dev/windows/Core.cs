using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Net;
using System.Diagnostics;
using System.Windows.Forms;
using System.Drawing;
using System.Reflection;
[assembly:AssemblyVersion("1.0.0.0")]
[assembly:AssemblyFileVersion("1.0.0.0")]
[assembly:AssemblyProduct("Ports of Call")]

static class Core {
    const string lib="PortsCore.dll";
    [DllImport(lib)] internal static extern int installed(string root);
    [DllImport(lib)] internal static extern int installDisk(string root,byte[] disk,int n,byte[] tables,int m);
    [DllImport(lib)] internal static extern int openGame(string root,int lang);
    [DllImport(lib)] internal static extern void closeGame();
    [DllImport(lib)] internal static extern int advanceGame(int n,[Out]int[] pixels,[Out]short[] pcm,int smooth);
    [DllImport(lib)] internal static extern int snapshot([Out]byte[] bytes);
    [DllImport(lib)] internal static extern void command(int kind,int a,int b=0,int c=0);
    [DllImport(lib)] internal static extern IntPtr messageText();
    internal static string Asset(string name){return Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"Resources",name);}
    internal static int lang=0;
    internal static string[] names,codes;
    static Dictionary<string,string[]> ui=new Dictionary<string,string[]>(),game=new Dictionary<string,string[]>();
    static Dictionary<Regex,string[]> patterns=new Dictionary<Regex,string[]>();
    public static void Catalog(){
        foreach(string row in File.ReadLines(Asset("labels.tsv"))){
            var v=row.Split('\t');
            if(v[0]=="names")names=v.Skip(1).ToArray();
            if(v[0]=="codes")codes=v.Skip(1).ToArray();
            if(v.Length>=11 && v[0]=="ui")ui[v[1]]=v.Skip(2).ToArray();
            if(v.Length>=9 && v[0]=="game"){
                game[v[1]]=v.Skip(2).ToArray();
                if(v[1].IndexOfAny(new[]{'#','~'})>=0)
                    patterns[new Regex("^"+Regex.Escape(v[1]).Replace(@"\#","([+-]?[0-9]+)").Replace("~","(.+?)")+"$",RegexOptions.IgnoreCase)]=game[v[1]];
            }
        }
    }
    public static string T(string k){return ui.ContainsKey(k)?ui[k][lang]:k;}
    static Dictionary<string,string> cache=new Dictionary<string,string>();
    public static string Translate(string s){
        if(lang<2)return s;
        string key=lang+s;
        if(cache.ContainsKey(key))return cache[key];
        string word=Regex.Replace(s.Trim(),@"\s+"," ").Replace(" :",":").Replace("$ ","$");
        string lower=word.ToLowerInvariant();
        if(game.ContainsKey(lower))return game[lower][lang-2];
        foreach(var pair in patterns)if(pair.Key.IsMatch(word))return cache[key]=pair.Key.Replace(word,pair.Value[lang-2]);
        return cache[key]=s;
    }
    public static void Manual(){
        string page=new Uri(Asset("index.html")).AbsoluteUri+"#app-"+codes[lang];
        Process.Start(new ProcessStartInfo(page){UseShellExecute=true});
    }
    static string Hash(string path){
        using(var input=File.OpenRead(path))using(var sha=SHA256.Create())
            return BitConverter.ToString(sha.ComputeHash(input)).Replace("-","").ToLowerInvariant();
    }
    static bool Complete(string root,string[] manifest){
        foreach(var row in manifest.Skip(2)){
            var parts=row.Split(new[]{' '},3);
            var file=Path.Combine(root,parts[2]);
            if(!File.Exists(file)||new FileInfo(file).Length!=long.Parse(parts[1])||Hash(file)!=parts[0])return false;
        }
        return true;
    }
    public static void Media(string local=null){
        var info=File.ReadAllLines(Asset("media.txt"));
        if(Complete("Work",info))return;
        var id=Guid.NewGuid().ToString("N");var zip=id+".zip";
        try{
            if(local!=null)File.Copy(local,zip);
            else{
                ServicePointManager.SecurityProtocol=SecurityProtocolType.Tls12;
                using(var web=new WebClient())web.DownloadFile(info[0],zip);
            }
            if(Hash(zip)!=info[1])throw new InvalidDataException("work.zip · SHA-256");
            ZipFile.ExtractToDirectory(zip,id);
            if(!Complete(id,info))throw new InvalidDataException("work.zip");
            var old=id+".old";
            if(Directory.Exists("Work"))Directory.Move("Work",old);
            try{Directory.Move(id,"Work");}
            catch{if(Directory.Exists(old))Directory.Move(old,"Work");throw;}
            if(Directory.Exists(old))Directory.Delete(old,true);
        }finally{
            File.Delete(zip);
            if(Directory.Exists(id))Directory.Delete(id,true);
        }
    }
    public static bool Import(string path){
        var size=new FileInfo(path).Length;
        if(size>64*1024*1024)return false;
        const int length=901120;
        var table=File.ReadAllBytes(Asset("disks.bin"));
        if(path.EndsWith(".adf",StringComparison.OrdinalIgnoreCase))
            return size==length && installDisk(".",File.ReadAllBytes(path),length,table,table.Length)!=0;
        using(var zip=ZipFile.OpenRead(path)){
            int count=0;
            foreach(var e in zip.Entries){
                if(!e.Name.EndsWith(".adf",StringComparison.OrdinalIgnoreCase)||e.Length!=length)continue;
                if(++count>64)break;
                using(var stream=e.Open())using(var reader=new BinaryReader(stream)){
                    byte[] data=reader.ReadBytes(length);
                    if(data.Length==length&&installDisk(".",data,data.Length,table,table.Length)!=0)return true;
                }
            }
        }
        return false;
    }
    public static void Save(){
        var data=new byte[130000];int n=snapshot(data);if(n==0)return;
        var file=@"Games\Autosave.trp";
        for(int i=2;File.Exists(file)&&!File.Exists(file+".auto");i++)file=@"Games\Autosave-"+i+".trp";
        using(var f=File.Create(file+".part"))f.Write(data,0,n);
        if(File.Exists(file))File.Replace(file+".part",file,null);else File.Move(file+".part",file);
        File.WriteAllText(file+".auto","1");
    }
    public static string Notice(){return Translate(Marshal.PtrToStringAnsi(messageText()));}
}
