import com.google.gson.*;
import java.nio.file.*;
import java.sql.*;
import java.time.LocalDate;
import java.util.*;

/** Persistence and warehouse operations. Each request owns its connection. */
final class StockStore {
    static final LocalDate DAY = LocalDate.of(2026, 11, 27);
    private final String url;
    StockStore(Path path) throws Exception {
        Files.createDirectories(path.toAbsolutePath().getParent());
        url = "jdbc:sqlite:" + path.toAbsolutePath();
        try (Connection db = open(); Statement s = db.createStatement()) {
            s.execute("BEGIN IMMEDIATE");
            if (rows(db, "SELECT name FROM sqlite_master WHERE type='table'").isEmpty()) {
                for (String file : List.of("schema.sql", "seed.sql"))
                    for (String sql : Files.readString(Path.of("db",file)).split(";"))
                        if (!sql.isBlank()) s.execute(sql);
            }
            s.execute("COMMIT");
        }
    }

    private Connection open() throws SQLException {
        Connection db = DriverManager.getConnection(url);
        try (Statement s = db.createStatement()) {
            s.execute("PRAGMA foreign_keys=ON");
            s.execute("PRAGMA busy_timeout=10000");
        }
        return db;
    }
    private static PreparedStatement statement(Connection db,String sql,Object... args) throws SQLException {
        PreparedStatement ps=db.prepareStatement(sql);
        for (int i=0;i<args.length;i++) ps.setObject(i+1,args[i]);
        return ps;
    }
    private static List<Map<String,Object>> rows(Connection db,String sql,Object... args) throws SQLException {
        List<Map<String,Object>> result=new ArrayList<>();
        try (var ps=statement(db,sql,args);var rs=ps.executeQuery()) {
            while(rs.next()) {
                Map<String,Object> row=new LinkedHashMap<>();
                for(int i=1;i<=rs.getMetaData().getColumnCount();i++)
                    row.put(rs.getMetaData().getColumnLabel(i),rs.getObject(i));
                result.add(row);
            }
        }
        return result;
    }
    private static void update(Connection db,String sql,Object... args) throws SQLException {
        try(var ps=statement(db,sql,args)){ps.executeUpdate();}
    }
    private static long number(Map<String,Object> row,String key){return ((Number)row.get(key)).longValue();}
    private static long positive(JsonObject data,String key){
        JsonElement v=data.get(key);
        if(v==null || !v.isJsonPrimitive() || !v.getAsJsonPrimitive().isNumber())
            throw new IllegalArgumentException("Требуется целое число: "+key);
        long value=v.getAsBigDecimal().longValueExact();
        if(value<1 || value>Integer.MAX_VALUE) throw new IllegalArgumentException("Количество или код вне диапазона.");
        return value;
    }
    Object handle(String action,JsonObject data) throws SQLException {
        boolean write=Set.of("receive","orders","ship").contains(action);
        try(var db=open();var tx=db.createStatement()){
            tx.execute(write?"BEGIN IMMEDIATE":"BEGIN");
            try {
                Object result=switch(action){
                    case "state" -> Map.of("day",DAY.toString(),
                        "customers",rows(db,"SELECT * FROM customer ORDER BY id"),
                        "products",rows(db,"SELECT * FROM product ORDER BY id"),
                        "lots",rows(db,"SELECT l.*,p.name FROM lot l JOIN product p ON p.id=l.product_id ORDER BY l.product_id,l.expiry,l.id"),
                        "items",rows(db,"SELECT i.*,p.name FROM item i JOIN product p ON p.id=i.product_id ORDER BY sale_id,product_id"),
                        "orders",rows(db,"SELECT s.*,c.name FROM sale s JOIN customer c ON c.id=s.customer_id ORDER BY s.id DESC"));
                    case "orders" -> createOrder(db,data);
                    case "receive" -> receive(db,data);
                    case "plan","ship" -> allocate(db,positive(data,"order"),action.equals("ship"));
                    default -> throw new IllegalArgumentException("Неизвестная операция");
                };
                tx.execute("COMMIT");
                return result;
            } catch (SQLException | RuntimeException ex) {
                tx.execute("ROLLBACK");
                throw ex;
            }
        }
    }
    private static Object receive(Connection db,JsonObject data) throws SQLException {
        LocalDate expiry=LocalDate.parse(data.get("expiry").getAsString());
        if(expiry.isBefore(DAY)) throw new IllegalArgumentException("Срок годности истёк.");
        update(db,"INSERT INTO lot(product_id,boxes,expiry) VALUES(?,?,?)",positive(data,"product"),positive(data,"boxes"),expiry.toString());
        return rows(db,"SELECT last_insert_rowid() AS id").get(0);
    }
    private static Object createOrder(Connection db,JsonObject data) throws SQLException {
        var lines=data.getAsJsonArray("lines");
        if(lines==null || lines.isEmpty()) throw new IllegalArgumentException("Добавьте товар.");
        update(db,"INSERT INTO sale(customer_id) VALUES(?)",positive(data,"customer"));
        var order=rows(db,"SELECT last_insert_rowid() AS id").get(0);
        for(JsonElement element:lines){
            var line=element.getAsJsonObject();
            update(db,"INSERT INTO item VALUES(?,?,?) ON CONFLICT(sale_id,product_id) DO UPDATE SET boxes=item.boxes+excluded.boxes",
                order.get("id"),positive(line,"product"),positive(line,"boxes"));
        }
        return order;
    }
    private static Object allocate(Connection db,long order,boolean ship) throws SQLException {
        var sales=rows(db,"SELECT state,shipped_on FROM sale WHERE id=?",order);
        if(sales.isEmpty()) throw new IllegalArgumentException("Заказ не найден.");
        List<List<Long>> picks=new ArrayList<>();
        if("SHIPPED".equals(sales.get(0).get("state"))){
            for(var r:rows(db,"SELECT * FROM pick WHERE sale_id=? ORDER BY product_id,lot_id",order))
                picks.add(List.of(number(r,"product_id"),number(r,"lot_id"),number(r,"boxes")));
            return Map.of("status","Уже отгружен "+sales.get(0).get("shipped_on"),"picks",picks);
        }
        List<Planner.Line> lines=new ArrayList<>();
        for(var r:rows(db,"SELECT * FROM item WHERE sale_id=? ORDER BY product_id",order))
            lines.add(new Planner.Line(number(r,"product_id"),number(r,"boxes")));
        if(lines.isEmpty()) throw new IllegalArgumentException("Пустой заказ.");
        List<Planner.Lot> lots=new ArrayList<>();
        for(var r:rows(db,"SELECT l.* FROM lot l JOIN item i ON i.product_id=l.product_id WHERE i.sale_id=?",order))
            lots.add(new Planner.Lot(number(r,"id"),number(r,"product_id"),LocalDate.parse((String)r.get("expiry")),number(r,"boxes")));
        for(var pick:new Planner.FefoPolicy().allocate(lines,lots,DAY)){
            picks.add(List.of(pick.product(),pick.lot(),pick.boxes()));
            if(ship){
                update(db,"UPDATE lot SET boxes=boxes-? WHERE id=?",pick.boxes(),pick.lot());
                update(db,"INSERT INTO pick VALUES(?,?,?,?)",order,pick.product(),pick.lot(),pick.boxes());
            }
        }
        if(ship) update(db,"UPDATE sale SET state='SHIPPED',shipped_on=? WHERE id=?",DAY.toString(),order);
        return Map.of("status",ship?"Отгружен":"План отбора","picks",picks);
    }
}
