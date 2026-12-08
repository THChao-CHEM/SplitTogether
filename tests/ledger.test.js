import test from 'node:test';import assert from 'node:assert/strict';import {cents,split,balances,simplify} from '../js/ledger.js';
const entries=(...v)=>v.map((value,i)=>({id:String.fromCharCode(97+i),value}));
test('decimal currency is exact and bounded',()=>{assert.equal(cents('0.29'),29);assert.equal(cents('1000000'),100000000);for(const v of ['0.001','-2','1e2','1000001',''])assert.throws(()=>cents(v));});
test('equal split preserves cents',()=>assert.deepEqual(split(100,entries(1,1,1),'equal'),{a:34,b:33,c:33}));
test('exact split validates amount',()=>{assert.deepEqual(split(100,entries('0.70','0.30'),'exact'),{a:70,b:30});assert.throws(()=>split(100,entries('.30','0.60'),'exact'));});
test('percent split rounds fairly',()=>{assert.deepEqual(split(101,entries('50','30','20'),'percent'),{a:51,b:30,c:20});assert.throws(()=>split(100,entries('50','40'),'percent'));});
test('weighted shares',()=>{assert.deepEqual(split(100,entries(1,2,0),'shares'),{a:33,b:67,c:0});assert.throws(()=>split(100,entries(0,0),'shares'));});
test('expenses and repayment conserve balance',()=>{const e=[{payer_id:'a',amount_cents:100,shares:{a:34,b:33,c:33}}];const p=[{from_id:'b',to_id:'a',amount_cents:33}];const b=balances(['a','b','c'],e,p);assert.deepEqual(b,{a:33,b:0,c:-33});assert.deepEqual(simplify(b),[{from:'c',to:'a',amount:33}]);});
test('simplification settles every balance, at most n-1 transfers',()=>{const b={a:133,b:-90,c:22,d:-65};const ts=simplify(b);for(const t of ts){b[t.from]+=t.amount;b[t.to]-=t.amount;}assert.ok(Object.values(b).every(x=>x===0));assert.ok(ts.length<=3);});
