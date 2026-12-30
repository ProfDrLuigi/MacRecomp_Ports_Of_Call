using System;
using System.IO;
using System.Text;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Collections.Generic;

sealed class Hd:IDisposable {
    [DllImport("PortsCore.dll")]static extern void setWorld(int[] pixels);
    [DllImport("PortsCore.dll")]static extern void globeMap([Out]int[] pixels,int lon,int lat);
    readonly Dictionary<string,Bitmap> images=new Dictionary<string,Bitmap>();
    readonly Dictionary<int,Font> fonts=new Dictionary<int,Font>();
    readonly StringFormat format=new StringFormat(StringFormat.GenericTypographic);
    [DllImport("PortsCore.dll")]static extern int reliefMap([In,Out]int[] pixels);
    Bitmap reef;
    int reefId;
    Bitmap Relief(int id,string key){
        if(reef!=null&&reefId==id)return reef;
        if(reef==null)reef=new Bitmap(1280,800,PixelFormat.Format32bppArgb);
        using(var surface=Graphics.FromImage(reef))
        using(var tex=new TextureBrush(Image(key))){
            tex.ScaleTransform(256f/tex.Image.Width,128f/tex.Image.Height);
            surface.FillRectangle(tex,0,0,1280,800);
        }
        var rows=reef.LockBits(new Rectangle(0,0,1280,800),ImageLockMode.ReadWrite,PixelFormat.Format32bppArgb);
        int[] pixels=new int[1280*800];
        try{
            Marshal.Copy(rows.Scan0,pixels,0,pixels.Length);
            if(reliefMap(pixels)==0)throw new OutOfMemoryException();
            Marshal.Copy(pixels,0,rows.Scan0,pixels.Length);
        }finally{reef.UnlockBits(rows);}
        reefId=id;return reef;
    }
    Bitmap sphere;
    int[] projection;
    int longitude,latitude;
    long bytes;
    Bitmap Image(string key){
        Bitmap b;
        if(!images.TryGetValue(key,out b)){
            if(bytes>192*1024*1024){foreach(var image in images.Values)image.Dispose();images.Clear();bytes=0;}
            var path=Path.Combine(@"Work\HD",key);
            if(!File.Exists(path))return null;
            b=new Bitmap(path);images.Add(key,b);bytes+=4L*b.Width*b.Height;
        }
        return b;
    }
    public Hd(){
        format.FormatFlags|=StringFormatFlags.NoWrap;
        using(var world=new Bitmap(Image("world.png"),1729,910)){
            var lockData=world.LockBits(new Rectangle(0,0,1729,910),ImageLockMode.ReadOnly,PixelFormat.Format32bppArgb);
            var pixels=new int[1729*910];
            Marshal.Copy(lockData.Scan0,pixels,0,pixels.Length);world.UnlockBits(lockData);
            setWorld(pixels);
        }
    }
    Bitmap Globe(int lon,int lat){
        if(sphere==null||longitude!=lon||latitude!=lat){
            if(sphere==null){
                sphere=new Bitmap(576,576,PixelFormat.Format32bppArgb);projection=new int[576*576];
            }
            globeMap(projection,lon,lat);
            var row=sphere.LockBits(new Rectangle(0,0,576,576),ImageLockMode.WriteOnly,PixelFormat.Format32bppArgb);
            Marshal.Copy(projection,0,row.Scan0,projection.Length);sphere.UnlockBits(row);longitude=lon;latitude=lat;
        }
        return sphere;
    }
    Font Face(float height,bool bold){
        int size=Math.Max(4,(int)Math.Round(height*.83f)),key=bold?-size:size;
        Font font;
        if(!fonts.TryGetValue(key,out font)){
            if(fonts.Count>120){foreach(Font f in fonts.Values)f.Dispose();fonts.Clear();}
            font=new Font("Segoe UI",size,bold?FontStyle.Bold:FontStyle.Regular,GraphicsUnit.Pixel);
            fonts.Add(key,font);
        }
        return font;
    }
    public void Draw(Graphics g,int[] p,Rectangle view){
        if(p[139999]<=64001)return;
        var state=g.Save();GraphicsState clip=null;
        g.SetClip(view);g.TranslateTransform(view.X,view.Y);
        g.SmoothingMode=SmoothingMode.AntiAlias;g.InterpolationMode=InterpolationMode.Bilinear;
        float k=view.Width/320f,unit=k*.01f;
        using(var brush=new SolidBrush(Color.Black))
        using(var pen=new Pen(Color.Black)){
            for(int i=64001;i<p[139999];){
                int op=p[i++];
                float x=p[i++]*unit,y=p[i++]*unit,w=p[i++]*unit,h=p[i++]*unit;
                int a=p[i++],b=p[i++],n=p[i++];
                string s="";
                if(n!=0){
                    var str=new StringBuilder(n);for(int j=0;j<n;j++)str.Append((char)p[i++]);
                    s=str.ToString();
                }
                var color=Color.FromArgb(a|unchecked((int)0xff000000));
                brush.Color=color;
                switch(op){
                case 1:g.FillRectangle(brush,x,y,w,h);break;
                case 2:g.FillEllipse(brush,x,y,w,h);break;
                case 3:pen.Color=color;pen.Width=Math.Max(.6f,b*unit);g.DrawLine(pen,x,y,w,h);break;
                case 4:case 6:case 9:case 11:{
                    var map=op==11?Relief(a,s):op==6?Globe(a,b):Image(s);if(map==null)break;
                    if(op==4&&b!=0){
                        var t=g.Save();g.TranslateTransform(x,y);g.RotateTransform(b==2?a*.01f:a);
                        g.DrawImage(map,-w*.5f,-h*.5f,w,h);g.Restore(t);
                    }else if(op==9){
                        float u=map.Width/(320*k),v=map.Height/(200*k);
                        g.DrawImage(map,new RectangleF(x,y-.25f,w,h+.5f),new RectangleF(x*u,y*v,w*u,h*v),GraphicsUnit.Pixel);
                    }else g.DrawImage(map,x,y,w,h);
                    break;
                }
                case 5:{
                    if(n==0||w<=0||h<=0)break;
                    s=Core.Translate(s);
                    var f=Face(h,b==1);
                    var size=g.MeasureString(s,f,10000,format);
                    var t=g.Save();
                    g.TranslateTransform(x+(b==1?Math.Max(0,w-size.Width)*.5f:0),y+(h-size.Height)*.5f);
                    g.ScaleTransform(Math.Min(1,w/Math.Max(1,size.Width)),1);
                    g.DrawString(s,f,brush,0,0,format);g.Restore(t);break;
                }
                case 7:clip=g.Save();g.SetClip(new RectangleF(x,y,w,h),CombineMode.Intersect);break;
                case 8:if(clip!=null)g.Restore(clip);clip=null;break;
                case 10:pen.Color=color;pen.Width=Math.Max(1,k*.48f);g.DrawRectangle(pen,x,y,w,h);break;
                }
            }
        }
        g.Restore(state);
    }
    public void Dispose(){
        foreach(var map in images.Values)map.Dispose();
        foreach(var f in fonts.Values)f.Dispose();
        if(sphere!=null)sphere.Dispose();
        if(reef!=null)reef.Dispose();
        format.Dispose();
    }
}
