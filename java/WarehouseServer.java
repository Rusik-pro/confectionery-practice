import com.google.gson.*;
import com.sun.net.httpserver.*;
import java.awt.Desktop;
import java.net.*;
import java.nio.file.*;
import java.io.IOException;
import java.util.Map;
import java.util.concurrent.Executors;
import static java.nio.charset.StandardCharsets.UTF_8;

public class WarehouseServer {
    private static final Gson JSON=new GsonBuilder().serializeNulls().create();
    private static void send(HttpExchange x,int code,String type,byte[] bytes) throws IOException {
        x.getResponseHeaders().set("Content-Type",type+"; charset=utf-8");
        x.getResponseHeaders().set("Cache-Control","no-store");
        x.sendResponseHeaders(code,bytes.length);
        x.getResponseBody().write(bytes);
    }
    private static void json(HttpExchange x,int code,Object data) throws IOException {
        send(x,code,"application/json",JSON.toJson(data).getBytes(UTF_8));
    }
    private static void serve(HttpExchange x,StockStore store,String origin) throws IOException {
        try(x){
            String path=x.getRequestURI().getPath(), method=x.getRequestMethod();
            if(method.equals("GET") && Map.of("/","index.html","/style.css","style.css","/app.js","app.js").containsKey(path)){
                String file=path.equals("/")?"index.html":path.substring(1);
                send(x,200,switch(file){case "index.html" -> "text/html";case "style.css" -> "text/css";default -> "text/javascript";},Files.readAllBytes(Path.of("web",file)));
                return;
            }
            try{
                if(method.equals("GET") && path.equals("/api/state")){json(x,200,store.handle("state",null));return;}
                if(!method.equals("POST") || !path.matches("/api/(orders|receive|plan|ship)")){json(x,404,Map.of());return;}
                if(!origin.equals(x.getRequestHeaders().getFirst("Origin")) || !"application/json".equals(x.getRequestHeaders().getFirst("Content-Type"))){json(x,403,Map.of("error","Недопустимый источник запроса."));return;}
                byte[] bytes=x.getRequestBody().readNBytes(65537);
                if(bytes.length>65536) throw new IllegalArgumentException("Слишком большой запрос.");
                JsonObject input=JsonParser.parseString(new String(bytes,UTF_8)).getAsJsonObject();
                json(x,200,store.handle(path.substring(5),input));
            }catch(Exception ex){
                String msg=ex.getMessage()==null?"Проверьте данные запроса.":ex.getMessage();
                if(msg.startsWith("SHORT ")){
                    String[] fields=msg.split(" ");
                    msg="Товар № "+fields[1]+": не хватает "+fields[2]+" кор. Заказ остаётся открытым.";
                }
                json(x,400,Map.of("error",msg));
            }
        }
    }
    public static void main(String[] args) throws Exception {
        Path db=Path.of("local","warehouse.db");
        int port=0;
        boolean browser=true;
        for(int i=0;i<args.length;i++) switch(args[i]){
            case "--db" -> db=Path.of(args[++i]);
            case "--port" -> port=Integer.parseInt(args[++i]);
            case "--no-browser" -> browser=false;
            default -> throw new IllegalArgumentException(args[i]);
        }
        StockStore store=new StockStore(db);
        HttpServer server=HttpServer.create(new InetSocketAddress("127.0.0.1",port),32);
        String origin="http://127.0.0.1:"+server.getAddress().getPort();
        server.createContext("/",x->serve(x,store,origin));
        server.setExecutor(Executors.newFixedThreadPool(4));
        server.start();
        System.out.println(origin);
        if(browser && Desktop.isDesktopSupported()){
            try {Desktop.getDesktop().browse(URI.create(origin));}
            catch(Exception e){System.err.println("Open the printed URL in your browser.");}
        }
    }
}
