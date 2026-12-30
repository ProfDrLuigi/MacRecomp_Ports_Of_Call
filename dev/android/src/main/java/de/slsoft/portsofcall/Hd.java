package de.slsoft.portsofcall;
import android.graphics.*;
import android.util.LruCache;
import java.io.File;

// Coordinates are in hundredths of an original game pixel. All image and
// glyph rasterization is deferred until the final Canvas transform is known.
final class Hd {
    private final Data data;
    private final Paint brush=new Paint(Paint.ANTI_ALIAS_FLAG|Paint.FILTER_BITMAP_FLAG|Paint.SUBPIXEL_TEXT_FLAG);
    private final Typeface normal,bold;
    private final RectF rect=new RectF();
    private final Rect crop=new Rect();
    private Bitmap reef;
    private int reefId;
    private Bitmap relief(int id,String name){
        if(reef!=null&&reefId==id)return reef;
        if(reef==null)reef=Bitmap.createBitmap(1280,800,Bitmap.Config.ARGB_8888);
        Bitmap water=image(name);
        Canvas texture=new Canvas(reef);
        Rect target=new Rect(0,0,256,128);
        for(int y=0;y<800;y+=128)for(int x=0;x<1280;x+=256){
            target.offsetTo(x,y);texture.drawBitmap(water,null,target,brush);
        }
        int[] grid=new int[1280*800];
        reef.getPixels(grid,0,1280,0,0,1280,800);
        if(Main.relief(grid)!=0){reef.setPixels(grid,0,1280,0,0,1280,800);reefId=id;}
        return reef;
    }
    private Bitmap sphere;
    private int[] projection;
    private int longitude,latitude;
    private boolean registered;
    private final LruCache<String,Bitmap> images=new LruCache<String,Bitmap>(64*1024*1024){
        protected int sizeOf(String key,Bitmap map){return map.getAllocationByteCount();}
    };
    Hd(Data data){
        this.data=data;
        normal=Typeface.createFromFile(file("Fonts/NotoSans-Regular.ttf"));
        bold=Typeface.createFromFile(file("Fonts/NotoSans-SemiBold.ttf"));
    }
    private File file(String name){return new File(data.work,"HD/"+name);}
    private Bitmap image(String name){
        Bitmap map=images.get(name);
        if(map==null){
            map=BitmapFactory.decodeFile(file(name).getPath());
            if(map!=null)images.put(name,map);
        }
        return map;
    }
    void register(){
        if(registered)return;
        Bitmap raw=image("world.png");
        if(raw==null)return;
        Bitmap b=Bitmap.createScaledBitmap(raw,1729,910,true);
        int[] atlas=new int[1729*910];
        b.getPixels(atlas,0,1729,0,0,1729,910);
        registered=Main.world(atlas)==0;
    }
    private Bitmap globe(int lon,int lat){
        if(sphere==null||longitude!=lon||latitude!=lat){
            if(sphere==null){
                sphere=Bitmap.createBitmap(576,576,Bitmap.Config.ARGB_8888);
                projection=new int[576*576];
            }
            Main.globe(projection,lon,lat);
            sphere.setPixels(projection,0,576,0,0,576,576);longitude=lon;latitude=lat;
        }
        return sphere;
    }
    void draw(Canvas c,int[] p,float scale){
        if(p[139999]<=64001)return;
        int saved=c.save();
        for(int i=64001;i<p[139999];){
            int op=p[i++];
            float x=p[i++]*.01f,y=p[i++]*.01f,w=p[i++]*.01f,h=p[i++]*.01f;
            int a=p[i++],b=p[i++],n=p[i++];
            String s=n==0?"":new String(p,i,n);i+=n;
            rect.set(x,y,x+w,y+h);
            brush.setColor(0xff000000|a);
            brush.setStyle(Paint.Style.FILL);
            switch(op){
            case 1:c.drawRect(rect,brush);break;
            case 2:c.drawOval(rect,brush);break;
            case 3:brush.setStrokeWidth(b*.01f);c.drawLine(x,y,w,h,brush);break;
            case 4:case 6:case 9:case 11:{
                Bitmap map=op==11?relief(a,s):op==6?globe(a,b):image(s);
                if(map==null)break;
                if(op==4&&b!=0){
                    c.save();c.translate(x,y);c.rotate(b==2?a*.01f:a);
                    rect.offsetTo(-w*.5f,-h*.5f);c.drawBitmap(map,null,rect,brush);c.restore();
                }else if(op==9){
                    float u=map.getWidth()/320f,v=map.getHeight()/200f;
                    crop.set(Math.round(x*u),Math.round(y*v),Math.round((x+w)*u),Math.round((y+h)*v));
                    rect.inset(0,-.08f);c.drawBitmap(map,crop,rect,brush);
                }else c.drawBitmap(map,null,rect,brush);
                break;
            }
            case 5:{
                if(n==0||w<=0||h<=0)break;
                s=data.translate(s);
                brush.setTypeface(b==1?bold:normal);brush.setTextScaleX(1);
                brush.setTextSize(h*.83f*scale);
                float width=brush.measureText(s);
                brush.setTextScaleX(Math.min(1,w*scale/Math.max(1,width)));
                float left=x*scale+(b==1?Math.max(0,w*scale-width)*.5f:0);
                float base=(y+.5f*h)*scale-(brush.descent()+brush.ascent())*.5f;
                c.save();c.scale(1/scale,1/scale);c.drawText(s,left,base,brush);c.restore();break;
            }
            case 7:c.save();c.clipRect(rect);break;
            case 8:c.restore();break;
            case 10:brush.setStyle(Paint.Style.STROKE);brush.setStrokeWidth(.48f);
                c.drawRoundRect(rect,1.3f,1.3f,brush);break;
            }
        }
        c.restoreToCount(saved);
    }
}
