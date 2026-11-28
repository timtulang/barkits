import assert from 'node:assert/strict';
import {spawn,spawnSync} from 'node:child_process';
import {randomBytes,randomUUID,createHash} from 'node:crypto';
import {createApi} from '../server/api.mjs';

let url;
try {url=new URL(process.env.DIRECT_DATABASE_URL);} catch {throw new Error('Set DIRECT_DATABASE_URL to isolated local PostgreSQL.');}
assert.ok(['postgres:','postgresql:'].includes(url.protocol)&&url.hostname==='127.0.0.1'&&url.pathname==='/barkits_r2_circles',
  'This fixture check requires the isolated local barkits_r2_circles database.');
const env={...process.env,PGPASSWORD:decodeURIComponent(url.password)};
const args=['-X','--no-password','-Atq','--set=ON_ERROR_STOP=1','--set=VERBOSITY=verbose',
  '-h',url.hostname,'-p',url.port||'5432','-U',decodeURIComponent(url.username),'-d','barkits_r2_circles'];
const quote=value=>"'"+String(value).replaceAll("'","''")+"'";
function sql(statement) {
  const result=spawnSync('psql',args,{input:statement,env,encoding:'utf8',timeout:15000});
  if(result.status!==0){
    const found=/ERROR:\s+([A-Z0-9]{5}):\s*([^\n]+)/.exec(result.stderr??'');
    throw Object.assign(new Error(found?.[2]??'Local SQL failed.'),{code:found?.[1]});
  }
  return result.stdout.trim();
}
function parallel(statement,runtime=true) {
  return new Promise((resolve,reject)=>{
    const child=spawn('psql',args,{env,timeout:15000});let error='';
    child.stdout.resume();child.stderr.on('data',data=>{error+=data;});child.on('error',reject);
    child.on('close',code=>resolve({code,error}));child.stdin.end((runtime?'set role barkits_runtime;':'')+statement);
  });
}
const users=[];
const tokens=Array.from({length:3},()=>randomBytes(32).toString('base64url'));
const digests=tokens.map(value=>createHash('sha256').update(value).digest('hex'));
const group=randomUUID(),raceGroup=randomUUID(),duplicateGroup=randomUUID(),capacityGroup=randomUUID();
const origin='http://127.0.0.1:8788';
const adapter={async query(statement,params){
  const prepared='select coalesce(json_agg(row_to_json(result)),\'[]\'::json) from ('+statement+') result';
  const result=sql('begin;set local role barkits_runtime;prepare request_query as '+prepared+';execute request_query('
    +params.map(value=>typeof value==='number'?String(value):quote(value)).join(',')+');commit;');
  return JSON.parse(result);
}};
const api=createApi({origin,signingKey:'local-circle-verification-only',clientId:'local-only',googleClient:{},sql:adapter,vercel:false});
async function request(index,path,body,status=200){
  const response=await api(new Request(origin+path,{method:body===undefined?'GET':'POST',headers:{Origin:origin,
    Cookie:'barkits_session='+tokens[index],'Content-Type':'application/json'},body:body===undefined?undefined:JSON.stringify(body)}));
  assert.equal(response.status,status);return response.json();
}
try {
  for(let i=0;i<3;i++){
    sql(`set role barkits_runtime;select barkits.start_google_session(${quote(digests[i===1?0:i])},'Local circle check',${quote(digests[i])},null);`);
    const id=sql(`select id from barkits.session_user(${quote(digests[i])});`);if(!users.includes(id))users.push(id);
  }
  const created=await request(0,'/api/circles/create',[group,'Local circle']);assert.equal(created.role,'owner');
  assert.deepEqual(await request(1,'/api/circles/'+group),created);
  const listed=await request(1,'/api/entry?__barkits_route=circles&path=circles&offset=0');assert.equal(listed.total,1);
  await request(2,'/api/circles/'+group,undefined,404);
  await request(2,'/api/circles/rename',[group,1,'Forbidden'],403);
  sql(`insert into barkits.circle_members values(${quote(group)},${quote(users[1])},'admin');`);
  const renamed=await request(2,'/api/circles/rename',[group,1,'Saved circle']);assert.equal(renamed.revision,2);
  await request(0,'/api/circles/delete',[group,1],409);
  await request(2,'/api/circles/delete',[group,2],403);
  assert.deepEqual(await request(0,'/api/circles/delete',[group,2]),{deleted:true});
  const create=id=>`select barkits.create_circle(${quote(digests[0])},${quote(id)},'Concurrent circle');`;
  sql(create(raceGroup));
  const renamedRace=await Promise.all(['First','Second'].map(name=>parallel(
    `select barkits.rename_circle(${quote(digests[0])},${quote(raceGroup)},1,${quote(name)});`)));
  assert.equal(renamedRace.filter(x=>x.code===0).length,1);
  assert.equal(renamedRace.filter(x=>x.error.includes('P0001')).length,1);
  assert.equal(JSON.parse(sql(`select barkits.get_circle(${quote(digests[0])},${quote(raceGroup)});`)).revision,2);
  const duplicate=await Promise.all([parallel(create(duplicateGroup)),parallel(create(duplicateGroup))]);
  assert.ok(duplicate.every(x=>x.code===0));
  assert.equal(sql(`select count(*) from barkits.circles where id=${quote(duplicateGroup)};`),'1');
  sql(create(capacityGroup));
  const extra=Array.from({length:99},()=>randomUUID());users.push(...extra);
  sql('insert into barkits.users(id,display_name) values '+extra.map(id=>`(${quote(id)},'Local member')`).join(',')+';');
  sql('insert into barkits.circle_members(circle_id,user_id) values '+extra.slice(0,98).map(id=>`(${quote(capacityGroup)},${quote(id)})`).join(',')+';');
  const capacity=await Promise.all([extra[98],users[1]].map(id=>parallel(
    `insert into barkits.circle_members(circle_id,user_id) values(${quote(capacityGroup)},${quote(id)});`,false)));
  assert.equal(capacity.filter(x=>x.code===0).length,1);
  assert.equal(capacity.filter(x=>x.error.includes('P0001')).length,1);
  assert.equal(sql(`select count(*) from barkits.circle_members where circle_id=${quote(capacityGroup)};`),'100');
  const owned=Number(sql(`select count(*) from barkits.circles where owner_id=${quote(users[0])};`));
  for(let i=owned;i<19;i++)sql(create(randomUUID()));
  const ownership=await Promise.all([parallel(create(randomUUID())),parallel(create(randomUUID()))]);
  assert.equal(ownership.filter(x=>x.code===0).length,1);
  assert.equal(ownership.filter(x=>x.error.includes('P0001')).length,1);
  assert.equal(sql(`select count(*) from barkits.circles where owner_id=${quote(users[0])};`),'20');
  console.log('Local API/two-session persistence, role isolation, stale writes, duplicate creation and concurrent rename/capacity/ownership limits passed.');
} finally {
  if(users.length){
    const ids=users.map(quote).join(',');
    sql(`begin;delete from barkits.circles where owner_id in (${ids});delete from barkits.rate_limit_buckets where subject in (${users.map(id=>quote('user:'+id)).join(',')});delete from barkits.users where id in (${ids});commit;`);
  }
}
