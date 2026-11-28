import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {test} from 'node:test';
import {createApi} from './api.mjs';

const origin='https://barkits.example';
const token='a'.repeat(43);
const digest=createHash('sha256').update(token).digest('hex');
const circle='11111111-1111-4111-8111-111111111111';
function fixture({failure,value={id:circle},retry=0}={}) {
  const calls=[],budgets=[];
  const handle=createApi({origin,signingKey:'test-only',clientId:'test',googleClient:{},vercel:true,
    sql:{async query(query,params){
      if(query.includes('consume_ip_quota'))return [{retry_after:0}];
      if(query.includes('consume_account_quota')){
        if(params[0]!==digest)throw Object.assign(new Error('Expired'),{code:'28000'});
        budgets.push(params[1]);return [{retry_after:retry}];
      }
      calls.push({query,params});if(failure)throw failure;return [{value}];
    }}});
  const request=(path,body,headers={})=>handle(new Request(origin+path,{method:body===undefined?'GET':'POST',
    headers:{Origin:origin,Cookie:'__Host-barkits_session='+token,'Content-Type':'application/json','x-vercel-forwarded-for':'192.0.2.10',...headers},
    body:body===undefined?undefined:JSON.stringify(body)}));
  return {request,calls,budgets};
}

test('circle reads bind cookie/native identity and accept rewrite metadata',async()=>{
  const f=fixture();
  const response=await f.request('/api/entry?__barkits_route=circles&path=circles&offset=50&user_id=victim');
  assert.equal(response.status,200);assert.equal(response.headers.get('cache-control'),'no-store');
  assert.deepEqual(f.calls[0],{query:'select barkits.list_circles($1,$2) as value',params:[digest,50]});
  assert.equal((await f.request('/api/circles/'+circle,undefined,{Cookie:'',Authorization:'Bearer '+token})).status,200);
  assert.deepEqual(f.calls[1],{query:'select barkits.get_circle($1,$2) as value',params:[digest,circle]});
  assert.deepEqual(f.budgets,['read','read']);
  for(const offset of ['-1','1','100050','NaN'])assert.equal((await f.request('/api/circles?offset='+offset)).status,400);
  assert.equal((await f.request('/api/circles/not-a-uuid')).status,404);
  assert.equal((await fixture({value:null}).request('/api/circles/'+circle)).status,404);
});

test('circle writes use an allowlisted function, bound inputs and existing quotas',async()=>{
  const f=fixture();
  assert.equal((await f.request('/api/circles/create',[circle,"O'Brien"])).status,200);
  assert.deepEqual(f.calls[0],{query:'select barkits.create_circle($1,$2,$3) as value',params:[digest,circle,"O'Brien"]});
  assert.equal((await f.request('/api/circles/rename',[circle,1,'Weekend'])).status,200);
  assert.deepEqual(f.calls[1],{query:'select barkits.rename_circle($1,$2,$3,$4) as value',params:[digest,circle,1,'Weekend']});
  assert.deepEqual(f.budgets,['create','write']);
  const d=fixture({value:true});const response=await d.request('/api/circles/delete',[circle,2]);
  assert.equal(response.status,200);assert.deepEqual(await response.json(),{deleted:true});
  assert.deepEqual(d.calls[0],{query:'select barkits.delete_circle($1,$2,$3) as value',params:[digest,circle,2]});
  assert.equal((await fixture({value:false}).request('/api/circles/delete',[circle,2])).status,503);
  assert.equal((await f.request('/api/circles/execute',[circle,1])).status,404);
});

test('circle actions reject malformed input, expired sessions and foreign origins',async()=>{
  const f=fixture();
  for(const [action,body] of [['create',{}],['create',[circle,'name','owner']],['create',['bad','name']],
    ['create',[circle,null]],['rename',[circle,'1','name']],['rename',[circle,0,'name']],['delete',[circle,1.5]]]){
    assert.equal((await f.request('/api/circles/'+action,body)).status,400);
  }
  assert.equal((await f.request('/api/circles',undefined,{Cookie:''})).status,401);
  assert.equal((await f.request('/api/circles',undefined,{Cookie:'',Authorization:'Bearer '+'b'.repeat(43)})).status,401);
  assert.equal((await f.request('/api/circles/create',[circle,'Name'],{Origin:'https://evil.example'})).status,403);
  assert.equal(f.calls.length,0);
});

test('circle permission, conflict, database and quota failures never report success',async()=>{
  for(const [code,status] of [['42501',403],['P0001',409],['22023',400],[undefined,503]]){
    const f=fixture({failure:Object.assign(new Error('Denied'),{code})});
    assert.equal((await f.request('/api/circles/rename',[circle,1,'Name'])).status,status);
  }
  const f=fixture({retry:20});const response=await f.request('/api/circles/create',[circle,'Name']);
  assert.equal(response.status,429);assert.equal(response.headers.get('retry-after'),'20');assert.equal(f.calls.length,0);
});
