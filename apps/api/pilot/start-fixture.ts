import { createServer } from 'node:http';
import { encode } from 'jpeg-js';
import { compareLiveSelfie, loadSelfieModels, validatePilotProfile } from '../src/lib/live-selfie-models';
import { inspectProfileJpeg } from '../src/lib/profile-face-detector';
import { newFixture } from './fixture-http';

async function warm() {
  const [ort, identity, spoof] = await loadSelfieModels();
  for (const [model, size, expected] of [[identity,112,128],[spoof,128,2]] as const) {
    const tensor = new ort.Tensor('float32',new Float32Array(3*size*size),[1,3,size,size]);
    try {
      const result=await model.run({[model.inputNames[0]!]:tensor});
      try {
        const output=result[model.outputNames[0]!]?.data;
        if (!(output instanceof Float32Array) || output.length!==expected || !output.every(Number.isFinite)) throw Error('Model shape check failed');
      } finally { for (const value of Object.values(result)) value.dispose(); }
    } finally { tensor.dispose(); }
  }
  const blank=encode({data:Buffer.alloc(64*64*4),width:64,height:64},90).data;
  if (await inspectProfileJpeg(blank)) throw Error('Flat fixture should not contain a face');
}
async function main() {
  const port=Number(process.env.PORT ?? 8787);
  if (!Number.isInteger(port)||port<1||port>65535) throw Error('Invalid port');
  const denied = ['MONGODB_URI','MONGO_URI','DATABASE_URL','JWT_SECRET','CLOUDINARY_URL','FIREBASE_SERVICE_ACCOUNT_JSON'];
  if (denied.some(k=>process.env[k])) throw Error('Fixture must not inherit app infrastructure');
  const preflight=process.argv.includes('--preflight-only');
  const started=performance.now();
  await warm();
  console.info(JSON.stringify({event:'fixture-models-ready',models:3,ms:Math.round(performance.now()-started),rssMiB:Math.round(process.memoryUsage.rss()/1048576)}));
  const app=preflight?createServer((req,res)=>{
    res.setHeader('Cache-Control','no-store');
    res.setHeader('Content-Type','application/json');
    res.setHeader('X-Robots-Tag','noindex');
    const ready=req.url==='/healthz'&&req.method==='GET';
    res.writeHead(ready?200:404).end(JSON.stringify(ready?{ready:true,mode:'preflight-only'}:{error:'Not found'}));
  }):newFixture({token:process.env.PAIRZEE_FIXTURE_TOKEN??'',expires:Number(process.env.PAIRZEE_FIXTURE_EXPIRES_MS),compare:compareLiveSelfie,validateProfile:validatePilotProfile});
  app.listen(port,'0.0.0.0');
}
main().catch(()=>{console.error('Fixture startup failed');process.exitCode=1;});
