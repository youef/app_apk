package sa.youef.huidi.launcher;

import android.app.Activity;
import android.graphics.Bitmap;
import com.google.zxing.BarcodeFormat;
import com.google.zxing.EncodeHintType;
import com.google.zxing.MultiFormatWriter;
import com.google.zxing.common.BitMatrix;
import java.util.HashMap;
import java.util.Map;
import android.content.Context;
import android.content.Intent;
import android.net.wifi.WifiManager;
import android.os.Handler;
import android.os.Looper;
import android.view.KeyEvent;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.Inet4Address;
import java.net.NetworkInterface;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.net.URLDecoder;
import java.security.SecureRandom;
import java.util.Collections;
import java.util.Enumeration;

/** Opt-in, temporary LAN remote. Only allow-listed commands and a 192-bit pairing token. */
public final class HuidiRemote {
    private static final int PORT=18377;
    private static final long SESSION_MS=20L*60L*1000L;
    private static final SecureRandom RANDOM=new SecureRandom();
    private static final Handler MAIN=new Handler(Looper.getMainLooper());
    private static volatile ServerSocket server;
    private static volatile String token="",url="";
    private static volatile long expires=0,generation=0;
    private static volatile Activity foreground;
    private HuidiRemote(){}
    public static void setForeground(Activity a){foreground=a;}
    public static void clearForeground(Activity a){if(foreground==a)foreground=null;}
    public static synchronized String start(Context context)throws Exception{
        stop();
        String host=localIp();
        if(host.length()==0)throw new IllegalStateException("تأكد من اتصال التلفزيون بشبكة Wi-Fi");
        byte[] bytes=new byte[24];RANDOM.nextBytes(bytes);StringBuilder b=new StringBuilder();
        for(byte x:bytes)b.append(String.format(java.util.Locale.US,"%02x",x&255));
        token=b.toString();expires=System.currentTimeMillis()+SESSION_MS;
        url="http://"+host+":"+PORT+"/#pair="+token;
        final ServerSocket socket=new ServerSocket(PORT,8);socket.setSoTimeout(1200);server=socket;
        final long id=++generation;
        Thread worker=new Thread(new Runnable(){public void run(){serve(socket,id);}},"huidi-lan-remote");
        worker.setDaemon(true);worker.start();return url;
    }
    public static synchronized void stop(){
        generation++;token="";url="";expires=0;
        try{if(server!=null)server.close();}catch(Exception ignored){}server=null;
    }
    public static Bitmap qr(String value)throws Exception{
        Map<EncodeHintType,Object> hints=new HashMap<EncodeHintType,Object>();hints.put(EncodeHintType.MARGIN,1);
        BitMatrix bits=new MultiFormatWriter().encode(value,BarcodeFormat.QR_CODE,340,340,hints);
        Bitmap image=Bitmap.createBitmap(bits.getWidth(),bits.getHeight(),Bitmap.Config.RGB_565);
        for(int y=0;y<bits.getHeight();y++)for(int x=0;x<bits.getWidth();x++)image.setPixel(x,y,bits.get(x,y)?0xFF101722:0xFFFFFFFF);
        return image;
    }
    private static String localIp()throws Exception{
        Enumeration<NetworkInterface> all=NetworkInterface.getNetworkInterfaces();
        if(all==null)return "";
        for(NetworkInterface n:Collections.list(all)){
            if(!n.isUp()||n.isLoopback())continue;
            for(java.net.InetAddress a:Collections.list(n.getInetAddresses()))
                if(a instanceof Inet4Address&&a.isSiteLocalAddress())return a.getHostAddress();
        }return "";
    }
    private static boolean active(){return server!=null&&System.currentTimeMillis()<expires;}
    private static void serve(ServerSocket socket,long id){
        while(active()&&server==socket&&generation==id){
            Socket client=null;
            try{
                client=socket.accept();client.setSoTimeout(2200);
                java.net.InetAddress peer=client.getInetAddress();
                if(!peer.isSiteLocalAddress()&&!peer.isLoopbackAddress())continue;
                handle(client);
            }catch(SocketTimeoutException ignored){}catch(Exception ignored){}
            finally{if(client!=null)try{client.close();}catch(Exception ignored){}}
        }
        synchronized(HuidiRemote.class){if(server==socket&&generation==id)stop();}
    }
    private static void handle(Socket s)throws Exception{
        BufferedReader in=new BufferedReader(new InputStreamReader(s.getInputStream(),"ISO-8859-1"));
        String req=in.readLine();if(req==null||req.length()>180)return;
        int length=0;String line;
        while((line=in.readLine())!=null&&!line.isEmpty()){
            if(line.length()>512)return;
            int p=line.indexOf(':');if(p>0&&"content-length".equalsIgnoreCase(line.substring(0,p).trim()))
                length=Integer.parseInt(line.substring(p+1).trim());
        }
        int status=404;String body="Not found",type="text/plain; charset=utf-8";
        if(req.startsWith("GET / ")){status=200;type="text/html; charset=utf-8";body=page();}
        else if(req.startsWith("GET /health ")){status=active()?200:403;body=active()?"OK":"Expired";}
        else if(req.startsWith("POST /command ")&&length>0&&length<=256){
            char[] data=new char[length];int n=0;while(n<length){int x=in.read(data,n,length-n);if(x<0)break;n+=x;}
            String payload=new String(data,0,n),pair=value(payload,"pair"),cmd=value(payload,"cmd");
            if(active()&&token.equals(pair)&&pair.length()==48&&dispatch(cmd)){status=200;body="OK";}
            else{status=403;body="Forbidden";}
        }
        byte[] bytes=body.getBytes("UTF-8");
        String head="HTTP/1.1 "+status+" "+(status==200?"OK":status==403?"Forbidden":"Not Found")+
            "\r\nContent-Type: "+type+"\r\nContent-Length: "+bytes.length+
            "\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff"+
            "\r\nContent-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'"+
            "\r\nConnection: close\r\n\r\n";
        OutputStream out=s.getOutputStream();out.write(head.getBytes("UTF-8"));out.write(bytes);out.flush();
    }
    private static String value(String body,String key)throws Exception{
        for(String part:body.split("&")){int i=part.indexOf('=');if(i>0&&key.equals(part.substring(0,i)))return URLDecoder.decode(part.substring(i+1),"UTF-8");}
        return "";
    }
    private static String page(){
        return "<!doctype html><html lang='ar' dir='rtl'><meta name='viewport' content='width=device-width,initial-scale=1'><title>HUIDI Remote</title>"+
        "<style>body{font:18px system-ui;background:#101722;color:#fff;text-align:center;max-width:430px;margin:auto;padding:18px}h2{color:#ffc76d}.pad{display:grid;grid-template-columns:repeat(3,1fr);gap:9px}button{min-height:62px;border:1px solid #60738b;border-radius:15px;background:#243449;color:white;font-size:22px}.wide{width:100%;margin-top:10px}</style>"+
        "<h2>HUIDI • ريموت بيتي</h2><p>الهاتف والتلفزيون على شبكة Wi-Fi نفسها</p><div class='pad'><i></i><button onclick=\"send('up')\">▲</button><i></i>"+
        "<button onclick=\"send('left')\">◀</button><button onclick=\"send('ok')\">OK</button><button onclick=\"send('right')\">▶</button><i></i><button onclick=\"send('down')\">▼</button><i></i></div>"+
        "<button class='wide' onclick=\"send('back')\">رجوع</button><button class='wide' onclick=\"send('home')\">الرئيسية</button><button class='wide' onclick=\"send('recents')\">التطبيقات المفتوحة</button><p id='s'>متصل عند نجاح الاقتران</p>"+
        "<script>const t=new URLSearchParams(location.hash.slice(1)).get('pair')||'',s=document.getElementById('s');async function send(c){try{let r=await fetch('/command',{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:'pair='+encodeURIComponent(t)+'&cmd='+c});s.textContent=r.ok?'✓ تم إرسال الأمر':'انتهت الجلسة أو رمز الاقتران غير صحيح';}catch(e){s.textContent='تعذر الاتصال بالتلفزيون';}}</script></html>";
    }
    private static boolean dispatch(final String command){
        if(!("up".equals(command)||"down".equals(command)||"left".equals(command)||"right".equals(command)||
             "ok".equals(command)||"back".equals(command)||"home".equals(command)||"recents".equals(command)))return false;
        final Activity a=foreground;
        MAIN.post(new Runnable(){public void run(){
            if("home".equals(command)||"recents".equals(command)){
                if(HuidiAccessibilityService.perform(command))return;
                if(a!=null){Intent i=new Intent(Intent.ACTION_MAIN);i.addCategory("home".equals(command)?Intent.CATEGORY_HOME:Intent.CATEGORY_DEFAULT);i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);try{a.startActivity(i);}catch(Exception ignored){}}
                return;
            }
            if("back".equals(command)&&HuidiAccessibilityService.perform("back"))return;
            if(a==null||a.isFinishing())return;
            int key="up".equals(command)?KeyEvent.KEYCODE_DPAD_UP:"down".equals(command)?KeyEvent.KEYCODE_DPAD_DOWN:
                "left".equals(command)?KeyEvent.KEYCODE_DPAD_LEFT:"right".equals(command)?KeyEvent.KEYCODE_DPAD_RIGHT:
                "ok".equals(command)?KeyEvent.KEYCODE_DPAD_CENTER:KeyEvent.KEYCODE_BACK;
            a.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN,key));a.dispatchKeyEvent(new KeyEvent(KeyEvent.ACTION_UP,key));
        }});
        return true;
    }
}
