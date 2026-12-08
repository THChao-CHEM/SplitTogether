export function cents(value) {
  const s = String(value).trim();
  if (!/^\d+(\.\d{1,2})?$/.test(s)) throw Error('Enter a dollar amount with at most two decimals.');
  const [a,b=''] = s.split('.'); const n = Number(a)*100+Number(b.padEnd(2,'0'));
  if (!Number.isSafeInteger(n) || n>100000000) throw Error('Amount must be at most $1,000,000.');
  return n;
}
export const money = n => new Intl.NumberFormat('en-US',{style:'currency',currency:'USD'}).format(n/100);
export function split(amount, entries, method) {
  if (!Number.isSafeInteger(amount) || amount<=0 || !entries.length || new Set(entries.map(e=>e.id)).size!==entries.length) throw Error('Enter a positive amount and select participants.');
  if (method==='exact') {
    const vals=entries.map(e=>cents(e.value));
    if(vals.reduce((a,b)=>a+b,0)!==amount) throw Error('Exact amounts must add up to the expense total.');
    return Object.fromEntries(entries.map((e,i)=>[e.id,vals[i]]));
  }
  const weights=entries.map(e=>method==='equal'?1:method==='percent'?cents(e.value):Number(e.value));
  if(weights.some(w=>!Number.isSafeInteger(w)||w<0||w>1000000)) throw Error('Enter valid nonnegative weights (shares must be whole numbers).');
  const total=weights.reduce((a,b)=>a+b,0);
  if(!total || (method==='percent'&&total!==10000)) throw Error(method==='percent'?'Percentages must add up to 100%.':'At least one share must be positive.');
  const t=BigInt(total), a=BigInt(amount);
  const parts=entries.map((e,i)=>({id:e.id,n:Number(a*BigInt(weights[i])/t),r:a*BigInt(weights[i])%t,i}));
  let rem=amount-parts.reduce((s,p)=>s+p.n,0);
  for(const p of [...parts].sort((x,y)=>x.r===y.r?x.i-y.i:x.r>y.r?-1:1)) {if(!rem)break;p.n++;rem--;}
  return Object.fromEntries(parts.map(p=>[p.id,p.n]));
}
export function balances(members,expenses,settlements) {
 const b=Object.fromEntries(members.map(id=>[id,0]));
 for(const e of expenses){b[e.payer_id]=(b[e.payer_id]||0)+e.amount_cents;for(const [id,n] of Object.entries(e.shares)) b[id]=(b[id]||0)-n;}
 for(const s of settlements){b[s.from_id]=(b[s.from_id]||0)+s.amount_cents;b[s.to_id]=(b[s.to_id]||0)-s.amount_cents;}
 return b;
}
// Greedy net settlement: at most n-1 transfers; not necessarily globally optimal.
export function simplify(b) {
 const d=Object.entries(b).filter(([,n])=>n<0).map(([id,n])=>({id,n:-n})).sort((a,b)=>b.n-a.n);
 const c=Object.entries(b).filter(([,n])=>n>0).map(([id,n])=>({id,n})).sort((a,b)=>b.n-a.n);
 const out=[];let i=0,j=0;
 while(i<d.length&&j<c.length){const n=Math.min(d[i].n,c[j].n);out.push({from:d[i].id,to:c[j].id,amount:n});d[i].n-=n;c[j].n-=n;if(!d[i].n)i++;if(!c[j].n)j++;}
 return out;
}
