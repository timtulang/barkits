import { HttpError, json, readJson } from './http.mjs';

const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i;
const mutations=new Map([
  ['create',['create_circle',2,'create']],
  ['rename',['rename_circle',3,'write']],
  ['delete',['delete_circle',2,'write']],
]);

async function query(sql,statement,params) {
  try {
    const [row]=await sql.query(statement,params);
    if(!row || row.value===undefined)throw new Error('Missing circle result.');
    return row.value;
  } catch(error) {
    if(error?.code==='42501')throw new HttpError(403,'Your circle role doesn’t allow this action.');
    throw error;
  }
}

export async function circles(sql,session,request,parts,limits) {
  if(!session)throw new HttpError(401,'Sign in again to continue.');
  if(request.method==='GET' && parts.length===0) {
    await limits.account(session,'read');
    const offset=new URL(request.url).searchParams.get('offset')??'0';
    if(!/^\d+$/.test(offset)||Number(offset)>100000||Number(offset)%50)throw new HttpError(400,'Choose a valid circles page.');
    return json(await query(sql,'select barkits.list_circles($1,$2) as value',[session,Number(offset)]));
  }
  if(request.method==='GET' && parts.length===1 && uuid.test(parts[0])) {
    await limits.account(session,'read');
    const data=await query(sql,'select barkits.get_circle($1,$2) as value',[session,parts[0]]);
    if(!data)throw new HttpError(404,'Couldn’t find this circle.');
    return json(data);
  }
  const mutation=request.method==='POST' && parts.length===1 ? mutations.get(parts[0]) : undefined;
  if(!mutation)throw new HttpError(404,'This circle action isn’t available.');
  const [name,count,budget]=mutation;
  await limits.account(session,budget);
  const body=await readJson(request);
  if(!Array.isArray(body)||body.length!==count||typeof body[0]!=='string'||!uuid.test(body[0])||
    (name==='create_circle' ? typeof body[1]!=='string' : !Number.isInteger(body[1])||body[1]<1)||
    (name==='rename_circle' && typeof body[2]!=='string'))throw new HttpError(400,'Check the circle name, ID and saved revision.');
  const placeholders=Array.from({length:count+1},(_,i)=>'$'+(i+1)).join(',');
  const result=await query(sql,`select barkits.${name}(${placeholders}) as value`,[session,...body]);
  if(result===null || (name==='delete_circle' && result!==true))throw new HttpError(503,'Barkits couldn’t confirm the circle change.');
  return json(name==='delete_circle'?{deleted:true}:result);
}
