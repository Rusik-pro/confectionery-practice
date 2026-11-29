const $ = id => document.getElementById(id);
const esc = value => String(value).replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
let state, selected = 1, stock = false;
async function api(path, body) {
  const response = await fetch("/api/" + path, body ? {method:"POST", headers:{"Content-Type":"application/json"}, body:JSON.stringify(body)} : {});
  const data = await response.json();
  if (!response.ok) throw Error(data.error || "Не удалось выполнить операцию.");
  return data;
}
const pill = (label, color="") => '<span class="pill '+color+'">'+label+'</span>';
const status = order => order.state === "OPEN" ? pill("Открыт") : pill("Отгружен","green");
const line = (name,value) => '<div class="line"><span>'+esc(name)+'</span><b>'+esc(value)+'</b></div>';
function render() {
  const open = state.orders.filter(o => o.state === "OPEN").length;
  const available = state.lots.reduce((n,l) => n+(l.expiry >= state.day ? l.boxes : 0),0);
  $("overview").textContent = "Заказы покупателей и отбор по срокам годности";
  $("metrics").innerHTML = [["Открытые заказы",open],["Пригодно к отгрузке, кор.",available],["Отгружено заказов",state.orders.length-open]].map(([s,n])=>'<div class="metric"><span>'+s+'</span><b>'+n+'</b></div>').join("");
  $("ordersTab").classList.toggle("active",!stock); $("stockTab").classList.toggle("active",stock);
  $("ordersView").hidden=stock; $("stockView").hidden=!stock;
  $("add").textContent=stock ? "+ Принять партию" : "+ Создать заказ";
  $("orders").innerHTML=state.orders.map(o=>'<button class="order '+(o.id===selected?'selected':'')+'" data-id="'+o.id+'"><span><b>Заказ № '+o.id+'</b><small>'+esc(o.name)+'</small></span>'+status(o)+'</button>').join("");
  const order=state.orders.find(o=>o.id===selected);
  $("controls").hidden=!order;
  $("detail").innerHTML= order ? '<h2>Заказ № '+order.id+'</h2><p>'+esc(order.name)+' · '+status(order)+'</p>'+state.items.filter(i=>i.sale_id===selected).map(i=>line(i.name,i.boxes+' кор.')).join("") : '<h2>Выберите заказ</h2>';
  $("ship").hidden=order?.state==="SHIPPED";
  $("plan").textContent=order?.state==="SHIPPED" ? "Лист отгрузки" : "Показать план";
  $("lots").innerHTML=state.lots.map(l=>'<tr><td>№ '+l.id+'</td><td>'+esc(l.name)+'</td><td>'+esc(l.expiry)+'</td><td>'+l.boxes+'</td><td>'+(l.boxes===0?pill("Исчерпана"):l.expiry<state.day?pill("Просрочена","red"):pill("Доступна","green"))+'</td></tr>').join("");
}
async function refresh(){state=await api("state");render();}
$("orders").onclick=e=>{const row=e.target.closest("[data-id]");if(row){selected=Number(row.dataset.id);$("result").textContent="";render();}};
$("ordersTab").onclick=()=>{stock=false;render();}; $("stockTab").onclick=()=>{stock=true;render();};

async function run(action){
  const id=selected;
  $("plan").disabled=$("ship").disabled=true;
  try {
    const r=await api(action,{order:id});
    await refresh();
    if(selected===id) $("result").textContent=r.status+" · № "+id+"\n"+r.picks.map(([p,l,q])=>state.products.find(v=>v.id===p).name+" · партия "+l+" → "+q+" кор.").join("\n");
  } catch(e){if(selected===id)$("result").textContent=e.message;}
  finally{$("plan").disabled=$("ship").disabled=false;}
}
$("plan").onclick=()=>run("plan"); $("ship").onclick=()=>run("ship");
const options=items=>items.map(i=>'<option value="'+i.id+'">'+esc(i.name)+'</option>').join("");
$("add").onclick=()=>{
  $("error").textContent=""; $("title").textContent=stock?"Приёмка партии":"Новый заказ";
  $("fields").innerHTML=stock?'<label>Товар<select id="product">'+options(state.products)+'</select></label><label>Количество коробок<input id="qty" type="number" min="1" max="100000" value="1" required></label><label>Годна до<input id="expiry" type="date" min="'+state.day+'" value="2026-12-20" required></label>':'<label>Покупатель<select id="customer">'+options(state.customers)+'</select></label>'+state.products.map(p=>'<label>'+esc(p.name)+', кор.<input data-product="'+p.id+'" type="number" min="0" max="100000" value="0" required></label>').join("");
  $("modal").showModal();
};
$("cancel").onclick=()=>$("modal").close();
$("form").onsubmit=async e=>{
  e.preventDefault();$("submit").disabled=true;
  try {
    if(stock)await api("receive",{product:Number($("product").value),boxes:Number($("qty").value),expiry:$("expiry").value});
    else {const lines=[...document.querySelectorAll("[data-product]")].map(i=>({product:Number(i.dataset.product),boxes:Number(i.value)})).filter(i=>i.boxes>0);
      const r=await api("orders",{customer:Number($("customer").value),lines});selected=r.id;
    }
    $("result").textContent="";$("modal").close();await refresh();
  } catch(err){$("error").textContent=err.message;}finally{$("submit").disabled=false;}
};
refresh().catch(e=>{$("overview").textContent=e.message;});