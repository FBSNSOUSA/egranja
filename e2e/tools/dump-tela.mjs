import { chromium } from '@playwright/test';
const [,, email, pass, ...routes] = process.argv;
const base='http://localhost:18000';
const r0 = email==='-' ? {data:{access_token:'',refresh_token:'',usuario:{}}} : await (await fetch(base+'/api/v1/auth/login',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({login:email,senha:pass})})).json();
const d0=r0.data;
const b = await chromium.launch();
const ctx = await b.newContext({viewport:{width:1280,height:900}, locale:'pt-BR'});
if(email!=='-') await ctx.addInitScript(([a,r,u])=>{ localStorage.setItem('egranja_access_token',a); localStorage.setItem('egranja_refresh_token',r); localStorage.setItem('egranja_user',JSON.stringify({id:u.id,login:'',nome:u.nome,tipo:u.tipo,ativo:true,email:'',telefone:'',foto_url:''})); },[d0.access_token,d0.refresh_token,d0.usuario]);
const p = await ctx.newPage();
p.on('pageerror', e=>console.log('PAGEERR', String(e).slice(0,300)));
await p.goto(base+'/#/painel');
await p.waitForTimeout(5000);
const dump = async (r) => {
  await p.evaluate((h)=>{location.hash=h}, r);
  await p.waitForTimeout(3000);
  const d = await p.evaluate(()=>{
    const out={texts:[],buttons:[],inputs:[]};
    document.querySelectorAll('flt-semantics').forEach(n=>{
      const inp=n.querySelector(':scope > input, :scope > textarea');
      if(inp){ out.inputs.push((inp.getAttribute('aria-label')||'')+'['+inp.type+']'); return;}
      const role=n.getAttribute('role');
      const t=(n.getAttribute('aria-label')||n.textContent||'').trim().replace(/\s+/g,' ');
      if(!t) return;
      if(role==='button'||role==='tab'||role==='checkbox'||role==='switch'||role==='radio'||role==='link') out.buttons.push(role+':'+t.slice(0,50));
      else if(!n.querySelector('flt-semantics')) out.texts.push(t.slice(0,70));
    });
    return out;
  });
  console.log('=== '+r+' -> '+await p.evaluate(()=>location.hash));
  console.log(' T:', [...new Set(d.texts)].join(' | ').slice(0,700));
  console.log(' B:', [...new Set(d.buttons)].join(' | ').slice(0,700));
  console.log(' I:', d.inputs.join(' | '));
};
for (const r of routes) await dump(r);
await b.close();
