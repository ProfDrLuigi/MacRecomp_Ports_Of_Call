package de.slsoft.portsofcall;
import android.content.Context;
import android.net.Uri;
import java.io.*;
import java.util.*;
import java.util.regex.*;
import java.util.zip.*;
import java.net.*;
import java.security.*;
import java.nio.file.*;
import java.nio.charset.StandardCharsets;

final class Data {
    final Context ctx;
    final File root,work,games;
    final Map<String,String[]> ui=new HashMap<>(),game=new HashMap<>();
    final Map<Pattern,String[]> patterns=new LinkedHashMap<>();
    final Map<String,String> cache=new HashMap<>();
    int lang;
    String[] codes,names;
    Data(Context context) throws Exception {
        ctx=context;root=ctx.getFilesDir();work=new File(root,"Work");
        games=new File(root,"Games");games.mkdirs();
        for(String row:lines("labels.tsv")){
            String[] v=row.split("\t",-1);
            if(v[0].equals("codes"))codes=v;
            if(v[0].equals("names"))names=v;
            if(v[0].equals("ui")&&v.length>=11)ui.put(v[1],v);
            if(v[0].equals("game")&&v.length>=9){
                game.put(v[1],v);
                if(v[1].contains("#")||v[1].contains("~")){
                    String p=Pattern.quote(v[1]).replace("#","\\E([+-]?[0-9]+)\\Q").replace("~","\\E(.+?)\\Q");
                    patterns.put(Pattern.compile(p,Pattern.CASE_INSENSITIVE),v);
                }
            }
        }
    }
    String t(String key){return ui.containsKey(key)?ui.get(key)[lang+2]:key;}
    String translate(String s){
        if(lang<2)return s;
        String id=lang+s;
        if(cache.containsKey(id))return cache.get(id);
        String clean=s.trim().replaceAll("\\s+"," ").replace(" :",":").replace("$ ","$");
        String[] literals=game.get(clean.toLowerCase(Locale.ROOT));
        if(literals!=null)return literals[lang];
        for(Map.Entry<Pattern,String[]> pair:patterns.entrySet()){
            Matcher m=pair.getKey().matcher(clean);
            if(!m.matches())continue;
            String value=pair.getValue()[lang];
            for(int j=1;j<=m.groupCount();j++)value=value.replace("$"+j,m.group(j));
            s=value;break;
        }
        if(cache.size()>3000)cache.clear();
        cache.put(id,s);return s;
    }
    private List<String> lines(String name)throws IOException{
        ArrayList<String> list=new ArrayList<>();
        try(BufferedReader r=new BufferedReader(new InputStreamReader(ctx.getAssets().open(name),StandardCharsets.UTF_8))){
            for(String s;(s=r.readLine())!=null;)list.add(s);
        }
        return list;
    }
    static void copy(InputStream in,OutputStream out,long max)throws IOException{
        byte[] b=new byte[65536];
        for(int n;(n=in.read(b))!=-1;){
            if((max-=n)<0)throw new IOException("File too large");
            out.write(b,0,n);
        }
    }
    static String hash(File path)throws Exception{
        MessageDigest sha=MessageDigest.getInstance("SHA-256");
        try(InputStream f=new FileInputStream(path)){
            byte[] buf=new byte[65536];
            for(int n;(n=f.read(buf))!=-1;)sha.update(buf,0,n);
        }
        StringBuilder b=new StringBuilder();
        for(byte v:sha.digest())b.append(Integer.toHexString((v&255)+256).substring(1));
        return b.toString();
    }
    private boolean complete(File dir,List<String> manifest)throws Exception{
        for(int i=2;i<manifest.size();i++){
            String[] v=manifest.get(i).split(" ",3);
            File f=new File(dir,v[2]);
            if(!f.isFile()||f.length()!=Long.parseLong(v[1])||!hash(f).equals(v[0]))return false;
        }
        return true;
    }
    static void clear(File f){
        File[] children=f.listFiles();if(children!=null)for(File c:children)clear(c);
        f.delete();
    }
    void media()throws Exception{
        List<String> info=lines("media.txt");
        if(complete(work,info))return;
        File zip=new File(ctx.getCacheDir(),"work.zip"),stage=new File(root,"staging");
        clear(stage);stage.mkdirs();
        try{
            URLConnection con=new URL(info.get(0)).openConnection();
            con.setConnectTimeout(20000);con.setReadTimeout(60000);
            try(InputStream in=con.getInputStream();FileOutputStream o=new FileOutputStream(zip)){copy(in,o,120L<<20);}
            if(!hash(zip).equals(info.get(1)))throw new IOException("work.zip · SHA-256");
            try(ZipFile archive=new ZipFile(zip)){
                for(int i=2;i<info.size();i++){
                    String[] v=info.get(i).split(" ",3);
                    File dst=new File(stage,v[2]);dst.getParentFile().mkdirs();
                    try(InputStream in=archive.getInputStream(archive.getEntry(v[2]));FileOutputStream out=new FileOutputStream(dst)){
                        copy(in,out,Long.parseLong(v[1]));
                    }
                }
            }
            if(!complete(stage,info))throw new IOException("work.zip");
            File old=new File(root,"previous");clear(old);
            if(work.exists())Files.move(work.toPath(),old.toPath());
            try{Files.move(stage.toPath(),work.toPath());}catch(Exception e){if(old.exists())old.renameTo(work);throw e;}
            clear(old);
        }finally{zip.delete();clear(stage);}
    }
    boolean ready(){return Main.disk(root.getPath(),null,null)!=0;}
    boolean importUri(Uri uri)throws Exception{
        File file=File.createTempFile("amiga",".tmp",ctx.getCacheDir());
        try{
            try(InputStream in=ctx.getContentResolver().openInputStream(uri);FileOutputStream out=new FileOutputStream(file)){copy(in,out,64L<<20);}
            ByteArrayOutputStream block=new ByteArrayOutputStream();
            try(InputStream in=ctx.getAssets().open("disks.bin")){copy(in,block,16L<<20);}
            byte[] table=block.toByteArray();
            if(file.length()==901120&&Main.disk(root.getPath(),Files.readAllBytes(file.toPath()),table)==1)return true;
            try(ZipFile zip=new ZipFile(file)){
                int checked=0;
                for(Enumeration<? extends ZipEntry> it=zip.entries();it.hasMoreElements();){
                    ZipEntry e=it.nextElement();
                    if(e.getSize()!=901120||!e.getName().toLowerCase(Locale.ROOT).endsWith(".adf"))continue;
                    if(++checked>64)break;
                    block.reset();
                    try(InputStream in=zip.getInputStream(e)){copy(in,block,901120);}
                    if(Main.disk(root.getPath(),block.toByteArray(),table)==1)return true;
                }
            }catch(ZipException e){return false;}
            return false;
        }finally{file.delete();}
    }
    void checkpoint()throws IOException{
        byte[] bytes=new byte[130000];int n=Main.save(bytes);
        if(n==0)return;
        File target=new File(games,"Autosave.trp");
        for(int i=2;target.exists()&&!new File(target+".auto").exists();i++)target=new File(games,"Autosave-"+i+".trp");
        File tmp=new File(games,"autosave.part");
        try(FileOutputStream out=new FileOutputStream(tmp)){out.write(bytes,0,n);out.getFD().sync();}
        Files.move(tmp.toPath(),target.toPath(),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING);
        new File(target+".auto").createNewFile();
    }
}
