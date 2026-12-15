import { test } from 'node:test';
import { strict as a } from 'node:assert';
import { createHash } from 'node:crypto';
import { newFixture } from './fixture-http';
const hash = (b:Buffer) => createHash('sha256').update(b).digest('hex');
const jpeg = (n:number) => Buffer.from([255,216,n,n,n,n,255,217]);
const frame = (b:Buffer) => { const x = Buffer.alloc(4);x.writeUInt32BE(b.length);return Buffer.concat([x,b]); };
test('fixture only: explicit consent, token, immutable images, replay, expiry and zeroed frames', async t => {
  let t0 = Date.now(), observed: Buffer[] = [];
  const code = 'a'.repeat(43), photo = jpeg(1), front = jpeg(2), turn = jpeg(3);
  const server = newFixture({token:code,expires:t0+600_000,clock:()=>t0,validateProfile:async(p)=>p.equals(photo),compare:async(p,f,b,d)=>{
    a.deepEqual([p,f,b],[photo,front,turn]);a.ok(d===1||d===-1);observed=[p,f,b];return 'match';
  }});
  await new Promise<void>(done=>server.listen(0,'127.0.0.1',done));
  t.after(()=>{server.closeAllConnections();server.close();});
  const port = (server.address() as {port:number}).port;
  const base = 'http://127.0.0.1:'+port;
  const ask = (override={}) => JSON.stringify({consent:'fixture-selfie-v1',profileDigest:hash(photo),frontDigest:hash(front),...override});
  const start = (data=ask(), token=code) => fetch(base+'/challenge',{method:'POST',headers:{'Content-Type':'application/json',authorization:'Bearer '+token},body:data});
  const check = (p=photo, consent='fixture-profile-v2') => fetch(base+'/profile-check',{method:'POST',headers:{'Content-Type':'application/octet-stream',authorization:'Bearer '+code,'x-photo-consent':consent},body:p});
  const finish = (id:string, p=photo, f=front, b=turn) => fetch(base+'/submit',{method:'POST',headers:{'Content-Type':'application/octet-stream',authorization:'Bearer '+code,'x-selfie-challenge':id},body:Buffer.concat([frame(p),frame(f),b])});
  a.equal((await fetch(base+'/healthz')).status,200);
  a.equal((await start(ask(),'production-token')).status,404);
  a.equal((await start(ask({consent:'other'}))).status,400);
  a.equal((await start()).status,409);
  a.equal((await check(photo,'invalid')).status,400);
  a.equal((await check(jpeg(4))).status,422);
  a.equal((await check()).status,200);
  a.equal((await start(ask({profileDigest:hash(jpeg(4))}))).status,409);
  let r=await start();a.equal(r.status,200);const {challenge}=await r.json();
  a.equal((await finish(challenge,jpeg(4))).status,409);
  a.equal((await finish(challenge)).status,400);
  const clean=(await (await start()).json()).challenge;
  a.equal((await finish(clean,photo,front,front)).status,400);
  const clean2=(await (await start()).json()).challenge;
  r=await finish(clean2);a.equal(r.status,200);a.deepEqual(await r.json(),{verdict:'match'});
  a.ok(observed.length===3&&observed.every(b=>b.every(x=>x===0)));
  a.equal((await finish(clean2)).status,400);
  t0+=601_000;a.equal((await start()).status,404);
});

test('phone pilot: already accepted request can be polled without uploading photos again', async t => {
  const now = Date.now(), code = 'a'.repeat(43);
  const photo = jpeg(5), front = jpeg(6), turn = jpeg(7);
  let release!: (value: 'match') => void;
  const verdict = new Promise<'match'>(resolve => { release = resolve; });
  let seen: Buffer[] = [];
  const server = newFixture({token:code,expires:now+600_000,validateProfile:async()=>true,
    compare:async(p,f,b)=>{ seen = [p,f,b]; return verdict; }});
  await new Promise<void>(done=>server.listen(0,'127.0.0.1',done));
  t.after(()=>{server.closeAllConnections();server.close();});
  const base = 'http://127.0.0.1:'+(server.address() as {port:number}).port;
  const auth = {authorization:'Bearer '+code};
  const status = () => fetch(base+'/status',{headers:auth});
  a.equal((await fetch(base+'/status')).status,404);
  a.deepEqual(await (await status()).json(),{state:'none'});
  const p = await fetch(base+'/profile-check',{method:'POST',headers:{...auth,
    'content-type':'application/octet-stream','x-photo-consent':'fixture-profile-v2'},body:photo});
  a.equal(p.status,200);
  const c = await fetch(base+'/challenge',{method:'POST',headers:{...auth,'content-type':'application/json'},
    body:JSON.stringify({consent:'fixture-selfie-v1',profileDigest:hash(photo),frontDigest:hash(front)})});
  const {challenge}=await c.json();
  const s=await fetch(base+'/return-submit',{method:'POST',headers:{...auth,
    'content-type':'application/octet-stream','x-selfie-challenge':challenge},body:Buffer.concat([frame(photo),frame(front),turn])});
  a.equal(s.status,202);
  const pending = await s.json();
  a.equal(pending.state,'pending');
  a.equal(pending.id,challenge);
  a.deepEqual(await (await status()).json(),pending);
  release('match');
  const restored = await (await status()).json();
  a.equal(restored.state,'verified');
  a.ok(seen.length===3 && seen.every(buf=>buf.every(byte=>byte===0)));
});
