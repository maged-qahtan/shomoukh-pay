import {createModel} from './model.mjs';
const model=createModel(), $=id=>document.getElementById(id);
function list(id,values){$(id).replaceChildren(...values.map(value=>{const li=document.createElement('li');li.textContent=value;return li}))}
function options(id,values){const el=$(id),old=el.value;el.replaceChildren(...values.map(v=>new Option(v.name,v.id)));if(values.some(v=>v.id===old))el.value=old}
function render(){const s=model.snapshot();list('networks',s.networks.map(n=>n.name+' — '+n.currency));options('networkSelect',s.networks);options('packageSelect',s.packages);list('packages',s.packages.map(p=>p.name+' — '+p.price+' / '+p.cost+' — '+p.currency));list('inventory',s.packages.map(p=>p.name+': '+p.count+' كرت تجريبي'))}
function bind(id,action){$(id).addEventListener('submit',e=>{e.preventDefault();try{action(Object.fromEntries(new FormData(e.currentTarget)));e.currentTarget.reset();render();$('status').textContent='تمت الإضافة محلياً'}catch(err){$('status').textContent=err.message}})}
bind('network',v=>model.addNetwork(v));bind('package',v=>model.addPackage(v));bind('stock',v=>model.importCodes(v.package,v.codes));render();